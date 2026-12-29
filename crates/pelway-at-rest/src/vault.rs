//! 発言の添付の受け取りと検査（#458）。規則の正本は `docs/technical.md`
//! 「添付の保存（提案）」。
//!
//! [`AttachmentVault::stage`] が、大きさ・MIME・hash を調べながら一時領域へ書く。発言の保存部の
//! ロックを取る前に済ませる。発言に載せるのは [`crate::publish`]。

use std::collections::HashMap;
use std::io::Read;
use std::path::Path;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use pelway_contract::ids::WorkspaceId;
use pelway_contract::store::StagedAttachmentId;
use sha2::{Digest, Sha256};

use crate::attachments::{
    AttachmentError, AttachmentStore, STAGING_DIR, map_io_error, map_store_error,
};
use crate::publish::{Staged, State};
use crate::sniff::Sniffer;
use crate::structure;

/// 1 件の上限（技術13 §5 の C02）。
pub const MAX_ATTACHMENT_BYTES: u64 = 50 * 1024 * 1024;
/// 1 workspace の一時領域の上限（C04）。
const STAGING_QUOTA: u64 = 2 * 1024 * 1024 * 1024;
/// 1 workspace の合計の上限（C01）。ここで数えるのは添付だけ。
const WORKSPACE_QUOTA: u64 = 10 * 1024 * 1024 * 1024;
/// 一度にメモリへ載せる量。S3 互換の保存先の multipart の最小の大きさに合わせる。
const PART_BYTES: u64 = 5 * 1024 * 1024;

/// 暗号化されているか。受領したバイト列の構造から決める。`Plain` でも、中身を検査できるとは限らない。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Encryption {
    Plain,
    Encrypted,
}

impl Encryption {
    /// DB の列の値。[`Self::parse`] と対になる。
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Plain => "plain",
            Self::Encrypted => "encrypted",
        }
    }

    #[must_use]
    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "plain" => Some(Self::Plain),
            "encrypted" => Some(Self::Encrypted),
            _ => None,
        }
    }
}

/// 受け取りを断った理由。どれも一時ファイルを消す。消せなければ、容量の予約を持ち続ける。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum StageError {
    /// [`MAX_ATTACHMENT_BYTES`] を超えた。
    TooLarge,
    /// 受け取った量が、宣言された長さと違う。
    LengthMismatch,
    /// 許可リストに無い種類か、種類を判定できない。中身がその形式として読めないときも含む。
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

    /// 消せないファイルが残った。開き直すまで数え続ける。
    fn keep(&mut self) {
        self.bytes = 0;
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
    /// 不変 key にある中身の合計。最初に要るときに、実際のファイルを数える。
    pub(crate) stored: Mutex<HashMap<WorkspaceId, u64>>,
}

impl std::fmt::Debug for AttachmentVault {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("AttachmentVault").finish_non_exhaustive()
    }
}

/// 受け取り終えた添付。発言に付けないまま破棄すると、一時領域から消える。
pub struct StagedUpload {
    vault: Arc<AttachmentVault>,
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
        if let Some(mut staged) = staged {
            self.vault.discard_staged(&self.id, &mut staged.reservation);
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
            stored: Mutex::default(),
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
        match self.receive(workspace_id, &id.0, limit, declared_len, &mut content) {
            Ok(content) => {
                reservation.shrink_to(content.size);
                Ok(self.hold(id, content, reservation))
            }
            Err(err) => {
                self.discard_staged(&id, &mut reservation);
                Err(err)
            }
        }
    }

    /// 確定済みの発言の再送と照らすために、中身を保存せず hash だけを取る。容量も予約しない。
    /// 中身が無いので、新しい発言には載せられない。
    ///
    /// # Errors
    /// `content` を読めないとき [`StageError::Interrupted`]。1 件の上限を超えたとき
    /// [`StageError::TooLarge`]。
    pub fn stage_for_comparison(
        self: &Arc<Self>,
        workspace_id: &WorkspaceId,
        mut content: impl Read,
    ) -> Result<StagedUpload, StageError> {
        let mut hasher = Sha256::new();
        let mut chunk = [0; 16 * 1024];
        let mut size = 0;
        loop {
            let read = content.read(&mut chunk);
            let read = read.map_err(|_| StageError::Interrupted)?;
            if read == 0 {
                break;
            }
            hasher.update(&chunk[..read]);
            size += read as u64;
            if size > MAX_ATTACHMENT_BYTES {
                return Err(StageError::TooLarge);
            }
        }
        let content = StagedContent {
            content_hash: format!("sha256:{}", hex(&hasher.finalize())),
            mime: "application/octet-stream",
            size,
            encryption: Encryption::Plain,
        };
        let reservation = Reservation {
            reserved: Arc::clone(&self.reserved),
            workspace_id: workspace_id.clone(),
            bytes: 0,
        };
        let id = StagedAttachmentId(random_id("up"));
        Ok(self.hold(id, content, reservation))
    }

