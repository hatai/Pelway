//! 外部への送信の開始・結果・人の確定（#1436、ADR 0016）。

use pelway_contract::approval::{
    ApprovalCard, ApproveError, ApproveRequest, ConfirmOutcomeError, ConfirmOutcomeRequest,
    ConfirmOutcomeResponse, ConfirmedResult, Decider, OUTCOME_BASIS_MAX_CHARS, SendResult,
};
use pelway_contract::handoff::{HandoffContext, HandoffRequest};
use pelway_contract::ids::{IdempotencyKey, MemberId};
use pelway_contract::ledger::{ApprovalLedger, BeginApproval, NewCard, SendTicket};
use pelway_contract::member::MemberKind;
use pelway_contract::snapshot::ActionPayload;
use pelway_contract::task::{ActionKind, TaskState};

const CARD: &str = "card-outcome";
const APPROVER: &str = "m-approver";

fn ledger() -> ApprovalLedger {
    let mut ledger = ApprovalLedger::new();
    ledger
        .create_card(NewCard {
            workspace_id: "ws-synthetic".into(),
            channel_id: "ch-synthetic".into(),
            card_id: CARD.into(),
            payload: ActionPayload {
                action_kind: ActionKind::CustomerSend,
                recipient: "customer@example.invalid".to_owned(),
                subject: None,
                body: "合成データの本文".to_owned(),
                attachments: Vec::new(),
                account: "acct-1".to_owned(),
                scope: Vec::new(),
                reference_version: None,
                integration_version: None,
            },
            requester: "m-requester".into(),
            decider: Decider::Member(APPROVER.into()),
            deadline: None,
        })
        .expect("new card");
    ledger
}

fn card(ledger: &ApprovalLedger) -> &ApprovalCard {
    ledger.card(&CARD.into()).expect("card")
}

/// 画面に出ている今の版と hash での承認要求。
fn approval(ledger: &ApprovalLedger, key: &str) -> ApproveRequest {
    ApproveRequest {
        card_id: CARD.into(),
        card_version: card(ledger).card_version,
        snapshot_hash: card(ledger).snapshot_hash.clone(),
        send_route: pelway_contract::approval::SendRouteKind::Simulated,
        idempotency_key: IdempotencyKey::new(format!("outcome-key-{key}-0000")).expect("key"),
    }
}

fn reserve(ledger: &mut ApprovalLedger, req: &ApproveRequest) -> SendTicket {
    match ledger.begin_approve(req, &APPROVER.into()) {
        Ok(BeginApproval::Reserved(ticket)) => ticket,
        other => panic!("予約できるはず: {other:?}"),
    }
}

/// 承認して外部への送信を始め、`result` を記録する。
fn send(ledger: &mut ApprovalLedger, key: &str, result: SendResult) -> ApproveRequest {
    let req = approval(ledger, key);
    let ticket = reserve(ledger, &req);
    let started = ledger
        .start_send(ticket, format!("op-{key}").as_str().into(), 100)
        .expect("started");
    let outcome = ledger.finish_send(started, result).expect("finished");
    assert_eq!(outcome.state, card(ledger).state);
    assert_eq!(outcome.card_version, card(ledger).card_version);
    assert_eq!(outcome.simulated_send_id, None);
    req
}

fn unknown() -> SendResult {
    SendResult::Unknown {
        reason: "no_response".to_owned(),
    }
}

fn confirmation(version: u64, result: ConfirmedResult) -> ConfirmOutcomeRequest {
    ConfirmOutcomeRequest {
        card_id: CARD.into(),
        card_version: version,
        result,
        basis: "受信者に確かめた".to_owned(),
    }
}

fn confirm(
    ledger: &mut ApprovalLedger,
    req: ConfirmOutcomeRequest,
) -> Result<ConfirmOutcomeResponse, ConfirmOutcomeError> {
    ledger.confirm_outcome(req, &APPROVER.into(), MemberKind::Human, 200)
}

