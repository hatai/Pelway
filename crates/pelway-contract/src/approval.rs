//! 承認カードと承認 API の契約。03 §5（固定承認）と 04 §3 の `approvals/{id}/decide` を
//! デモ向けに「コメント保存」「直す（改訂）」「承認」の別 API に分けたもの。
//!
//! # API（案）
//!
//! | method/path | 入力 | 動作 |
//! |---|---|---|
//! | `POST /v1/approvals/{card_id}/comments` | [`SaveCommentRequest`] | コメントを保存するだけ。状態・`card_version`・`snapshot_hash` のいずれも変えず、送信しない。現在の `snapshot_hash` を返す。送信承認待ちでないカードには 409 `not_awaiting_approval` |
//! | `POST /v1/approvals/{card_id}/approve` | [`ApproveRequest`] | 版・snapshot・送り方・冪等キーを検査し、送信を 1 回だけ行う。既定は疑似送信 |
//! | `POST /v1/approvals/{card_id}/revise` | [`ReviseRequest`] | 「直す」。本文だけを差し替えて版を上げる。前の版への承認は通らなくなり、状態は送信承認待ちのまま。送信しない |
//! | `POST /v1/approvals/{card_id}/outcome` | [`ConfirmOutcomeRequest`] | 結果不明の送信を、承認者が「送信済み」か「未送信」に確定する。送信しない |
//! | `GET /v1/approvals/{card_id}?actor={member_id}` | なし | 現在のカードと、承認したときの送り方（[`ApprovalCardDetail`]）を返す。承認と改訂に使う版と `snapshot_hash` はここで読む |
//!
//! # UI とサーバーの役割分担
//!
//! コメント欄での Enter（IME 変換中・確定後・変換なしのいずれも）は改行の挿入で、
//! 承認にも送信にもならない。承認は承認ボタンのクリック、またはボタンにフォーカスが
//! ある状態での Enter/Space だけ。メンション候補の Enter/Esc も送信しない。
//! **この区別は UI の防御**で、HTTP 要求からは Enter とクリックを区別できない。
//! サーバーが保証するのは次のことだけ：
//!
//! 1. `approve` が呼ばれない限り、何も送らない（コメント保存は送信状態へ移さない）。
//! 2. `approve` は `card_id`・`card_version`・`snapshot_hash` がすべて現在のカードと
//!    一致し、`send_route` が今の送り方と同じときだけ受け付ける。`snapshot_hash` は正規化した payload
//!    （[`crate::snapshot::ActionPayload`]）から計算し、コメント保存では変わらない
//!    （#87）。変わるのは payload 改訂のときだけで、そのときは版も上がる。
//! 3. 冪等キーは送信前に「処理中」として (`card_id`, `card_version`, `snapshot_hash`) に
//!    結び付けて記録し、送信が終わったら「完了」にする。
//!    - 同じキー・同じ内容の再送：完了なら最初と同じ結果を返し、2 回目の送信をしない。
//!      処理中なら [`ApproveError::ApprovalInProgress`]（409）で、送信しない。
//!    - 同じキー・違う内容：[`ApproveError::IdempotencyKeyReused`]（422）。前の結果は返さない。
//!    - 送信前の検査で失敗した場合（409 の版違い・snapshot 違いなど）は何も送っておらず、
//!      キーは記録しない（解放）。
//!
//! クライアントは承認ボタンを押すたびに新しい冪等キーを作り、通信の失敗で送り直すときだけ
//! 同じキーを使う。409 のあとはカードを読み直し、利用者がもう一度押したら新しいキーを作る。
//!
//! TODO(U06): 承認者は単一（ADR 0002: 指名した1人か役割「代表」のどちらか。#86）。
//! 複数承認者・「ワークスペースの誰でも承認できる」設定・承認期限は作らない。
//! TODO(U01): 開始資格（5 秒）は S1 検証前のため表さない。外部への送信の開始・結果・
//! 人の確定は [`SendAttempt`] に残す（ADR 0016）。

use crate::ids::{
    CardId, ChannelId, CommentId, IdempotencyKey, MemberId, OperationId, SimulatedSendId,
    WorkspaceId,
};
use crate::member::MemberKind;
use crate::snapshot::{ActionPayload, SubjectError};
use crate::store::TsMs;
use crate::task::TaskState;

/// 承認者の役割（ADR 0002「例：代表」）。MVP で作るのは代表だけ。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
pub enum ApproverRole {
    /// ワークスペースの代表（[`ApprovalPolicy::representative`] の人）。
    Representative,
}

