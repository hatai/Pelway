//! 発言の添付（#458）。規則の正本は `docs/technical.md`「添付の保存（提案）」。
//!
//! この crate はクライアントも依存するので、置くのは利用者向けの参照と、保存層への口だけに
//! する。storage key などの内部の列を持つ型は、保存層を実装するサーバー側の crate に置く。

use std::sync::Arc;

use super::{DataStore, SavedChat, StorageLocation, StoreError, StoredMessage};
use crate::ids::{AttachmentId, WorkspaceId};

/// 利用者向けの添付の参照。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct AttachmentRef {
    pub attachment_id: AttachmentId,
    /// 利用者が付けた表示名。パスとして使わない。
    pub name: String,
    pub mime: String,
    pub size: u64,
    /// 受領したバイト列の `sha256:<hex>`。
    pub content_hash: String,
}

/// 保存層が一時領域に受け取り終えた中身を指す ID。応答には出さない。
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct StagedAttachmentId(pub String);

/// 発言に付ける添付の入力。大きさ・MIME・hash は保存層が受領したバイト列から決めるので、
/// ここには無い。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewAttachment {
    pub name: String,
    pub staged: StagedAttachmentId,
    /// 転送のとき、元の添付。
    pub origin_ref: Option<AttachmentId>,
}

/// 添付の中身と内部の行を持つ保存層。受け取りと検査は、この口を呼ぶ前に済んでいる。
pub trait AttachmentStorage: std::fmt::Debug + Send + Sync {
    /// 送り直された `resent` が、保存済みの `saved` と同じ添付を同じ順で並べているか。
    ///
    /// # Errors
    /// `resent` の一時領域の中身が無いとき [`StoreError::InvalidReference`]。
    fn is_same(
        &self,
        workspace_id: &WorkspaceId,
        saved: &[AttachmentRef],
        resent: &[NewAttachment],
    ) -> Result<bool, StoreError>;

    /// `attachments` をすべて不変 key へ移して `message` の添付にするか、1 件も移さない。
    ///
    /// # Errors
    /// 使えない一時領域の中身か転送元を指すとき [`StoreError::InvalidReference`]、移せない
    /// とき [`StoreError::Unavailable`]。
    fn publish(
        &self,
        message: &StoredMessage,
        attachments: &[NewAttachment],
    ) -> Result<Vec<AttachmentRef>, StoreError>;

    /// [`publish`](Self::publish) の後に `message` を確定できなかったとき、その添付を読めなくする。
    /// 確定したか分からない失敗もあるので、中身は消さず、[`settle`](Self::settle) まで保留する。
    fn retract(&self, message: &StoredMessage);

    /// 保存先から読み直した `workspace_id` の全発言 `saved` と照らし、保留した添付のうち、発言が
    /// 確定していたものを読めるように戻す。
    fn settle(&self, workspace_id: &WorkspaceId, saved: &[StoredMessage]);
}

impl DataStore {
    /// 添付の保存層を付ける。付けるまでは、添付の付いた発言を断る。
    pub fn attach_attachment_storage(&mut self, storage: Arc<dyn AttachmentStorage>) {
        self.register_location(StorageLocation::file("message_attachments"));
        self.attachments = Some(storage);
    }

    fn attachment_storage(&self) -> Result<&dyn AttachmentStorage, StoreError> {
        self.attachments.as_deref().ok_or(StoreError::Unavailable)
    }

    pub(super) fn same_attachments(
        &self,
        saved: &StoredMessage,
        resent: &[NewAttachment],
    ) -> Result<bool, StoreError> {
        if saved.attachments.is_empty() || resent.is_empty() {
            return Ok(saved.attachments.is_empty() && resent.is_empty());
        }
        self.attachment_storage()?
            .is_same(&saved.workspace_id, &saved.attachments, resent)
    }

    pub(super) fn publish_attachments(
        &self,
        message: &StoredMessage,
        attachments: &[NewAttachment],
    ) -> Result<Vec<AttachmentRef>, StoreError> {
        if attachments.is_empty() {
            return Ok(vec![]);
        }
        self.attachment_storage()?.publish(message, attachments)
    }

    pub(super) fn retract_attachments(&self, message: &StoredMessage) {
        if let Some(storage) = &self.attachments
            && !message.attachments.is_empty()
        {
            storage.retract(message);
        }
    }

    pub(super) fn settle_attachments(&self, chat: &SavedChat) {
        if let Some(storage) = &self.attachments {
            storage.settle(&chat.workspace.workspace_id, &chat.messages);
        }
    }
}
