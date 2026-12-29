//! 承認の検証とタスク状態遷移の核（TCB）の性質テスト（Issue #1091）。
//!
//! ランダムな操作列を台帳に流し、例示ではなく性質で守る不変条件:
//!
//! - 内容固定: カードの `snapshot_hash` は常に payload から計算した値と一致し、
//!   版か hash の違う承認は必ず断られ、何も送られない。
//! - 失効: 改訂で上がる前の版への承認は、その後どんな操作列を挟んでも通らない。
//! - 再利用不可: 同じ版の送信は 1 度だけ。完了した冪等キーの再送は最初の結果を返し、
//!   2 回目の送信をしない。同じキーで違う内容は必ず断られる。
//! - 身元: 承認者でない人の承認・改訂・確定は必ず断られ、台帳は変わらない。
//! - エラーの原子性: エラーを返した操作は、外から見える台帳の状態を何も変えない。
//! - 状態遷移: 観測される遷移は許可された経路だけで、版は単調に増え、
//!   送信の記録は失われない。送信済みの状態には必ず送信の証拠がある。

use pelway_contract::approval::{
    ApprovalCard, ApproveRequest, ConfirmOutcomeRequest, ConfirmedResult, Decider, ReviseRequest,
    SaveCommentRequest, SendResult, SendRouteKind,
};
use pelway_contract::ids::{CardId, IdempotencyKey, MemberId};
use pelway_contract::ledger::{ApprovalLedger, BeginApproval, NewCard};
use pelway_contract::member::MemberKind;
use pelway_contract::snapshot::{ActionPayload, compute_snapshot_hash};
use pelway_contract::task::{ActionKind, TaskState};
use proptest::prelude::*;

/// 操作列を流す対象のカードの数（少なく絞り、深い状態へ届きやすくする）。
const CARDS: usize = 2;
/// メンバーの数。カードの承認者と他人の両方を引けるよう 2 以上。
const MEMBERS: usize = 3;
/// 冪等キーの数。少なく絞り、再利用・衝突が起きるようにする。
const KEYS: usize = 3;

fn member(i: usize) -> MemberId {
    MemberId::from(format!("m-{i}").as_str())
}

fn card_id(i: usize) -> CardId {
    CardId::from(format!("card-{i}").as_str())
}

fn key(i: usize) -> IdempotencyKey {
    IdempotencyKey::new(format!("idem-key-{i:013}")).unwrap()
}

fn payload(variant: u8) -> ActionPayload {
    ActionPayload {
        action_kind: ActionKind::CustomerSend,
        recipient: format!("customer-{variant}@example.invalid"),
        subject: None,
        body: format!("本文 {variant}"),
        attachments: Vec::new(),
        account: "acct-1".to_owned(),
        scope: Vec::new(),
        reference_version: None,
        integration_version: None,
    }
}

/// 台帳へ流す操作。パラメータは小さな整数に抑え、解釈時に今の状態へ写像する
/// （生成時点では状態が分からないため、版や hash の正誤はフラグで指定する）。
#[derive(Debug, Clone)]
enum Op {
    /// カードを作る（既にあれば失敗する）。
    Create {
        card: usize,
        decider: usize,
        body_variant: u8,
    },
    /// コメントを保存する。`blank` なら空白だけの本文。
    Comment {
        card: usize,
        author: usize,
        blank: bool,
    },
    /// 本文の改訂。版をずらす・承認者以外・空本文をフラグで選ぶ。
    Revise {
        card: usize,
        by: usize,
        stale_version: bool,
        empty_body: bool,
        body_variant: u8,
    },
    /// 疑似送信の承認。版・hash・送り方をずらすか、承認者以外かをフラグで選ぶ。
    Approve {
        card: usize,
        by: usize,
        key: usize,
        stale_version: bool,
        bad_hash: bool,
        wrong_route: bool,
    },
    /// 外部への送信。`abort` なら予約だけして送信前に中止し、そうでなければ
    /// 開始を記録して `result`（0=Sent, 1=NotSent, 2=Unknown）で終える。
    LiveSend {
        card: usize,
        key: usize,
        result: u8,
        abort: bool,
    },
    /// 結果不明の確定。版をずらす・承認者以外・Bot・空の根拠をフラグで選ぶ。
    Confirm {
        card: usize,
        by: usize,
        sent: bool,
        stale_version: bool,
        as_bot: bool,
        empty_basis: bool,
    },
}