impl ApproverRole {
    /// ワイヤ上の値（serde の `snake_case` タグと同じ）。
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Representative => "representative",
        }
    }

    /// ワイヤ上の値から作る。未知の値は `None`。
    #[must_use]
    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "representative" => Some(Self::Representative),
            _ => None,
        }
    }
}

/// 承認カードの承認者の指定（ADR 0002。カード作成時のみ使う）。
/// 指名した1人か、役割のどちらか。役割は [`ApprovalPolicy`] で作成時に
/// 「誰が承認できるか」へ解決し、解決先を [`ApprovalCard`] に固定する
/// （作成後の代表の変更では動かない。ADR 0002「承認カードを作るときに承認者を決める」）。
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
pub enum Decider {
    /// 指名した1人。
    Member(MemberId),
    /// 役割（例: 代表）。作成時に解決できなければカードは作れない。
    Role(ApproverRole),
}

/// ワークスペースごとの承認の設定（ADR 0002）。既定は「依頼者が承認者を
/// 兼ねてよい」（既存の合成データ・デモの requester == decider を壊さない）。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ApprovalPolicy {
    /// 依頼者が承認者を兼ねてよいか（ADR 0002）。`false` なら、承認者が依頼者に
    /// 解決されるカード（指名・役割のどちらも）は作れない。
    pub allow_requester_as_decider: bool,
    /// 役割「代表」を持つメンバー（[`Decider::Role`] の解決先）。
    /// `None` のとき代表を承認者にするカードは作れない。
    pub representative: Option<MemberId>,
}

impl Default for ApprovalPolicy {
    fn default() -> Self {
        Self {
            allow_requester_as_decider: true,
            representative: None,
        }
    }
}

/// 承認者の指定（[`Decider`]）を「誰が承認できるか」に解決する（ADR 0002）。
/// 指名した1人ならその人、役割なら [`ApprovalPolicy`] の対応する人
/// （代表）。解決できなければ `None`（代表が未設定など）。
/// カード作成時だけ使い、解決先は [`ApprovalCard::decider`] に固定する。
#[must_use]
pub fn resolve_decider(decider: &Decider, policy: &ApprovalPolicy) -> Option<MemberId> {
    match decider {
        Decider::Member(member) => Some(member.clone()),
        Decider::Role(ApproverRole::Representative) => policy.representative.clone(),
    }
}

/// コメント保存 API のパス。
pub const COMMENTS_PATH: &str = "/v1/approvals/{card_id}/comments";
/// 承認 API のパス。
pub const APPROVE_PATH: &str = "/v1/approvals/{card_id}/approve";
/// 「直す」（改訂）API のパス。
pub const REVISE_PATH: &str = "/v1/approvals/{card_id}/revise";
/// 結果不明の確定 API のパス。
pub const OUTCOME_PATH: &str = "/v1/approvals/{card_id}/outcome";
/// カードを読む API のパス。
pub const CARD_PATH: &str = "/v1/approvals/{card_id}";

/// チャンネルにある承認カードの ID の一覧（`GET`。応答は `Vec<CardId>`）。判断待ち一覧
/// （[`crate::inbox`]）と違い、承認者とカードの状態では絞らない。
pub const CHANNEL_APPROVALS_PATH: &str = "/v1/channels/{channel_id}/approvals";

/// [`COMMENTS_PATH`] の `{card_id}` を差し替えて、要求に使う実際の経路を作る。
/// サーバー（`pelway-http`）の経路判定もテストもこの関数で経路を作り、
/// 文字列リテラルで書き写さない（定数と経路の一致を構造的に保つ）。
#[must_use]
pub fn comments_path(card_id: &CardId) -> String {
    COMMENTS_PATH.replace("{card_id}", card_id.as_str())
}

/// [`APPROVE_PATH`] の `{card_id}` を差し替えて、要求に使う実際の経路を作る。
#[must_use]
pub fn approve_path(card_id: &CardId) -> String {
    APPROVE_PATH.replace("{card_id}", card_id.as_str())
}

/// [`REVISE_PATH`] の `{card_id}` を差し替えて、要求に使う実際の経路を作る。
#[must_use]
pub fn revise_path(card_id: &CardId) -> String {
    REVISE_PATH.replace("{card_id}", card_id.as_str())
}

/// [`OUTCOME_PATH`] の `{card_id}` を差し替えて、要求に使う実際の経路を作る。
#[must_use]
pub fn outcome_path(card_id: &CardId) -> String {
    OUTCOME_PATH.replace("{card_id}", card_id.as_str())
}

