//! 合成データ用のメモリ内保存部（QA-GDPR-02 の仮置き。04・05・10 が使う前提の置き場）。
//!
//! - workspace・channel・message・明示メモリ・根拠記録・利用方針・削除/制限記録を
//!   メモリに持つ。ディスクには書かない（07 のログが `target/demo-logs/` に
//!   出る既存経路以外、この crate はファイルを作らない）。チャンネルと発言だけは、
//!   [`DataStore::attach_persistence`] で付けた保存先にも書き通す。添付の中身は
//!   [`DataStore::attach_attachment_storage`] で付けた保存層が持つ。
//! - 保存する記録の ID・時刻・版・epoch は **サーバーが付ける**。要求や画面から来た
//!   値を正本にしない（12 §3.2 の `communication_basis_records` /
//!   `communication_use_policies` の列名は論理単位で、確定 DDL ではない）。
//! - `scope` と参照列（`*_ref`、`source_scope`、`retention_policy_ref`）は **参照だけ**
//!   にする。保存前に合成の参照形式（ASCII 小文字・数字・`-`・`_` の識別子。
//!   参照列は `ref:` で始まる）の検証を通し、形式に合わない値＝本文や人物情報の
//!   自由文の複製は [`StoreError::InvalidReference`] として **保存しない**
//!   （12 §3.2「人物情報や本文の不要な複製を避ける」）。
//! - `client_msg_id` は投稿に付いてきたときだけ保存する（冪等キー。Issue #326 の
//!   デモ用）。メッセージは既存の [`crate::message::Message`] ではなく
//!   [`StoredMessage`] を使う。同じ `client_msg_id` の再投稿は二重に記録せず、
//!   要求の内容が違えば [`StoreError::Conflict`] を返す（04 §2 の 409 相当）。
//!   ログに `client_msg_id` は出さない（07 の決まりは変わらない）。
//! - 本文中の `@メンション` をチャンネルのメンバーに解決する検出
//!   （[`DataStore::mentioned_members`]）と、デモ用の最小 seed
//!   （[`DataStore::new_demo_seeded`]）を持つ。seed の根拠記録だけは
//!   例外的に [`BasisStatus::Active`] で作る（本番には Active な根拠を作る
//!   経路が無いため、デモで `is_purpose_enabled` を満たす合成データ。
//!   根拠の目的 ID は [`DataStore::new_demo_seeded_with_basis`] が受け取る）。
//! - 保存物には `purpose_id`（[`PurposeId`]、P01〜P08 のみ）が必須。未設定・不正値は
//!   serde の脱直列化エラーとして拒否する。学習・広告・会社横断分析の経路は作らない。
//! - 根拠記録の status は 12 §3.2/§3.3 に従い、`pending`・欠落・不明・期限切れ・
//!   撤回済みを同意根拠として使わない。この実装には有効（Active）な根拠記録を
//!   作る経路が無く、同意を使う機能（P03/P04/P06）は初期オフ（他の目的も同様）。
//! - 取消P・同意撤回（根拠失効）・削除の利用停止は別の状態として持てる
//!   （[`HaltKind`]/[`HaltState`]）。この実装が遷移を実装するのは撤回だけ
//!   （撤回後の読取・検索・AI 入力の拒否は QA-GDPR-03 の範囲で、ここでは実装しない）。
//! - 削除の処理そのもの（05）、本人 JSON 書き出し（04）、所在一覧 API（10）は
//!   実装しない。所在は [`StorageRegistry`] に各保存部が自分を登録できる形のみ用意する。

use std::collections::{HashMap, VecDeque};
use std::sync::Arc;

use crate::ids::{
    BasisId, ChannelId, ClientMsgId, DeletionRestrictionId, MemberId, MemoryId, MessageId,
    WorkspaceId,
};
use crate::member::{ChannelMember, MemberKind};
use crate::message::{Channel, ChannelVisibility};
use crate::reply_guard::{
    ReplyGuardPattern, ReplyGuardReason, ReplyGuardSettings, ReplyGuardVerdict, check_reply_body,
};
use crate::reply_guard_pipeline::{
    AuditLog, NoticeLog, ReplyGuardAuditEntry, ReplyGuardAuditKey, ReplyGuardNotice,
    ReplyGuardRateLimiter, ReplyGuardSettingsState, SharedReplyGuardNotifier, keyed_body_hash,
};

mod access;
mod attachments;
mod message_log;
mod persist;
pub use attachments::{AttachmentRef, AttachmentStorage, NewAttachment, StagedAttachmentId};
use message_log::MessageLog;
pub use persist::{ChatPersistence, PersistError, SavedChat};

/// サーバーが付けた時刻（UNIX エポックからのミリ秒）。ログの `ts_ms` と同じ単位。
pub type TsMs = u64;

/// デモ seed の workspace ID（合成。[`DataStore::new_demo_seeded`]）。
pub const DEMO_WORKSPACE_ID: &str = "ws-demo-01";
/// デモ seed のチャンネル ID（#案件B。[`DataStore::new_demo_seeded`]）。
pub const DEMO_CHANNEL_ID: &str = "ch-demo-anken-b";
/// デモ seed の AI Bot ハルの member ID（[`DataStore::new_demo_seeded`]）。
pub const DEMO_HAL_MEMBER_ID: &str = "m-hal";

/// 目的 ID（P01〜P08 のみ。12 §3 の表）。
/// どの根拠の種類がどの目的に当てはまるかは **この crate では決めない**（U03 未決）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "lowercase"))]
pub enum PurposeId {
    P01,
    P02,
    P03,
    P04,
    P05,
    P06,
    P07,
    P08,
}

impl PurposeId {
    /// 全目的（テスト・表示用）。
    pub const ALL: [Self; 8] = [
        Self::P01,
        Self::P02,
        Self::P03,
        Self::P04,
        Self::P05,
        Self::P06,
        Self::P07,
        Self::P08,
    ];

    /// 設定値からの解析（`P01`〜`P08`。大文字・小文字のどちらも受ける）。
    /// それ以外は `None`（呼び出し側で設定エラーとして扱う）。
    #[must_use]
    pub fn parse(text: &str) -> Option<Self> {
        match text.to_ascii_uppercase().as_str() {
            "P01" => Some(Self::P01),
            "P02" => Some(Self::P02),
            "P03" => Some(Self::P03),
            "P04" => Some(Self::P04),
            "P05" => Some(Self::P05),
            "P06" => Some(Self::P06),
            "P07" => Some(Self::P07),
            "P08" => Some(Self::P08),
            _ => None,
        }
    }

    /// 表示・メッセージ用の安定名（`P01`〜`P08`）。
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Self::P01 => "P01",
            Self::P02 => "P02",
            Self::P03 => "P03",
            Self::P04 => "P04",
            Self::P05 => "P05",
            Self::P06 => "P06",
            Self::P07 => "P07",
            Self::P08 => "P08",
        }
    }
}

/// 根拠の種類（`basis_type` 列）。**合成の値** で、実際の根拠分類との対応は未決
/// （U03。この crate では決めない）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
pub enum BasisType {
    /// 同意のような合成値。
    SyntheticConsent,
    /// 同意以外のような合成値。
    SyntheticNonConsent,
}

/// 根拠記録の status（12 §3.2/§3.3）。`pending`・欠落・不明・期限切れ・撤回済みは
/// 同意根拠として使わない。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
pub enum BasisStatus {
    /// 未確定（作成直後）。同意根拠として使わない。
    Pending,
    /// 有効な根拠が確認できた状態。公開経路ではこの状態を作らない
    /// （法的な当てはめは U03 未決。同意を使う機能は初期オフのまま）。
    /// デモ seed（[`DataStore::new_demo_seeded`]）だけが根拠をこの状態で登録する。
    Active,
    /// 撤回済み（根拠失効）。
    Withdrawn,
}

/// 保存部の workspace（合成）。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct StoredWorkspace {
    pub workspace_id: WorkspaceId,
    /// サーバーが付けた登録時刻。
    pub created_at: TsMs,
}

/// 保存部のメッセージ。既存の [`crate::message::Message`] と違い、時刻は
/// [`TsMs`]（サーバー付け）で `purpose_id` を持つ。`client_msg_id` は投稿に
/// 付いてきたときだけ保持する冪等キーで、無い投稿の直列化にはキーも出ない。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct StoredMessage {
    /// サーバー採番。
    pub message_id: MessageId,
    pub workspace_id: WorkspaceId,
    pub channel_id: ChannelId,
    /// チャンネル内の発言順（サーバー採番）。
    pub seq: u64,
    pub author_id: MemberId,
    pub member_kind: MemberKind,
    /// 保存に必要な目的（必須・P01〜P08 のみ）。
    pub purpose_id: PurposeId,
    pub body: String,
    pub thread_root: Option<MessageId>,
    /// クライアントが付けた送信 ID（冪等キー）。無い投稿では `None`。
    #[cfg_attr(feature = "serde", serde(skip_serializing_if = "Option::is_none"))]
    pub client_msg_id: Option<ClientMsgId>,
    /// 添付の参照。無い発言の直列化にはキーも出ない。
    #[cfg_attr(
        feature = "serde",
        serde(default, skip_serializing_if = "Vec::is_empty")
    )]
    pub attachments: Vec<AttachmentRef>,
    /// サーバーが付けた保存時刻。
    pub created_at: TsMs,
}

/// 明示メモリ（合成）。本文（content）を持つが、根拠記録・利用方針はこれを複製しない。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct ExplicitMemory {
    /// サーバー採番。
    pub memory_id: MemoryId,
    pub workspace_id: WorkspaceId,
    /// 将来再利用の目的（必須・P01〜P08 のみ）。
    pub purpose_id: PurposeId,
    /// 合成の内容。
    pub content: String,
    /// source 参照（参照のみ）。
    pub source_ref: String,
    /// サーバーが付けた保存時刻。
    pub created_at: TsMs,
}

/// 利用方針（12 §3.2 `communication_use_policies`。列名は論理単位で確定 DDL ではない）。
/// 変更前の版は証拠参照として [`DataStore`] が残す（削除しない）。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct UsePolicy {
    pub workspace_id: WorkspaceId,
    pub purpose_id: PurposeId,
    /// 版（サーバー採番。同じ workspace × purpose で 1 から振る）。
    pub version: u64,
    /// データ分類（合成）。
    pub data_classes: Vec<String>,
    /// source の範囲（合成の参照形式のみ。本文や人物情報の自由文は入れない）。
    pub source_scope: String,
    /// 取扱主体（合成）。
    pub processors: Vec<String>,
    /// 許可される出力（合成）。
    pub allowed_outputs: Vec<String>,
    /// 説明版。
    pub explanation_version: String,
    /// 保持方針への参照（参照のみ。`ref:` で始まる合成の参照形式）。
    pub retention_policy_ref: String,
    /// サーバーが付けた作成時刻（12 §3.2 の列に加えた追加列。時刻はサーバー付けの約束のため）。
    pub created_at: TsMs,
}

/// 根拠記録（12 §3.2 `communication_basis_records`。列名は論理単位で確定 DDL ではない）。
/// 参照列（`*_ref`）は参照のみで、本文や人物情報の不要な複製を持たない。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct BasisRecord {
    pub workspace_id: WorkspaceId,
    /// サーバー採番。
    pub basis_id: BasisId,
    /// サーバー採番（この実装では作成時に 1）。
    pub basis_version: u64,
    /// 合成の根拠の種類（実際の当てはめは未決・U03）。
    pub basis_type: BasisType,
    pub purpose_id: PurposeId,
    /// 対象 scope（合成の参照形式のみ。`ch-synthetic-02` 等の識別子で、本文や
    /// 人物情報の自由文は入れない）。
    pub scope: String,
    /// 通信当事者の充足状況への参照（参照のみ。`ref:` で始まる合成の参照形式）。
    pub party_coverage_ref: String,
    /// 同意取得者・根拠確認担当への参照（参照のみ。`ref:` で始まる合成の参照形式）。
    pub grantor_ref: String,
    /// 代理権の確認方法への参照（参照のみ。`ref:` で始まる合成の参照形式）。
    pub representative_authority_ref: Option<String>,
    pub explanation_version: String,
    /// 証拠への参照（参照のみ。`ref:` で始まる合成の参照形式）。
    pub evidence_ref: String,
    /// サーバーが付けた取得時刻。
    pub collected_at: TsMs,
    /// 発効時刻（未確定のうちは `None`）。
    pub effective_at: Option<TsMs>,
    /// 期限。
    pub expires_at: Option<TsMs>,
    /// 撤回時刻（サーバーが付けた。未撤回なら `None`）。
    pub withdrawn_at: Option<TsMs>,
    /// 撤回方法への参照（参照のみ。`ref:` で始まる合成の参照形式）。
    pub withdrawal_method_ref: Option<String>,
    pub status: BasisStatus,
    /// 失効の世代（撤回で進む）。
    pub epoch: u64,
}

