//! 承認カードの保存と、再起動の後の復元（#1481）。保存先は偽物で、壊れ方を選べる。

use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};

use pelway_contract::approval::{
    ApprovalCard, ApproveError, ApproveRequest, CommentError, ConfirmOutcomeError,
    ConfirmOutcomeRequest, ConfirmedResult, CreateCardError, Decider, ReviseError, ReviseRequest,
    ReviseSnapshotError, SaveCommentRequest, SendResult, SendRouteKind,
};
use pelway_contract::handoff::{HandoffContext, HandoffError, HandoffRequest};
use pelway_contract::ids::{IdempotencyKey, WorkspaceId};
use pelway_contract::ledger::{
    ApprovalLedger, BeginApproval, CardPersistence, NewCard, SendTicket, StartedSend,
};
use pelway_contract::member::MemberKind;
use pelway_contract::snapshot::ActionPayload;
use pelway_contract::store::PersistError;
use pelway_contract::task::{ActionKind, TaskState};

const WS: &str = "ws-synthetic";
const CARD: &str = "card-1";
const APPROVER: &str = "m-approver";

/// `save` の壊れ方。
#[derive(Debug, Clone, Copy, Default, PartialEq)]
enum Fault {
    #[default]
    None,
    /// 書かずに失敗する。
    Lost,
    /// 書けたが、応答が失われて失敗に見える。
    CommittedButUnknown,
}

#[derive(Debug, Clone, Default)]
struct Fake(Arc<Mutex<(BTreeMap<String, ApprovalCard>, Fault)>>);

impl Fake {
    fn fail_with(&self, fault: Fault) {
        self.0.lock().unwrap().1 = fault;
    }

    fn saved(&self) -> ApprovalCard {
        self.0.lock().unwrap().0[CARD].clone()
    }

    /// プロセスを起動し直したときの台帳。
    fn restart(&self) -> ApprovalLedger {
        self.fail_with(Fault::None);
        let mut ledger = ApprovalLedger::new();
        ledger
            .attach_persistence(Box::new(self.clone()), &[WorkspaceId::from(WS)])
            .expect("読み込める");
        ledger
    }
}

impl CardPersistence for Fake {
    fn load(&self, workspace_id: &WorkspaceId) -> Result<Vec<ApprovalCard>, PersistError> {
        let cards = self.0.lock().unwrap().0.clone().into_values();
        Ok(cards.filter(|c| &c.workspace_id == workspace_id).collect())
    }

    fn save(&self, card: &ApprovalCard) -> Result<(), PersistError> {
        let mut state = self.0.lock().unwrap();
        let ids = |c: &ApprovalCard| -> Vec<_> {
            c.send_attempts
                .iter()
                .map(|a| a.operation_id.clone())
                .collect()
        };
        if let Some(saved) = state.0.get(card.card_id.as_str())
            && !ids(saved).iter().all(|id| ids(card).contains(id))
        {
            return Err(PersistError("unknown send".to_owned()));
        }
        if state.1 != Fault::Lost {
            state.0.insert(card.card_id.as_str().into(), card.clone());
        }
        match state.1 {
            Fault::None => Ok(()),
            _ => Err(PersistError("fault".to_owned())),
        }
    }
}

fn new_card(id: &str) -> NewCard {
    NewCard {
        workspace_id: WS.into(),
        channel_id: "ch-synthetic".into(),
        card_id: id.into(),
        payload: ActionPayload {
            action_kind: ActionKind::CustomerSend,
            recipient: "customer@example.invalid".to_owned(),
            subject: Some("件名".to_owned()),
            body: "合成データの本文".to_owned(),
            attachments: Vec::new(),
            account: "acct-1".to_owned(),
            scope: Vec::new(),
            reference_version: None,
            integration_version: None,
        },
        requester: "m-requester".into(),
        decider: Decider::Member(APPROVER.into()),
        deadline: Some(9_000),
    }
}

/// カードが 1 枚保存されている台帳。
fn setup() -> (Fake, ApprovalLedger) {
    let fake = Fake::default();
    let mut ledger = fake.restart();
    ledger.create_card(new_card(CARD)).expect("new card");
    (fake, ledger)
}