/// [`CHANNEL_APPROVALS_PATH`] の `{channel_id}` を差し替えて、要求に使う実際の経路を作る。
#[must_use]
pub fn channel_approvals_path(channel_id: &ChannelId) -> String {
    CHANNEL_APPROVALS_PATH.replace("{channel_id}", channel_id.as_str())
}

/// [`CARD_PATH`] の `{card_id}` を差し替えて、要求に使う実際の経路を作る。
#[must_use]
pub fn card_path(card_id: &CardId) -> String {
    CARD_PATH.replace("{card_id}", card_id.as_str())
}

/// コメント本文の上限。単位は Unicode のコードポイント数（Rust の `str::chars().count()`）。
/// サーバーもクライアントもこの定数を使い、公開している長さの数え方は [`comment_len`] と同じにする。
pub const COMMENT_MAX_CHARS: usize = 4000;

fn comment_body_is_not_blank(value: &str) -> bool {
    !value.trim().is_empty()
}

/// 検証済みのコメント本文。空白だけではなく、長さは [`COMMENT_MAX_CHARS`]
/// コードポイント以内。`try_new` と serde の脱直列化のどちらでも同じ検証を通る。
///
/// 要求型 [`SaveCommentRequest`] の `body` はあえて `String` のままにする。
/// nutype を要求型に直接使うと不正な本文が serde の脱直列化エラーになり、
/// 現在の 422 `empty_body` / `too_long` を返す契約が 400 に変わるため。
#[cfg(feature = "serde")]
#[nutype::nutype(
    validate(predicate = comment_body_is_not_blank, len_char_max = COMMENT_MAX_CHARS),
    derive(Debug, Clone, PartialEq, Eq, Hash, AsRef, Serialize, Deserialize),
)]
#[serde(transparent)]
pub struct CommentBody(String);

/// 検証済みのコメント本文（serde なしのビルド）。
#[cfg(not(feature = "serde"))]
#[nutype::nutype(
    validate(predicate = comment_body_is_not_blank, len_char_max = COMMENT_MAX_CHARS),
    derive(Debug, Clone, PartialEq, Eq, Hash, AsRef),
)]
pub struct CommentBody(String);

/// コメント本文を検査して検証済みの値にする。
///
/// # Errors
/// 空白だけなら [`CommentError::EmptyBody`]、[`comment_len`] が
/// [`COMMENT_MAX_CHARS`] を超えたら [`CommentError::TooLong`]。
pub fn parse_comment_body(body: impl Into<String>) -> Result<CommentBody, CommentError> {
    CommentBody::try_new(body).map_err(CommentError::from)
}

impl From<CommentBodyError> for CommentError {
    fn from(error: CommentBodyError) -> Self {
        match error {
            CommentBodyError::PredicateViolated => Self::EmptyBody,
            CommentBodyError::LenCharMaxViolated => Self::TooLong {
                max_chars: COMMENT_MAX_CHARS,
            },
        }
    }
}

/// コメント本文の長さ（Unicode コードポイント数）。
///
/// 書記素（見た目の 1 文字）ではない。例：`"é"` を `e` + 結合用アクセントで書くと 2、
/// ZWJ でつないだ家族の絵文字は構成するコードポイントの数になる。改行も 1 と数える。
#[must_use]
pub fn comment_len(body: &str) -> usize {
    body.chars().count()
}

/// コメント本文を検査する。空白だけは [`CommentError::EmptyBody`]、
/// [`comment_len`] が [`COMMENT_MAX_CHARS`] を超えたら [`CommentError::TooLong`]。
///
/// # Errors
/// 上のとおり。
pub fn validate_comment(body: &str) -> Result<(), CommentError> {
    parse_comment_body(body).map(|_| ())
}