/// 削除・制限記録（12 §3.2 の「削除・制限記録」行。対象ID・種類・発効順序・保全理由・処理結果）。
/// 削除の処理そのもの（05）は実装しない。ここは記録の構造と状態だけ。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct DeletionRestriction {
    pub workspace_id: WorkspaceId,
    /// サーバー採番。
    pub record_id: DeletionRestrictionId,
    /// 対象 ID（参照のみ）。
    pub target_ref: String,
    /// 操作の種類（取消P・根拠失効・削除の利用停止の区別）。
    pub kind: HaltKind,
    /// 記録の状態。
    pub state: HaltState,
    /// 保全の理由への参照（あれば）。
    pub preservation_ref: Option<String>,
    /// 処理結果（合成）。
    pub outcome: String,
    /// 発効順序（サーバー採番）。
    pub effective_seq: u64,
    /// サーバーが付けた記録時刻。
    pub created_at: TsMs,
}

/// 利用停止系の操作の区別（12 §5: 通常取消・integration grant 取消・通信利用の同意撤回/
/// 法的根拠失効は別の事実として記録する）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
pub enum HaltKind {
    /// task/operation の通常取消（取消P）。03 の 9 状態には **足さない**
    /// （この実装では遷移を作らない。台帳側は既存のまま）。
    OperationCancellation,
    /// 同意撤回・法的根拠失効（[`DataStore::withdraw_basis_record`] の遷移）。
    BasisInvalidation,
    /// 削除に伴う利用停止（05 の範囲。この実装では遷移を作らない）。
    DeletionSuspension,
}

/// 利用停止系記録の状態（受付と実効の停止は別の事実）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
pub enum HaltState {
    /// 受付済み（処理の完了ではない）。
    Received,
    /// 利用停止済み（読取・検索・AI 入力の拒否は QA-GDPR-03 の範囲）。
    Suspended,
}

/// 保存先の登録簿（10 の所在一覧用の型のみ。応答 API は作らない）。
/// [`DataStore`] の各保存部に加え、外の保存部（07 のログ出力先など）も登録できる。
#[derive(Debug, Default)]
pub struct StorageRegistry {
    entries: Vec<StorageLocation>,
}

/// 保存先 1 件。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct StorageLocation {
    /// 保存部の名前。
    pub name: String,
    /// メモリか、ワークスペース内のファイルか。
    pub medium: StorageMedium,
}

/// 保存の媒体。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
pub enum StorageMedium {
    /// メモリのみ（ディスクに書かない）。
    Memory,
    /// ファイル（07 の既存ログは `target/demo-logs/` の下）。
    File,
    /// データベース（[`DataStore::attach_persistence`] で付けた保存先）。
    Database,
}

impl StorageLocation {
    /// メモリ保存部の登録情報を作る。
    #[must_use]
    pub fn memory(name: &str) -> Self {
        Self {
            name: name.to_owned(),
            medium: StorageMedium::Memory,
        }
    }

    /// ファイル保存部の登録情報を作る（`name` は置き場所の名前）。
    #[must_use]
    pub fn file(name: &str) -> Self {
        Self {
            name: name.to_owned(),
            medium: StorageMedium::File,
        }
    }
}

impl StorageRegistry {
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// 保存部を登録する（同一 name の再登録も許す。単なる登録簿）。
    pub fn register(&mut self, location: StorageLocation) {
        self.entries.push(location);
    }

    fn set_medium(&mut self, name: &str, medium: StorageMedium) {
        for entry in self.entries.iter_mut().filter(|e| e.name == name) {
            entry.medium = medium;
        }
    }

    /// 登録済みの保存先一覧。
    #[must_use]
    pub fn locations(&self) -> &[StorageLocation] {
        &self.entries
    }
}

/// メッセージ保存の入力（ID・時刻・seq はサーバー付けのため入力に無い）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewMessage {
    pub workspace_id: WorkspaceId,
    pub channel_id: ChannelId,
    pub author_id: MemberId,
    pub member_kind: MemberKind,
    pub purpose_id: PurposeId,
    pub body: String,
    pub thread_root: Option<MessageId>,
    /// クライアントが付けた送信 ID（冪等キー。投稿に付いてきたときだけ。
    /// [`DataStore::post_message`] が重複の検出に使う）。
    pub client_msg_id: Option<ClientMsgId>,
    pub attachments: Vec<NewAttachment>,
}

/// 明示メモリ保存の入力（ID・時刻はサーバー付け）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewExplicitMemory {
    pub workspace_id: WorkspaceId,
    pub purpose_id: PurposeId,
    pub content: String,
    pub source_ref: String,
}

/// 根拠記録作成の入力。ID・時刻・status・epoch はサーバー付けのため入力に無い
/// （要求側から指定できない）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewBasisRecord {
    pub basis_type: BasisType,
    pub purpose_id: PurposeId,
    pub scope: String,
    pub party_coverage_ref: String,
    pub grantor_ref: String,
    pub representative_authority_ref: Option<String>,
    pub explanation_version: String,
    pub evidence_ref: String,
}

impl NewBasisRecord {
    /// `scope` と参照列（`*_ref`）が合成の参照形式か（本文や人物情報の複製を
    /// 参照欄に入れさせない。[`create_basis_record`](DataStore::create_basis_record)
    /// が保存前に必ずこの検証を通す）。
    fn validate(&self) -> Result<(), StoreError> {
        validate_scope("scope", &self.scope)?;
        validate_ref("party_coverage_ref", &self.party_coverage_ref)?;
        validate_ref("grantor_ref", &self.grantor_ref)?;
        validate_opt_ref(
            "representative_authority_ref",
            self.representative_authority_ref.as_deref(),
        )?;
        validate_ref("evidence_ref", &self.evidence_ref)
    }
}

/// 利用方針作成の入力（version はサーバー付け）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewUsePolicy {
    pub purpose_id: PurposeId,
    pub data_classes: Vec<String>,
    pub source_scope: String,
    pub processors: Vec<String>,
    pub allowed_outputs: Vec<String>,
    pub explanation_version: String,
    pub retention_policy_ref: String,
}

impl NewUsePolicy {
    /// `source_scope` と `retention_policy_ref` が合成の参照形式か
    /// （[`create_use_policy`](DataStore::create_use_policy) が保存前に必ず通す）。
    fn validate(&self) -> Result<(), StoreError> {
        validate_scope("source_scope", &self.source_scope)?;
        validate_ref("retention_policy_ref", &self.retention_policy_ref)
    }
}

/// 削除・制限記録の入力。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewDeletionRestriction {
    pub target_ref: String,
    pub kind: HaltKind,
    pub preservation_ref: Option<String>,
    pub outcome: String,
}

/// `POST /v1/workspaces/{workspace_id}/communication-basis-records`（**仮の経路**）の要求。
/// `basis_id`・時刻・`status`・`epoch` 等の名前のフィールドは持たず、未知フィールドは
/// 拒否する（`deny_unknown_fields`）。偽の ID・時刻を送っても保存されない。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct CreateBasisRecordRequest {
    /// 要求者の合成利用者 ID（引数で渡す。開発リードの仮の決め方 2026-11-10）。
    pub actor: MemberId,
    pub basis_type: BasisType,
    /// P01〜p08 のみ。未設定・不正値は拒否。
    pub purpose_id: PurposeId,
    pub scope: String,
    pub party_coverage_ref: String,
    pub grantor_ref: String,
    pub representative_authority_ref: Option<String>,
    pub explanation_version: String,
    pub evidence_ref: String,
}

impl From<CreateBasisRecordRequest> for NewBasisRecord {
    fn from(req: CreateBasisRecordRequest) -> Self {
        Self {
            basis_type: req.basis_type,
            purpose_id: req.purpose_id,
            scope: req.scope,
            party_coverage_ref: req.party_coverage_ref,
            grantor_ref: req.grantor_ref,
            representative_authority_ref: req.representative_authority_ref,
            explanation_version: req.explanation_version,
            evidence_ref: req.evidence_ref,
        }
    }
}

/// `POST /v1/workspaces/{workspace_id}/communication-basis-records/{basis_id}/withdraw`
/// （**仮の経路**）の要求。撤回は取得と同じ 1 操作（別の難しい手順を課さない）。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct WithdrawBasisRecordRequest {
    /// 要求者の合成利用者 ID。
    pub actor: MemberId,
    /// 撤回方法への参照（あれば）。
    pub withdrawal_method_ref: Option<String>,
}

/// `POST /v1/workspaces/{workspace_id}/communication-use-policies`（**仮の経路**）の要求。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct CreateUsePolicyRequest {
    /// 要求者の合成利用者 ID。
    pub actor: MemberId,
    /// P01〜p08 のみ。未設定・不正値は拒否。
    pub purpose_id: PurposeId,
    pub data_classes: Vec<String>,
    pub source_scope: String,
    pub processors: Vec<String>,
    pub allowed_outputs: Vec<String>,
    pub explanation_version: String,
    pub retention_policy_ref: String,
}

impl From<CreateUsePolicyRequest> for NewUsePolicy {
    fn from(req: CreateUsePolicyRequest) -> Self {
        Self {
            purpose_id: req.purpose_id,
            data_classes: req.data_classes,
            source_scope: req.source_scope,
            processors: req.processors,
            allowed_outputs: req.allowed_outputs,
            explanation_version: req.explanation_version,
            retention_policy_ref: req.retention_policy_ref,
        }
    }
}

/// 保存部の失敗。
#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
pub enum StoreError {
    /// 対象の記録が無い。
    #[error("target record not found")]
    NotFound,
    /// 参照列（`*_ref`）または `scope`/`source_scope` の値が合成の参照形式でない
    /// （本文や人物情報など、参照以外の複製を入れさせない検証。どの列かは `column`）。
    #[error("column {column} is not a synthetic reference form")]
    InvalidReference {
        /// 検証に失敗した列の名前（ログ・デバッグ用。HTTP 応答には出さない）。
        column: &'static str,
    },
    /// 同じ `client_msg_id` の再投稿だが要求の内容が違う（04 §2 の 409 相当）。
    #[error("conflicting repost for the same client_msg_id")]
    Conflict,
    /// チャンネルと発言か、添付の保存先で確定できなかった（メモリにも反映していない）。
    #[error("chat persistence is unavailable")]
    Unavailable,
    /// reply-guard が人以外の発言を止めた。理由・パターン・本文をこの値に入れない
    /// （AI へ返すのは固定の汎用文だけ）。
    #[error("reply was blocked by reply guard")]
    ReplyGuardBlocked,
}

/// reply-guard のチャンネル設定を変えられない理由。
#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
pub enum ReplyGuardSettingsError {
    /// チャンネルが無いか、操作者が参加していない。
    #[error("channel not found")]
    ChannelNotFound,
    /// サーバー側のチャンネルメンバー記録で、人間のチャンネル管理者と確認できない。
    #[error("only the human channel administrator can change reply guard settings")]
    Forbidden,
}

/// 合成の参照列（`*_ref`）の形式: `ref:` の後に ASCII 小文字・数字・`-`・`_` だけが
/// 1 文字以上並び、全体（`ref:` を含む）が [`MAX_REF_BYTES`] バイト以内。
/// この形式は **合成データ用の仮の規則**（12 §3.2 は論理単位のみを定め、確定 DDL
/// ではない）。大文字・空白・記号・多バイト文字を含む値＝本文や人物情報のような
/// 自由文は、参照列への複製として **受け付けない**。
const REF_PREFIX: &str = "ref:";

/// 参照列・scope の長さの上限（バイト）。参照識別子には十分で、本文の複製には短い。
const MAX_REF_BYTES: usize = 64;

