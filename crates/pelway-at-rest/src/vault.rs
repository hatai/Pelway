//! 発言の添付の受け取りと検査（#458）。規則の正本は `docs/technical.md`
//! 「添付の保存（提案）」。
//!
//! [`AttachmentVault::stage`] が、大きさ・MIME・hash を調べながら一時領域へ書く。発言の保存部の
//! ロックを取る前に済ませる。発言に載せるのは [`crate::publish`]。

use std::collections::HashMap;
use std::io::Read;
use std::path::Path;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use object_store::MultipartUpload;
use pelway_contract::ids::WorkspaceId;
use pelway_contract::store::StagedAttachmentId;
use sha2::{Digest, Sha256};

use crate::attachments::{AttachmentError, AttachmentStore, STAGING_DIR, map_store_error};
use crate::publish::{Staged, State};
use crate::sniff::Sniffer;

/// 1 件の上限（技術13 §5 の C02）。
pub const MAX_ATTACHMENT_BYTES: u64 = 50 * 1024 * 1024;
/// 1 workspace の一時領域の上限（C04）。
const STAGING_QUOTA: u64 = 2 * 1024 * 1024 * 1024;
/// 1 workspace の合計の上限（C01）。ここで数えるのは添付だけ。
const WORKSPACE_QUOTA: u64 = 10 * 1024 * 1024 * 1024;
/// 一度にメモリへ載せる量。S3 互換の保存先の multipart の最小の大きさに合わせる。
const PART_BYTES: u64 = 5 * 1024 * 1024;

/// 中身を検査できる形か。受領したバイト列から決める。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Encryption {
    Plain,
    Encrypted,
}

/// 受け取りを断った理由。どれも一時領域に何も残さない。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum StageError {
    /// [`MAX_ATTACHMENT_BYTES`] を超えた。
    TooLarge,
    /// 受け取った量が、宣言された長さと違う。
    LengthMismatch,
    /// 許可リストに無い種類か、種類を判定できない。
    UnsupportedType,
    /// workspace の容量か一時領域が足りない。
    QuotaExceeded,
    /// 送り手からの読み取りが途中で失敗した。
    Interrupted,
    /// 保存先に書けない。
    Storage(AttachmentError),
}

impl std::fmt::Display for StageError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::TooLarge => f.write_str("添付が 1 件の上限を超えた"),
            Self::LengthMismatch => f.write_str("添付の長さが宣言と違う"),
            Self::UnsupportedType => f.write_str("受け付けない種類の添付"),
            Self::QuotaExceeded => f.write_str("添付の容量が足りない"),
            Self::Interrupted => f.write_str("添付の受け取りが途中で切れた"),
            Self::Storage(err) => write!(f, "添付を一時領域に書けない: {err}"),
        }
    }
}

impl std::error::Error for StageError {}

impl From<AttachmentError> for StageError {
    fn from(err: AttachmentError) -> Self {
        Self::Storage(err)
    }
}

/// 受け取り中と一時領域にある分の、workspace ごとの予約量。
type Reserved = Arc<Mutex<HashMap<WorkspaceId, u64>>>;

/// 予約した容量。破棄すると返す。
pub(crate) struct Reservation {
    reserved: Reserved,
    pub(crate) workspace_id: WorkspaceId,
    bytes: u64,
}

impl Reservation {
    fn shrink_to(&mut self, bytes: u64) {
        if let Some(total) = lock(&self.reserved).get_mut(&self.workspace_id) {
            *total -= self.bytes - bytes;
        }
        self.bytes = bytes;
    }
}

impl Drop for Reservation {
    fn drop(&mut self) {
        self.shrink_to(0);
    }
}

/// 受領したバイト列から決めた、検査を通った中身の性質。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StagedContent {
    /// `sha256:<hex>`。
    pub content_hash: String,
    pub mime: &'static str,
    pub size: u64,
    pub encryption: Encryption,
}

/// 添付の保存層。同じ `root` を開くのは 1 プロセスだけとする。
pub struct AttachmentVault {
    pub(crate) files: AttachmentStore,
    allowed_mimes: &'static [&'static str],
    reserved: Reserved,
    state: Mutex<State>,
}

impl std::fmt::Debug for AttachmentVault {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("AttachmentVault").finish_non_exhaustive()
    }
}

/// 受け取り終えた添付。発言に付けないまま破棄すると、一時領域から消える。
pub struct StagedUpload {
    vault: Arc<AttachmentVault>,
    workspace_id: WorkspaceId,
    id: StagedAttachmentId,
    content: StagedContent,
}