fn arb_op() -> impl Strategy<Value = Op> {
    prop_oneof![
        2 => (0..CARDS, 0..MEMBERS, any::<u8>()).prop_map(|(card, decider, body_variant)| Op::Create { card, decider, body_variant }),
        2 => (0..CARDS, 0..MEMBERS, any::<bool>()).prop_map(|(card, author, blank)| Op::Comment { card, author, blank }),
        2 => (0..CARDS, 0..MEMBERS, any::<bool>(), any::<bool>(), any::<u8>())
            .prop_map(|(card, by, stale_version, empty_body, body_variant)| Op::Revise { card, by, stale_version, empty_body, body_variant }),
        3 => (
            0..CARDS,
            0..MEMBERS,
            0..KEYS,
            any::<bool>(),
            any::<bool>(),
            any::<bool>(),
        )
            .prop_map(|(card, by, key, stale_version, bad_hash, wrong_route)| Op::Approve {
                card,
                by,
                key,
                stale_version,
                bad_hash,
                wrong_route,
            }),
        3 => (0..CARDS, 0..KEYS, 0u8..3, any::<bool>())
            .prop_map(|(card, key, result, abort)| Op::LiveSend { card, key, result, abort }),
        2 => (0..CARDS, 0..MEMBERS, any::<bool>(), any::<bool>(), any::<bool>(), any::<bool>()).prop_map(
            |(card, by, sent, stale_version, as_bot, empty_basis)| Op::Confirm {
                card,
                by,
                sent,
                stale_version,
                as_bot,
                empty_basis,
            },
        ),
    ]
}

/// 外から見える台帳の状態。エラーの原子性と遷移の検査に使う。
#[derive(Debug, Clone, PartialEq, Eq)]
struct Observable {
    cards: Vec<(CardId, ApprovalCard)>,
    send_log_len: usize,
    keys: Vec<Option<String>>,
}

fn observe(ledger: &ApprovalLedger) -> Observable {
    let mut cards: Vec<_> = (0..CARDS)
        .filter_map(|i| ledger.card(&card_id(i)).map(|c| (card_id(i), c.clone())))
        .collect();
    cards.sort_by(|a, b| a.0.as_str().cmp(b.0.as_str()));
    let keys = (0..KEYS)
        .map(|i| ledger.idempotency_state(&key(i)).map(|s| format!("{s:?}")))
        .collect();
    Observable {
        cards,
        send_log_len: ledger.send_log().len(),
        keys,
    }
}

/// 許可された遷移（03 §3 の表の、実装済みの部分機械）。
/// - 送信承認待ち→送信中: 有効な承認の予約。
/// - 送信中→送信済み・顧客回答待ち: 送信の成功の記録。
/// - 送信中→送信承認待ち: 未送信の確定、または送信前の中止による予約の巻き戻し。
/// - 送信中→結果不明: 応答不明の記録。
/// - 結果不明→送信済み・顧客回答待ち / 送信承認待ち: 人の確定。
///
/// `macro_composite` は `approve()` の観測でのみ true。`approve()` は予約と
/// 疑似送信を 1 回の呼出で原子に行う公開操作で、途中の送信中は外から観測できない。
/// その前後では、合法な 2 遷移の合成である 送信承認待ち→送信済み・顧客回答待ち
/// だけを追加で許す。部分操作を観測できる経路（begin/start/finish）では許さない。
fn allowed_transition(from: TaskState, to: TaskState, macro_composite: bool) -> bool {
    use TaskState::{
        AwaitingSendApproval as Awaiting, OutcomeUnknown as Unknown, Sending,
        SentAwaitingReply as Sent,
    };
    matches!(
        (from, to),
        (Awaiting, Sending)
            | (Sending, Sent)
            | (Sending, Awaiting)
            | (Sending, Unknown)
            | (Unknown, Sent)
            | (Unknown, Awaiting)
    ) || (macro_composite && matches!((from, to), (Awaiting, Sent)))
}

