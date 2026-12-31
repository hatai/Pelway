//! 受け取り終えた添付を発言に載せる（#458）。規則の正本は `docs/technical.md`
//! 「添付の保存（提案）」。
//!
//! [`DataStore`](pelway_contract::store::DataStore) の投稿が [`AttachmentStorage::publish`] を
//! 呼び、不変 key へ移してから発言を確定する。
//!
//! 内部の行（[`AttachmentRow`]）はメモリに持つ。応答やログに出ないよう、`Serialize` も
//! `Debug` も実装しない。DB にも残すのは `pelway-db` の `ChatDb` で、起動したときは
//! [`AttachmentVault::restore`] で戻す。

use std::collections::{HashMap, HashSet};

use pelway_contract::ids::{AttachmentId, MessageId, WorkspaceId};
use pelway_contract::member::MemberKind;
use pelway_contract::store::{
    AttachmentRef, AttachmentStorage, NewAttachment, StagedAttachmentId, StoreError, StoredMessage,
    TsMs,
};

use crate::attachments::AttachmentError;
use crate::vault::{AttachmentVault, Encryption, Reservation, StagedContent, lock, random_id};

/// 原提供元の種類。発言の `member_kind` から決める。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OriginKind {
    HumanUpload,
    BotForward,
    BotNew,
}

impl OriginKind {
    /// DB の列の値。[`Self::parse`] と対になる。
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Self::HumanUpload => "human_upload",
            Self::BotForward => "bot_forward",
            Self::BotNew => "bot_new",
        }
    }

    #[must_use]
    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "human_upload" => Some(Self::HumanUpload),
            "bot_forward" => Some(Self::BotForward),
            "bot_new" => Some(Self::BotNew),
            _ => None,
        }
    }
}

/// 出口検査の結果。検査器をつなぐ #461 が、検査した後の値を足す。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum InspectResult {
    NotInspected,
    /// この版の知らない値。値を足した版から戻したときに読む。検査を通ったとも未検査とも
    /// 扱わない。元の値を保つのは、別の値に書き換えないため。
    Unknown(String),
}

impl InspectResult {
    /// DB の列の値。[`Self::parse`] と対になる。
    #[must_use]
    pub fn as_str(&self) -> &str {
        match self {
            Self::NotInspected => "not_inspected",
            Self::Unknown(value) => value,
        }
    }

    /// 失敗しない。1 行の知らない値で、その会社の読み込み全体を止めないため。
    #[must_use]
    pub fn parse(value: String) -> Self {
        match value.as_str() {
            "not_inspected" => Self::NotInspected,
            _ => Self::Unknown(value),
        }
    }
}

/// 添付の内部の行。
#[derive(Clone)]
pub struct AttachmentRow {
    pub attachment_id: AttachmentId,
    pub workspace_id: WorkspaceId,
    pub message_id: MessageId,
    pub name: String,
    pub content_hash: String,
    pub storage_key: String,
    pub mime: String,
    pub size: u64,
    pub encryption: Encryption,
    pub origin_kind: OriginKind,
    pub origin_ref: Option<AttachmentId>,
    pub inspect_result: InspectResult,
    pub created_at: TsMs,
}

impl AttachmentRow {
    /// 発言に載せる、利用者向けの参照。
    #[must_use]
    pub fn to_ref(&self) -> AttachmentRef {
        AttachmentRef {
            attachment_id: self.attachment_id.clone(),
            name: self.name.clone(),
            mime: self.mime.clone(),
            size: self.size,
            content_hash: self.content_hash.clone(),
        }
    }
}

/// 一時領域にあり、検査を通った中身。
pub(crate) struct Staged {
    pub(crate) content: StagedContent,
    pub(crate) reservation: Reservation,
}