/// 承認カード。1 枚が 1 つの不変 `ActionSnapshot`（の現在版）を表す。
///
/// `card_version` は承認に関わる内容（payload の改訂、状態遷移）でだけ増える。
/// コメント保存では `card_version` も `snapshot_hash` も変わらない（#87）。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ApprovalCard {
    pub workspace_id: WorkspaceId,
    pub channel_id: ChannelId,
    pub card_id: CardId,
    pub card_version: u64,
    /// 正規化した操作の中身（操作の種類・宛先・件名・本文・添付・使うアカウント・範囲・
    /// 参照版・integration 版）。
    pub payload: ActionPayload,
    /// 承認者が承認する hash。`payload` から
    /// [`crate::snapshot::compute_snapshot_hash`] で計算する。コメントは対象外。
    pub snapshot_hash: String,
    pub state: TaskState,
    /// 依頼した人（04 §2 の `tasks` の source message を出した人に当たる）。
    /// 判断待ち一覧の「自分の依頼」タブの判定に使う。
    pub requester: MemberId,
    /// 誰の判断待ちか（ADR 0002 の承認者。作成時に決めた1人）。指名した1人、
    /// または役割を作成時に解決した人（当時の代表）。`action_kind` が `AgentHandoff`
    /// のカードでは引き継ぎ先の担当に当たる。判断待ち一覧の「自分の判断待ち」
    /// タブの判定に使う。承認 API での身元検査は #86 の範囲。
    /// 作成後の設定変更（代表の交代）では動かない。承認者の変更は明示的な
    /// 再割当て（handoff）だけが行う。
    pub decider: MemberId,
    /// 判断の期限（ADR 0002）。判断待ち一覧を期限の近い順へ並べるキー。
    /// 期限切れの状態・通知はこの crate では作らない（別作業）。
    pub deadline: Option<TsMs>,
    pub comments: Vec<CardComment>,
    /// 疑似送信済みなら、その安定 ID。
    pub simulated_send_id: Option<SimulatedSendId>,
    /// 外部への送信の記録（古い順）。疑似送信は含まない。
    pub send_attempts: Vec<SendAttempt>,
}

/// 今このカードを承認したときの送り方。サーバーの設定で決まり、カードには保存しない。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize))]
#[cfg_attr(feature = "serde", serde(tag = "kind", rename_all = "snake_case"))]
pub enum SendRoute {
    /// 疑似送信。何も送らない。
    Simulated,
    /// 本物と同じ手順で、手元の模擬サーバーへ送る。
    Loopback { from: String },
    /// 本物の提供元へ送る。
    Live { from: String },
}

impl SendRoute {
    #[must_use]
    pub fn kind(&self) -> SendRouteKind {
        match self {
            Self::Simulated => SendRouteKind::Simulated,
            Self::Loopback { .. } => SendRouteKind::Loopback,
            Self::Live { .. } => SendRouteKind::Live,
        }
    }
}

/// [`SendRoute`] の種類。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
pub enum SendRouteKind {
    Simulated,
    Loopback,
    Live,
}

/// `GET /v1/approvals/{card_id}` の応答。カードの各欄と同じ階層に `send_route` を足す。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize))]
pub struct ApprovalCardDetail {
    #[cfg_attr(feature = "serde", serde(flatten))]
    pub card: ApprovalCard,
    pub send_route: SendRoute,
}

/// 外部への送信 1 回の記録。提供元へ要求を出す前に作り、結果と人の確定を足していく。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct SendAttempt {
    pub operation_id: OperationId,
    pub card_version_approved: u64,
    pub snapshot_hash: String,
    /// 承認で確定した操作の中身。カードは後で直されることがあるので、ここに写しを残す。
    pub payload: ActionPayload,
    pub started_at: TsMs,
    /// どこへ送ったか。この欄ができる前の記録では `None` で、分からない。
    pub route: Option<SendRouteKind>,
    /// まだ結果を記録していなければ `None`。
    pub result: Option<SendResult>,
    /// 結果不明を人が確定した記録。
    pub confirmation: Option<OutcomeConfirmation>,
}

/// 外部への送信の結果（分け方は ADR 0016）。`reason` は画面に出るので、分類の名前だけを
/// 入れ、宛先・本文・提供元の応答の文は入れない。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(tag = "kind", rename_all = "snake_case"))]
pub enum SendResult {
    /// 提供元が受理した。相手に届いたという意味ではない。
    Sent { provider_message_id: String },
    /// 送られていない。
    NotSent { reason: String },
    /// 送られたかどうか分からない。
    Unknown { reason: String },
}

/// 人が結果不明を確定するときに選ぶ結果。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
pub enum ConfirmedResult {
    Sent,
    NotSent,
}

/// 結果不明を確定した記録。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct OutcomeConfirmation {
    /// 確定した人が見ていた、結果不明のときの版。
    pub card_version: u64,
    pub result: ConfirmedResult,
    /// 根拠の文。
    pub basis: String,
    pub confirmed_by: MemberId,
    pub confirmed_at: TsMs,
}

/// カードに付いたコメント。`snapshot_hash` の計算には含まれない（#87）。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct CardComment {
    pub comment_id: CommentId,
    pub author_id: MemberId,
    pub member_kind: MemberKind,
    /// 改行（Enter で挿入されたもの）をそのまま含む。
    #[cfg_attr(feature = "ts-rs", ts(type = "string"))]
    pub body: CommentBody,
}