fn card(ledger: &ApprovalLedger) -> &ApprovalCard {
    ledger.card(&CARD.into()).expect("card")
}

/// 今の版と hash での承認要求。
fn approval(ledger: &ApprovalLedger, key: &str) -> ApproveRequest {
    ApproveRequest {
        card_id: CARD.into(),
        card_version: card(ledger).card_version,
        snapshot_hash: card(ledger).snapshot_hash.clone(),
        send_route: pelway_contract::approval::SendRouteKind::Simulated,
        idempotency_key: IdempotencyKey::new(format!("persist-key-{key}-0000")).expect("key"),
    }
}

fn reserve(ledger: &mut ApprovalLedger, req: &ApproveRequest) -> SendTicket {
    match ledger.begin_approve(req, &APPROVER.into()) {
        Ok(BeginApproval::Reserved(ticket)) => ticket,
        other => panic!("予約できるはず: {other:?}"),
    }
}

fn start(ledger: &mut ApprovalLedger, req: &ApproveRequest) -> Result<StartedSend, ApproveError> {
    let ticket = reserve(ledger, req);
    ledger.start_send(ticket, "op-1".into(), SendRouteKind::Live, 100)
}

fn comment(ledger: &mut ApprovalLedger) -> Result<String, CommentError> {
    let req = SaveCommentRequest {
        card_id: CARD.into(),
        body: "コメント".to_owned(),
    };
    let saved = ledger.save_comment(APPROVER.into(), MemberKind::Human, req)?;
    Ok(saved.comment_id.as_str().to_owned())
}

fn confirm(
    ledger: &mut ApprovalLedger,
    result: ConfirmedResult,
) -> Result<(), ConfirmOutcomeError> {
    let req = ConfirmOutcomeRequest {
        card_id: CARD.into(),
        card_version: card(ledger).card_version,
        result,
        basis: "受信者に確かめた".to_owned(),
    };
    let operator = APPROVER.into();
    ledger
        .confirm_outcome(req, &operator, MemberKind::Human, 200)
        .map(|_| ())
}

fn hand_off(ledger: &mut ApprovalLedger, to: &str) -> Result<(), HandoffError> {
    let req = HandoffRequest {
        card_id: CARD.into(),
        from: APPROVER.into(),
        to: to.into(),
        context: HandoffContext {
            decisions: Vec::new(),
            sent: Vec::new(),
            current_state: TaskState::AwaitingSendApproval,
            remaining_work: Vec::new(),
            awaiting: to.into(),
        },
    };
    ledger.hand_off(req, 300).map(|_| ())
}

fn revise(ledger: &mut ApprovalLedger) -> Result<(), ReviseError> {
    let req = ReviseRequest {
        card_id: CARD.into(),
        card_version: card(ledger).card_version,
        body: "直した本文".to_owned(),
    };
    ledger.revise_body(req, &APPROVER.into()).map(|_| ())
}

fn unknown() -> SendResult {
    SendResult::Unknown {
        reason: "no_response".to_owned(),
    }
}

#[test]
fn restart_keeps_edits_comments_and_decider() {
    let (fake, mut ledger) = setup();
    revise(&mut ledger).expect("直せる");
    comment(&mut ledger).expect("コメントできる");
    hand_off(&mut ledger, "m-next").expect("引き継げる");
    let before = card(&ledger).clone();
    assert_eq!(before.decider, "m-next".into());

    let mut restarted = fake.restart();
    assert_eq!(card(&restarted), &before);
    let req = approval(&restarted, "a");
    restarted
        .approve(req, &"m-next".into())
        .expect("再起動の後も承認できる");
}

