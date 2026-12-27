//! バックエンド契約（[`pelway-contract`]）の再エクスポート。手作業の部分写しだった
//! `src/contract.rs` を、ずれの恐れの無い直接利用に置き換えた（Issue #91）。
//!
//! 提供: `approval` からコメント本文の検査（[`COMMENT_MAX_CHARS`]・
//! [`comment_len`]・[`validate_comment`]・[`parse_comment_body`]）、要求・応答の型（[`SaveCommentRequest`]・
//! [`CommentSaved`]・[`ApproveRequest`]・[`ApproveOutcome`]）、エラー
//! （[`ApproveError`]・[`CommentError`]）、経路の構築（[`comments_path`]・
//! [`approve_path`]）。`ids` から [`CardId`]・[`CommentId`]・[`SimulatedSendId`]・
//! [`IdempotencyKey`]。`task` から [`TaskState`]。
//!
//! serde derive（ワイヤ形式）は原本が持つ。エラーのタグ（`snake_case`）も derive が
//! 作り、`http_status()` の値は原本のまま。手書きの `code()` は持たない
//! （テストは直列化で確かめる）。

pub use pelway_contract::approval::{
    ApproveError, ApproveOutcome, ApproveRequest, COMMENT_MAX_CHARS, CommentBody, CommentError,
    CommentSaved, SaveCommentRequest, SendRouteKind, approve_path, comment_len, comments_path,
    parse_comment_body, validate_comment,
};
pub use pelway_contract::decision::{
    CreateDecisionError, CreateDecisionRequest, DecideRequest, DecisionCard, DecisionError,
    DecisionListItem, DecisionOption, DecisionOutcome,
};
pub use pelway_contract::ids::{
    CardId, ChannelId, CommentId, DecisionId, IdempotencyKey, InvalidIdempotencyKey, MemberId,
    MessageId, OptionId, SimulatedSendId, WorkspaceId,
};
pub use pelway_contract::ledger::ApprovalLedger;
pub use pelway_contract::store::TsMs;
pub use pelway_contract::task::TaskState;