/// `POST /v1/approvals/{card_id}/comments` の入力。書き手は認証済みセッションから決める。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct SaveCommentRequest {
    pub card_id: CardId,
    pub body: String,
}

/// コメント保存の結果。状態・版・`snapshot_hash` はいずれも保存前と同じ値
/// （コメントは hash に含まれない、#87）。クライアントは承認にこの
/// `snapshot_hash` と `card_version` をそのまま使える。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct CommentSaved {
    pub card_id: CardId,
    pub comment_id: CommentId,
    pub card_version: u64,
    pub snapshot_hash: String,
    pub state: TaskState,
}

/// `POST /v1/approvals/{card_id}/approve` の入力。すべての欄が必須。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ApproveRequest {
    pub card_id: CardId,
    /// 承認者が画面で見ていた版。現在の版と違えば 409。
    pub card_version: u64,
    /// 承認者が画面で見ていた snapshot の hash。現在の値と違えば 409。
    pub snapshot_hash: String,
    /// 承認者が画面で見ていた送り方。サーバーの今の送り方と違えば 409。
    pub send_route: SendRouteKind,
    pub idempotency_key: IdempotencyKey,
}

impl ApproveRequest {
    /// パスの `{card_id}` と本文の `card_id` が一致するか検査する。
    ///
    /// # Errors
    /// 一致しなければ [`ApproveError::CardIdMismatch`]。
    pub fn check_path(&self, path_card_id: &CardId) -> Result<(), ApproveError> {
        if &self.card_id == path_card_id {
            Ok(())
        } else {
            Err(ApproveError::CardIdMismatch)
        }
    }
}

/// 承認の結果。冪等リプレイでは最初と同じ値を返す。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ApproveOutcome {
    pub card_id: CardId,
    /// 承認による遷移後の版。
    pub card_version: u64,
    /// 送信の結果で決まる。疑似送信後は常に [`TaskState::SentAwaitingReply`]。
    pub state: TaskState,
    /// 外部への送信では `None`。
    pub simulated_send_id: Option<SimulatedSendId>,
    /// 承認で確定した宛先。
    pub recipient: String,
    /// 承認で確定した本文。
    pub body: String,
}

/// 承認 API のエラー。どれも新たな送信を起こさない。
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(tag = "code", rename_all = "snake_case"))]
pub enum ApproveError {
    #[error("approval card not found")]
    CardNotFound,
    #[error("card_id in path and body differ")]
    CardIdMismatch,
    /// 操作した人はこのカードの承認者ではない（ADR 0002・#86）。
    /// 承認者に解決される人（指名された1人、または役割を持つ人）だけが承認できる。
    #[error("operator is not the approval card decider")]
    NotDecider,
    /// 画面の版が古い。最新の版を読み直してから承認し直す。
    #[error("approval card version conflict (current version: {current_version})")]
    VersionConflict { current_version: u64 },
    /// 画面の snapshot が古い（payload 改訂のあと）。読み直してから承認し直す。
    #[error("snapshot hash does not match the current payload")]
    SnapshotMismatch,
    /// 画面で見ていた送り方が、サーバーの今の送り方と違う。読み直してから承認し直す。
    #[error("send route differs from the one the approver saw")]
    SendRouteMismatch,
    /// 送信承認待ちではない（承認済み・送信済み・止まっている等）。
    #[error("approval card is not awaiting approval (state: {state:?})")]
    NotAwaitingApproval { state: TaskState },
    /// 同じ冪等キー・同じ内容の承認がまだ処理中。送信はしていない（この要求では）。
    /// 少し待って同じキーで送り直すと、完了後は最初の結果が返る。
    #[error("approval is already in progress")]
    ApprovalInProgress,
    /// 同じ冪等キーが別の内容（card_id・card_version・snapshot_hash のどれか）に使われた。
    #[error("idempotency key was reused with different approval content")]
    IdempotencyKeyReused,
    /// 外部への送信を承認できるのは人だけ。
    #[error("only a human can approve an external send")]
    NotHuman,
    /// 承認の期限が過ぎた（ADR 0002）。
    #[error("approval deadline has passed")]
    Expired,
    /// 宛先がメールアドレスの形ではない。
    #[error("recipient is not an email address")]
    RecipientNotAnAddress,
    /// 宛先がサーバーの許可リストに無い（ADR 0016）。
    #[error("recipient is not on the allow list")]
    RecipientNotAllowed,
    /// カードの送信元（`account`）が、このサーバーの送信元と違う。
    #[error("sender account does not match this server")]
    SenderMismatch,
    /// 件名が無いか、添付がある。承認した内容のままでは送れない。
    #[error("mail needs a subject and cannot carry attachments")]
    MailContentUnsupported,
    /// 保存先で確定できなかった。カードは変えていない。HTTP では共通の 500 を返すので、
    /// ワイヤ形式には無い。
    #[error("approval card could not be saved")]
    #[cfg_attr(feature = "ts-rs", ts(skip))]
    #[cfg_attr(feature = "serde", serde(skip))]
    Unavailable,
}