#[test]
fn ids_continue_after_restart() {
    let (fake, mut ledger) = setup();
    let first = comment(&mut ledger).expect("コメントできる");
    let mut ledger = fake.restart();
    assert_ne!(comment(&mut ledger).expect("コメントできる"), first);

    let approve = |ledger: &mut ApprovalLedger, id: &str| {
        let card = ledger.card(&id.into()).expect("card");
        let req = ApproveRequest {
            card_id: id.into(),
            card_version: card.card_version,
            snapshot_hash: card.snapshot_hash.clone(),
            send_route: pelway_contract::approval::SendRouteKind::Simulated,
            idempotency_key: IdempotencyKey::new(format!("persist-{id}-0000000")).expect("key"),
        };
        ledger.approve(req, &APPROVER.into()).expect("承認できる")
    };
    let sent = approve(&mut ledger, CARD);
    let mut ledger = fake.restart();
    ledger.create_card(new_card("card-2")).expect("new card");
    assert_ne!(
        approve(&mut ledger, "card-2").simulated_send_id,
        sent.simulated_send_id
    );
}

#[test]
fn interrupted_send_becomes_unknown_and_is_never_sent_again() {
    for result in [ConfirmedResult::Sent, ConfirmedResult::NotSent] {
        let (fake, mut ledger) = setup();
        let req = approval(&ledger, "a");
        let _started = start(&mut ledger, &req).expect("開始できる");

        let mut ledger = fake.restart();
        assert_eq!(card(&ledger).state, TaskState::OutcomeUnknown);
        let latest = approval(&ledger, "b");
        let latest_same_key = approval(&ledger, "a");
        for again in [&req, &latest, &latest_same_key] {
            assert!(ledger.begin_approve(again, &APPROVER.into()).is_err());
        }
        assert_eq!(card(&ledger).send_attempts.len(), 1);

        confirm(&mut ledger, result).expect("確定できる");
        let confirmed = card(&ledger).clone();
        let mut ledger = fake.restart();
        assert_eq!(card(&ledger), &confirmed, "確定が残る");
        assert!(
            ledger.begin_approve(&req, &APPROVER.into()).is_err(),
            "止まる前の承認は、未送信に確定した後も使えない"
        );
    }
}

#[test]
fn recorded_result_survives_restart() {
    let sent = SendResult::Sent {
        provider_message_id: "pm-1".to_owned(),
    };
    let not_sent = SendResult::NotSent {
        reason: "rejected".to_owned(),
    };
    for result in [sent, not_sent, unknown()] {
        let (fake, mut ledger) = setup();
        let req = approval(&ledger, "a");
        let started = start(&mut ledger, &req).expect("開始できる");
        let _ = ledger
            .finish_send(started, result.clone())
            .expect("記録できる");
        let mut restarted = fake.restart();
        assert_eq!(card(&restarted), card(&ledger));
        assert_eq!(card(&restarted).send_attempts[0].result, Some(result));
        assert!(restarted.begin_approve(&req, &APPROVER.into()).is_err());
    }
}

#[test]
fn reservation_without_saved_start_goes_back_to_approval() {
    // 予約だけで止まる。引き継ぎは送信中のカードもまるごと保存する。
    for handed_off in [false, true] {
        let (fake, mut ledger) = setup();
        let req = approval(&ledger, "a");
        let _ticket = reserve(&mut ledger, &req);
        if handed_off {
            hand_off(&mut ledger, "m-next").expect("引き継げる");
            assert_eq!(fake.saved().state, TaskState::Sending);
        }
        let mut ledger = fake.restart();
        let decider = card(&ledger).decider.clone();
        assert_eq!(card(&ledger).state, TaskState::AwaitingSendApproval);
        let Ok(BeginApproval::Reserved(ticket)) = ledger.begin_approve(&req, &decider) else {
            panic!("承認し直せる");
        };
        let _started = ledger
            .start_send(ticket, "op-2".into(), SendRouteKind::Live, 100)
            .expect("開始できる");
        assert_eq!(card(&ledger).send_attempts.len(), 1);
    }
}