fn is_allowed_ref_char(b: u8) -> bool {
    b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-' || b == b'_'
}

/// 参照列（`*_ref`）の値が合成の参照形式か。
fn is_synthetic_ref(value: &str) -> bool {
    let Some(rest) = value.strip_prefix(REF_PREFIX) else {
        return false;
    };
    !rest.is_empty() && value.len() <= MAX_REF_BYTES && rest.bytes().all(is_allowed_ref_char)
}

/// scope / source_scope の値が合成の参照形式か（`ref:` 無しの識別子形式。
/// `ch-synthetic-02` 等、参照先の種別 + 識別子）。
fn is_synthetic_scope(value: &str) -> bool {
    !value.is_empty() && value.len() <= MAX_REF_BYTES && value.bytes().all(is_allowed_ref_char)
}

fn validate_ref(column: &'static str, value: &str) -> Result<(), StoreError> {
    if is_synthetic_ref(value) {
        Ok(())
    } else {
        Err(StoreError::InvalidReference { column })
    }
}

fn validate_opt_ref(column: &'static str, value: Option<&str>) -> Result<(), StoreError> {
    match value {
        Some(v) => validate_ref(column, v),
        None => Ok(()),
    }
}

fn validate_scope(column: &'static str, value: &str) -> Result<(), StoreError> {
    if is_synthetic_scope(value) {
        Ok(())
    } else {
        Err(StoreError::InvalidReference { column })
    }
}

/// 本文中の `@メンション` のトークン（`@` の直後の名前・ID 部分）を出現順に抜き出す。
/// トークンは Unicode の英数字（かな・漢字を含む）と `-`・`_` の連続で、
/// 空白・句読点・`@`・その他の記号で切れる。`@` の直後がトークン文字で
/// なければその `@` はメンションではない。日本語入力で打たれる全角の `＠` も `@` と同じに読む。
///
/// URL とメールアドレスを貼っただけでは宛先にしない。そのため、URL の中の `@` と、直前が
/// メールアドレスに使う文字の `@` は読まない。`youtube.com/@名前` や `https://example.com/資料/@名前`
/// のように [`url_len`] の範囲に入らない URL のために、[`UrlPath`] が続く間の `/` の直後の `@` も
/// 読まない。`@田中/@佐藤` のように並べた宛先は読む。日本語は前の語と空白で区切らないので、
/// かな・漢字の直後の `@` は読む。
///
/// 画面の印（`client/packages/core/src/message-content.ts`）と、入力欄の候補
/// （`client/packages/ui/src/features/conversation/mention.ts`）も、この規則に合わせる。
fn mention_tokens(body: &str) -> Vec<&str> {
    let mut tokens = Vec::new();
    let mut previous = None;
    let mut path = None;
    let mut rest = body;
    loop {
        // URL の続きでない間は、宛先・URL・ホスト名の後の `/` のどれかになりうる文字まで飛ばす。
        if path.is_none() {
            let skipped = rest.find(['@', '＠', '/', 'h', 'H']).unwrap_or(rest.len());
            previous = rest[..skipped].chars().next_back().or(previous);
            rest = &rest[skipped..];
        }
        let Some(c) = rest.chars().next() else { break };
        let url = url_len(rest);
        if url > 0 {
            previous = rest[..url].chars().next_back();
            path = Some(UrlPath::AfterUrl);
            rest = &rest[url..];
            continue;
        }
        let after = &rest[c.len_utf8()..];
        let is_at = matches!(c, '@' | '＠');
        let continues = match path {
            Some(UrlPath::AfterUrl) => is_url_char(c) || c.is_alphanumeric() || is_at,
            Some(UrlPath::AfterHost) => is_url_char(c) || is_at,
            None => false,
        };
        if !continues {
            path = None;
        }
        if path.is_none() && c == '/' && ends_with_host(&body[..body.len() - rest.len()]) {
            path = Some(UrlPath::AfterHost);
        }
        let in_address =
            previous.is_some_and(is_mail_local_char) || (path.is_some() && previous == Some('/'));
        if is_at && !in_address {
            let end = after
                .find(|c: char| !(c.is_alphanumeric() || c == '-' || c == '_'))
                .unwrap_or(after.len());
            if end > 0 {
                tokens.push(&after[..end]);
                path = None;
            }
        }
        previous = Some(c);
        rest = after;
    }
    tokens
}

/// URL の続きとみなす範囲。宛先を 1 つ読むか、URL に使わない文字（空白、括弧、全角の記号）が来ると終わる。
#[derive(Clone, Copy)]
enum UrlPath {
    /// [`url_len`] の範囲の後。日本語のパスが続きうる。
    AfterUrl,
    /// `youtube.com/` のように scheme の無いホスト名の後。`Next.js/React` のような語もここに入るので、
    /// 日本語が来たら終える。
    AfterHost,
}

/// `text` の先頭から始まる URL の長さ。URL で始まらなければ 0。範囲は ADR 0020「リンク」の
/// べた書きの URL に合わせ、URL に使える ASCII の文字が続くところまでにする。画面でリンクに
/// しない `http://` も、貼っただけで宛先にならないように数える。
///
/// `[資料](https://…)@ハル` の宛先を読めるように、対になる開きの無い閉じ括弧で終える。末尾の
/// 句読点は ADR と違って除かない。直後に `@` が続くと、URL の途中の文字と区別できないため。
/// ただし `**https://…**@ハル` の宛先を読めるように、`@` の直前の `*` と `~` は強調の閉じとみなして
/// 終える。
fn url_len(text: &str) -> usize {
    if !["https://", "http://"].iter().any(|scheme| {
        text.get(..scheme.len())
            .is_some_and(|head| head.eq_ignore_ascii_case(scheme))
    }) {
        return 0;
    }
    let (mut parens, mut brackets) = (0_usize, 0_usize);
    for (at, c) in text.char_indices() {
        let open = match c {
            '(' => {
                parens += 1;
                continue;
            }
            '[' => {
                brackets += 1;
                continue;
            }
            ')' => &mut parens,
            ']' => &mut brackets,
            '*' | '~' if text[at + 1..].starts_with('@') => return at,
            _ if is_url_char(c) => continue,
            _ => return at,
        };
        match open.checked_sub(1) {
            Some(left) => *open = left,
            None => return at,
        }
    }
    text.len()
}

fn is_url_char(c: char) -> bool {
    c.is_ascii_alphanumeric() || "-._~:/?#@!$&'*+,;=%".contains(c)
}

/// `text` がホスト名で終わるか。URL らしさの境界は
/// `at_names_in_urls_and_mail_addresses_are_not_mentions` の試験に合わせる。
fn ends_with_host(text: &str) -> bool {
    let without_port = text.trim_end_matches(|c: char| c.is_ascii_digit());
    let host = without_port.strip_suffix(':').unwrap_or(text);
    let name = host.trim_end_matches(|c: char| c.is_ascii_alphabetic());
    host.len() - name.len() >= 2
        && name
            .strip_suffix('.')
            .is_some_and(|name| name.ends_with(|c: char| c.is_alphanumeric()))
}

fn is_mail_local_char(c: char) -> bool {
    c.is_ascii_alphanumeric() || "._%+-".contains(c)
}

/// 合成データ用のメモリ内保存部。チャンネルと発言は、
/// [`attach_persistence`](Self::attach_persistence) で付けた保存先にも書き通す。
#[derive(Debug, Default)]
pub struct DataStore {
    workspaces: Vec<StoredWorkspace>,
    channels: Vec<Channel>,
    messages: MessageLog,
    explicit_memories: Vec<ExplicitMemory>,
    basis_records: Vec<BasisRecord>,
    use_policies: Vec<UsePolicy>,
    deletion_restrictions: Vec<DeletionRestriction>,
    registry: StorageRegistry,
    next_message: u64,
    next_memory: u64,
    next_basis: u64,
    next_restriction: u64,
    persistence: Option<Box<dyn ChatPersistence>>,
    attachments: Option<Arc<dyn AttachmentStorage>>,
    /// 途中からの履歴だけを読めるメンバーの、読める最初の `seq`。
    history_starts: HashMap<(ChannelId, MemberId), u64>,
    /// 前の書き込みが失敗し、保存先とメモリがずれているかもしれない。
    reload_before_write: bool,
    reply_guard_settings: HashMap<ChannelId, ReplyGuardSettingsState>,
    reply_guard_notifier: Option<SharedReplyGuardNotifier>,
    reply_guard_notices: NoticeLog,
    reply_guard_audit: AuditLog,
    reply_guard_audit_key: ReplyGuardAuditKey,
    reply_guard_rate_limiter: ReplyGuardRateLimiter,
}

impl DataStore {
    #[must_use]
    pub fn new() -> Self {
        // 各保存部が自分を登録簿に登録する（10 の所在一覧の種。API は未実装）。
        let mut registry = StorageRegistry::new();
        for name in [
            "workspaces",
            "channels",
            "messages",
            "explicit_memories",
            "communication_basis_records",
            "communication_use_policies",
            "deletion_restrictions",
        ] {
            registry.register(StorageLocation::memory(name));
        }
        Self {
            registry,
            ..Self::default()
        }
    }

    /// デモ用の最小 seed 入りの保存部を作る（Issue #326。すべてメモリ上の
    /// 合成データで、ディスクには書かない）。内容:
    ///
    /// - workspace（[`DEMO_WORKSPACE_ID`]）とチャンネル 1 つ（#案件B、
    ///   [`DEMO_CHANNEL_ID`]）。メンバー4人（田中・山本・佐藤・AI Bot ハル。
    ///   ハルは [`MemberKind::Bot`]）。
    /// - 過去の会話（台本の前提になる相談。`client_msg_id` はクライアント投稿に
    ///   だけ付くため無し）。投稿の時刻は `now` より前に、間を空けて置く。
    /// - LLM 利用の根拠の [`BasisStatus::Active`] な記録。本番には
    ///   Active な根拠を作る経路が無いため、デモで
    ///   [`is_purpose_enabled`](Self::is_purpose_enabled) を満たすためだけの
    ///   seed 専用データ（根拠の種類の当てはめは U03 未決のまま）。
    ///
    /// 根拠の目的 ID は [`Self::new_demo_seeded_with_basis`] が受け取る
    /// （コードに固定しない。Issue #330）。この関数はデモの既定である
    /// P06（BYOK。hatai 決定 2026-11-16）を使う。
    #[must_use]
    pub fn new_demo_seeded(now: TsMs) -> Self {
        Self::new_demo_seeded_with_basis(now, PurposeId::P06)
    }