impl ApproveError {
    /// HTTP ステータスへの対応。
    #[must_use]
    pub fn http_status(&self) -> u16 {
        match self {
            Self::CardNotFound => 404,
            Self::Unavailable => 500,
            Self::NotDecider | Self::NotHuman => 403,
            Self::CardIdMismatch
            | Self::IdempotencyKeyReused
            | Self::RecipientNotAnAddress
            | Self::RecipientNotAllowed
            | Self::SenderMismatch
            | Self::MailContentUnsupported => 422,
            Self::VersionConflict { .. }
            | Self::Expired
            | Self::SnapshotMismatch
            | Self::SendRouteMismatch
            | Self::NotAwaitingApproval { .. }
            | Self::ApprovalInProgress => 409,
        }
    }
}

/// `POST /v1/approvals/{card_id}/revise` の入力。変えられるのは本文だけで、宛先などの
/// 欄は受け付けない（未知のフィールドとして断る）。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ReviseRequest {
    pub card_id: CardId,
    /// 直す人が画面で見ていた版。現在の版と違えば 409。
    pub card_version: u64,
    /// 差し替える本文の全体。
    pub body: String,
}

/// 改訂の結果。次の承認にはこの版と hash を使う。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ReviseOutcome {
    pub card_id: CardId,
    /// 改訂後の版。
    pub card_version: u64,
    pub snapshot_hash: String,
    /// 改訂後も常に [`TaskState::AwaitingSendApproval`]。
    pub state: TaskState,
}

/// 改訂 API のエラー。どれもカードを変えない。
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(tag = "code", rename_all = "snake_case"))]
pub enum ReviseError {
    #[error("approval card not found")]
    CardNotFound,
    #[error("card_id in path and body differ")]
    CardIdMismatch,
    /// 操作した人はこのカードの承認者ではない。
    #[error("operator is not the approval card decider")]
    NotDecider,
    /// 送信承認待ちではない（送信中・送信済み等）。
    #[error("approval card is not awaiting approval (state: {state:?})")]
    NotAwaitingApproval { state: TaskState },
    /// 画面の版が古い。読み直してから直す。
    #[error("approval card version conflict (current version: {current_version})")]
    VersionConflict { current_version: u64 },
    #[error("body must not be blank")]
    EmptyBody,
    /// 保存先で確定できなかった。カードは変えていない。HTTP では共通の 500 を返すので、
    /// ワイヤ形式には無い。
    #[error("approval card could not be saved")]
    #[cfg_attr(feature = "ts-rs", ts(skip))]
    #[cfg_attr(feature = "serde", serde(skip))]
    Unavailable,
}

impl ReviseError {
    /// HTTP ステータスへの対応。
    #[must_use]
    pub fn http_status(&self) -> u16 {
        match self {
            Self::CardNotFound => 404,
            Self::Unavailable => 500,
            Self::NotDecider => 403,
            Self::CardIdMismatch | Self::EmptyBody => 422,
            Self::NotAwaitingApproval { .. } | Self::VersionConflict { .. } => 409,
        }
    }
}

/// 確定の根拠の文の上限（Unicode のコードポイント数）。
pub const OUTCOME_BASIS_MAX_CHARS: usize = 1000;

/// `POST /v1/approvals/{card_id}/outcome` の入力。確定する人は合成ヘッダーから決める。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ConfirmOutcomeRequest {
    pub card_id: CardId,
    /// 確定する人が画面で見ていた版。
    pub card_version: u64,
    pub result: ConfirmedResult,
    pub basis: String,
}

/// 確定の結果。同じ確定の再送には、最初と同じ値を返す。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ConfirmOutcomeResponse {
    pub card_id: CardId,
    /// 確定による遷移後の版。
    pub card_version: u64,
    /// 「送信済み」なら [`TaskState::SentAwaitingReply`]、「未送信」なら
    /// [`TaskState::AwaitingSendApproval`]。
    pub state: TaskState,
    pub confirmation: OutcomeConfirmation,
}