#[test]
fn start_is_recorded_before_the_result_and_lost_result_becomes_unknown() {
    let mut ledger = ledger();
    let req = approval(&ledger, "a");
    let ticket = reserve(&mut ledger, &req);
    assert!(
        card(&ledger).send_attempts.is_empty(),
        "予約だけでは開始を記録しない"
    );

    let started = ledger
        .start_send(ticket, "op-a".into(), 100)
        .expect("started");
    let [attempt] = &card(&ledger).send_attempts[..] else {
        panic!("開始の記録は 1 件");
    };
    assert_eq!(attempt.operation_id.as_str(), "op-a");
    assert_eq!(attempt.card_version_approved, 1);
    assert_eq!(attempt.snapshot_hash, req.snapshot_hash);
    assert_eq!(attempt.payload, card(&ledger).payload);
    assert_eq!(attempt.started_at, 100);
    assert_eq!((&attempt.result, &attempt.confirmation), (&None, &None));
    assert_eq!(card(&ledger).state, TaskState::Sending);

    let _ = ledger.finish_send(started, unknown()).expect("finished");
    assert_eq!(card(&ledger).state, TaskState::OutcomeUnknown);
    assert_eq!(card(&ledger).card_version, 2);
    assert_eq!(card(&ledger).send_attempts[0].result, Some(unknown()));
    assert!(ledger.send_log().is_empty(), "疑似送信の記録には入れない");
}

#[test]
fn unknown_card_never_starts_another_send_with_any_key() {
    let mut ledger = ledger();
    let first = send(&mut ledger, "a", unknown());

    // 同じキーの再送には最初の結果が返り、予約はできない。
    let replay = ledger.approve(first, &APPROVER.into()).expect("replay");
    assert_eq!(replay.state, TaskState::OutcomeUnknown);
    // 違うキーは、今の版と hash を合わせても断られる。
    let other = approval(&ledger, "b");
    assert_eq!(
        ledger.approve(other, &APPROVER.into()),
        Err(ApproveError::NotAwaitingApproval {
            state: TaskState::OutcomeUnknown
        })
    );
    assert_eq!(card(&ledger).send_attempts.len(), 1);
    assert!(ledger.send_log().is_empty());
}

#[test]
fn rejected_send_keeps_the_reason_and_needs_a_new_approval() {
    let mut ledger = ledger();
    let rejected = SendResult::NotSent {
        reason: "rejected".to_owned(),
    };
    let first = send(&mut ledger, "a", rejected.clone());
    assert_eq!(card(&ledger).state, TaskState::AwaitingSendApproval);
    assert_eq!(card(&ledger).send_attempts[0].result, Some(rejected));

    let stale = ApproveRequest {
        send_route: pelway_contract::approval::SendRouteKind::Simulated,
        idempotency_key: approval(&ledger, "b").idempotency_key,
        ..first
    };
    assert_eq!(
        ledger.approve(stale, &APPROVER.into()),
        Err(ApproveError::VersionConflict { current_version: 2 })
    );

    // 新しい承認での送信は、前の記録を残したまま足される。
    let sent = SendResult::Sent {
        provider_message_id: "msg-1".to_owned(),
    };
    send(&mut ledger, "c", sent.clone());
    assert_eq!(card(&ledger).state, TaskState::SentAwaitingReply);
    assert_eq!(card(&ledger).send_attempts.len(), 2);
    assert_eq!(card(&ledger).send_attempts[1].result, Some(sent));
}

#[test]
fn confirming_sent_records_who_when_what_and_why() {
    let mut ledger = ledger();
    send(&mut ledger, "a", unknown());
    let response = confirm(&mut ledger, confirmation(2, ConfirmedResult::Sent)).expect("confirmed");
    assert_eq!(response.state, TaskState::SentAwaitingReply);
    assert_eq!(response.card_version, 3);
    assert_eq!(card(&ledger).state, TaskState::SentAwaitingReply);
    assert_eq!(card(&ledger).card_version, 3);

    let attempt = &card(&ledger).send_attempts[0];
    let record = attempt.confirmation.as_ref().expect("confirmation");
    assert_eq!(record, &response.confirmation);
    assert_eq!(record.confirmed_by, MemberId::from(APPROVER));
    assert_eq!(record.confirmed_at, 200);
    assert_eq!(record.result, ConfirmedResult::Sent);
    assert_eq!(record.basis, "受信者に確かめた");
    assert_eq!(attempt.result, Some(unknown()), "最初の結果は書き換えない");
}