#[derive(Default)]
pub(crate) struct State {
    pub(crate) staged: HashMap<StagedAttachmentId, Staged>,
    pub(crate) rows: HashMap<WorkspaceId, HashMap<AttachmentId, AttachmentRow>>,
    /// 発言が確定したか分からない行。読み直した発言と照らすまで、読めないままにする。
    unsettled: Vec<AttachmentRow>,
}

impl State {
    fn row(&self, workspace_id: &WorkspaceId, id: &AttachmentId) -> Option<&AttachmentRow> {
        self.rows.get(workspace_id)?.get(id)
    }

    fn staged(
        &self,
        workspace_id: &WorkspaceId,
        id: &StagedAttachmentId,
    ) -> Result<&Staged, StoreError> {
        self.staged
            .get(id)
            .filter(|s| &s.reservation.workspace_id == workspace_id)
            .ok_or(StoreError::InvalidReference { column: "staged" })
    }
}

impl AttachmentVault {
    /// `workspace_id` の確定した添付の、内部の行。応答には [`AttachmentRef`] を使う。
    #[must_use]
    pub fn row(&self, workspace_id: &WorkspaceId, id: &AttachmentId) -> Option<AttachmentRow> {
        self.state().row(workspace_id, id).cloned()
    }

    /// 保存先から読んだ、確定済みの行を加える。
    pub fn restore(&self, rows: impl IntoIterator<Item = AttachmentRow>) {
        let mut state = self.state();
        for row in rows {
            let saved = state.rows.entry(row.workspace_id.clone()).or_default();
            saved.insert(row.attachment_id.clone(), row);
        }
    }

    /// `workspace_id` の確定した添付の中身が、いまもあるか。中身は読まない。
    #[must_use]
    pub fn has_content(&self, workspace_id: &WorkspaceId, id: &AttachmentId) -> bool {
        self.row(workspace_id, id).is_some()
            && self.files.contains(workspace_id.as_str(), id.as_str())
    }

    /// `workspace_id` の確定した添付の中身を読む。発言を読む権限は、呼び出し側が先に確かめる。
    ///
    /// # Errors
    /// その workspace に無いとき [`AttachmentError::NotFound`]。読めないとき
    /// [`AttachmentError::Io`]。
    pub fn read(
        &self,
        workspace_id: &WorkspaceId,
        id: &AttachmentId,
    ) -> Result<Vec<u8>, AttachmentError> {
        self.row(workspace_id, id)
            .ok_or(AttachmentError::NotFound)?;
        self.files.get(workspace_id.as_str(), id.as_str())
    }
}

impl AttachmentStorage for AttachmentVault {
    fn is_same(
        &self,
        workspace_id: &WorkspaceId,
        saved: &[AttachmentRef],
        resent: &[NewAttachment],
    ) -> Result<bool, StoreError> {
        let state = self.state();
        let mut same = saved.len() == resent.len();
        for (saved, resent) in saved.iter().zip(resent) {
            let staged = state.staged(workspace_id, &resent.staged)?;
            let row = state.row(workspace_id, &saved.attachment_id);
            same &= saved.name == resent.name
                && saved.content_hash == staged.content.content_hash
                && row.is_some_and(|row| row.origin_ref == resent.origin_ref);
        }
        Ok(same)
    }