/// 確定 API のエラー。どれもカードを変えない。
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(tag = "code", rename_all = "snake_case"))]
pub enum ConfirmOutcomeError {
    #[error("approval card not found")]
    CardNotFound,
    #[error("card_id in path and body differ")]
    CardIdMismatch,
    /// 操作した人はこのカードの承認者ではない。
    #[error("operator is not the approval card decider")]
    NotDecider,
    /// 確定できるのは人だけ（ADR 0016）。
    #[error("only a human can confirm an unknown outcome")]
    NotHuman,
    /// この結果不明は、違う結果で確定済み。
    #[error("the outcome is already confirmed with a different result")]
    AlreadyConfirmed,
    #[error("approval card outcome is not unknown (state: {state:?})")]
    NotOutcomeUnknown { state: TaskState },
    #[error("approval card version conflict (current version: {current_version})")]
    VersionConflict { current_version: u64 },
    #[error("basis must not be blank")]
    EmptyBasis,
    #[error("basis exceeds {max_chars} characters")]
    BasisTooLong { max_chars: usize },
    /// 保存先で確定できなかった。カードは変えていない。HTTP では共通の 500 を返すので、
    /// ワイヤ形式には無い。
    #[error("approval card could not be saved")]
    #[cfg_attr(feature = "ts-rs", ts(skip))]
    #[cfg_attr(feature = "serde", serde(skip))]
    Unavailable,
}

impl ConfirmOutcomeError {
    /// HTTP ステータスへの対応。
    #[must_use]
    pub fn http_status(&self) -> u16 {
        match self {
            Self::CardNotFound => 404,
            Self::Unavailable => 500,
            Self::NotDecider | Self::NotHuman => 403,
            Self::CardIdMismatch | Self::EmptyBasis | Self::BasisTooLong { .. } => 422,
            Self::AlreadyConfirmed
            | Self::NotOutcomeUnknown { .. }
            | Self::VersionConflict { .. } => 409,
        }
    }
}

/// カード作成（合成データ）の失敗（ADR 0002・#86）。
/// 作成の経路は HTTP に無く台帳メソッドのみなので、HTTP ステータスとの対応は持たない。
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum CreateCardError {
    /// 同じ card_id のカードが既にある。
    #[error("approval card already exists")]
    DuplicateCardId,
    /// 依頼者が承認者を兼ねることは、このワークスペースの設定
    /// （[`ApprovalPolicy::allow_requester_as_decider`]）で許されていない。
    #[error("requester cannot also be the approval card decider")]
    RequesterAsDeciderNotAllowed,
    /// 承認者の役割が解決できない（代表が未設定など）。
    #[error("approval card decider role could not be resolved")]
    UnresolvedDeciderRole,
    /// 件名がメールのヘッダーに入れられない（[`ActionPayload::check_subject`]）。
    #[error("invalid subject: {0}")]
    InvalidSubject(SubjectError),
    /// 保存先で確定できなかった。カードは変えていない。
    #[error("approval card could not be saved")]
    Unavailable,
}

/// 承認カードの payload 全体の改訂（台帳メソッドのみ）の失敗。HTTP の改訂は本文
/// だけを変える別の入口で、エラーは [`ReviseError`]。
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum ReviseSnapshotError {
    #[error("approval card not found")]
    CardNotFound,
    /// 送信承認待ちではない（承認済み・送信済み・止まっている等）。
    #[error("approval card is not awaiting approval (state: {state:?})")]
    NotAwaitingApproval { state: TaskState },
    /// 件名がメールのヘッダーに入れられない（[`ActionPayload::check_subject`]）。
    #[error("invalid subject: {0}")]
    InvalidSubject(SubjectError),
    /// 保存先で確定できなかった。カードは変えていない。
    #[error("approval card could not be saved")]
    Unavailable,
}

/// コメント保存 API のエラー。
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(tag = "code", rename_all = "snake_case"))]
pub enum CommentError {
    #[error("approval card not found")]
    CardNotFound,
    #[error("comment body must not be blank")]
    EmptyBody,
    #[error("comment body exceeds {max_chars} characters")]
    TooLong { max_chars: usize },
    /// 送信承認待ちではない（送信中・送信済み等）。承認が確定したカードの
    /// 議論欄を後から変えないために断る（`snapshot_hash` はコメントでは
    /// 変わらないので、hash 整合のためではない）。
    #[error("approval card is not awaiting approval (state: {state:?})")]
    NotAwaitingApproval { state: TaskState },
    /// 保存先で確定できなかった。カードは変えていない。HTTP では共通の 500 を返すので、
    /// ワイヤ形式には無い。
    #[error("approval card could not be saved")]
    #[cfg_attr(feature = "ts-rs", ts(skip))]
    #[cfg_attr(feature = "serde", serde(skip))]
    Unavailable,
}