#[test]
fn confirming_not_sent_invalidates_the_previous_approval() {
    let mut ledger = ledger();
    let first = send(&mut ledger, "a", unknown());
    confirm(&mut ledger, confirmation(2, ConfirmedResult::NotSent)).expect("confirmed");
    assert_eq!(card(&ledger).state, TaskState::AwaitingSendApproval);
    assert_eq!(card(&ledger).card_version, 3);

    let stale = ApproveRequest {
        send_route: pelway_contract::approval::SendRouteKind::Simulated,
        idempotency_key: approval(&ledger, "b").idempotency_key,
        ..first
    };
    assert_eq!(
        ledger.approve(stale, &APPROVER.into()),
        Err(ApproveError::VersionConflict { current_version: 3 })
    );
    assert_eq!(card(&ledger).send_attempts.len(), 1);

    // 送り直した後に前の確定が再送されても、最初の結果を返すだけで今のカードは変わらない。
    send(&mut ledger, "c", unknown());
    let before = card(&ledger).clone();
    let replay = confirm(&mut ledger, confirmation(2, ConfirmedResult::NotSent)).expect("replay");
    assert_eq!(replay.card_version, 3);
    assert_eq!(card(&ledger), &before);
    // 2 回目の結果不明は、別に確定できる。
    confirm(&mut ledger, confirmation(4, ConfirmedResult::Sent)).expect("second");
    assert_eq!(card(&ledger).state, TaskState::SentAwaitingReply);
}

#[test]
fn refused_confirmations_leave_the_card_unchanged() {
    let mut ledger = ledger();
    let ok = || confirmation(2, ConfirmedResult::Sent);
    assert_eq!(
        confirm(&mut ledger, confirmation(1, ConfirmedResult::Sent)),
        Err(ConfirmOutcomeError::NotOutcomeUnknown {
            state: TaskState::AwaitingSendApproval
        })
    );
    send(&mut ledger, "a", unknown());
    let before = card(&ledger).clone();

    let mut by = |member: &str, kind| ledger.confirm_outcome(ok(), &member.into(), kind, 1);
    assert_eq!(
        by("m-requester", MemberKind::Human),
        Err(ConfirmOutcomeError::NotDecider)
    );
    assert_eq!(
        by(APPROVER, MemberKind::Bot),
        Err(ConfirmOutcomeError::NotHuman)
    );
    let long = "あ".repeat(OUTCOME_BASIS_MAX_CHARS + 1);
    for (req, want) in [
        (
            confirmation(1, ConfirmedResult::Sent),
            ConfirmOutcomeError::VersionConflict { current_version: 2 },
        ),
        (
            ConfirmOutcomeRequest {
                basis: " \n　".to_owned(),
                ..ok()
            },
            ConfirmOutcomeError::EmptyBasis,
        ),
        (
            ConfirmOutcomeRequest {
                basis: long,
                ..ok()
            },
            ConfirmOutcomeError::BasisTooLong {
                max_chars: OUTCOME_BASIS_MAX_CHARS,
            },
        ),
    ] {
        assert_eq!(confirm(&mut ledger, req), Err(want));
    }
    assert_eq!(card(&ledger), &before);

    let at_limit = ConfirmOutcomeRequest {
        basis: "あ".repeat(OUTCOME_BASIS_MAX_CHARS),
        ..ok()
    };
    confirm(&mut ledger, at_limit).expect("上限ちょうどは通る");
    let before = card(&ledger).clone();
    assert_eq!(
        confirm(&mut ledger, confirmation(2, ConfirmedResult::NotSent)),
        Err(ConfirmOutcomeError::AlreadyConfirmed)
    );
    assert_eq!(card(&ledger), &before);
}

#[test]
fn handing_off_an_unknown_card_moves_the_right_to_confirm() {
    let mut ledger = ledger();
    send(&mut ledger, "a", unknown());
    let handoff = HandoffRequest {
        card_id: CARD.into(),
        from: APPROVER.into(),
        to: "m-next".into(),
        context: HandoffContext {
            decisions: Vec::new(),
            sent: Vec::new(),
            current_state: TaskState::OutcomeUnknown,
            remaining_work: Vec::new(),
            awaiting: "m-next".into(),
        },
    };
    ledger.hand_off(handoff, 150).expect("引き継げる");
    let version = card(&ledger).card_version;
    let req = || confirmation(version, ConfirmedResult::Sent);
    assert_eq!(
        confirm(&mut ledger, req()),
        Err(ConfirmOutcomeError::NotDecider),
        "前の承認者は確定できない"
    );
    ledger
        .confirm_outcome(req(), &"m-next".into(), MemberKind::Human, 200)
        .expect("新しい承認者は確定できる");
    assert_eq!(card(&ledger).state, TaskState::SentAwaitingReply);
}