#[test]
fn start_is_refused_unless_it_is_saved() {
    for fault in [Fault::Lost, Fault::CommittedButUnknown] {
        let (fake, mut ledger) = setup();
        let before = card(&ledger).clone();
        let req = approval(&ledger, "a");
        fake.fail_with(fault);
        assert_eq!(
            start(&mut ledger, &req).err(),
            Some(ApproveError::Unavailable)
        );
        assert_eq!(card(&ledger), &before, "予約を取り消す");

        // 書けていなければ、同じキーで承認し直せる。書けていれば、起動し直すまで断られる。
        // どちらも記録は 1 件になる。
        fake.fail_with(Fault::None);
        let ticket = reserve(&mut ledger, &req);
        let retried = ledger.start_send(ticket, "op-2".into(), SendRouteKind::Live, 100);
        assert_eq!(retried.is_ok(), fault == Fault::Lost, "{fault:?}");
        assert_eq!(fake.saved().send_attempts.len(), 1);
    }

    // 開始が書けていたかもしれないまま止まったら、人の確定を待つ。
    let (fake, mut ledger) = setup();
    let req = approval(&ledger, "a");
    fake.fail_with(Fault::CommittedButUnknown);
    let _ = start(&mut ledger, &req);
    assert_eq!(card(&fake.restart()).state, TaskState::OutcomeUnknown);
}

#[test]
fn simulated_send_that_only_looked_unsaved_is_never_repeated() {
    let (fake, mut ledger) = setup();
    let before = card(&ledger).clone();
    let req = approval(&ledger, "a");
    fake.fail_with(Fault::CommittedButUnknown);
    assert_eq!(
        ledger.approve(req.clone(), &APPROVER.into()),
        Err(ApproveError::Unavailable)
    );
    assert_eq!(card(&ledger), &before, "予約を取り消す");

    // 書けていたので、起動し直すと送信済みで読め、同じ承認は通らない。
    let mut restarted = fake.restart();
    assert_eq!(card(&restarted).state, TaskState::SentAwaitingReply);
    assert!(restarted.approve(req, &APPROVER.into()).is_err());
    assert_eq!(card(&restarted), &fake.saved());
}

#[test]
fn unsaved_result_stays_visible_and_becomes_unknown_after_restart() {
    let (fake, mut ledger) = setup();
    let req = approval(&ledger, "a");
    let started = start(&mut ledger, &req).expect("開始できる");
    fake.fail_with(Fault::Lost);
    let sent = SendResult::Sent {
        provider_message_id: "pm-1".to_owned(),
    };
    let outcome = ledger.finish_send(started, sent).expect("結果は失わない");
    assert_eq!(outcome.state, TaskState::SentAwaitingReply);
    assert_eq!(card(&ledger).state, TaskState::SentAwaitingReply);
    assert_eq!(card(&fake.restart()).state, TaskState::OutcomeUnknown);
}

#[test]
fn failed_save_leaves_the_card_unchanged() {
    let (fake, mut ledger) = setup();
    fake.fail_with(Fault::Lost);
    let before = card(&ledger).clone();

    assert_eq!(
        ledger.create_card(new_card("card-2")).err(),
        Some(CreateCardError::Unavailable)
    );
    assert!(ledger.card(&"card-2".into()).is_none());
    assert_eq!(revise(&mut ledger), Err(ReviseError::Unavailable));
    let payload = new_card(CARD).payload;
    assert_eq!(
        ledger.revise_snapshot(&CARD.into(), payload),
        Err(ReviseSnapshotError::Unavailable)
    );
    assert_eq!(comment(&mut ledger), Err(CommentError::Unavailable));
    assert_eq!(
        hand_off(&mut ledger, "m-next"),
        Err(HandoffError::Unavailable)
    );
    assert!(ledger.handoff_log(&CARD.into()).is_empty());
    let req = approval(&ledger, "a");
    assert_eq!(
        ledger.approve(req.clone(), &APPROVER.into()),
        Err(ApproveError::Unavailable)
    );
    assert!(ledger.send_log().is_empty());
    assert_eq!(card(&ledger), &before);

    fake.fail_with(Fault::None);
    let started = start(&mut ledger, &req).expect("同じキーで承認し直せる");
    let _ = ledger.finish_send(started, unknown()).expect("記録できる");
    let before = card(&ledger).clone();
    fake.fail_with(Fault::Lost);
    assert_eq!(
        confirm(&mut ledger, ConfirmedResult::Sent),
        Err(ConfirmOutcomeError::Unavailable)
    );
    assert_eq!(card(&ledger), &before);
}