impl CommentError {
    /// HTTP ステータスへの対応。
    #[must_use]
    pub fn http_status(&self) -> u16 {
        match self {
            Self::CardNotFound => 404,
            Self::Unavailable => 500,
            Self::EmptyBody | Self::TooLong { .. } => 422,
            Self::NotAwaitingApproval { .. } => 409,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn comment_len_counts_code_points() {
        assert_eq!(comment_len(""), 0);
        assert_eq!(comment_len("abc"), 3);
        // CJK は 1 文字 1 コードポイント（UTF-8 では 3 バイト）。
        assert_eq!(comment_len("合成データ"), 5);
        // 絵文字 1 つ（U+1F600、UTF-8 では 4 バイト）。
        assert_eq!(comment_len("\u{1F600}"), 1);
        // e + 結合用アキュート（見た目は 1 文字、コードポイントは 2）。
        assert_eq!(comment_len("e\u{0301}"), 2);
        // ZWJ でつないだ家族の絵文字：男・ZWJ・女・ZWJ・女の子 = 5。
        assert_eq!(
            comment_len("\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"),
            5
        );
        // 国旗（地域指示子 2 つ）。
        assert_eq!(comment_len("\u{1F1EF}\u{1F1F5}"), 2);
        // 改行も 1。
        assert_eq!(comment_len("1行目\n2行目"), 7);
    }

    #[test]
    fn validate_comment_boundaries() {
        for unit in ["a", "あ", "\u{1F600}", "\u{0301}"] {
            let exact = format!("x{}", unit.repeat(COMMENT_MAX_CHARS - 1));
            assert_eq!(comment_len(&exact), COMMENT_MAX_CHARS, "unit={unit:?}");
            assert_eq!(validate_comment(&exact), Ok(()), "unit={unit:?}");
            let over = format!("{exact}{unit}");
            assert_eq!(comment_len(&over), COMMENT_MAX_CHARS + 1);
            assert_eq!(
                validate_comment(&over),
                Err(CommentError::TooLong {
                    max_chars: COMMENT_MAX_CHARS
                }),
                "unit={unit:?}"
            );
        }
        // バイト数では上限の 4 倍でも、コードポイント数が 4000 なら通る。
        let emoji = "\u{1F600}".repeat(COMMENT_MAX_CHARS);
        assert_eq!(emoji.len(), COMMENT_MAX_CHARS * 4);
        assert_eq!(validate_comment(&emoji), Ok(()));
        // 結合文字列：e + U+0301 を 2000 組 = 4000 コードポイントで通り、1 つ足すと超える。
        let combining = "e\u{0301}".repeat(COMMENT_MAX_CHARS / 2);
        assert_eq!(validate_comment(&combining), Ok(()));
        assert!(validate_comment(&format!("{combining}e")).is_err());
        // ZWJ 家族絵文字 800 個 = 4000 コードポイント。
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}".repeat(800);
        assert_eq!(comment_len(&family), 4000);
        assert_eq!(validate_comment(&family), Ok(()));
        assert!(validate_comment(&format!("{family}\u{200D}")).is_err());
    }

    #[test]
    fn validate_comment_rejects_blank() {
        for blank in ["", " ", "\n", " \n\t ", "\u{3000}"] {
            assert_eq!(validate_comment(blank), Err(CommentError::EmptyBody));
        }
        assert_eq!(validate_comment("\n了解\n"), Ok(()));
    }

    #[test]
    fn path_builders_replace_the_card_id_segment() {
        let card = CardId::from("card-1");
        assert_eq!(comments_path(&card), "/v1/approvals/card-1/comments");
        assert_eq!(approve_path(&card), "/v1/approvals/card-1/approve");
        assert_eq!(revise_path(&card), "/v1/approvals/card-1/revise");
        assert_eq!(card_path(&card), "/v1/approvals/card-1");
        // テンプレートのプレフィックスは仕様 04 §3 の approvals の下。
        assert!(comments_path(&card).starts_with("/v1/approvals/"));
        assert!(approve_path(&card).starts_with("/v1/approvals/"));
    }

    // #86: 役割のワイヤ値（serde のタグと同じ対応）。
    #[test]
    fn approver_role_str_round_trips_known_value() {
        assert_eq!(ApproverRole::Representative.as_str(), "representative");
        assert_eq!(
            ApproverRole::parse("representative"),
            Some(ApproverRole::Representative)
        );
        for bad in ["", "Representative", "owner", "member"] {
            assert_eq!(ApproverRole::parse(bad), None, "{bad:?}");
        }
    }
}
