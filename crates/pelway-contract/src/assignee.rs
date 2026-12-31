//! 業務の担当と、担当を引き継ぐ人が読む引き継ぎ欄（#335）。
//!
//! 担当は案件を進める人で、承認者（カードの `decider`）とは別に持つ。担当を変えても
//! 承認者・カードの状態・待ち先は変わらない。承認者を移すのは [`crate::handoff`]。
//!
//! 引き継ぎ欄は要求から受け取らず、読むたびに決定とカードの送信の記録から組み立てる
//! （[`build_handover`]）。事実と食い違う文を保存しないため。
//!
//! 担当の記録と、カードと決定の結び付きは、まだ保存していない（#542）。再起動すると
//! 担当は依頼した人に戻り、決まったことは空になる。

use crate::approval::{ApprovalCard, ConfirmedResult, SendAttempt, SendResult, SendRouteKind};
use crate::decision::DecisionOutcome;
use crate::ids::{CardId, MemberId};
use crate::snapshot::ActionPayload;
use crate::store::TsMs;
use crate::task::TaskState;

/// 担当変更 API（`POST`）のパス。
pub const ASSIGNEE_PATH: &str = "/v1/approvals/{card_id}/assignee";

/// 引き継ぎ欄 API（`GET`。読む人はクエリ `actor`）のパス。
pub const HANDOVER_PATH: &str = "/v1/approvals/{card_id}/handover";

/// [`ASSIGNEE_PATH`] の `{card_id}` を差し替える。
#[must_use]
pub fn assignee_path(card_id: &CardId) -> String {
    ASSIGNEE_PATH.replace("{card_id}", card_id.as_str())
}

/// [`HANDOVER_PATH`] の `{card_id}` を差し替える。
#[must_use]
pub fn handover_path(card_id: &CardId) -> String {
    HANDOVER_PATH.replace("{card_id}", card_id.as_str())
}

/// 担当変更の入力。今の担当は、操作した人の合成ヘッダーで受ける。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ChangeAssigneeRequest {
    pub card_id: CardId,
    /// 次の担当。
    pub to: MemberId,
}

/// 担当変更 1 件の記録。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct AssigneeChange {
    pub from: MemberId,
    pub to: MemberId,
    pub changed_at: TsMs,
}

/// 引き継ぎ欄のデータ。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct Handover {
    pub card_id: CardId,
    /// 今の担当。
    pub assignee: MemberId,
    /// 担当変更の記録（古い順）。
    pub assignee_changes: Vec<AssigneeChange>,
    /// 決まったこと。
    pub decisions: Vec<DecisionOutcome>,
    /// 送った内容（古い順）。送れたと分かっているものだけで、結果不明は入れない。
    pub sent: Vec<SentContent>,
    pub current_state: TaskState,
    /// 今の待ち先。誰も待っていなければ `None`。
    pub waiting_on: Option<WaitingOn>,
}

/// 送った内容 1 件。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct SentContent {
    /// 疑似送信か（実際には何も送っていない）。
    pub simulated: bool,
    /// どこへ送ったか。送信の記録の写しで、記録に無ければ `None`（[`SendAttempt::route`]）。
    pub route: Option<SendRouteKind>,
    /// 承認で確定した操作の中身。
    pub payload: ActionPayload,
    /// 送信を始めた時刻。疑似送信は時刻を記録していないので `None`。
    pub started_at: Option<TsMs>,
}

/// 今の待ち先。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(tag = "kind", rename_all = "snake_case"))]
pub enum WaitingOn {
    /// メンバーの判断を待っている。
    Member { member_id: MemberId },
    /// 送った相手の回答を待っている。
    Recipient { recipient: String },
}

/// 担当変更と引き継ぎ欄の API のエラー。どれも担当を変えない。
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(tag = "code", rename_all = "snake_case"))]
pub enum AssigneeError {
    #[error("approval card not found")]
    CardNotFound,
    #[error("card_id in path and body differ")]
    CardIdMismatch,
    /// 操作した人が人のメンバーではない。
    #[error("operator is not a human")]
    NotHuman,
    /// 操作した人が今の担当ではない。
    #[error("operator is not the current assignee (current: {current})")]
    NotCurrentAssignee { current: MemberId },
    /// 次の担当が今の担当と同じ。
    #[error("new assignee must differ from the current one")]
    SameAssignee,
    /// 次の担当が、カードのチャンネルにいる人のメンバーではない。担当を変えられるのは
    /// 今の担当だけなので、いない人に渡すと誰も戻せなくなる。
    #[error("new assignee is not a human member of the channel")]
    InvalidAssignee,
}

impl AssigneeError {
    /// HTTP ステータスへの対応。
    #[must_use]
    pub fn http_status(&self) -> u16 {
        match self {
            Self::CardNotFound => 404,
            Self::NotHuman => 403,
            Self::NotCurrentAssignee { .. } => 409,
            Self::CardIdMismatch | Self::SameAssignee | Self::InvalidAssignee => 422,
        }
    }
}

/// 今の担当。一度も変えていなければ、依頼した人。
#[must_use]
pub fn current_assignee<'a>(card: &'a ApprovalCard, changes: &'a [AssigneeChange]) -> &'a MemberId {
    changes.last().map_or(&card.requester, |c| &c.to)
}

/// 引き継ぎ欄を、カードと確定した決定から組み立てる。
#[must_use]
pub fn build_handover(
    card: &ApprovalCard,
    changes: &[AssigneeChange],
    decisions: Vec<DecisionOutcome>,
) -> Handover {
    let external = card
        .send_attempts
        .iter()
        .filter(|a| was_sent(a))
        .map(|a| SentContent {
            simulated: false,
            route: a.route,
            payload: a.payload.clone(),
            started_at: Some(a.started_at),
        });
    // 疑似送信の後はカードを直せないので、カードの中身が送った中身と同じ。
    let simulated = card.simulated_send_id.iter().map(|_| SentContent {
        simulated: true,
        route: Some(SendRouteKind::Simulated),
        payload: card.payload.clone(),
        started_at: None,
    });
    Handover {
        card_id: card.card_id.clone(),
        assignee: current_assignee(card, changes).clone(),
        assignee_changes: changes.to_vec(),
        decisions,
        sent: external.chain(simulated).collect(),
        current_state: card.state,
        waiting_on: waiting_on(card),
    }
}

fn was_sent(attempt: &SendAttempt) -> bool {
    match &attempt.confirmation {
        Some(c) => c.result == ConfirmedResult::Sent,
        None => matches!(attempt.result, Some(SendResult::Sent { .. })),
    }
}

fn waiting_on(card: &ApprovalCard) -> Option<WaitingOn> {
    match card.state {
        TaskState::AwaitingDecision
        | TaskState::AwaitingSendApproval
        | TaskState::OutcomeUnknown => Some(WaitingOn::Member {
            member_id: card.decider.clone(),
        }),
        TaskState::SentAwaitingReply => Some(WaitingOn::Recipient {
            recipient: card.payload.recipient.clone(),
        }),
        TaskState::Requested
        | TaskState::Working
        | TaskState::Sending
        | TaskState::Stopped
        | TaskState::Done => None,
    }
}