    /// [`Self::new_demo_seeded`] の、LLM 利用の根拠として登録する目的 ID を
    /// 指定する形（Issue #330。設定で受けた根拠を seed に登録するために使う）。
    #[must_use]
    pub fn new_demo_seeded_with_basis(now: TsMs, llm_basis: PurposeId) -> Self {
        let mut store = Self::new();
        let workspace_id = WorkspaceId::from(DEMO_WORKSPACE_ID);
        store.ensure_workspace(&workspace_id, now);
        let channel_id = ChannelId::from(DEMO_CHANNEL_ID);
        let seeded = store.add_channel(Channel {
            workspace_id: workspace_id.clone(),
            channel_id: channel_id.clone(),
            name: "案件B".to_owned(),
            visibility: ChannelVisibility::Private,
            description: String::new(),
            members: vec![
                ChannelMember {
                    member_id: MemberId::from("m-tanaka"),
                    display_name: "田中".to_owned(),
                    member_kind: MemberKind::Human,
                },
                ChannelMember {
                    member_id: MemberId::from("m-yamamoto"),
                    display_name: "山本".to_owned(),
                    member_kind: MemberKind::Human,
                },
                ChannelMember {
                    member_id: MemberId::from("m-sato"),
                    display_name: "佐藤".to_owned(),
                    member_kind: MemberKind::Human,
                },
                ChannelMember {
                    member_id: MemberId::from(DEMO_HAL_MEMBER_ID),
                    display_name: "ハル".to_owned(),
                    member_kind: MemberKind::Bot,
                },
            ],
        });
        seeded.expect("保存先の無い保存部への追加は失敗しない");
        // 過去の会話（合成）。先頭は、投稿が `now` の何分前かを表す。
        let history = [
            (42, "m-tanaka", "案件B、顧客から納期延長の相談が来ています"),
            (
                40,
                "m-tanaka",
                "B社の受け入れテストの準備が遅れていて、今の納期では確認が終わらないそうです",
            ),
            (
                31,
                "m-sato",
                "開発は予定どおりです。納期を延ばす間も、テスト環境は残せます",
            ),
            (
                12,
                "m-yamamoto",
                "返事は今日のうちにしたいです。案が出たら私が決めます",
            ),
            (10, "m-tanaka", "了解です。ハルに案を出してもらいます"),
        ];
        for (minutes_ago, author, body) in history {
            let seeded = store.add_message(
                NewMessage {
                    workspace_id: workspace_id.clone(),
                    channel_id: channel_id.clone(),
                    author_id: MemberId::from(author),
                    member_kind: MemberKind::Human,
                    purpose_id: PurposeId::P01,
                    body: body.to_owned(),
                    thread_root: None,
                    client_msg_id: None,
                    attachments: vec![],
                },
                now.saturating_sub(minutes_ago * 60_000),
            );
            seeded.expect("保存先の無い保存部への追加は失敗しない");
        }
        // 指定された根拠の Active な記録（デモの is_purpose_enabled を満たす
        // seed 専用）。参照形式の検証は既存の作成経路を通し、status・発効だけ
        // ここで確定させる。
        let created = store
            .create_basis_record(
                &workspace_id,
                NewBasisRecord {
                    basis_type: BasisType::SyntheticConsent,
                    purpose_id: llm_basis,
                    scope: DEMO_CHANNEL_ID.to_owned(),
                    party_coverage_ref: "ref:demo-party-coverage".to_owned(),
                    grantor_ref: "ref:demo-grantor".to_owned(),
                    representative_authority_ref: None,
                    explanation_version: "expl-v1".to_owned(),
                    evidence_ref: "ref:demo-evidence".to_owned(),
                },
                now,
            )
            .expect("seed の参照列は合成の参照形式");
        let record = store
            .basis_records
            .iter_mut()
            .find(|r| r.basis_id == created.basis_id)
            .expect("さきほど作った記録");
        record.status = BasisStatus::Active;
        record.effective_at = Some(now);
        store
    }

    /// workspace を登録する（冪等。既にあれば何もしない）。時刻はサーバー付け。
    pub fn ensure_workspace(&mut self, workspace_id: &WorkspaceId, now: TsMs) -> StoredWorkspace {
        if let Some(w) = self
            .workspaces
            .iter()
            .find(|w| &w.workspace_id == workspace_id)
        {
            return w.clone();
        }
        let w = StoredWorkspace {
            workspace_id: workspace_id.clone(),
            created_at: now,
        };
        self.workspaces.push(w.clone());
        w
    }

    /// 登録済みの workspace 一覧。
    #[must_use]
    pub fn workspaces(&self) -> &[StoredWorkspace] {
        &self.workspaces
    }

    /// channel を保存部に加える。
    ///
    /// # Errors
    /// 保存先で確定できないとき [`StoreError::Unavailable`]。保存先があるのに
    /// workspace が未登録のとき [`StoreError::NotFound`]（どちらも追加しない）。
    pub fn add_channel(&mut self, channel: Channel) -> Result<(), StoreError> {
        self.reload_after_failure()?;
        let workspace_id = channel.workspace_id.clone();
        self.persist(&workspace_id, vec![channel.clone()], vec![])?;
        self.channels.push(channel);
        Ok(())
    }

    /// workspace の channel 一覧。
    #[must_use]
    pub fn channels(&self, workspace_id: &WorkspaceId) -> Vec<&Channel> {
        self.channels
            .iter()
            .filter(|c| &c.workspace_id == workspace_id)
            .collect()
    }

    /// channel を 1 件読む。`channel_id` で探す（この実装では channel_id は
    /// workspace をまたいで一意とみなす。重複登録があるときは先に登録されたもの）。
    #[must_use]
    pub fn channel(&self, channel_id: &ChannelId) -> Option<&Channel> {
        self.channels.iter().find(|c| &c.channel_id == channel_id)
    }

    /// channel のメッセージ一覧（保存順 = seq の昇順。`seq` はチャンネル内の発言順）。
    #[must_use]
    pub fn channel_messages(&self, channel_id: &ChannelId) -> Vec<&StoredMessage> {
        self.messages.in_channel(channel_id, |_| true).collect()
    }

    /// channel のメッセージのうち、`after_seq` より後で `before_seq` より前のもの
    /// （どちらも省ける。保存順 = seq の昇順）。
    pub fn channel_messages_between(
        &self,
        channel_id: &ChannelId,
        after_seq: Option<u64>,
        before_seq: Option<u64>,
    ) -> impl Iterator<Item = &StoredMessage> {
        self.messages.in_channel(channel_id, move |seq| {
            after_seq.is_none_or(|a| seq > a) && before_seq.is_none_or(|b| seq < b)
        })
    }

    /// reply-guard の通知先として使うチャンネル管理者。今の `ChannelMember` には
    /// 役割列が無いため、デモの縮約として members の先頭の人間を管理者とみなす。
    /// 役割の永続モデルが入ったら、この 1 か所をその役割へ差し替える。
    fn reply_guard_admin(&self, channel_id: &ChannelId) -> Option<&ChannelMember> {
        self.channels
            .iter()
            .find(|c| &c.channel_id == channel_id)?
            .members
            .iter()
            .find(|m| m.member_kind == MemberKind::Human)
    }

    fn reply_guard_settings_for(&self, channel_id: &ChannelId) -> ReplyGuardSettings {
        self.reply_guard_settings
            .get(channel_id)
            .map(|state| state.settings)
            .unwrap_or_default()
    }

    /// 操作者の ID と種別の組が、サーバー側の記録でチャンネル管理者と一致するか。
    fn require_reply_guard_admin(
        &self,
        channel_id: &ChannelId,
        actor: &MemberId,
        actor_kind: MemberKind,
    ) -> Result<(), ReplyGuardSettingsError> {
        if self.readable_channel(actor, channel_id).is_none() {
            return Err(ReplyGuardSettingsError::ChannelNotFound);
        }
        self.reply_guard_admin(channel_id)
            .filter(|m| m.member_id == *actor && actor_kind == m.member_kind)
            .map(|_| ())
            .ok_or(ReplyGuardSettingsError::Forbidden)
    }

    /// チャンネルの今の reply-guard 設定と、最後に設定した操作者。
    ///
    /// # Errors
    /// [`set_reply_guard_settings`](Self::set_reply_guard_settings) と同じ。
    pub fn reply_guard_settings_state(
        &self,
        channel_id: &ChannelId,
        actor: &MemberId,
        actor_kind: MemberKind,
    ) -> Result<ReplyGuardSettingsState, ReplyGuardSettingsError> {
        self.require_reply_guard_admin(channel_id, actor, actor_kind)?;
        Ok(self
            .reply_guard_settings
            .get(channel_id)
            .cloned()
            .unwrap_or_default())
    }

    /// チャンネルの reply-guard 設定を変える。操作者の ID と種別の組は、
    /// サーバー側のチャンネルメンバー記録と一致するときだけ使う。
    ///
    /// 設定はメモリだけに置く。再起動すると緩和は消え、厳しい既定へ戻る。
    ///
    /// # Errors
    /// チャンネルが無い、操作者が参加していない、人間でない、または管理者でないとき
    /// [`ReplyGuardSettingsError`]。
    pub fn set_reply_guard_settings(
        &mut self,
        channel_id: &ChannelId,
        actor: &MemberId,
        actor_kind: MemberKind,
        settings: ReplyGuardSettings,
    ) -> Result<ReplyGuardSettings, ReplyGuardSettingsError> {
        self.require_reply_guard_admin(channel_id, actor, actor_kind)?;
        self.reply_guard_settings.insert(
            channel_id.clone(),
            ReplyGuardSettingsState {
                settings,
                last_changed_by: Some(actor.clone()),
            },
        );
        Ok(settings)
    }

    /// 通知の送り先を差し替える。差し替えたあとはメモリ内の記録へは残さず、
    /// 差し替え先だけに渡す。
    pub fn set_reply_guard_notifier(&mut self, notifier: SharedReplyGuardNotifier) {
        self.reply_guard_notifier = Some(notifier);
    }

    /// 既定のメモリ内通知記録（差し替え前の通知だけ）。上限は
    /// [`retention`](crate::reply_guard_pipeline::retention)。
    #[must_use]
    pub fn reply_guard_notices(&self) -> &VecDeque<ReplyGuardNotice> {
        &self.reply_guard_notices.entries
    }

    /// 上限のために捨てた通知の件数。0 でなければ、記録は先頭が欠けている。
    #[must_use]
    pub fn reply_guard_notices_dropped(&self) -> u64 {
        self.reply_guard_notices.dropped
    }

    /// 監査ログ（追記だけ。更新・削除する公開経路は作らない）。上限は
    /// [`retention`](crate::reply_guard_pipeline::retention)。
    #[must_use]
    pub fn reply_guard_audit_entries(&self) -> &VecDeque<ReplyGuardAuditEntry> {
        &self.reply_guard_audit.entries
    }

    /// 上限のために捨てた監査の件数。0 でなければ、監査は先頭が欠けている。
    #[must_use]
    pub fn reply_guard_audit_dropped(&self) -> u64 {
        self.reply_guard_audit.dropped
    }

    /// 監査 hash の鍵を差し替える。HTTP サーバーは起動時にランダムな鍵を注入する。
    pub fn set_reply_guard_audit_key(&mut self, key: ReplyGuardAuditKey) {
        self.reply_guard_audit_key = key;
    }

    fn bot_reply_block_reason(
        &mut self,
        input: &NewMessage,
        now: TsMs,
    ) -> Option<ReplyGuardReason> {
        if input.member_kind == MemberKind::Human {
            return None;
        }
        if !self.reply_guard_rate_limiter.allow_attempt(input, now) {
            let pattern = ReplyGuardPattern::RateLimit;
            return Some(ReplyGuardReason {
                class: pattern.class(),
                pattern,
                match_at: 0,
            });
        }
        self.content_block_reason(&input.channel_id, &input.body)
    }

    fn content_block_reason(&self, channel_id: &ChannelId, body: &str) -> Option<ReplyGuardReason> {
        let settings = self.reply_guard_settings_for(channel_id);
        match check_reply_body(body, &settings) {
            ReplyGuardVerdict::Allow => None,
            ReplyGuardVerdict::Block(reason) => Some(reason),
        }
    }

    /// 保存以外の場所へ出す前に、生成した Bot 本文を検査する（連続投稿の計数は
    /// 実際の投稿時に 1 回だけ）。止めたときは通知と監査を残す。
    ///
    /// # Errors
    /// 検査で止めたとき [`StoreError::ReplyGuardBlocked`]。
    pub fn check_bot_body(&mut self, channel_id: &ChannelId, body: &str) -> Result<(), StoreError> {
        if let Some(reason) = self.content_block_reason(channel_id, body) {
            self.record_reply_guard_block(channel_id, body, reason);
            return Err(StoreError::ReplyGuardBlocked);
        }
        Ok(())
    }

    fn record_reply_guard_block(
        &mut self,
        channel_id: &ChannelId,
        body: &str,
        reason: ReplyGuardReason,
    ) {
        self.reply_guard_audit.push(ReplyGuardAuditEntry {
            reason_code: reason.pattern.code(),
            body_hash: keyed_body_hash(&self.reply_guard_audit_key, body),
        });
        let Some(recipient) = self.reply_guard_admin(channel_id) else {
            return;
        };
        let notice = ReplyGuardNotice {
            recipient: recipient.member_id.clone(),
            class: reason.class,
            pattern: reason.pattern,
            match_at: reason.match_at,
            body: body.to_owned(),
        };
        if let Some(notifier) = &self.reply_guard_notifier {
            notifier.notify(&notice);
        } else {
            self.reply_guard_notices.push(notice);
        }
    }