/// 観測境界 1 つ分の不変条件（部分操作の前後に適用する）。
fn check_boundary(before: &Observable, after: &Observable, macro_composite: bool, context: &str) {
    for (id, card_after) in &after.cards {
        // 内容固定: snapshot_hash は常に payload だけから計算した値。
        assert_eq!(
            card_after.snapshot_hash,
            compute_snapshot_hash(&card_after.payload),
            "snapshot_hash が payload と不整合: {context}"
        );
        let before_card = before
            .cards
            .iter()
            .find(|(bid, _)| bid == id)
            .map(|(_, c)| c);
        if let Some(card_before) = before_card {
            // 版は決して下がらない。
            assert!(
                card_after.card_version >= card_before.card_version,
                "版が下がった: {context}"
            );
            // 状態遷移は許可された経路だけ。
            if card_after.state != card_before.state {
                assert!(
                    allowed_transition(card_before.state, card_after.state, macro_composite),
                    "許可されない遷移 {:?} → {:?}: {context}",
                    card_before.state,
                    card_after.state
                );
            }
            // 送信の記録は失われない（件数が減らず、operation_id が残る）。
            assert!(
                card_after.send_attempts.len() >= card_before.send_attempts.len(),
                "送信の記録が減った: {context}"
            );
            for attempt in &card_before.send_attempts {
                assert!(
                    card_after
                        .send_attempts
                        .iter()
                        .any(|a| a.operation_id == attempt.operation_id),
                    "送信の記録が消えた: {context}"
                );
            }
        }
        // 進行中の送信は 1 つだけ（結果の無い記録は高々 1 件）。
        let unfinished = card_after
            .send_attempts
            .iter()
            .filter(|a| a.result.is_none())
            .count();
        assert!(unfinished <= 1, "結果の無い送信が並存: {context}");
        // 送信済み・顧客回答待ちには必ず送信の証拠がある。
        if card_after.state == TaskState::SentAwaitingReply {
            let evidence = card_after.simulated_send_id.is_some()
                || card_after.send_attempts.iter().any(|a| {
                    matches!(a.result, Some(SendResult::Sent { .. }))
                        || matches!(
                            a.confirmation.as_ref().map(|c| c.result),
                            Some(ConfirmedResult::Sent)
                        )
                });
            assert!(evidence, "送信の証拠の無い送信済み: {context}");
        }
        // 結果不明には必ず結果不明の記録がある。
        if card_after.state == TaskState::OutcomeUnknown {
            let evidence = card_after.send_attempts.iter().any(|a| {
                matches!(a.result, Some(SendResult::Unknown { .. })) && a.confirmation.is_none()
            });
            assert!(evidence, "結果不明の記録の無い結果不明: {context}");
        }
    }
}

/// 疑似送信の記録（`send_log`）の性質: 同じ版の送信は 1 度だけで、
/// 記録はいずれかの時点で通った承認に対応する。
fn check_send_log(ledger: &ApprovalLedger, approved: &[(CardId, u64, String)]) {
    let mut versions = std::collections::HashSet::new();
    for record in ledger.send_log() {
        assert!(
            versions.insert((record.card_id.clone(), record.card_version_approved)),
            "同じ版が 2 度送られた: {:?}",
            record.card_id
        );
        assert!(
            approved.iter().any(|(id, v, h)| {
                *id == record.card_id
                    && *v == record.card_version_approved
                    && *h == record.snapshot_hash
            }),
            "承認の記録に無い送信: {:?}",
            record.card_id
        );
    }
}

