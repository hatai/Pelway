//! TypeScript への書き出し対象（画面が `client/packages/core` 経由で使う型）の一覧。
//! `TsMs` (`u64`) は JSON の数値に写し、TypeScript では `number` に固定する。

use std::path::Path;

use ts_rs::{Config, ExportError, TS};

use crate::approval::{
    ApprovalCard, ApprovalCardDetail, ApproveError, ApproveOutcome, ApproveRequest, CommentError,
    CommentSaved, ConfirmOutcomeError, ConfirmOutcomeRequest, ConfirmOutcomeResponse, ReviseError,
    ReviseOutcome, ReviseRequest, SaveCommentRequest,
};
use crate::assignee::{AssigneeChange, AssigneeError, ChangeAssigneeRequest, Handover};
use crate::bot_status::BotStatus;
use crate::decision::{
    CreateDecisionError, CreateDecisionRequest, DecideRequest, DecisionCard, DecisionError,
    DecisionListItem, DecisionOption, DecisionOutcome,
};
use crate::inbox::Inbox;
use crate::server_status::ServerStatus;
use crate::task::TaskState;

/// 書き出し対象と依存にある ID 型を `out_dir` に書き出す。整数表現は環境変数に委ねない。
pub fn export_all(out_dir: &Path) -> Result<(), ExportError> {
    let config = Config::new().with_out_dir(out_dir).with_large_int("number");

    SaveCommentRequest::export_all(&config)?;
    CommentSaved::export_all(&config)?;
    ApproveRequest::export_all(&config)?;
    ApproveOutcome::export_all(&config)?;
    ApproveError::export_all(&config)?;
    CommentError::export_all(&config)?;
    ApprovalCard::export_all(&config)?;
    ApprovalCardDetail::export_all(&config)?;
    ReviseRequest::export_all(&config)?;
    ReviseOutcome::export_all(&config)?;
    ReviseError::export_all(&config)?;
    Inbox::export_all(&config)?;
    ServerStatus::export_all(&config)?;
    BotStatus::export_all(&config)?;
    ConfirmOutcomeRequest::export_all(&config)?;
    ConfirmOutcomeResponse::export_all(&config)?;
    ConfirmOutcomeError::export_all(&config)?;
    CreateDecisionRequest::export_all(&config)?;
    DecideRequest::export_all(&config)?;
    DecisionCard::export_all(&config)?;
    DecisionOutcome::export_all(&config)?;
    DecisionListItem::export_all(&config)?;
    DecisionError::export_all(&config)?;
    CreateDecisionError::export_all(&config)?;
    DecisionOption::export_all(&config)?;
    TaskState::export_all(&config)?;
    ChangeAssigneeRequest::export_all(&config)?;
    AssigneeChange::export_all(&config)?;
    AssigneeError::export_all(&config)?;
    Handover::export_all(&config)?;

    Ok(())
}