    fn publish(
        &self,
        message: &StoredMessage,
        attachments: &[NewAttachment],
    ) -> Result<Vec<AttachmentRef>, StoreError> {
        let workspace_id = &message.workspace_id;
        let mut state = self.state();
        let mut rows = Vec::with_capacity(attachments.len());
        for attachment in attachments {
            let staged = state.staged(workspace_id, &attachment.staged)?;
            let attachment_id = AttachmentId(random_id("att"));
            rows.push(AttachmentRow {
                workspace_id: workspace_id.clone(),
                message_id: message.message_id.clone(),
                name: attachment.name.clone(),
                content_hash: staged.content.content_hash.clone(),
                storage_key: format!("workspaces/{workspace_id}/attachments/{attachment_id}"),
                mime: staged.content.mime.to_owned(),
                size: staged.content.size,
                encryption: staged.content.encryption,
                origin_kind: origin_kind(&state, message, attachment.origin_ref.as_ref())?,
                origin_ref: attachment.origin_ref.clone(),
                inspect_result: InspectResult::NotInspected,
                created_at: message.created_at,
                attachment_id,
            });
        }
        // 移し終えるまで、受け取りの側に数え直させない。
        let mut stored = lock(&self.stored);
        // Bot の発言の添付の出口検査（#461）はここに入る。止める添付を不変 key に置かない。
        for (moved, (attachment, row)) in attachments.iter().zip(&rows).enumerate() {
            let (workspace, id) = (workspace_id.as_str(), row.attachment_id.as_str());
            let Err(err) = self
                .files
                .publish_staged(workspace, &attachment.staged.0, id)
            else {
                continue;
            };
            tracing::error!(error = %err, "添付を不変 key へ移せない");
            for row in &rows[..moved] {
                let removed = self
                    .files
                    .remove_published(workspace, row.attachment_id.as_str());
                if let Err(err) = removed {
                    tracing::warn!(error = %err, "参照の無い添付が残ったかもしれない");
                }
            }
            // 消えたかどうかはエラーから分からないので、次の予約で数え直す。
            stored.remove(workspace_id);
            return Err(StoreError::Unavailable);
        }
        if let Some(stored) = stored.get_mut(workspace_id) {
            *stored += rows.iter().map(|row| row.size).sum::<u64>();
        }
        let refs = rows.iter().map(AttachmentRow::to_ref).collect();
        let saved = state.rows.entry(workspace_id.clone()).or_default();
        saved.extend(rows.into_iter().map(|row| (row.attachment_id.clone(), row)));
        for attachment in attachments {
            state.staged.remove(&attachment.staged);
            // 中身は移したので、残るのは空のディレクトリ。消せなくても、次に開いたときに消える。
            let _ = self
                .files
                .remove_staged(workspace_id.as_str(), &attachment.staged.0);
        }
        Ok(refs)
    }

    fn retract(&self, message: &StoredMessage) {
        let mut state = self.state();
        for attachment in &message.attachments {
            let rows = state.rows.get_mut(&message.workspace_id);
            let row = rows.and_then(|rows| rows.remove(&attachment.attachment_id));
            state.unsettled.extend(row);
        }
    }

    fn settle(&self, workspace_id: &WorkspaceId, saved: &[StoredMessage]) {
        let mut state = self.state();
        let (here, other) = std::mem::take(&mut state.unsettled)
            .into_iter()
            .partition::<Vec<_>, _>(|row| &row.workspace_id == workspace_id);
        state.unsettled = other;
        let refs = saved.iter().flat_map(|message| &message.attachments);
        let refs: HashSet<_> = refs.map(|saved| &saved.attachment_id).collect();
        let rows = state.rows.entry(workspace_id.clone()).or_default();
        let committed = here
            .into_iter()
            .filter(|row| refs.contains(&row.attachment_id));
        rows.extend(committed.map(|row| (row.attachment_id.clone(), row)));
    }
}

/// 原提供元を決める。人は転送元を申告できず、転送元は同じ workspace の人のアップロードに限る。
fn origin_kind(
    state: &State,
    message: &StoredMessage,
    origin_ref: Option<&AttachmentId>,
) -> Result<OriginKind, StoreError> {
    let is_human = message.member_kind == MemberKind::Human;
    let Some(origin) = origin_ref else {
        return Ok(if is_human {
            OriginKind::HumanUpload
        } else {
            OriginKind::BotNew
        });
    };
    let from_human = state
        .row(&message.workspace_id, origin)
        .is_some_and(|row| row.origin_kind == OriginKind::HumanUpload);
    if is_human || !from_human {
        return Err(StoreError::InvalidReference {
            column: "origin_ref",
        });
    }
    Ok(OriginKind::BotForward)
}