    /// メッセージを 1 件保存する。ID・seq・時刻はサーバー付け。
    /// 冪等の確認はしない（seed など内部の追加に使う。投稿経路は
    /// [`post_message`](Self::post_message)）。
    ///
    /// # Errors
    /// 保存先で確定できないとき [`StoreError::Unavailable`]。保存先があるのに
    /// workspace が未登録のとき [`StoreError::NotFound`]（どちらも追加しない）。
    /// 添付については [`AttachmentStorage::publish`] の失敗も返す（同じく追加しない）。
    pub fn add_message(
        &mut self,
        input: NewMessage,
        now: TsMs,
    ) -> Result<StoredMessage, StoreError> {
        self.reload_after_failure()?;
        if let Some(reason) = self.bot_reply_block_reason(&input, now) {
            self.record_reply_guard_block(&input.channel_id, &input.body, reason);
            return Err(StoreError::ReplyGuardBlocked);
        }
        let number = self.next_message + 1;
        let seq = self
            .messages
            .in_channel(&input.channel_id, |_| true)
            .rfind(|m| m.workspace_id == input.workspace_id)
            .map_or(1, |last| last.seq + 1);
        let mut message = StoredMessage {
            message_id: MessageId(format!("msg-{number:08}")),
            workspace_id: input.workspace_id,
            channel_id: input.channel_id,
            seq,
            author_id: input.author_id,
            member_kind: input.member_kind,
            purpose_id: input.purpose_id,
            body: input.body,
            thread_root: input.thread_root,
            client_msg_id: input.client_msg_id,
            attachments: vec![],
            created_at: now,
        };
        message.attachments = self.publish_attachments(&message, &input.attachments)?;
        self.persist(&message.workspace_id, vec![], vec![message.clone()])
            .inspect_err(|_| self.retract_attachments(&message))?;
        self.next_message = number;
        self.messages.push(message.clone());
        Ok(message)
    }

    /// `author_id` が、この `client_msg_id` ですでに投稿しているか。
    #[must_use]
    pub fn is_sent(
        &self,
        workspace_id: &WorkspaceId,
        author_id: &MemberId,
        client_msg_id: &ClientMsgId,
    ) -> bool {
        let sent = self
            .messages
            .sent_as(workspace_id, author_id, client_msg_id);
        sent.is_some()
    }

    /// メッセージの投稿（冪等）。`client_msg_id` を持つ投稿は
    /// （workspace × author × `client_msg_id`、04 §2 の unique）をキーに
    /// 既存のメッセージを探し、要求の内容（チャンネル・目的・本文・スレッド・添付）が
    /// すべて同じなら既存のメッセージをそのまま返す（二重に記録しない）。
    /// 内容が違う再投稿は [`StoreError::Conflict`] を返して記録しない。
    /// `client_msg_id` が無い投稿は常に新規保存（[`add_message`](Self::add_message)
    /// と同じ）。
    ///
    /// # Errors
    /// 同じ `client_msg_id` で要求の内容が違うとき [`StoreError::Conflict`]。
    /// 保存先に関する失敗は [`add_message`](Self::add_message) と同じ。
    pub fn post_message(
        &mut self,
        input: NewMessage,
        now: TsMs,
    ) -> Result<StoredMessage, StoreError> {
        self.reload_after_failure()?;
        if let Some(client_msg_id) = &input.client_msg_id
            && let Some(existing) =
                self.messages
                    .sent_as(&input.workspace_id, &input.author_id, client_msg_id)
        {
            let same_request = existing.channel_id == input.channel_id
                && existing.member_kind == input.member_kind
                && existing.purpose_id == input.purpose_id
                && existing.body == input.body
                && existing.thread_root == input.thread_root
                && self.same_attachments(existing, &input.attachments)?;
            return if same_request {
                Ok(existing.clone())
            } else {
                Err(StoreError::Conflict)
            };
        }
        self.add_message(input, now)
    }

    /// workspace の発言 1 件。全発言は読まない。
    #[must_use]
    pub fn message(
        &self,
        workspace_id: &WorkspaceId,
        message_id: &MessageId,
    ) -> Option<&StoredMessage> {
        self.messages.get(workspace_id, message_id)
    }

    /// workspace のメッセージ一覧。
    #[must_use]
    pub fn messages(&self, workspace_id: &WorkspaceId) -> Vec<&StoredMessage> {
        self.messages
            .iter()
            .filter(|m| &m.workspace_id == workspace_id)
            .collect()
    }

    /// 本文中の `@メンション` を検出し、チャンネルのメンバーに解決する。
    /// `@` の直後のトークン（英数字・`-`・`_`・英数字以外の文字、かな・漢字等の
    /// 連続）が、メンバーの `member_id` か `display_name` に **完全一致** した
    /// ときだけメンションとみなす（`@ハルカ` は `@ハル` とは別トークンのため
    /// 検出しない）。見つかったメンバー ID を本文の出現順で返す（重複は除く）。
    /// チャンネルが無ければ空。
    #[must_use]
    pub fn mentioned_members(
        &self,
        workspace_id: &WorkspaceId,
        channel_id: &ChannelId,
        body: &str,
    ) -> Vec<MemberId> {
        let Some(channel) = self
            .channels
            .iter()
            .find(|c| &c.workspace_id == workspace_id && &c.channel_id == channel_id)
        else {
            return Vec::new();
        };
        let mut found: Vec<MemberId> = Vec::new();
        for token in mention_tokens(body) {
            if let Some(member) = channel
                .members
                .iter()
                .find(|m| m.member_id.as_str() == token || m.display_name == token)
                && !found.contains(&member.member_id)
            {
                found.push(member.member_id.clone());
            }
        }
        found
    }

    /// 明示メモリを 1 件保存する。ID・時刻はサーバー付け。
    pub fn add_explicit_memory(&mut self, input: NewExplicitMemory, now: TsMs) -> ExplicitMemory {
        self.next_memory += 1;
        let memory = ExplicitMemory {
            memory_id: MemoryId(format!("mem-{:08}", self.next_memory)),
            workspace_id: input.workspace_id,
            purpose_id: input.purpose_id,
            content: input.content,
            source_ref: input.source_ref,
            created_at: now,
        };
        self.explicit_memories.push(memory.clone());
        memory
    }

    /// workspace の明示メモリ一覧。
    #[must_use]
    pub fn explicit_memories(&self, workspace_id: &WorkspaceId) -> Vec<&ExplicitMemory> {
        self.explicit_memories
            .iter()
            .filter(|m| &m.workspace_id == workspace_id)
            .collect()
    }

    /// 根拠記録を 1 件作る。ID・版・時刻・status（`pending`）・epoch はサーバー付け
    /// （要求からは指定できない）。作成直後は未確定（[`BasisStatus::Pending`]）で、
    /// 同意根拠として使える状態にはしない。`scope` と参照列（`*_ref`）は保存前に
    /// 合成の参照形式の検証を通り、形式に合わない値（本文や人物情報の自由文)は
    /// [`StoreError::InvalidReference`] として保存しない（参照列は参照だけにする）。
    ///
    /// # Errors
    /// `scope` または参照列が合成の参照形式でないとき
    /// [`StoreError::InvalidReference`]。
    pub fn create_basis_record(
        &mut self,
        workspace_id: &WorkspaceId,
        input: NewBasisRecord,
        now: TsMs,
    ) -> Result<BasisRecord, StoreError> {
        input.validate()?;
        self.next_basis += 1;
        let record = BasisRecord {
            workspace_id: workspace_id.clone(),
            basis_id: BasisId(format!("bas-{:08}", self.next_basis)),
            basis_version: 1,
            basis_type: input.basis_type,
            purpose_id: input.purpose_id,
            scope: input.scope,
            party_coverage_ref: input.party_coverage_ref,
            grantor_ref: input.grantor_ref,
            representative_authority_ref: input.representative_authority_ref,
            explanation_version: input.explanation_version,
            evidence_ref: input.evidence_ref,
            collected_at: now,
            effective_at: None,
            expires_at: None,
            withdrawn_at: None,
            withdrawal_method_ref: None,
            status: BasisStatus::Pending,
            epoch: 1,
        };
        self.basis_records.push(record.clone());
        Ok(record)
    }

    /// workspace の根拠記録一覧。
    #[must_use]
    pub fn basis_records(&self, workspace_id: &WorkspaceId) -> Vec<&BasisRecord> {
        self.basis_records
            .iter()
            .filter(|r| &r.workspace_id == workspace_id)
            .collect()
    }

    /// 根拠記録を 1 件読む。
    #[must_use]
    pub fn basis_record(
        &self,
        workspace_id: &WorkspaceId,
        basis_id: &BasisId,
    ) -> Option<&BasisRecord> {
        self.basis_records
            .iter()
            .find(|r| &r.workspace_id == workspace_id && &r.basis_id == basis_id)
    }

    /// 撤回する（取得と同じ 1 操作）。対象の `epoch` を 1 進め、`withdrawn_at`（サーバー
    /// 付け）と status を更新する。撤回後の読取・検索・AI 入力の拒否そのものは
    /// QA-GDPR-03 の範囲（ここでは実装しない）。撤回済みの記録の再撤回も受け付ける
    /// （epoch をさらに進める。取得より難しい別手順にはしない）。`withdrawal_method_ref`
    /// は合成の参照形式だけを受け付ける（形式に合わない値は保存しない）。
    ///
    /// # Errors
    /// 対象の記録が見つからないとき [`StoreError::NotFound`]。
    /// `withdrawal_method_ref` が合成の参照形式でないとき
    /// [`StoreError::InvalidReference`]（この場合状態を変えない）。
    pub fn withdraw_basis_record(
        &mut self,
        workspace_id: &WorkspaceId,
        basis_id: &BasisId,
        withdrawal_method_ref: Option<String>,
        now: TsMs,
    ) -> Result<BasisRecord, StoreError> {
        validate_opt_ref("withdrawal_method_ref", withdrawal_method_ref.as_deref())?;
        let Some(record) = self
            .basis_records
            .iter_mut()
            .find(|r| &r.workspace_id == workspace_id && &r.basis_id == basis_id)
        else {
            return Err(StoreError::NotFound);
        };
        record.epoch += 1;
        record.withdrawn_at = Some(now);
        if withdrawal_method_ref.is_some() {
            record.withdrawal_method_ref = withdrawal_method_ref;
        }
        record.status = BasisStatus::Withdrawn;
        Ok(record.clone())
    }

    /// 利用方針を 1 件作る（version はサーバー付け。同じ workspace × purpose で
    /// 1 から振る）。変更前の版は証拠参照として削除せず残す。`source_scope` と
    /// `retention_policy_ref` は保存前に合成の参照形式の検証を通り、形式に合わない
    /// 値は [`StoreError::InvalidReference`] として保存しない。
    ///
    /// # Errors
    /// `source_scope` または `retention_policy_ref` が合成の参照形式でないとき
    /// [`StoreError::InvalidReference`]。
    pub fn create_use_policy(
        &mut self,
        workspace_id: &WorkspaceId,
        input: NewUsePolicy,
        now: TsMs,
    ) -> Result<UsePolicy, StoreError> {
        input.validate()?;
        let version = u64::try_from(
            self.use_policies
                .iter()
                .filter(|p| &p.workspace_id == workspace_id && p.purpose_id == input.purpose_id)
                .count(),
        )
        .unwrap_or(u64::MAX)
            + 1;
        let policy = UsePolicy {
            workspace_id: workspace_id.clone(),
            purpose_id: input.purpose_id,
            version,
            data_classes: input.data_classes,
            source_scope: input.source_scope,
            processors: input.processors,
            allowed_outputs: input.allowed_outputs,
            explanation_version: input.explanation_version,
            retention_policy_ref: input.retention_policy_ref,
            created_at: now,
        };
        self.use_policies.push(policy.clone());
        Ok(policy)
    }

    /// workspace の利用方針一覧（変更前の版を含む）。
    #[must_use]
    pub fn use_policies(&self, workspace_id: &WorkspaceId) -> Vec<&UsePolicy> {
        self.use_policies
            .iter()
            .filter(|p| &p.workspace_id == workspace_id)
            .collect()
    }

    /// 削除・制限記録を 1 件残す（削除の処理そのものは 05 の範囲で実装しない）。
    pub fn record_deletion_restriction(
        &mut self,
        workspace_id: &WorkspaceId,
        input: NewDeletionRestriction,
        now: TsMs,
    ) -> DeletionRestriction {
        self.next_restriction += 1;
        let record = DeletionRestriction {
            workspace_id: workspace_id.clone(),
            record_id: DeletionRestrictionId(format!("del-{:08}", self.next_restriction)),
            target_ref: input.target_ref,
            kind: input.kind,
            state: HaltState::Received,
            preservation_ref: input.preservation_ref,
            outcome: input.outcome,
            effective_seq: self.next_restriction,
            created_at: now,
        };
        self.deletion_restrictions.push(record.clone());
        record
    }