/// 生成した操作列を台帳に流す。状態が変わりうる境界（部分操作の前後）ごとに
/// 遷移と不変条件を確かめ、エラーを返した操作については台帳が無変化であることを確かめる。
fn run_ops(ops: &[Op]) {
    let mut ledger = ApprovalLedger::new();
    // 通った承認（begin_approve が予約を返した要求）の記録。
    let mut approved: Vec<(CardId, u64, String)> = Vec::new();
    for (step, op) in ops.iter().enumerate() {
        let context = format!("step {step}: {op:?}");
        let op_start = observe(&ledger);
        let mut prev = op_start.clone();
        // 部分操作の境界。遷移と不変条件を確かめて観測を進める。
        macro_rules! boundary {
            (atomic) => {{
                let cur = observe(&ledger);
                check_boundary(&prev, &cur, false, &context);
                prev = cur;
            }};
            (composite) => {{
                let cur = observe(&ledger);
                check_boundary(&prev, &cur, true, &context);
                prev = cur;
            }};
        }
        // エラーを返した操作は台帳を変えない（複合操作の巻き戻しを含む）。
        macro_rules! atomic_if_errored {
            ($errored:expr) => {{
                if $errored {
                    let cur = observe(&ledger);
                    assert_eq!(op_start, cur, "エラーの操作で台帳が変わった: {context}");
                }
            }};
        }
        match op {
            Op::Create {
                card,
                decider,
                body_variant,
            } => {
                let mut p = payload(*body_variant);
                p.body = format!("本文 {body_variant}");
                let errored = ledger
                    .create_card(NewCard {
                        workspace_id: "ws-tcb".into(),
                        channel_id: "ch-tcb".into(),
                        card_id: card_id(*card),
                        payload: p,
                        requester: member(0),
                        decider: Decider::Member(member(*decider)),
                        deadline: None,
                    })
                    .is_err();
                boundary!(atomic);
                atomic_if_errored!(errored);
            }
            Op::Comment {
                card,
                author,
                blank,
            } => {
                let body = if *blank {
                    "  ".to_owned()
                } else {
                    "確認しました".to_owned()
                };
                let errored = ledger
                    .save_comment(
                        member(*author),
                        MemberKind::Human,
                        SaveCommentRequest {
                            card_id: card_id(*card),
                            body,
                        },
                    )
                    .is_err();
                boundary!(atomic);
                atomic_if_errored!(errored);
            }
            Op::Revise {
                card,
                by,
                stale_version,
                empty_body,
                body_variant,
            } => {
                let Some(current) = ledger.card(&card_id(*card)) else {
                    continue;
                };
                let version = if *stale_version {
                    current.card_version.wrapping_add(1)
                } else {
                    current.card_version
                };
                let body = if *empty_body {
                    " ".to_owned()
                } else {
                    format!("直し {body_variant}")
                };
                let errored = ledger
                    .revise_body(
                        ReviseRequest {
                            card_id: card_id(*card),
                            card_version: version,
                            body,
                        },
                        &member(*by),
                    )
                    .is_err();
                boundary!(atomic);
                atomic_if_errored!(errored);
            }
            Op::Approve {
                card,
                by,
                key: ki,
                stale_version,
                bad_hash,
                wrong_route,
            } => {
                let Some(current) = ledger.card(&card_id(*card)) else {
                    continue;
                };
                let version = if *stale_version {
                    current.card_version.wrapping_add(1)
                } else {
                    current.card_version
                };
                let hash = if *bad_hash {
                    "sha256:0000000000000000000000000000000000000000000000000000000000000000"
                        .to_owned()
                } else {
                    current.snapshot_hash.clone()
                };
                let req = ApproveRequest {
                    card_id: card_id(*card),
                    card_version: version,
                    snapshot_hash: hash,
                    send_route: if *wrong_route {
                        SendRouteKind::Live
                    } else {
                        SendRouteKind::Simulated
                    },
                    idempotency_key: key(*ki),
                };
                let correct = version == current.card_version
                    && req.snapshot_hash == current.snapshot_hash
                    && !wrong_route;
                let is_decider = member(*by) == current.decider;
                let sends_before = ledger.send_log().len();
                // 公開の合成操作 approve() をそのまま呼ぶ。予約・送り方の検査・
                // 疑似送信・巻き戻しを内側で一気に行うので、外からは 1 つの
                // 境界（macro）として観測する。内部を真似て再実装すると、
                // approve() 自身の検査（送り方の相違など）を試験できない。
                let errored = ledger.approve(req.clone(), &member(*by)).is_err();
                boundary!(composite);
                // 送信が増えるのは、版・hash・送り方のすべてが今のカードと一致し、
                // 操作者が承認者のときだけ（内容固定・失効・身元）。不正な入力や
                // 他人の操作で送られることは、完了済みキーの再送でも起きない。
                let sent_now = ledger.send_log().len() > sends_before;
                assert!(
                    !sent_now || (correct && is_decider),
                    "不正な承認で送信が起きた: {context}"
                );
                if sent_now {
                    approved.push((
                        req.card_id.clone(),
                        req.card_version,
                        req.snapshot_hash.clone(),
                    ));
                }
                atomic_if_errored!(errored);
            }
            Op::LiveSend {
                card,
                key: ki,
                result,
                abort,
            } => {
                let Some(current) = ledger.card(&card_id(*card)) else {
                    continue;
                };
                let req = ApproveRequest {
                    card_id: card_id(*card),
                    card_version: current.card_version,
                    snapshot_hash: current.snapshot_hash.clone(),
                    send_route: SendRouteKind::Live,
                    idempotency_key: key(*ki),
                };
                let decider = current.decider.clone();
                match ledger.begin_approve(&req, &decider) {
                    Err(_) => atomic_if_errored!(true),
                    Ok(BeginApproval::Replay(_)) => boundary!(atomic),
                    Ok(BeginApproval::Reserved(ticket)) => {
                        approved.push((
                            req.card_id.clone(),
                            req.card_version,
                            req.snapshot_hash.clone(),
                        ));
                        // 予約の境界: 送信承認待ち → 送信中。
                        boundary!(atomic);
                        if *abort {
                            // 送信前の中止: 予約が巻き戻り、操作の前後で台帳は一致する。
                            ledger.abort_before_send(ticket);
                            boundary!(atomic);
                            assert_eq!(
                                op_start,
                                observe(&ledger),
                                "中止で台帳が変わった: {context}"
                            );
                        } else {
                            let send_result = match result % 3 {
                                0 => SendResult::Sent {
                                    provider_message_id: "pm-1".to_owned(),
                                },
                                1 => SendResult::NotSent {
                                    reason: "refused".to_owned(),
                                },
                                _ => SendResult::Unknown {
                                    reason: "timeout".to_owned(),
                                },
                            };
                            let started = ledger.start_send(
                                ticket,
                                format!("op-{step}").as_str().into(),
                                SendRouteKind::Live,
                                100,
                            );
                            match started {
                                Err(_) => boundary!(atomic),
                                Ok(started) => {
                                    let _ = ledger.finish_send(started, send_result);
                                    // 終了の境界: 送信中 → 結果に応じた状態。
                                    boundary!(atomic);
                                }
                            }
                        }
                    }
                }
            }
            Op::Confirm {
                card,
                by,
                sent,
                stale_version,
                as_bot,
                empty_basis,
            } => {
                let Some(current) = ledger.card(&card_id(*card)) else {
                    continue;
                };
                let version = if *stale_version {
                    current.card_version.wrapping_add(1)
                } else {
                    current.card_version
                };
                let kind = if *as_bot {
                    MemberKind::Bot
                } else {
                    MemberKind::Human
                };
                let errored = ledger
                    .confirm_outcome(
                        ConfirmOutcomeRequest {
                            card_id: card_id(*card),
                            card_version: version,
                            result: if *sent {
                                ConfirmedResult::Sent
                            } else {
                                ConfirmedResult::NotSent
                            },
                            basis: if *empty_basis {
                                " ".to_owned()
                            } else {
                                "照会した".to_owned()
                            },
                        },
                        &member(*by),
                        kind,
                        200,
                    )
                    .is_err();
                boundary!(atomic);
                atomic_if_errored!(errored);
            }
        }
    }
    check_send_log(&ledger, &approved);
}

/// 失敗の再現用の種をワークツリーへファイルとして残さない
/// （panic の最小化入力で十分再現でき、生成物をコミットしない運用にする）。
fn tcb_config() -> ProptestConfig {
    let mut config = ProptestConfig::with_cases(64);
    config.failure_persistence = None;
    config
}

proptest! {
    #![proptest_config(tcb_config())]

    /// ランダムな操作列（8〜32 個）を流しても、承認の検証と状態遷移の
    /// 不変条件はすべて保たれる。
    #[test]
    fn invariants_hold_for_any_operation_sequence(ops in prop::collection::vec(arb_op(), 8..32)) {
        run_ops(&ops);
    }
}