impl StagedUpload {
    #[must_use]
    pub fn id(&self) -> &StagedAttachmentId {
        &self.id
    }

    #[must_use]
    pub fn content(&self) -> &StagedContent {
        &self.content
    }
}

impl std::fmt::Debug for StagedUpload {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("StagedUpload").finish_non_exhaustive()
    }
}

impl Drop for StagedUpload {
    fn drop(&mut self) {
        // ファイルを消し終えるまで、容量の予約を持ち続ける。
        let staged = self.vault.state().staged.remove(&self.id);
        if staged.is_some() {
            self.vault.discard_staged(&self.workspace_id, &self.id);
        }
    }
}

impl AttachmentVault {
    /// `root` の下に保存する。前のプロセスが残した一時領域は消す。
    ///
    /// `allowed_mimes` は受け付ける種類。既定値は無い（初期値は hatai の承認で決まる）。
    ///
    /// # Errors
    /// `root` が無いか、一時領域を消せないとき。
    pub fn open(
        root: &Path,
        allowed_mimes: &'static [&'static str],
    ) -> Result<Self, AttachmentError> {
        let files = AttachmentStore::local(root)?;
        // 書きかけのファイルは object_store の一覧に出ないので、ディレクトリごと消す。
        match std::fs::remove_dir_all(root.join(STAGING_DIR)) {
            Err(err) if err.kind() != std::io::ErrorKind::NotFound => {
                return Err(AttachmentError::Io(err.to_string()));
            }
            _ => {}
        }
        Ok(Self {
            files,
            allowed_mimes,
            reserved: Reserved::default(),
            state: Mutex::default(),
        })
    }

    /// 添付 1 件を読みながら一時領域へ書き、検査する。`declared_len` は要求が宣言した長さ。
    ///
    /// # Errors
    /// 上限・種類・容量の規則に合わないとき、読み書きに失敗したとき。
    pub fn stage(
        self: &Arc<Self>,
        workspace_id: &WorkspaceId,
        declared_len: Option<u64>,
        mut content: impl Read,
    ) -> Result<StagedUpload, StageError> {
        let limit = declared_len.unwrap_or(MAX_ATTACHMENT_BYTES);
        if limit > MAX_ATTACHMENT_BYTES {
            return Err(StageError::TooLarge);
        }
        let mut reservation = self.reserve(workspace_id, limit)?;
        let id = StagedAttachmentId(random_id("up"));
        let mut upload = self.files.begin_staging(workspace_id.as_str(), &id.0)?;
        let content = match self.receive(&mut *upload, limit, declared_len, &mut content) {
            Ok(content) => content,
            Err(err) => {
                // 消せなくても、次に開いたときに消える。
                let _ = futures::executor::block_on(upload.abort());
                return Err(err);
            }
        };
        if let Err(err) = futures::executor::block_on(upload.complete()) {
            self.discard_staged(workspace_id, &id);
            return Err(map_store_error(err).into());
        }
        reservation.shrink_to(content.size);
        let staged = Staged {
            content: content.clone(),
            reservation,
        };
        self.state().staged.insert(id.clone(), staged);
        Ok(StagedUpload {
            vault: Arc::clone(self),
            workspace_id: workspace_id.clone(),
            id,
            content,
        })
    }

    fn receive(
        &self,
        upload: &mut dyn MultipartUpload,
        limit: u64,
        declared_len: Option<u64>,
        content: &mut impl Read,
    ) -> Result<StagedContent, StageError> {
        let mut hasher = Sha256::new();
        let mut sniffer = Sniffer::default();
        let mut size = 0;
        loop {
            // 上限の 1 バイト先まで読み、超えたことを確かめたらやめる。
            let mut part = Vec::new();
            let want = PART_BYTES.min(limit + 1 - size);
            let read = content.by_ref().take(want).read_to_end(&mut part);
            size += read.map_err(|_| StageError::Interrupted)? as u64;
            if size > limit {
                return Err(match declared_len {
                    Some(_) => StageError::LengthMismatch,
                    None => StageError::TooLarge,
                });
            }
            if part.is_empty() {
                break;
            }
            hasher.update(&part);
            sniffer.update(&part);
            futures::executor::block_on(upload.put_part(part.into())).map_err(map_store_error)?;
        }
        if declared_len.is_some_and(|len| len != size) {
            return Err(StageError::LengthMismatch);
        }
        let (mime, encryption) = sniffer
            .finish()
            .filter(|(mime, _)| self.allowed_mimes.contains(mime))
            .ok_or(StageError::UnsupportedType)?;
        Ok(StagedContent {
            content_hash: format!("sha256:{}", hex(&hasher.finalize())),
            mime,
            size,
            encryption,
        })
    }

    /// 並行する受け取りの分も合わせて、書き始める前に容量を確保する。
    fn reserve(&self, workspace_id: &WorkspaceId, bytes: u64) -> Result<Reservation, StageError> {
        let state = self.state();
        let rows = state.rows.get(workspace_id).into_iter().flatten();
        let stored: u64 = rows.map(|(_, row)| row.size).sum();
        let mut reserved = lock(&self.reserved);
        let total = reserved.entry(workspace_id.clone()).or_default();
        let wanted = *total + bytes;
        if wanted > STAGING_QUOTA || stored + wanted > WORKSPACE_QUOTA {
            return Err(StageError::QuotaExceeded);
        }
        *total = wanted;
        Ok(Reservation {
            reserved: Arc::clone(&self.reserved),
            workspace_id: workspace_id.clone(),
            bytes,
        })
    }

    pub(crate) fn state(&self) -> MutexGuard<'_, State> {
        lock(&self.state)
    }

    /// 消せなくても、次に開いたときに消える。
    fn discard_staged(&self, workspace_id: &WorkspaceId, id: &StagedAttachmentId) {
        let _ = self.files.remove_staged(workspace_id.as_str(), &id.0);
    }
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