    /// workspace の削除・制限記録一覧。
    #[must_use]
    pub fn deletion_restrictions(&self, workspace_id: &WorkspaceId) -> Vec<&DeletionRestriction> {
        self.deletion_restrictions
            .iter()
            .filter(|r| &r.workspace_id == workspace_id)
            .collect()
    }

    /// 目的の機能が有効か（12 §3.3: 根拠未確定の機能は無効）。
    /// 有効（Active）で期間内の根拠記録があるときだけ `true`。**この実装には
    /// Active な根拠記録を作る経路が無い** ため、同意を使う機能（P03/P04/P06）は
    /// 常にオフ（初期オフ）。`pending`・撤回済み・期限切れは根拠にしない。
    #[must_use]
    pub fn is_purpose_enabled(
        &self,
        workspace_id: &WorkspaceId,
        purpose: PurposeId,
        now: TsMs,
    ) -> bool {
        self.basis_records
            .iter()
            .any(|r| &r.workspace_id == workspace_id && r.is_valid_consent_basis_at(purpose, now))
    }

    /// 外の保存部（07 のログ出力先など）を登録簿に登録する。
    pub fn register_location(&mut self, location: StorageLocation) {
        self.registry.register(location);
    }

    /// 登録済みの保存先一覧（10 の所在一覧 API は未実装）。
    #[must_use]
    pub fn registered_locations(&self) -> &[StorageLocation] {
        self.registry.locations()
    }
}