    fn hold(
        self: &Arc<Self>,
        id: StagedAttachmentId,
        content: StagedContent,
        reservation: Reservation,
    ) -> StagedUpload {
        let staged = Staged {
            content: content.clone(),
            reservation,
        };
        self.state().staged.insert(id.clone(), staged);
        StagedUpload {
            vault: Arc::clone(self),
            id,
            content,
        }
    }

    fn receive(
        &self,
        workspace_id: &WorkspaceId,
        id: &str,
        limit: u64,
        declared_len: Option<u64>,
        content: &mut impl Read,
    ) -> Result<StagedContent, StageError> {
        let mut upload = self.files.begin_staging(workspace_id.as_str(), id)?;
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
        let mime = sniffer
            .finish()
            .filter(|mime| self.allowed_mimes.contains(mime))
            .ok_or(StageError::UnsupportedType)?;
        futures::executor::block_on(upload.complete()).map_err(map_store_error)?;
        let mut file = self.files.open_staged(workspace_id.as_str(), id)?;
        let encryption = structure::inspect(mime, &mut file)
            .map_err(|err| map_io_error(&err))?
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
        let mut stored = lock(&self.stored);
        let used = if let Some(used) = stored.get(workspace_id) {
            *used
        } else {
            let used = self.files.stored_bytes(workspace_id.as_str())?;
            stored.insert(workspace_id.clone(), used);
            used
        };
        let mut reserved = lock(&self.reserved);
        let total = reserved.entry(workspace_id.clone()).or_default();
        let wanted = *total + bytes;
        if wanted > STAGING_QUOTA || used + wanted > WORKSPACE_QUOTA {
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

    /// 消せなければ、容量の予約を返さない。
    fn discard_staged(&self, id: &StagedAttachmentId, reservation: &mut Reservation) {
        let removed = self
            .files
            .remove_staged(reservation.workspace_id.as_str(), &id.0);
        if matches!(removed, Err(AttachmentError::Io(_))) {
            reservation.keep();
        }
    }
}

pub(crate) fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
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
    use std::path::PathBuf;

    #[derive(Clone, Copy)]
    enum Sabotage {
        /// 移す先をディレクトリでふさぎ、書き終える所で失敗させる。
        BlockRename,
        /// 受け取りのディレクトリをファイルに差し替え、片付けも失敗させる。
        BlockCleanup,
    }

    /// 読まれたときに一時領域を壊す送り手。
    struct Sabotaged {
        staging: PathBuf,
        sabotage: Sabotage,
        body: &'static [u8],
    }

    impl Read for Sabotaged {
        fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
            if !self.body.is_empty() {
                let mut entries = std::fs::read_dir(&self.staging)?;
                let upload = entries.next().expect("受け取り中の 1 件")?.path();
                match self.sabotage {
                    Sabotage::BlockRename => std::fs::create_dir(upload.join("content"))?,
                    Sabotage::BlockCleanup => {
                        std::fs::remove_dir_all(&upload)?;
                        std::fs::write(&upload, b"")?;
                    }
                }
            }
            self.body.read(buf)
        }
    }

    #[test]
    fn reservations_count_against_the_staging_quota() {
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

        let staged = vault.stage(&a, None, &b"text"[..]).expect("stage");
        assert_eq!(lock(&vault.reserved)[&a], 4, "実測の大きさだけを持つ");
        drop(staged);
        assert_eq!(lock(&vault.reserved)[&a], 0);
        std::fs::remove_dir_all(&root).expect("cleanup");
    }

    #[test]
    fn unfinished_uploads_are_removed_or_stay_counted() {
        let root =
            std::env::temp_dir().join(format!("pelway-vault-sabotage-{}", std::process::id()));
        std::fs::create_dir_all(&root).expect("temp root");
        let vault = Arc::new(AttachmentVault::open(&root, &["text/plain"]).expect("vault"));
        let a = WorkspaceId::from("ws-a");
        for (sabotage, held) in [
            (Sabotage::BlockRename, 0),
            (Sabotage::BlockCleanup, MAX_ATTACHMENT_BYTES),
        ] {
            let content = Sabotaged {
                staging: root.join(STAGING_DIR).join("ws-a"),
                sabotage,
                body: b"text",
            };
            let err = vault.stage(&a, None, content).unwrap_err();
            assert!(matches!(err, StageError::Storage(_)), "{err:?}");
            assert_eq!(lock(&vault.reserved)[&a], held);
            let left = std::fs::read_dir(root.join(STAGING_DIR).join("ws-a"));
            assert_eq!(left.expect("staging").count() as u64, held.min(1));
        }
        std::fs::remove_dir_all(&root).expect("cleanup");
    }
}