/// 推測できない ID。安全な 1 パス成分になる。
pub(crate) fn random_id(prefix: &str) -> String {
    let mut bytes = [0u8; 16];
    crate::os_fill(&mut bytes);
    format!("{prefix}-{}", hex(&bytes))
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use pelway_contract::member::MemberKind;
    use pelway_contract::store::{AttachmentStorage, NewAttachment, StoredMessage};

    #[test]
    fn reservations_count_against_both_quotas() {
        let root = std::env::temp_dir().join(format!("pelway-vault-quota-{}", std::process::id()));
        std::fs::create_dir_all(&root).expect("temp root");
        let vault = Arc::new(AttachmentVault::open(&root, &["text/plain"]).expect("vault"));
        let (a, b) = (WorkspaceId::from("ws-a"), WorkspaceId::from("ws-b"));
        let reserve = |ws, bytes| vault.reserve(ws, bytes).map_err(|err| err.to_string());
        let full = Err(StageError::QuotaExceeded.to_string());

        // 受け取り中の分を合わせて、一時領域の上限まで。
        let mut held = reserve(&a, STAGING_QUOTA - 10).expect("上限の手前");
        assert_eq!(reserve(&a, 11).map(drop), full);
        reserve(&a, 10).map(drop).expect("上限ちょうど");
        reserve(&b, STAGING_QUOTA)
            .map(drop)
            .expect("別の workspace");
        held.shrink_to(5);
        reserve(&a, STAGING_QUOTA - 5).map(drop).expect("縮めた分");
        drop(held);

        // 保存済みの分も合わせて、workspace の上限まで。
        let staged = vault.stage(&a, None, &b"text"[..]).expect("stage");
        assert_eq!(lock(&vault.reserved)[&a], 4, "実測の大きさだけを持つ");
        let message = StoredMessage {
            message_id: "msg-1".into(),
            workspace_id: a.clone(),
            channel_id: "ch-1".into(),
            seq: 1,
            author_id: "m-1".into(),
            member_kind: MemberKind::Human,
            purpose_id: pelway_contract::store::PurposeId::P01,
            body: String::new(),
            thread_root: None,
            client_msg_id: None,
            attachments: vec![],
            created_at: 1,
        };
        let input = NewAttachment {
            name: "a.txt".to_owned(),
            staged: staged.id().clone(),
            origin_ref: None,
        };
        let saved = vault.publish(&message, &[input]).expect("publish");
        assert_eq!(lock(&vault.reserved)[&a], 0);
        let mut state = vault.state();
        let rows = state.rows.get_mut(&a).expect("rows");
        rows.get_mut(&saved[0].attachment_id).expect("row").size = WORKSPACE_QUOTA - 10;
        drop(state);
        assert_eq!(reserve(&a, 11).map(drop), full);
        reserve(&a, 10).map(drop).expect("上限ちょうど");
        std::fs::remove_dir_all(&root).expect("cleanup");
    }
}