impl BasisRecord {
    /// 同意根拠として使えるか（12 §3.2: status・期間・目的で判定する）。
    /// `pending`・撤回済み・期限切れ・未発効は `false`。
    #[must_use]
    pub fn is_valid_consent_basis_at(&self, purpose: PurposeId, now: TsMs) -> bool {
        self.purpose_id == purpose
            && self.status == BasisStatus::Active
            && self.effective_at.is_some_and(|t| t <= now)
            && self.expires_at.is_none_or(|t| now < t)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    /// 本文・コメント用の合成 canary（07 の検証と同じ値。実在の値ではない）。
    const CANARY_BODY: &str = "PELWAY-CANARY-BODY-7Q2M9X";
    /// `client_msg_id` 用の合成 canary（UUIDv4 の形の合成値）。
    const CANARY_MSG_ID: &str = "3f6c2a9e-8b1d-4c7a-9e2f-5a1b7c3d9e04";

    fn ws() -> WorkspaceId {
        WorkspaceId::from("ws-synthetic-gdpr02")
    }

    fn new_basis(purpose: PurposeId) -> NewBasisRecord {
        NewBasisRecord {
            basis_type: BasisType::SyntheticConsent,
            purpose_id: purpose,
            scope: "ch-synthetic-02".to_owned(),
            party_coverage_ref: "ref:party-coverage-1".to_owned(),
            grantor_ref: "ref:grantor-1".to_owned(),
            representative_authority_ref: None,
            explanation_version: "expl-v1".to_owned(),
            evidence_ref: "ref:evidence-1".to_owned(),
        }
    }

    fn new_policy(explanation: &str) -> NewUsePolicy {
        NewUsePolicy {
            purpose_id: PurposeId::P04,
            data_classes: vec!["message-body".to_owned()],
            source_scope: "ch-synthetic-02".to_owned(),
            processors: vec!["processor-synthetic-1".to_owned()],
            allowed_outputs: vec!["summary".to_owned()],
            explanation_version: explanation.to_owned(),
            retention_policy_ref: "ref:retention-1".to_owned(),
        }
    }

    fn new_message(body: String) -> NewMessage {
        NewMessage {
            workspace_id: ws(),
            channel_id: ChannelId::from("ch-synthetic-02"),
            author_id: MemberId::from("m-human-gdpr02"),
            member_kind: MemberKind::Human,
            purpose_id: PurposeId::P01,
            body,
            thread_root: None,
            client_msg_id: None,
            attachments: vec![],
        }
    }

    // テスト1: 合成 workspace で、目的 P01〜P08 それぞれに根拠レコードが作れて読める。
    #[test]
    fn basis_records_are_created_and_read_for_all_purposes() {
        let mut store = DataStore::new();
        for (i, purpose) in PurposeId::ALL.iter().enumerate() {
            let rec = store
                .create_basis_record(&ws(), new_basis(*purpose), 1000 + i as TsMs)
                .expect("正当な参照形式で作成できる");
            assert_eq!(rec.purpose_id, *purpose);
            assert_eq!(rec.basis_id.as_str(), format!("bas-{:08}", i + 1));
            assert_eq!(rec.status, BasisStatus::Pending, "作成直後は未確定");
        }
        let all = store.basis_records(&ws());
        assert_eq!(all.len(), 8, "8 目的ぶん保存されている: {:?}", all);
        for purpose in PurposeId::ALL {
            assert!(
                all.iter().any(|r| r.purpose_id == purpose),
                "{purpose:?} が読めない"
            );
        }
        // 1 件読み
        let one = store.basis_record(&ws(), &BasisId::from("bas-00000001"));
        assert!(one.is_some());
    }

    // テスト2: 本文 canary をメッセージ・明示メモリに入れても、根拠レコードと
    // 利用方針の直列化に出ない。陽性対照（canary を含む文字列は同じ検査で見つかる）も書く。
    #[test]
    fn basis_and_policy_serialization_avoid_message_and_memory_content() {
        let mut store = DataStore::new();
        store.ensure_workspace(&ws(), 1);
        store
            .add_channel(Channel {
                workspace_id: ws(),
                channel_id: ChannelId::from("ch-synthetic-02"),
                name: "合成チャンネル".to_owned(),
                visibility: ChannelVisibility::Private,
                description: String::new(),
                members: Vec::new(),
            })
            .expect("保存できる");
        store
            .add_message(new_message(format!("合成本文 {CANARY_BODY}")), 10)
            .expect("保存できる");
        store.add_explicit_memory(
            NewExplicitMemory {
                workspace_id: ws(),
                purpose_id: PurposeId::P04,
                content: format!("合成メモリ {CANARY_BODY}"),
                source_ref: "ref:msg-00000001".to_owned(),
            },
            20,
        );

        let rec = store
            .create_basis_record(&ws(), new_basis(PurposeId::P03), 30)
            .expect("create basis");
        let pol = store
            .create_use_policy(&ws(), new_policy("expl-v1"), 40)
            .expect("create policy");

        let rec_json = serde_json::to_string(&rec).expect("basis record serializes");
        let pol_json = serde_json::to_string(&pol).expect("use policy serializes");
        assert!(
            !rec_json.contains(CANARY_BODY),
            "根拠レコードの直列化に本文 canary がある: {rec_json}"
        );
        assert!(
            !pol_json.contains(CANARY_BODY),
            "利用方針の直列化に本文 canary がある: {pol_json}"
        );

        // 保存部のメッセージ・明示メモリ自体は本文を持つ（これ自体は正しい）。
        // `client_msg_id` は投稿に付いてきたときだけ保存する（Issue #326）。
        // ここのメッセージは `client_msg_id` 無しなので、直列化にキーも値も出ない。
        let msg_json = serde_json::to_string(&store.messages(&ws())[0]).expect("msg");
        let mem_json = serde_json::to_string(&store.explicit_memories(&ws())[0]).expect("memory");
        assert!(msg_json.contains(CANARY_BODY));
        assert!(mem_json.contains(CANARY_BODY));
        for text in [&msg_json, &mem_json] {
            assert!(!text.contains("client_msg_id"), "{text}");
            assert!(!text.contains(CANARY_MSG_ID), "{text}");
        }

        // 陽性対照: canary を含む文字列は同じ検査（contains）で見つかる。
        let positive = format!("x {CANARY_BODY} y {CANARY_MSG_ID} z");
        assert_eq!(positive.matches(CANARY_BODY).count(), 1);
        assert_eq!(positive.matches(CANARY_MSG_ID).count(), 1);
        // canary の部分一致では拾わない（canary 全体が無いことの検査であること）。
        assert!(!"PELWAY-CANARY-BODY-7Q2M9".contains(CANARY_BODY));
    }

    // テスト3: 偽の時刻・ID を送っても、保存された正本はサーバーの値になる
    // （contract 側: 入力型に ID・時刻の欄が無く、サーバーが付けた値だけが入る）。
    #[test]
    fn server_assigns_ids_timestamps_and_epoch_at_creation() {
        let mut store = DataStore::new();
        let rec = store
            .create_basis_record(&ws(), new_basis(PurposeId::P06), 12_345)
            .expect("create basis");
        assert_eq!(rec.basis_id.as_str(), "bas-00000001", "ID はサーバー採番");
        assert_eq!(rec.basis_version, 1, "版はサーバー採番");
        assert_eq!(rec.epoch, 1, "epoch はサーバー採番");
        assert_eq!(rec.collected_at, 12_345, "時刻はサーバー渡しの値");
        assert_eq!(rec.effective_at, None, "未確定のうちは発効無し");
        assert_eq!(rec.withdrawn_at, None);
        assert_eq!(rec.status, BasisStatus::Pending);
        // 2 件目は別のサーバー ID。
        let rec2 = store
            .create_basis_record(&ws(), new_basis(PurposeId::P06), 12_500)
            .expect("create basis 2");
        assert_eq!(rec2.basis_id.as_str(), "bas-00000002");
    }

    // テスト5: 同意を使う機能が初期オフであること（根拠なし、または未確定の
    // 根拠だけでは有効にならない）。
    #[test]
    fn consent_using_purposes_stay_disabled_without_valid_basis() {
        let mut store = DataStore::new();
        for purpose in [PurposeId::P03, PurposeId::P04, PurposeId::P06] {
            assert!(
                !store.is_purpose_enabled(&ws(), purpose, 100),
                "{purpose:?} が根拠なしで有効になっている"
            );
        }
        // 未確定（pending）の根拠記録を作っても有効にしない。
        for purpose in [PurposeId::P03, PurposeId::P04, PurposeId::P06] {
            store
                .create_basis_record(&ws(), new_basis(purpose), 100)
                .expect("create basis");
        }
        for purpose in PurposeId::ALL {
            assert!(
                !store.is_purpose_enabled(&ws(), purpose, 200),
                "{purpose:?} が未確定根拠で有効になっている"
            );
        }
        // 撤回済みでも有効にしない（テスト6 と同じ操作）。
        let rec = store.basis_records(&ws())[0].clone();
        store
            .withdraw_basis_record(&ws(), &rec.basis_id, None, 300)
            .expect("withdraw");
        assert!(!store.is_purpose_enabled(&ws(), rec.purpose_id, 400));
    }

    // テスト6: 撤回が取得と同じ1操作で受け付けられ、epoch が進むこと。
    #[test]
    fn withdrawal_updates_epoch_status_and_time_in_one_call() {
        let mut store = DataStore::new();
        let rec = store
            .create_basis_record(&ws(), new_basis(PurposeId::P03), 1000)
            .expect("create basis");
        assert_eq!(rec.epoch, 1);
        assert_eq!(rec.status, BasisStatus::Pending);

        let withdrawn = store
            .withdraw_basis_record(
                &ws(),
                &rec.basis_id,
                Some("ref:withdraw-method-1".to_owned()),
                2000,
            )
            .expect("撤回は1操作で受け付ける");
        assert_eq!(withdrawn.epoch, 2, "撤回で epoch が進む");
        assert_eq!(withdrawn.status, BasisStatus::Withdrawn);
        assert_eq!(withdrawn.withdrawn_at, Some(2000), "撤回時刻はサーバー付け");
        assert_eq!(
            withdrawn.withdrawal_method_ref.as_deref(),
            Some("ref:withdraw-method-1")
        );

        // 保存部の中の記録も同じ状態（読み直しで確認）。
        let again = store.basis_record(&ws(), &rec.basis_id).expect("record");
        assert_eq!(again.epoch, 2);
        assert_eq!(again.status, BasisStatus::Withdrawn);

        // 対象が無ければエラー（状態を変えない）。
        assert_eq!(
            store.withdraw_basis_record(&ws(), &BasisId::from("bas-99999999"), None, 3000),
            Err(StoreError::NotFound)
        );
    }

    // テスト7: purpose_id の未設定・不正値の書き込みが拒否されること。
    #[test]
    fn purpose_id_invalid_or_missing_values_are_rejected_at_deserialization() {
        let valid = json!({
            "actor": "m-human-gdpr02",
            "basis_type": "synthetic_consent",
            "purpose_id": "p03",
            "scope": "ch-synthetic-02",
            "party_coverage_ref": "ref:1",
            "grantor_ref": "ref:2",
            "explanation_version": "expl-v1",
            "evidence_ref": "ref:3",
        });
        assert!(
            serde_json::from_value::<CreateBasisRecordRequest>(valid.clone()).is_ok(),
            "前提: p01〜p08 は受理"
        );
        // 不正値（P08 以外・大文字・空・別形式）。
        for bad in ["p09", "p0", "p1", "P03", "purpose-3", "", "x13"] {
            let mut v = valid.clone();
            v["purpose_id"] = json!(bad);
            assert!(
                serde_json::from_value::<CreateBasisRecordRequest>(v).is_err(),
                "根拠記録: {bad:?} が受理されている"
            );
        }
        // 未設定（項目ごと無い）。
        let mut missing = valid.clone();
        missing
            .as_object_mut()
            .expect("object")
            .remove("purpose_id");
        assert!(
            serde_json::from_value::<CreateBasisRecordRequest>(missing).is_err(),
            "根拠記録: purpose_id 未設定が受理されている"
        );

        // 利用方針も同じ検査。
        let policy = json!({
            "actor": "m-human-gdpr02",
            "purpose_id": "p04",
            "data_classes": ["message-body"],
            "source_scope": "ch-synthetic-02",
            "processors": ["processor-synthetic-1"],
            "allowed_outputs": ["summary"],
            "explanation_version": "expl-v1",
            "retention_policy_ref": "ref:retention-1",
        });
        assert!(serde_json::from_value::<CreateUsePolicyRequest>(policy.clone()).is_ok());
        let mut bad_policy = policy.clone();
        bad_policy["purpose_id"] = json!("p99");
        assert!(serde_json::from_value::<CreateUsePolicyRequest>(bad_policy).is_err());
        let mut missing_policy = policy;
        missing_policy
            .as_object_mut()
            .expect("object")
            .remove("purpose_id");
        assert!(serde_json::from_value::<CreateUsePolicyRequest>(missing_policy).is_err());

        // 保存部の内部 API（NewMessage 等）は purpose_id が必須（非 Option）のため、
        // 「未設定・不正値」は型レベルで不可能（値を作れない）。上の直列化検査と
        // 併せて、未設定・不正値の書き込み経路は無い。
    }

    // 利用方針の変更前の版は証拠として残る。
    #[test]
    fn use_policy_keeps_previous_versions() {
        let mut store = DataStore::new();
        let p1 = store
            .create_use_policy(&ws(), new_policy("expl-v1"), 10)
            .expect("create policy");
        assert_eq!(p1.version, 1);
        let p2 = store
            .create_use_policy(&ws(), new_policy("expl-v2"), 20)
            .expect("create policy 2");
        assert_eq!(p2.version, 2, "版はサーバーが進める");
        let all = store.use_policies(&ws());
        assert_eq!(all.len(), 2, "変更前の版も残る");
        assert!(all.iter().any(|p| p.explanation_version == "expl-v1"));
    }

    // 削除・制限記録は取消P・根拠失効・削除の利用停止を別の状態として持てる。
    #[test]
    fn deletion_restrictions_hold_kind_and_state_separately() {
        let mut store = DataStore::new();
        let r = store.record_deletion_restriction(
            &ws(),
            NewDeletionRestriction {
                target_ref: "ch:ch-synthetic-02".to_owned(),
                kind: HaltKind::DeletionSuspension,
                preservation_ref: None,
                outcome: "accepted".to_owned(),
            },
            10,
        );
        assert_eq!(r.kind, HaltKind::DeletionSuspension);
        assert_eq!(r.state, HaltState::Received, "受付と実効停止は別の状態");
        assert_eq!(r.effective_seq, 1);
        // 3 種類は別の値として区別できる（03 の 9 状態には足していない）。
        assert_ne!(HaltKind::OperationCancellation, HaltKind::BasisInvalidation);
        assert_ne!(HaltKind::BasisInvalidation, HaltKind::DeletionSuspension);
        assert_eq!(store.deletion_restrictions(&ws()).len(), 1);
    }

    // テスト8(contract 側): 参照列・scope は合成の参照形式だけを受け付ける。
    // 本文 canary(単体・混在)や自由文・空・長すぎは InvalidReference として保存しない。
    #[test]
    fn reference_columns_accept_only_synthetic_reference_forms() {
        let mut store = DataStore::new();
        // scope の不正値: canary 単体・canary 混在・空・大文字・空白・多バイト・長すぎ。
        let bad_scopes = [
            CANARY_BODY.to_owned(),
            format!("ch-synthetic-02 {CANARY_BODY}"),
            String::new(),
            "CH-synthetic-02".to_owned(),
            "ch synthetic".to_owned(),
            "チャンネル".to_owned(),
            "ref:x".to_owned(), // scope に参照プレフィックスは付けさせない
            format!("{}x", "a".repeat(MAX_REF_BYTES)),
        ];
        for bad in &bad_scopes {
            let mut input = new_basis(PurposeId::P03);
            input.scope = bad.clone();
            assert_eq!(
                store.create_basis_record(&ws(), input.clone(), 1),
                Err(StoreError::InvalidReference { column: "scope" }),
                "scope が受理されている: {bad:?}"
            );
        }
        // 参照列も同じ(canary・`ref:` 無し・空・混在・大文字)。
        for bad in [
            CANARY_BODY.to_owned(),
            format!("ref:evidence-1 {CANARY_BODY}"),
            String::new(),
            "evidence-1".to_owned(),
            "REF:evidence-1".to_owned(),
            "ref:にほんご".to_owned(),
        ] {
            let mut input = new_basis(PurposeId::P03);
            input.evidence_ref = bad.clone();
            assert_eq!(
                store.create_basis_record(&ws(), input.clone(), 1),
                Err(StoreError::InvalidReference {
                    column: "evidence_ref"
                }),
                "evidence_ref が受理されている: {bad:?}"
            );
            let mut input = new_basis(PurposeId::P03);
            input.party_coverage_ref = bad.clone();
            assert_eq!(
                store.create_basis_record(&ws(), input.clone(), 1),
                Err(StoreError::InvalidReference {
                    column: "party_coverage_ref"
                }),
                "party_coverage_ref が受理されている: {bad:?}"
            );
            let mut input = new_basis(PurposeId::P03);
            input.grantor_ref = bad.clone();
            assert_eq!(
                store.create_basis_record(&ws(), input.clone(), 1),
                Err(StoreError::InvalidReference {
                    column: "grantor_ref"
                }),
                "grantor_ref が受理されている: {bad:?}"
            );
            let mut input = new_basis(PurposeId::P03);
            input.representative_authority_ref = Some(bad.clone());
            assert_eq!(
                store.create_basis_record(&ws(), input.clone(), 1),
                Err(StoreError::InvalidReference {
                    column: "representative_authority_ref"
                }),
                "representative_authority_ref が受理されている: {bad:?}"
            );
        }
        // representative_authority_ref = None は正当(必須ではない)。
        store
            .create_basis_record(&ws(), new_basis(PurposeId::P03), 1)
            .expect("None は正当");
        // 不正値は 1 件も保存されていない。
        assert_eq!(store.basis_records(&ws()).len(), 1);
        // 正当な形式の参照列はそのまま保存される(参照だけが残る)。
        let (saved_scope, saved_evidence, basis_id) = {
            let rec = &store.basis_records(&ws())[0];
            (
                rec.scope.clone(),
                rec.evidence_ref.clone(),
                rec.basis_id.clone(),
            )
        };
        assert_eq!(saved_scope, "ch-synthetic-02");
        assert_eq!(saved_evidence, "ref:evidence-1");

        // 利用方針: source_scope / retention_policy_ref も同じ検査。
        for bad in [
            CANARY_BODY.to_owned(),
            format!("ch-synthetic-02 {CANARY_BODY}"),
            "ref:retention-1 x!".to_owned(),
        ] {
            let mut policy = new_policy("expl-v1");
            policy.source_scope = bad.clone();
            assert_eq!(
                store.create_use_policy(&ws(), policy.clone(), 2),
                Err(StoreError::InvalidReference {
                    column: "source_scope"
                }),
                "source_scope が受理されている: {bad:?}"
            );
            let mut policy = new_policy("expl-v1");
            policy.retention_policy_ref = bad.clone();
            assert_eq!(
                store.create_use_policy(&ws(), policy.clone(), 2),
                Err(StoreError::InvalidReference {
                    column: "retention_policy_ref"
                }),
                "retention_policy_ref が受理されている: {bad:?}"
            );
        }
        assert!(store.use_policies(&ws()).is_empty());

        // 撤回: withdrawal_method_ref に canary は InvalidReference(状態を変えない)。
        assert_eq!(
            store.withdraw_basis_record(
                &ws(),
                &basis_id,
                Some(format!("ref:withdraw-method-1 {CANARY_BODY}")),
                3
            ),
            Err(StoreError::InvalidReference {
                column: "withdrawal_method_ref"
            })
        );
        let unchanged = store.basis_record(&ws(), &basis_id).expect("record");
        assert_eq!(unchanged.epoch, 1, "検証失敗で epoch は進まない");
        assert_eq!(unchanged.status, BasisStatus::Pending);

        // 陽性対照: canary を含む文字列は同じ直列化検査で見つかる。
        // (canary 入り参照が保存されることがあれば直列化に出る、の対照。
        //   上の検査で保存は拒否されるため、ここでは文字列検査の有効性だけ示す。)
        let positive = serde_json::to_string(&json!({ "scope": CANARY_BODY })).expect("json");
        assert_eq!(positive.matches(CANARY_BODY).count(), 1);
    }

    // 登録簿: 各保存部が自分を登録し、外の保存部（07 のログ出力先など）も登録できる。
    #[test]
    fn store_registers_collections_and_accepts_external_locations() {
        let mut store = DataStore::new();
        let names: Vec<&str> = store
            .registered_locations()
            .iter()
            .map(|l| l.name.as_str())
            .collect();
        for want in [
            "workspaces",
            "channels",
            "messages",
            "explicit_memories",
            "communication_basis_records",
            "communication_use_policies",
            "deletion_restrictions",
        ] {
            assert!(names.contains(&want), "{want} が未登録: {names:?}");
        }
        assert!(
            store
                .registered_locations()
                .iter()
                .all(|l| l.medium == StorageMedium::Memory),
            "保存部はすべてメモリ"
        );
        // 外の保存部（例: 07 のログ出力先）の登録。
        store.register_location(StorageLocation::file("target/demo-logs"));
        assert!(
            store
                .registered_locations()
                .iter()
                .any(|l| l.name == "target/demo-logs" && l.medium == StorageMedium::File),
            "外部保存部が登録できない"
        );
    }

    // ---- Issue #326: デモ用の会話保存・冪等・メンション検出・最小 seed ----

    fn demo_ws() -> WorkspaceId {
        WorkspaceId::from(DEMO_WORKSPACE_ID)
    }

    fn demo_channel() -> ChannelId {
        ChannelId::from(DEMO_CHANNEL_ID)
    }

    // 受け入れ: メッセージ投稿時に client_msg_id が保存され、同じ client_msg_id の
    // 再投稿が二重に記録されない。同じ client_msg_id で本文が違えば拒否（04 §2 の 409）。
    #[test]
    fn client_msg_id_is_stored_and_repost_is_idempotent() {
        let mut store = DataStore::new();
        store.ensure_workspace(&ws(), 1);
        let mut input = new_message("納期延長の案をお願いします".to_owned());
        input.client_msg_id = Some(ClientMsgId::from("cm-demo-0001"));

        let first = store.post_message(input.clone(), 10).expect("post");
        assert_eq!(
            first.client_msg_id,
            Some(ClientMsgId::from("cm-demo-0001")),
            "client_msg_id が保存されていない"
        );

        // 同じ client_msg_id・同じ要求の再投稿は冪等（新しい記録を作らない）。
        let again = store.post_message(input.clone(), 20).expect("idempotent");
        assert_eq!(again.message_id, first.message_id);
        assert_eq!(again.seq, first.seq);
        assert_eq!(store.messages(&ws()).len(), 1, "二重に記録されている");

        // 同じ client_msg_id で本文が違う再投稿は拒否し、記録を増やさない。
        let mut changed = input.clone();
        changed.body = "まったく別の本文".to_owned();
        assert_eq!(store.post_message(changed, 30), Err(StoreError::Conflict));
        assert_eq!(store.messages(&ws()).len(), 1);

        let sent =
            |author: &str, id: &str| store.is_sent(&first.workspace_id, &author.into(), &id.into());
        assert!(sent(first.author_id.as_str(), "cm-demo-0001"));
        assert!(!sent(first.author_id.as_str(), "cm-demo-0002"));
        assert!(!sent("m-nobody", "cm-demo-0001"));

        // 別の author の同じ client_msg_id は別の投稿（04: unique は
        // workspace × author × client_msg_id）。
        let mut other = input;
        other.author_id = MemberId::from("m-human-other");
        assert!(
            store.post_message(other, 40).is_ok(),
            "別 author の同じ client_msg_id が誤って拒否された"
        );
        assert_eq!(store.messages(&ws()).len(), 2);

        // client_msg_id が無い投稿は常に新規（従来の add_message と同じ）。
        let bare = new_message("client_msg_id 無し".to_owned());
        assert_eq!(store.post_message(bare.clone(), 50).expect("post").seq, 3);
        assert_eq!(store.post_message(bare, 60).expect("post").seq, 4);
    }

    // 受け入れ: メッセージに seq がサーバーで採番され、順序が保持される。
    #[test]
    fn server_assigns_seq_per_channel_and_keeps_order() {
        let mut store = DataStore::new();
        store.ensure_workspace(&ws(), 1);
        let bodies = ["1件目", "2件目", "3件目"];
        for (i, body) in bodies.iter().enumerate() {
            let m = store
                .post_message(new_message((*body).to_owned()), (i + 1) as TsMs)
                .expect("post");
            assert_eq!(m.seq, (i + 1) as u64, "seq はチャンネル内の発言順");
        }
        let saved: Vec<(&str, u64)> = store
            .messages(&ws())
            .iter()
            .map(|m| (m.body.as_str(), m.seq))
            .collect();
        assert_eq!(saved, [("1件目", 1), ("2件目", 2), ("3件目", 3)]);
    }

    // 受け入れ: 本文中の @メンション（ハル宛て）を検出できる。
    #[test]
    fn mentions_to_hal_are_detected_from_body() {
        let store = DataStore::new_demo_seeded(1_000);
        let got = store.mentioned_members(
            &demo_ws(),
            &demo_channel(),
            "@ハル 納期延長の案を2つお願いします",
        );
        assert_eq!(got, [MemberId::from(DEMO_HAL_MEMBER_ID)]);

        // 他のメンバーへのメンションも検出する（表示名・member_id の両方）。
        assert_eq!(
            store.mentioned_members(&demo_ws(), &demo_channel(), "@山本 確認をお願いします"),
            [MemberId::from("m-yamamoto")]
        );
        assert_eq!(
            store.mentioned_members(&demo_ws(), &demo_channel(), "@m-sato 資料を見て"),
            [MemberId::from("m-sato")]
        );

        // 複数メンションは両方拾う（順序は本文の出現順）。
        let both = store.mentioned_members(
            &demo_ws(),
            &demo_channel(),
            "@ハル 案を。@田中 確認をお願いします",
        );
        assert_eq!(
            both,
            [
                MemberId::from(DEMO_HAL_MEMBER_ID),
                MemberId::from("m-tanaka")
            ]
        );

        // 日本語入力で打たれる全角の ＠ も、半角と同じに読む。
        assert_eq!(
            store.mentioned_members(&demo_ws(), &demo_channel(), "@田中 と＠ハル お願いします"),
            [
                MemberId::from("m-tanaka"),
                MemberId::from(DEMO_HAL_MEMBER_ID)
            ]
        );

        // @ が無い・メンバー以外の名前・名前の一部だけ一致では検出しない。
        assert!(
            store
                .mentioned_members(&demo_ws(), &demo_channel(), "ハル お願いします")
                .is_empty()
        );
        assert!(
            store
                .mentioned_members(&demo_ws(), &demo_channel(), "@未知 お願いします")
                .is_empty()
        );
        assert!(
            store
                .mentioned_members(&demo_ws(), &demo_channel(), "@ハルカ お願いします")
                .is_empty(),
            "表示名の前方一致だけでは検出しない"
        );
    }

    // 受け入れ: URL とメールアドレスの中の `@名前` は宛先に入らない（#1603）。
    #[test]
    fn at_names_in_urls_and_mail_addresses_are_not_mentions() {
        let store = DataStore::new_demo_seeded(1_000);
        let mentioned = |body: &str| store.mentioned_members(&demo_ws(), &demo_channel(), body);
        let hal = MemberId::from(DEMO_HAL_MEMBER_ID);
        let sato = MemberId::from("m-sato");

        for body in [
            "https://example.com/@ハル",
            "http://example.com/@ハル",
            "これを見て https://example.com/@m-sato/posts",
            "資料はhttps://example.com/@m-sato",
            "[資料](https://example.com/a?by=@m-sato)",
            "<https://example.com/@m-sato>",
            "https://example.com/@m-sato/@ハル",
            "https://example.com/a_(b)/@ハル",
            "https://example.com/?q[]=@m-sato",
            "youtube.com/@ハル",
            "動画はwww.example.com/@ハル",
            "Https://example.com/@ハル",
            "日本語.jp/@ハル",
            "資料.pdf/@ハル",
            "Https://example.com/資料/@ハル",
            "https://example.com/資料/@ハル",
            "https://localhost/資料/@ハル",
            "example.com:8080/a/@ハル",
            "youtube.com/@m-sato/@ハル",
            "taro@m-sato.example",
            "noah@m-sato.example",
            "taro.@m-sato",
            "taro_@m-sato",
            "taro%@m-sato",
            "taro+@m-sato",
            "taro-@m-sato",
            "taro＠ハル",
        ] {
            assert!(mentioned(body).is_empty(), "宛先に入れない: {body}");
        }

        // URL やメールアドレスの後ろにある宛先と、日本語や括弧の直後の宛先は読む。
        for body in [
            "依頼です@ハル",
            "依頼です＠ハル",
            "(@ハル)",
            "@ハル https://example.com/@m-sato を見て",
            "https://example.com/@m-sato @ハル",
            "https://example.com/aを見て@ハル",
            "https://example.com/a。@ハル",
            "[資料](https://example.com/a)@ハル 要約して",
            "[資料](https://example.com/a_(b))@ハル 要約して",
            "(https://example.com/@m-sato)@ハル",
            "[https://example.com/a]@ハル",
            "taro@m-sato.example に送って @ハル",
            "**https://example.com/a**@ハル",
            "~~https://example.com/a~~@ハル",
            "田中/@ハル",
            "v1.2/@ハル",
            "example.com/資料 田中/@ハル",
            "example.com/資料を確認。田中/@ハル",
            "example.com/資料/@ハル",
            "example.com/資料（1）/@ハル",
            "https://example.com/資料（1）/@ハル",
            "https://ja.wikipedia.org/wiki/東京・大阪/@ハル",
            "example.com/a（田中/@ハル）",
            "Next.js/Reactの件で田中/@ハル",
        ] {
            assert_eq!(
                mentioned(body),
                std::slice::from_ref(&hal),
                "宛先に入れる: {body}"
            );
        }
        assert_eq!(mentioned("@ハル@m-sato"), [hal.clone(), sato.clone()]);
        for body in [
            "@ハル/@m-sato",
            "[資料](https://example.com/a)@ハル/@m-sato",
            "**https://example.com/a**@ハル/@m-sato",
            "https://example.com/aを確認して！@ハル/@m-sato",
            "https://example.com/aを見て@ハル/@m-sato",
        ] {
            assert_eq!(mentioned(body), [hal.clone(), sato.clone()], "{body}");
        }
    }

    // 受け入れ: 起動時に最小 seed（チャンネル・メンバー・過去の会話・根拠）が
    // 用意される。保存はメモリ上のまま。デモの根拠の既定は P06（#330）。
    #[test]
    fn demo_seed_provides_channel_members_history_and_basis() {
        let now = 10_000_000;
        let store = DataStore::new_demo_seeded(now);

        // チャンネル（#案件B）1 つ。
        let channels = store.channels(&demo_ws());
        assert_eq!(channels.len(), 1, "seed のチャンネル: {channels:?}");
        let ch = channels[0];
        assert_eq!(ch.channel_id, demo_channel());
        assert_eq!(ch.name, "案件B");

        // メンバー4人（田中・山本・佐藤・AI Bot ハル）。
        let members: Vec<(&str, MemberKind)> = ch
            .members
            .iter()
            .map(|m| (m.display_name.as_str(), m.member_kind))
            .collect();
        assert_eq!(
            members,
            [
                ("田中", MemberKind::Human),
                ("山本", MemberKind::Human),
                ("佐藤", MemberKind::Human),
                ("ハル", MemberKind::Bot),
            ]
        );

        // 過去の会話が数件あり、seq がサーバー採番で付いている。
        let msgs = store.messages(&demo_ws());
        assert!(msgs.len() >= 3, "過去の会話: {msgs:?}");
        assert!(msgs.iter().all(|m| m.channel_id == ch.channel_id));
        let seqs: Vec<u64> = msgs.iter().map(|m| m.seq).collect();
        let mut sorted = seqs.clone();
        sorted.sort_unstable();
        assert_eq!(seqs, sorted, "会話は seq 順に保持される");
        // 時刻は投稿順に進み、すべて起動より前にある。
        let times: Vec<TsMs> = msgs.iter().map(|m| m.created_at).collect();
        assert!(times.windows(2).all(|w| w[0] < w[1]), "時刻: {times:?}");
        assert!(times.iter().all(|t| *t < now), "時刻: {times:?}");

        // LLM 利用の根拠（既定 P06）が登録され、デモの時刻で有効。
        assert!(
            store.is_purpose_enabled(&demo_ws(), PurposeId::P06, now),
            "P06 の根拠が有効ではない"
        );
        assert!(
            store
                .basis_records(&demo_ws())
                .iter()
                .any(|r| r.purpose_id == PurposeId::P06 && r.status == BasisStatus::Active),
            "Active な P06 根拠記録が無い"
        );

        // 保存はすべてメモリ上（ディスクに書かない）。
        assert!(
            store
                .registered_locations()
                .iter()
                .all(|l| l.medium == StorageMedium::Memory),
            "seed の保存部はすべてメモリ"
        );
    }

    // 根拠の目的 ID はコードに固定せず、設定で受けたものを登録できる（#330）。
    #[test]
    fn demo_seed_with_basis_registers_the_given_purpose() {
        let store = DataStore::new_demo_seeded_with_basis(1_000, PurposeId::P04);
        assert!(store.is_purpose_enabled(&demo_ws(), PurposeId::P04, 1_000));
        assert!(!store.is_purpose_enabled(&demo_ws(), PurposeId::P06, 1_000));
        assert!(
            store
                .basis_records(&demo_ws())
                .iter()
                .any(|r| r.purpose_id == PurposeId::P04 && r.status == BasisStatus::Active)
        );
    }

    // PurposeId::parse / as_str（設定値の読み書き。#330）。
    #[test]
    fn purpose_id_parse_roundtrip() {
        for purpose in PurposeId::ALL {
            assert_eq!(PurposeId::parse(purpose.as_str()), Some(purpose));
            assert_eq!(
                PurposeId::parse(&purpose.as_str().to_lowercase()),
                Some(purpose)
            );
        }
        for bad in ["P00", "P09", "p1", "purpose-6", "", " P06", "P06 "] {
            assert_eq!(PurposeId::parse(bad), None, "{bad}");
        }
    }
}
