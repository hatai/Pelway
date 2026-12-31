//! HTTP 層（下書き・デモ用・認証なし・ループバックのみ）。製品機能の下書きで、
//! 確定スキーマではない。
//!
//! - 経路は契約（`pelway-contract`）の [`COMMENTS_PATH`](pelway_contract::approval::COMMENTS_PATH)
//!   / [`APPROVE_PATH`](pelway_contract::approval::APPROVE_PATH)
//!   （`/v1/approvals/{card_id}/comments`・`/v1/approvals/{card_id}/approve`）。
//!   仕様 04 §3 の `POST /v1/approvals/{id}/decide` をデモ向けに「コメント保存」と
//!   「承認」の 2 API に分けたもの（`pelway-contract` の approval.rs 参照）。
//!   #332 で「直す」（[`REVISE_PATH`](pelway_contract::approval::REVISE_PATH)）と
//!   カードの読み取り（[`CARD_PATH`](pelway_contract::approval::CARD_PATH)。`GET`、
//!   actor はクエリで必須）を足した。
//!   #1436 で結果不明の確定（[`OUTCOME_PATH`](pelway_contract::approval::OUTCOME_PATH)）を
//!   足した。確定できるのはカードの承認者で、`x-pelway-member-kind` が `human` のときだけ。
//!   判定は [`match_path`] でテンプレート定数と照合し、経路を書き写さない（Issue #91）。
//! - QA-GDPR-02 で加えた **仮の経路**（根拠記録・利用方針の作成・読取・撤回。
//!   12 §3.2 の論理保存単位に対応する仮の名前で、確定 DDL ではない）:
//!   `POST|GET /v1/workspaces/{workspace_id}/communication-basis-records`、
//!   `POST /v1/workspaces/{workspace_id}/communication-basis-records/{basis_id}/withdraw`
//!   （撤回 = 取得と同じ1操作）、`POST|GET /v1/workspaces/{workspace_id}/communication-use-policies`。
//!   保存は [`pelway_contract::store::DataStore`]。
//! - #88 で加えた **仮の経路** `GET /v1/workspaces/{workspace_id}/inbox?actor={member_id}`
//!   （判断待ち一覧）。一覧用のデータは保存せず、台帳
//!   （[`pelway_contract::ledger::ApprovalLedger`]）の承認カードを検索して
//!   その場で組み立てる。
//! - チャンネルの承認カードの ID の一覧
//!   （[`CHANNEL_APPROVALS_PATH`](pelway_contract::approval::CHANNEL_APPROVALS_PATH)。`GET`、
//!   actor はクエリで必須）。判断待ち一覧と違い、承認者とカードの状態では絞らない。
//! - チャンネルの AI Bot の状態
//!   （[`CHANNEL_BOT_STATUS_PATH`](pelway_contract::bot_status::CHANNEL_BOT_STATUS_PATH)。`GET`、
//!   actor はクエリで必須）。
//! - #328 で加えた **A/B 決定（判断待ち）の経路**（送信承認 API とは別。
//!   経路は契約のテンプレート定数 `pelway_contract::decision::DECISIONS_PATH` /
//!   `DECIDE_PATH` と照合）:
//!   `POST /v1/workspaces/{workspace_id}/decisions`（作成。作る人は合成ヘッダー）、
//!   `GET /v1/workspaces/{workspace_id}/decisions?actor={member_id}`（自分が
//!   決定者の未確定一覧。確定済みは出ない。待ち時間は `waiting_since` から）、
//!   `POST /v1/decisions/{decision_id}/decide`（確定。操作者は合成ヘッダー。
//!   確定後の変更は拒否、同じ選択の再送は冪等リプレイ）。
//! - #327 で加えた **チャンネルとメッセージの経路**（04 §3。経路は契約の
//!   テンプレート定数 `CHANNELS_PATH` / `CHANNEL_PATH` / `CHANNEL_MESSAGES_PATH`
//!   と照合）: `GET /v1/workspaces/{w}/channels`（一覧）、
//!   `GET /v1/channels/{c}`（情報）、`POST`・`GET /v1/channels/{c}/messages`
//!   （投稿・取得。取得は `after_seq` で差分だけを取る）。GET 系は actor が
//!   クエリで必須、投稿は合成ヘッダー・`purpose_id` は P01 固定・
//!   `client_msg_id` 必須（再送は冪等、違う内容は 409）。
//! - チャンネルを指定する経路はどれも、参加していない人に、無いチャンネルと同じ 404 を返す
//!   （[`DataStore::readable_channel`]）。公開チャンネルの情報だけは要約を返す（#1935）。
//! - #460 で加えた **添付** （[`attachments`]。[`serve_with_attachments`] で保存層を付けたとき
//!   だけ）: 発言の投稿は `multipart/form-data` でも受け取り、
//!   `GET /v1/channels/{c}/attachments/{a}?actor={member_id}` で中身を返す。添付の参照と中身は、
//!   その発言をいま読める人にだけ出す。
//! - サーバーの状態 `GET /v1/server/status`（契約の `SERVER_STATUS_PATH`）。データベースを
//!   安全に使えないときの安全モード（[`serve_safe_mode`]）では、この経路だけが応じる。
//! - 認証は無い（デモ用）。comments/approve/revise の要求者は合成ヘッダー
//!   （`x-pelway-member-id`、`x-pelway-member-kind`。値は仕様 04 §2 の
//!   `human|bot|external_agent|external_tool`）で受ける。
//!   approve と revise では操作した人がカードの承認者（ADR 0002。指名した1人または役割）
//!   であることを台帳が確かめ、違えば 403 `not_decider` で断る（#86）。
//!   QA-GDPR-02 の仮経路では、**合成の利用者 ID を引数（要求本文・クエリの
//!   `actor`）で受け取る**（開発リードの仮の決め方 2026-11-10。ヘッダーや環境から
//!   本人を推定しない）。
//! - 保存する記録の ID・時刻・版・epoch・status はサーバーが付ける。要求に偽の
//!   値があっても正本にしない（未知フィールドとして 400 で拒否）。`scope` と
//!   参照列（`*_ref`、`source_scope`、`retention_policy_ref`）は保存部が合成の
//!   参照形式だけを受け付け、形式に合わない値（本文や人物情報の自由文の複製）は
//!   400 で拒否する（作成応答・GET 一覧の直列化に出さない）。
//! - 待ち受けは 127.0.0.1 だけ。127.0.0.2 など 127/8 のほかのアドレスや `::1` を含む
//!   IPv6 も拒否（QA 18:21、リード決定 2026-11-09 19:14）。外部へ接続するのは、本物の送信（[`mail`]）を
//!   付けたときだけ。
//! - [`ApprovalLedger`](pelway_contract::ledger::ApprovalLedger) 全体を 1 つの
//!   `std::sync::Mutex` で包んで共有する。1 つの要求の中で予約から模擬送信・
//!   完了までをロックを持ったまま行い、途中で別の要求が割り込まない。
//!   本物の送信では、開始を保存したらロックを離し、提供元の応答を待つ間はほかの要求を通す。
//!   ロックが poison した場合は 500 を返して状態を変えない
//!   （[`pelway_contract::store::DataStore`] も同じ扱い）。
//! - 要求本文の上限は [`MAX_BODY_BYTES`]（64 KiB。添付を付けた投稿だけは別の上限と期限）。`Content-Length` が上限を超えたら
//!   **本文を読み込む前に** 413 を返す（残余の読み捨ては応答の後）。
//!   ヘッダーは大きさ [`MAX_HEAD_BYTES`] と行数 [`MAX_HEADER_LINES`] で制限し、超えたら 431。
//!   大きさはヘッダーの終端（空行）までのバイト数で判定し、同じ読み取りに本文の
//!   バイトが混ざっていても数えない（レビュー5 指摘1）。終端がまだ見つからない
//!   ときは受け取ったバイト数で判定する（ヘッダーだけで超えている場合）。
//! - `Content-Length` は ASCII 数字 1 つだけを受け付ける（重複・負・`+` 付き・非数字は 400）。
//!   `Transfer-Encoding` 付きの要求は扱わず 400。不正な JSON も 400。
//!   リクエスト行の HTTP バージョンは `HTTP/1.1` の形だけ、ヘッダー名は RFC 9110 の
//!   token（空・空白・区切り文字入りは不可）でなければ 400。
//!   いずれも台帳の状態は変えない。
//! - 読み取りは 1 回あたり [`READ_TIMEOUT`] 秒で打ち切る（408 `request_timeout`）。
//!   1 回の読み取りのタイムアウトは「3 秒」と「全体期限までの残り」の短いほうで、
//!   残りが 0 以下なら読まずに打ち切る（レビュー5 指摘2）。
//!   ヘッダー読み取り・本文読み取り・413 後の読み捨てを合わせた 1 接続あたりの全体期限
//!   [`CONNECTION_DEADLINE`]（10 秒。添付を付けた投稿の本文だけは
//!   `attachments::TRANSFER_DEADLINE`）を超えても 408 を返して接続を閉じる
//!   （リード決定 2026-11-09 19:15、20:36 に本文の読み取りへ拡大）。止まった接続が
//!   あっても、接続ごとにスレッドを割り当てるため他の要求は処理される。
//! - 応答のエラー本文は契約エラー（`ApproveError` / `CommentError`）と同じ形の
//!   JSON（tag="code"、snake_case）。HTTP 層独自のエラーも [`HttpError`] で同じ形にする。
//! - 構造化ログ（[`log`]）: 出来事は列挙型で、項目は仮名化 ID・種別・数値・結果
//!   コードだけ。本文・コメント・`client_msg_id`・秘密・参照列の中身はログに入れない
//!   （QA-GDPR-07・QA-GDPR-12・QA-MSG-02・QA-GDPR-02）。既定の出力先は無し
//!   （[`serve`]）。[`serve_with_logger`] で出力先を指定する（テストと既知 salt
//!   の検証用）。[`serve_with_logger_urandom`] は salt を必ず OS の暗号用
//!   乱数源から作り、取得に失敗したら起動しない（salt の採取元は引数に取らない。
//!   本番のログ付き起動はこの入口。QA-GDPR-02 の保存部を渡すのは
//!   [`serve_with_store_and_logger_urandom`]）。

use std::borrow::Cow;
use std::cell::RefCell;
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::sync::{Arc, Mutex};
use std::time::SystemTime;

use pelway_contract::approval::{
    ApprovalCardDetail, ApproveError, ApproveRequest, CommentError, ConfirmOutcomeError,
    ConfirmOutcomeRequest, ReviseError, ReviseRequest, SaveCommentRequest,
};
use pelway_contract::assignee::{AssigneeError, ChangeAssigneeRequest};
use pelway_contract::bot_status::BotStatus;
use pelway_contract::decision::{
    CreateDecisionError, CreateDecisionRequest, DecideRequest, DecisionError,
};
use pelway_contract::handoff::{HandoffDecision, HandoffError, HandoffRequest};
use pelway_contract::ids::{BasisId, CardId, ChannelId, MemberId, WorkspaceId};
use pelway_contract::ledger::ApprovalLedger;
use pelway_contract::member::MemberKind;
use pelway_contract::message::PostMessageRequest;
use pelway_contract::reply_guard::ReplyGuardSettings;
use pelway_contract::reply_guard_pipeline::{REPLY_GUARD_AI_REJECTION, ReplyGuardAuditKey};
use pelway_contract::server_status::{SERVER_STATUS_PATH, SafeModeReason, ServerStatus};
use pelway_contract::store::{
    CreateBasisRecordRequest, CreateUsePolicyRequest, DataStore, NewAttachment, NewBasisRecord,
    NewMessage, NewUsePolicy, PurposeId, ReplyGuardSettingsError, StoreError,
    WithdrawBasisRecordRequest,
};
use pelway_mail::SendOutcome;
use serde::Serialize;

/// デモ用サーバー実行バイナリ（`pelway-demo-server`）の既定の待ち受けアドレス。
/// 固定ポートはクライアント側の接続先と揃えるためのデモ専用の値。
/// 環境変数 `PELWAY_DEMO_BIND_ADDR` で差し替えられるが、待ち受けは `127.0.0.1` のみに限る（`127.0.0.2` や `::1` も拒否する）。
pub const DEMO_SERVER_DEFAULT_BIND_ADDR: &str = "127.0.0.1:8787";

pub mod attachments;
pub mod log;
pub mod mail;
pub mod trace;
mod uploads;

// GDPR-07「本文を残さないログ」の検証（QA 用）。もともと tests/no_body_logs.rs の
// 結合テストだったが、r3 で `Logger::with_sink` をクレート外に公開しない形にした
// ことに伴い src 内に移した（検証内容は無変更。詳細はモジュールの doc と作業ログ）。
#[cfg(test)]
mod no_body_logs;

// QA-GDPR-02 の仮経路（根拠記録・利用方針）とログの検証（QA 用）。`Logger::with_sink` が
// `pub(crate)` のため src 内の `#[cfg(test)]` テストとしている（no_body_logs と同じ理由）。
#[cfg(test)]
mod gdpr02_routes;

/// 要求本文の上限（バイト）。超えたら 413。
pub const MAX_BODY_BYTES: usize = 64 * 1024;
/// 1 回の読み取りのタイムアウトの上限。実際のタイムアウトは「この 3 秒」と
/// 「全体期限までの残り」の短いほう（超えた接続は 408 で切断する）。
pub const READ_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(3);
/// 1 接続の全体期限（ヘッダー読み取り・本文読み取り・413 後の読み捨ての合計）。
/// 超えたら 408 を返して接続を閉じる（リード決定 2026-11-09 19:15、
/// 20:36 に本文の読み取りへ拡大）。
pub const CONNECTION_DEADLINE: std::time::Duration = std::time::Duration::from_secs(10);
/// ヘッダ部の上限（バイト）。超えたら 431。
pub const MAX_HEAD_BYTES: usize = 16 * 1024;
/// ヘッダ行数の上限。超えたら 431。
pub const MAX_HEADER_LINES: usize = 100;
/// 413 のとき読み捨てする上限（バイト）。これを超える要求は読み捨てずに切る。
const DRAIN_LIMIT_BYTES: usize = 1024 * 1024;

const MEMBER_ID_HEADER: &str = "x-pelway-member-id";
const MEMBER_KIND_HEADER: &str = "x-pelway-member-kind";

/// CORS の許可 Origin を読む環境変数。値はカンマ区切りの完全一致 Origin。
pub const CORS_ALLOWED_ORIGINS_ENV: &str = "PELWAY_CORS_ALLOWED_ORIGINS";

const DEFAULT_CORS_ALLOWED_ORIGINS: [&str; 2] = ["pelway://app", "http://localhost:5173"];
const CORS_ALLOW_METHODS: &str = "GET, POST";
const CORS_ALLOW_HEADERS: &str = "content-type, x-pelway-member-id, x-pelway-member-kind";

/// CORS 設定の読み取り失敗。入力値はエラー文言に含めない（設定値をログへ持ち出さない）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CorsConfigError(&'static str);

impl std::fmt::Display for CorsConfigError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "invalid CORS origin list ({})", self.0)
    }
}

impl std::error::Error for CorsConfigError {}

/// CORS の Origin 許可リスト。比較は Origin ヘッダーの文字列との完全一致。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CorsConfig {
    allowed_origins: Vec<String>,
}

impl Default for CorsConfig {
    fn default() -> Self {
        Self::new(DEFAULT_CORS_ALLOWED_ORIGINS).expect("default CORS origins are valid")
    }
}

impl CorsConfig {
    /// 許可リストを明示して作る。`*`・空要素・path/query/fragment 付きは拒否する。
    ///
    /// # Errors
    /// 1 件でも Origin として使えない値があるとき [`CorsConfigError`]。
    pub fn new<I, S>(origins: I) -> Result<Self, CorsConfigError>
    where
        I: IntoIterator<Item = S>,
        S: Into<String>,
    {
        let mut allowed_origins = Vec::new();
        for origin in origins {
            let origin = origin.into();
            if !valid_origin(&origin) {
                return Err(CorsConfigError("not an exact origin"));
            }
            allowed_origins.push(origin);
        }
        if allowed_origins.is_empty() {
            return Err(CorsConfigError("empty"));
        }
        Ok(Self { allowed_origins })
    }

    /// 環境変数 [`CORS_ALLOWED_ORIGINS_ENV`] から読む。未設定なら既定値。
    ///
    /// # Errors
    /// 設定値がカンマ区切りの完全一致 Origin リストでないとき、または値が
    /// UTF-8 でないとき [`CorsConfigError`]。UTF-8 でない値を未設定と同じ
    /// 既定へ黙って戻さないのは、運用者が絞った許可範囲を強制するため。
    pub fn from_env() -> Result<Self, CorsConfigError> {
        Self::from_vars(|name| std::env::var(name))
    }

    /// [`from_env`](Self::from_env) の本体。環境の読み取りを差し替えられる。
    ///
    /// # Errors
    /// 設定値がカンマ区切りの完全一致 Origin リストでないとき、または値が
    /// UTF-8 でない（`NotUnicode`）とき [`CorsConfigError`]。
    pub fn from_vars<F>(get: F) -> Result<Self, CorsConfigError>
    where
        F: Fn(&str) -> Result<String, std::env::VarError>,
    {
        match get(CORS_ALLOWED_ORIGINS_ENV) {
            Ok(value) => Self::new(value.split(',').map(str::trim)),
            Err(std::env::VarError::NotPresent) => Ok(Self::default()),
            Err(std::env::VarError::NotUnicode(_)) => Err(CorsConfigError("not unicode")),
        }
    }

    /// `origin` が許可リストと完全一致するとき true。
    #[must_use]
    pub fn allows(&self, origin: &str) -> bool {
        self.allowed_origins.iter().any(|allowed| allowed == origin)
    }
}

/// Origin の構文だけを検査する。比較は正規化しない完全一致なので、ここでも
/// 入力を書き換えない。`pelway://app` のような独自 scheme を許す。
fn valid_origin(origin: &str) -> bool {
    if origin.is_empty() || origin == "*" || origin.bytes().any(|b| b.is_ascii_whitespace()) {
        return false;
    }
    let Some((scheme, authority)) = origin.split_once("://") else {
        return false;
    };
    let mut scheme_chars = scheme.bytes();
    if !scheme_chars.next().is_some_and(|b| b.is_ascii_alphabetic())
        || !scheme_chars.all(|b| b.is_ascii_alphanumeric() || matches!(b, b'+' | b'-' | b'.'))
    {
        return false;
    }
    if authority.is_empty() || authority.contains(['/', '?', '#', '@']) || authority.contains('*') {
        return false;
    }
    let (host, port, bracketed) = if let Some(rest) = authority.strip_prefix('[') {
        let Some((host, tail)) = rest.split_once(']') else {
            return false;
        };
        let port = tail.strip_prefix(':');
        if !tail.is_empty() && port.is_none() {
            return false;
        }
        (host, port, true)
    } else {
        match authority.split_once(':') {
            Some((host, port)) if !port.contains(':') => (host, Some(port), false),
            Some(_) => return false,
            None => (authority, None, false),
        }
    };
    if bracketed {
        // bracket は IP-literal の形。ブラウザの Origin に載るのは IPv6 だけを許す
        // （`[localhost]` のような名前入りはシリアライズされない）。
        if host.parse::<std::net::Ipv6Addr>().is_err() {
            return false;
        }
    } else if host.is_empty()
        || !host
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-' | b'_'))
    {
        return false;
    }
    if let Some(port) = port {
        // 数字列でもポート番号の範囲（0〜65535）を外れる Origin はブラウザが作れない。
        return !port.is_empty()
            && port.bytes().all(|b| b.is_ascii_digit())
            && port.parse::<u16>().is_ok();
    }
    true
}

/// HTTP 層から見る台帳の共有状態。
pub type SharedLedger = Arc<Mutex<ApprovalLedger>>;

/// HTTP 層から見る QA-GDPR-02 保存部（合成データ・メモリのみ）の共有状態。
pub type SharedDataStore = Arc<Mutex<DataStore>>;

/// 起動の失敗。
#[derive(Debug)]
pub enum ServeError {
    /// 127.0.0.1 以外の待ち受けアドレス。127.0.0.2 など 127/8 のほか、`::1` も含む。
    NotLoopback(SocketAddr),
    /// ソケットの失敗。
    Io(std::io::Error),
    /// CORS の Origin 許可リストの設定が不正。
    InvalidCorsConfig(CorsConfigError),
}

impl std::fmt::Display for ServeError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NotLoopback(addr) => {
                write!(f, "serve address must be exactly 127.0.0.1, got {addr}")
            }
            Self::Io(e) => write!(f, "{e}"),
            Self::InvalidCorsConfig(e) => write!(f, "{e}"),
        }
    }
}

impl std::error::Error for ServeError {}

/// HTTP 層独自のエラー応答。契約エラーと同じ serde の形（tag="code"、snake_case）。
#[derive(Debug, Clone, Serialize)]
#[serde(tag = "code", rename_all = "snake_case")]
pub enum HttpError {
    /// 不正なリクエストライン・ヘッダー・JSON。
    BadRequest,
    /// comments で経路と本文の card_id が食い違う（approve は契約の
    /// [`ApproveError::CardIdMismatch`](pelway_contract::approval::ApproveError::CardIdMismatch)）。
    CardIdMismatch,
    /// 経路が無い。
    NotFound,
    /// 経路はあるがメソッドが POST 以外、または preflight の要求メソッドが GET/POST 以外。
    MethodNotAllowed,
    /// 同じ `client_msg_id` の再投稿だが内容が違う（04 §2 の 409）。
    Conflict,
    /// 本文が [`MAX_BODY_BYTES`] を超えた。添付を付けた投稿では、要求全体・1 件・件数のどれかの上限を超えた。
    PayloadTooLarge,
    /// 読み取りが [`READ_TIMEOUT`] 秒を超えた、または接続全体が
    /// [`CONNECTION_DEADLINE`] を超えた（1 回の読み取りのタイムアウトは
    /// 3 秒と全体期限までの残りの短いほう）。
    RequestTimeout,
    /// ヘッダーが大きすぎる、または行数が [`MAX_HEADER_LINES`] を超えた。
    HeadersTooLarge,
    /// Origin が CORS の許可リストに無い。
    OriginNotAllowed,
    /// Host がループバックの許可リストに無い（DNS rebinding の遮断）。
    HostNotAllowed,
    /// 操作者にこの操作の権限が無い。
    Forbidden,
    /// reply-guard が人以外の発言を止めた。`message` は固定の汎用文だけ。
    ReplyGuardBlocked {
        /// AI へ返す固定の汎用文（理由・パターン・一致位置・本文は入れない）。
        message: &'static str,
    },
    /// ロックが poison するなど、内部状態に触れない。
    Internal,
    /// 安全モードで動いていて、状態を問う経路のほかは応じない（ADR 0024）。
    SafeMode,
    /// 受け付けない種類の添付。
    UnsupportedMediaType,
    /// 添付を置く容量が足りない。
    QuotaExceeded,
    /// 同時に扱える添付の数を超えた。時間をおけば受け付ける。
    Busy,
}

impl HttpError {
    #[must_use]
    pub fn http_status(&self) -> u16 {
        match self {
            Self::BadRequest => 400,
            Self::CardIdMismatch => 422,
            Self::NotFound => 404,
            Self::MethodNotAllowed => 405,
            Self::Conflict => 409,
            Self::PayloadTooLarge => 413,
            Self::RequestTimeout => 408,
            Self::HeadersTooLarge => 431,
            Self::OriginNotAllowed => 403,
            Self::HostNotAllowed => 403,
            Self::Forbidden => 403,
            Self::ReplyGuardBlocked { .. } => 422,
            Self::Internal => 500,
            Self::SafeMode => 503,
            Self::UnsupportedMediaType => 415,
            Self::QuotaExceeded => 507,
            Self::Busy => 503,
        }
    }

    fn response(&self, code: log::Code) -> Response {
        Response::error(self.http_status(), self, code)
    }
}

/// 応答（状態コードと、JSON か添付の本文）。`code` は拒否ログ用の結果コード（4xx/5xx で設定）。
struct Response {
    status: u16,
    body: Vec<u8>,
    /// CORS などの追加ヘッダー。本文や要求の中身は入れない（例外的に、許可済みの Origin だけは応答へ返す）。
    headers: Vec<(&'static str, String)>,
    /// JSON の Content-Type を付けるか。204 の空応答では付けない。
    json_content_type: bool,
    /// 応答を書いた後に読み捨てる残りバイト数（413 と、添付を付けた投稿を途中で断ったとき）。
    drain_after_write: Option<usize>,
    /// 拒否の結果コード。成功応答では `None`。
    code: Option<log::Code>,
    /// 添付を送り終えるまで持つ、同時に送る数の 1 つ分。
    _slot: Option<attachments::Slot>,
}

impl Response {
    fn json<T: Serialize + ?Sized>(status: u16, value: &T) -> Self {
        Self {
            status,
            body: serde_json::to_vec(value).expect("response serializes"),
            headers: Vec::new(),
            json_content_type: true,
            drain_after_write: None,
            code: None,
            _slot: None,
        }
    }

    fn error<E: Serialize>(status: u16, error: &E, code: log::Code) -> Self {
        Self {
            status,
            body: serde_json::to_vec(error).expect("error serializes"),
            headers: Vec::new(),
            json_content_type: true,
            drain_after_write: None,
            code: Some(code),
            _slot: None,
        }
    }

    fn empty(status: u16) -> Self {
        Self {
            status,
            body: Vec::new(),
            headers: Vec::new(),
            json_content_type: false,
            drain_after_write: None,
            code: None,
            _slot: None,
        }
    }

    fn with_header(mut self, name: &'static str, value: impl Into<String>) -> Self {
        self.headers.push((name, value.into()));
        self
    }
}

fn bad_request() -> Response {
    Response::error(400, &HttpError::BadRequest, log::Code::BadRequest)
}

fn request_timeout() -> Response {
    Response::error(408, &HttpError::RequestTimeout, log::Code::RequestTimeout)
}

fn headers_too_large() -> Response {
    Response::error(431, &HttpError::HeadersTooLarge, log::Code::HeadersTooLarge)
}

fn internal_error() -> Response {
    Response::error(500, &HttpError::Internal, log::Code::Internal)
}

fn origin_not_allowed() -> Response {
    Response::error(
        403,
        &HttpError::OriginNotAllowed,
        log::Code::OriginNotAllowed,
    )
}

fn host_not_allowed() -> Response {
    Response::error(403, &HttpError::HostNotAllowed, log::Code::HostNotAllowed)
}

/// Host ヘッダーの値が待ち受け先（ループバック）に対応するか。
/// ブラウザの Host は URL のホストに一致するため、DNS rebinding でループバックへ
/// 届いたブラウザの要求は attacker の Host を名乗り、ここで落ちる。
/// 許すのは `127.0.0.1`・`localhost` の裸の形（ポート 80 のときブラウザ・curl が
/// 付ける形）と、待ち受けポート付きの形。名前の比較は DNS に倣って大文字小文字を
/// 区別しない。`127.0.0.1.evil.example` のような接尾辞や、IPv6 の bracket 形式は
/// 完全一致に外れるため落ちる（サーバーは IPv4 のループバックにしか bind しない）。
fn host_allowed(host: &str, port: u16) -> bool {
    let host = host.to_ascii_lowercase();
    host == "127.0.0.1"
        || host == "localhost"
        || host == format!("127.0.0.1:{port}")
        || host == format!("localhost:{port}")
}

/// 起動したサーバー。テスト用に待ち受けアドレスだけ返す。
/// 停止 API は無い（デモ用。テストはプロセスの終了と共に止まる）。
pub struct Server {
    addr: SocketAddr,
}

impl Server {
    #[must_use]
    pub fn local_addr(&self) -> SocketAddr {
        self.addr
    }
}

/// サーバーを起動する。接続ごとにスレッドを割り当てる。
/// QA-GDPR-02 の保存部（根拠記録・利用方針の仮経路）は
/// [`DataStore::new_demo_seeded`] の最小 seed を持つものを内部で用意する。
/// 空の保存部で起動したいとき（QA の仮経路テストなど）は
/// [`serve_with_store`] に明示の store を渡す。
///
/// # Errors
/// 127.0.0.1 以外のアドレス、またはソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub fn serve(addr: SocketAddr, ledger: SharedLedger) -> Result<Server, ServeError> {
    serve_inner(
        addr,
        ledger,
        Arc::new(Mutex::new(DataStore::new_demo_seeded(now_ms()))),
        CONNECTION_DEADLINE,
        Arc::new(log::Logger::disabled()),
        None,
    )
}

/// [`serve`] と同じだが、1 接続の全体期限（既定は [`CONNECTION_DEADLINE`]）を指定できる。
/// テストで短い期限を注入するために分けてある。
/// 期限が `Instant` で表せる範囲を超えるとき（`Duration::MAX` など）は丸めて
/// panic しない（[`deadline_at`] の説明どおり）。
///
/// # Errors
/// 127.0.0.1 以外のアドレス、またはソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub fn serve_with_connection_deadline(
    addr: SocketAddr,
    ledger: SharedLedger,
    connection_deadline: std::time::Duration,
) -> Result<Server, ServeError> {
    serve_inner(
        addr,
        ledger,
        Arc::new(Mutex::new(DataStore::new_demo_seeded(now_ms()))),
        connection_deadline,
        Arc::new(log::Logger::disabled()),
        None,
    )
}

/// [`serve`] と同じだが、ログの出力先（と仮名化の salt を持つ [`log::Logger`]）を
/// 指定する。**テストと既知 salt の検証用**。本番では OS の乱数源に固定した入口
/// （[`serve_with_logger_urandom`]）を使う。ログに出る ID はすべて仮名化され、
/// 本文・コメント・`client_msg_id`・秘密はログに入らない。1 接続の全体期限は
/// [`CONNECTION_DEADLINE`]。
///
/// # Errors
/// 127.0.0.1 以外のアドレス、またはソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub fn serve_with_logger(
    addr: SocketAddr,
    ledger: SharedLedger,
    logger: Arc<log::Logger>,
) -> Result<Server, ServeError> {
    serve_inner(
        addr,
        ledger,
        Arc::new(Mutex::new(DataStore::new_demo_seeded(now_ms()))),
        CONNECTION_DEADLINE,
        logger,
        None,
    )
}

/// [`serve_with_logger`] と同じログ付き起動だが、[`log::Logger`] はこちらで作る:
/// salt を必ず OS の暗号用乱数源から [`log::SALT_BYTES`]
/// バイト取る。**salt の採取元を引数に取らない**（呼び出し側が固定の値
/// などを渡せない形。実体は `log::os_random` 固定で
/// `serve_with_logger_salt_from` に委譲）。salt の取得は待ち受け（bind）より
/// **前** に行い、失敗したら [`ServeError::Io`] で `Err` を返して待ち受けを始めない。
/// フォールバック（代替の salt）は作らない。PID・時刻・アドレスを使う経路も無い。
/// 本番のログ付き起動はこの入口を使う。
///
/// # Errors
/// salt の取得に失敗、127.0.0.1 以外のアドレス、ソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub fn serve_with_logger_urandom(
    addr: SocketAddr,
    ledger: SharedLedger,
    sink: Arc<dyn log::LogSink>,
) -> Result<Server, ServeError> {
    serve_with_logger_salt_from(addr, ledger, sink, log::os_random)
}

/// [`serve`] と同じだが、QA-GDPR-02 の保存部（根拠記録・利用方針の仮経路で使う）
/// を呼び出し側が指定する。ログは無し。
///
/// # Errors
/// 127.0.0.1 以外のアドレス、またはソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub fn serve_with_store(
    addr: SocketAddr,
    ledger: SharedLedger,
    store: SharedDataStore,
) -> Result<Server, ServeError> {
    serve_inner(
        addr,
        ledger,
        store,
        CONNECTION_DEADLINE,
        Arc::new(log::Logger::disabled()),
        None,
    )
}

/// [`serve_with_store`] に runner-lite（#329）を加えたもの。投稿された
/// メッセージが bot 宛てのメンションなら runner がタスクを起こす。
/// `None` の runner では投稿経路の動きは変わらない。
///
/// # Errors
/// 127.0.0.1 以外のアドレス、またはソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub fn serve_with_store_and_runner(
    addr: SocketAddr,
    ledger: SharedLedger,
    store: SharedDataStore,
    runner: Arc<pelway_runner::Runner>,
) -> Result<Server, ServeError> {
    serve_inner(
        addr,
        ledger,
        store,
        CONNECTION_DEADLINE,
        Arc::new(log::Logger::disabled()),
        Some(runner),
    )
}

/// [`serve_with_store_and_runner`] に、承認したメールの本物の送信（#1438）を加えたもの。
/// `mailer` が `None` なら疑似送信のまま。
///
/// # Errors
/// 127.0.0.1 以外のアドレス、またはソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub fn serve_with_mailer(
    addr: SocketAddr,
    ledger: SharedLedger,
    store: SharedDataStore,
    runner: Option<Arc<pelway_runner::Runner>>,
    mailer: Option<mail::Mailer>,
) -> Result<Server, ServeError> {
    serve_inner_with_cors(
        addr,
        ledger,
        store,
        CONNECTION_DEADLINE,
        Arc::new(log::Logger::disabled()),
        Integrations {
            runner,
            mailer: mailer.map(Arc::new),
            attachments: None,
        },
        Admission::new(CorsConfig::from_env().map_err(ServeError::InvalidCorsConfig)?),
    )
}

/// [`serve_with_store_and_logger_urandom`] に、添付の受け取りとダウンロード（#460）を加えたもの。
/// `store` には、`attachments` の保存層をここで付ける。`store` の保存先が DB なら、同じ保存層を
/// [`ChatDb::with_attachments`](pelway_db::chat::ChatDb::with_attachments) にも渡しておく。
///
/// # Errors
/// salt の取得に失敗、127.0.0.1 以外のアドレス、ソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub fn serve_with_attachments(
    addr: SocketAddr,
    ledger: SharedLedger,
    store: SharedDataStore,
    attachments: attachments::Attachments,
    sink: Arc<dyn log::LogSink>,
) -> Result<Server, ServeError> {
    let salt = log::os_random().map_err(ServeError::Io)?;
    if let Ok(mut store) = store.lock() {
        store.attach_attachment_storage(attachments.vault.clone());
    }
    serve_inner_with_cors(
        addr,
        ledger,
        store,
        CONNECTION_DEADLINE,
        Arc::new(log::Logger::with_sink(sink, salt.to_vec())),
        Integrations {
            attachments: Some(attachments),
            ..Integrations::default()
        },
        Admission::new(CorsConfig::from_env().map_err(ServeError::InvalidCorsConfig)?),
    )
}

/// 安全モードのサーバーを起動する（ADR 0024）。状態を問う
/// [`SERVER_STATUS_PATH`] だけに応じ、ほかの経路は 503 で断る。保存部も台帳も受け取らない
/// ので、データベースには触れない。
///
/// # Errors
/// 127.0.0.1 以外のアドレス、またはソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub fn serve_safe_mode(addr: SocketAddr, reason: SafeModeReason) -> Result<Server, ServeError> {
    let cors = CorsConfig::from_env().map_err(ServeError::InvalidCorsConfig)?;
    // 空の保存部と台帳は、経路処理に進まないので使われない。
    serve_inner_with_cors(
        addr,
        SharedLedger::default(),
        SharedDataStore::default(),
        CONNECTION_DEADLINE,
        Arc::new(log::Logger::disabled()),
        Integrations::default(),
        Admission {
            safe_mode: Some(reason),
            ..Admission::new(cors)
        },
    )
}

/// [`serve_with_logger`] に QA-GDPR-02 の保存部を加えたもの。**テストと既知 salt の
/// 検証用**（ログ付き・保存部指定）。本番相当のログ付き起動は
/// [`serve_with_store_and_logger_urandom`] を使う。
///
/// # Errors
/// 127.0.0.1 以外のアドレス、またはソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub fn serve_with_store_and_logger(
    addr: SocketAddr,
    ledger: SharedLedger,
    store: SharedDataStore,
    logger: Arc<log::Logger>,
) -> Result<Server, ServeError> {
    serve_inner(addr, ledger, store, CONNECTION_DEADLINE, logger, None)
}

/// [`serve_with_logger_urandom`] に QA-GDPR-02 の保存部を加えたもの（本番相当の
/// ログ付き起動）。salt は必ず OS の暗号用乱数源から
/// [`log::SALT_BYTES`] バイト取り、取得に失敗したら待ち受けを始めない
/// （フォールバックなし）。
///
/// # Errors
/// salt の取得に失敗、127.0.0.1 以外のアドレス、ソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub fn serve_with_store_and_logger_urandom(
    addr: SocketAddr,
    ledger: SharedLedger,
    store: SharedDataStore,
    sink: Arc<dyn log::LogSink>,
) -> Result<Server, ServeError> {
    let salt = log::os_random().map_err(ServeError::Io)?;
    let logger = Arc::new(log::Logger::with_sink(sink, salt.to_vec()));
    serve_inner(addr, ledger, store, CONNECTION_DEADLINE, logger, None)
}

/// [`serve_with_logger_urandom`] の実体。salt の採取元を `salt_source` で受ける。
/// 公開入口は `log::os_random` 固定でこの関数に委譲する。採取元を引数に
/// 受けるのは**クレート内部のテストだけ**（salt の取得失敗を注入するために
/// 採取元を差し替える）。クレートの外からは見えない（`pub(crate)`）。本番・
/// example は採取元を取らない [`serve_with_logger_urandom`] を使う。salt の取得は
/// 待ち受け（bind）より **前** に行い、失敗したら [`ServeError::Io`] で `Err` を
/// 返して待ち受けを始めない。フォールバック（代替の salt）は作らない。
///
/// # Errors
/// salt の取得に失敗、127.0.0.1 以外のアドレス、ソケットの失敗。環境変数の CORS 設定が不正なら [`ServeError::InvalidCorsConfig`]。
pub(crate) fn serve_with_logger_salt_from(
    addr: SocketAddr,
    ledger: SharedLedger,
    sink: Arc<dyn log::LogSink>,
    salt_source: impl FnOnce() -> std::io::Result<[u8; log::SALT_BYTES]>,
) -> Result<Server, ServeError> {
    let salt = salt_source().map_err(ServeError::Io)?;
    let logger = Arc::new(log::Logger::with_sink(sink, salt.to_vec()));
    serve_inner(
        addr,
        ledger,
        Arc::new(Mutex::new(DataStore::new_demo_seeded(now_ms()))),
        CONNECTION_DEADLINE,
        logger,
        None,
    )
}

/// [`serve`] と同じだが、CORS の Origin 許可リストを明示する。テスト用。
/// 通常の起動は [`CorsConfig::from_env`] を読む [`serve`] 系を使う。
///
/// # Errors
/// 127.0.0.1 以外のアドレス、またはソケットの失敗。
pub fn serve_with_cors_config(
    addr: SocketAddr,
    ledger: SharedLedger,
    cors: CorsConfig,
) -> Result<Server, ServeError> {
    serve_inner_with_cors(
        addr,
        ledger,
        Arc::new(Mutex::new(DataStore::new_demo_seeded(now_ms()))),
        CONNECTION_DEADLINE,
        Arc::new(log::Logger::disabled()),
        Integrations::default(),
        Admission::new(cors),
    )
}

fn serve_inner(
    addr: SocketAddr,
    ledger: SharedLedger,
    store: SharedDataStore,
    connection_deadline: std::time::Duration,
    logger: Arc<log::Logger>,
    runner: Option<Arc<pelway_runner::Runner>>,
) -> Result<Server, ServeError> {
    let cors = CorsConfig::from_env().map_err(ServeError::InvalidCorsConfig)?;
    serve_inner_with_cors(
        addr,
        ledger,
        store,
        connection_deadline,
        logger,
        Integrations {
            runner,
            ..Integrations::default()
        },
        Admission::new(cors),
    )
}

/// 経路処理から呼ぶ、付けても付けなくてもよい部品。
#[derive(Clone, Default)]
struct Integrations {
    runner: Option<Arc<pelway_runner::Runner>>,
    mailer: Option<Arc<mail::Mailer>>,
    attachments: Option<attachments::Attachments>,
}

/// 経路処理へ進めるかを決める入口の判定材料。CORS の Origin 許可リスト、Host ヘッダーを
/// 照合する待ち受けポート、安全モードの理由。接続ごとに複製してスレッドへ渡す。
#[derive(Clone)]
struct Admission {
    cors: CorsConfig,
    /// 待ち受けを始めたときに決まる。
    bind_port: u16,
    /// あれば、状態を問う経路のほかは経路処理へ進めない（ADR 0024）。
    safe_mode: Option<SafeModeReason>,
}

impl Admission {
    fn new(cors: CorsConfig) -> Self {
        Self {
            cors,
            bind_port: 0,
            safe_mode: None,
        }
    }
}

fn serve_inner_with_cors(
    addr: SocketAddr,
    ledger: SharedLedger,
    store: SharedDataStore,
    connection_deadline: std::time::Duration,
    logger: Arc<log::Logger>,
    integrations: Integrations,
    admission: Admission,
) -> Result<Server, ServeError> {
    // 待ち受けは 127.0.0.1 だけ（QA 18:21、リード決定 2026-11-09 19:14）。
    // 127.0.0.2 など 127/8 のほか、`::1` を含む IPv6 も拒否する。
    if addr.ip() != std::net::IpAddr::V4(std::net::Ipv4Addr::LOCALHOST) {
        return Err(ServeError::NotLoopback(addr));
    }
    // 監査 hash は鍵付きにする。サーバー起動ごとに OS の CSPRNG から読み、
    // 固定の開発用鍵のまま監査レコードを作らない。ロックが poison 済みの store は
    // 要求処理でも使えないため、ここで無理に回復はしない。
    let audit_key = log::os_random().map_err(ServeError::Io)?;
    if let Ok(mut store) = store.lock() {
        store.set_reply_guard_audit_key(ReplyGuardAuditKey::from(audit_key));
    }
    let listener = TcpListener::bind(addr).map_err(ServeError::Io)?;
    let addr = listener.local_addr().map_err(ServeError::Io)?;
    let admission = Admission {
        bind_port: addr.port(),
        ..admission
    };
    std::thread::spawn(move || {
        for stream in listener.incoming() {
            let (Ok(mut stream), ledger, store, logger, integrations, admission) = (
                stream,
                Arc::clone(&ledger),
                Arc::clone(&store),
                Arc::clone(&logger),
                integrations.clone(),
                admission.clone(),
            ) else {
                continue;
            };
            std::thread::spawn(move || {
                handle_conn(
                    &mut stream,
                    &ledger,
                    &store,
                    connection_deadline,
                    &logger,
                    &integrations,
                    &admission,
                );
            });
        }
    });
    Ok(Server { addr })
}

struct Request {
    method: String,
    path: String,
    headers: Vec<(String, String)>,
    body: Vec<u8>,
    /// 添付を付けた投稿の、まだ読んでいない本文。このとき `body` は空。
    upload: Option<RefCell<uploads::Upload>>,
}

/// 接続開始時刻 `now` から全体期限（`Instant`）を作る。`budget` が `Instant` で
/// 表せる範囲を超える（`checked_add` が `None`）ときは 1 年に丸め、それでも
/// 表せないときは `now`（残り 0 の期限切れとして扱われる）を返す。
/// どの場合も panic しない（レビュー6 指摘1）。
///
/// 丸めを選んだ理由: あふれるほど巨大な期限は「無期限」の意図であり、本番の
/// 10 秒より十分長い 1 年は実運用上それと区別がつかない。エラーにしないのは、
/// [`ServeError`] は待ち受けアドレス・ソケットの失敗を表すもので、期限の大きさの
/// 解釈で起動を失敗させるのが不釣り合いなため。
fn deadline_at(now: std::time::Instant, budget: std::time::Duration) -> std::time::Instant {
    /// あふれる指定を丸める先。本番・テストのどの期限より十分長く、`Instant` の
    /// 表現範囲（基準時刻から数百年）には十分収まる。
    const FAR_FUTURE: std::time::Duration = std::time::Duration::from_secs(365 * 24 * 60 * 60);
    now.checked_add(budget)
        .or_else(|| now.checked_add(FAR_FUTURE))
        .unwrap_or(now)
}

fn handle_conn(
    stream: &mut TcpStream,
    ledger: &SharedLedger,
    store: &SharedDataStore,
    connection_deadline: std::time::Duration,
    logger: &log::Logger,
    integrations: &Integrations,
    admission: &Admission,
) {
    let started = std::time::Instant::now();
    // 全体期限（リード決定 2026-11-09 19:15、20:36 に本文の読み取りへ拡大）:
    // ヘッダー読み取り・本文読み取り・413 後の読み捨てを合わせた全体。
    // 1 回の読み取りのタイムアウトは read_once / drain が読み取りのたびに設定する。
    let deadline = deadline_at(std::time::Instant::now(), connection_deadline);
    let accept_uploads = integrations.attachments.is_some();
    let (mut response, route, upload) = match read_request(stream, deadline, accept_uploads) {
        Ok(req) => {
            let (response, route) = route(&req, ledger, store, logger, integrations, admission);
            (response, route, req.upload)
        }
        Err(resp) => (resp, log::Route::Unknown, None),
    };
    let mut drain_deadline = deadline;
    if let Some(upload) = upload {
        // 途中で断っても、送り手が応答を読めるように、残りを読み捨てる。添付の受け取りは
        // `deadline` より長くかかることがあるので、期限を取り直す。
        drain_deadline = deadline_at(std::time::Instant::now(), connection_deadline);
        response.drain_after_write = Some(upload.into_inner().unreceived());
    }
    let elapsed_ms = u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX);
    // 拒否（4xx）と内部エラー（5xx）の出来事。結果コードは応答と一緒に作ったもの。
    if response.status >= 500 {
        logger.emit(log::Event::InternalError { route });
    } else if response.status >= 400 {
        logger.emit(log::Event::Rejected {
            route,
            status: response.status,
            code: response.code.unwrap_or(log::Code::Unknown),
        });
    }
    // 応答した: 経路・状態コード・本文バイト数・所要ミリ秒だけ。
    logger.emit(log::Event::Responded {
        route,
        status: response.status,
        body_bytes: response.body.len(),
        elapsed_ms,
    });
    write_response(stream, &response);
    // 応答を先に書き、届いていない本文はこの後で読み捨てる。
    if let Some(remaining) = response.drain_after_write {
        drain(stream, remaining, drain_deadline);
    }
}

/// 1 回の読み取りのタイムアウト: [`READ_TIMEOUT`]（3 秒）と全体期限までの残りの
/// 短いほう。残りが 0 以下（期限切れ）のときは `None`（0 秒のタイムアウトは
/// 設定できないため、期限切れは読み取りの前に判定する）。
fn read_timeout_for(deadline: std::time::Instant) -> Option<std::time::Duration> {
    let remaining = deadline.checked_duration_since(std::time::Instant::now())?;
    if remaining.is_zero() {
        return None;
    }
    Some(READ_TIMEOUT.min(remaining))
}

/// 応答後の読み捨て。EOF・タイムアウト・エラー、または全体期限で打ち切って終了
/// （413 は応答済みなので、応答を追記せず接続を閉じるだけ）。
fn drain(stream: &mut TcpStream, mut remaining: usize, deadline: std::time::Instant) {
    let mut sink = [0u8; 4096];
    while remaining > 0 {
        // 1 回の読み取りも全体期限で打ち切る。期限が来ていれば読まずに終わる。
        let Some(timeout) = read_timeout_for(deadline) else {
            break;
        };
        let _ = stream.set_read_timeout(Some(timeout));
        match stream.read(&mut sink) {
            Ok(0) | Err(_) => break,
            Ok(n) => remaining -= n.min(remaining),
        }
    }
}

/// 1 回読む。タイムアウト（3 秒と全体期限までの残りの短いほう）は 408、それ以外の
/// 読み取り失敗は 400 に対応付ける。残りが 0 以下なら読まずに 408 を返す。
fn read_once(
    stream: &mut TcpStream,
    chunk: &mut [u8; 4096],
    deadline: std::time::Instant,
) -> Result<usize, Response> {
    let Some(timeout) = read_timeout_for(deadline) else {
        return Err(request_timeout());
    };
    let _ = stream.set_read_timeout(Some(timeout));
    match stream.read(chunk) {
        Ok(n) => Ok(n),
        Err(e)
            if matches!(
                e.kind(),
                std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
            ) =>
        {
            Err(request_timeout())
        }
        Err(_) => Err(bad_request()),
    }
}

fn find_terminate(buf: &[u8]) -> Option<usize> {
    buf.windows(4).position(|w| w == b"\r\n\r\n")
}

/// RFC 9110 の token 構成文字（tchar）なら true。ヘッダー名は 1*token でなければ 400。
fn is_tchar(b: u8) -> bool {
    b.is_ascii_alphanumeric()
        || matches!(
            b,
            b'!' | b'#'
                | b'$'
                | b'%'
                | b'&'
                | b'\''
                | b'*'
                | b'+'
                | b'-'
                | b'.'
                | b'^'
                | b'_'
                | b'`'
                | b'|'
                | b'~'
        )
}

/// 要求を読む。ヘッダ上限・Content-Length の検査・本文上限・全体期限をここで行う。
/// `Err` のときはそのまま書くべき応答（413 は応答後に読み捨てる分を含む）。
/// `accept_uploads` なら、添付を付けた投稿の本文は読まずに [`Request::upload`] で渡す。
fn read_request(
    stream: &mut TcpStream,
    deadline: std::time::Instant,
    accept_uploads: bool,
) -> Result<Request, Response> {
    let mut buf = Vec::new();
    let mut chunk = [0u8; 4096];
    let head_end = loop {
        // 大きさの上限はヘッダーの終端（空行）までのバイト数で判定する
        // （レビュー5 指摘1）。同じ読み取りに本文のバイトが混ざっていても
        // 上限には数えない。
        if let Some(pos) = find_terminate(&buf) {
            if pos + 4 > MAX_HEAD_BYTES {
                return Err(headers_too_large());
            }
            break pos;
        }
        // 終端がまだ見つからない: 受け取ったバイト数が上限を超えていれば、
        // ヘッダーだけで超えているので 431。
        if buf.len() > MAX_HEAD_BYTES {
            return Err(headers_too_large());
        }
        // 全体期限は read_once が読み取りごとに見る（期限切れは 408）。
        let n = read_once(stream, &mut chunk, deadline)?;
        if n == 0 {
            return Err(bad_request());
        }
        buf.extend_from_slice(&chunk[..n]);
    };

    let head = String::from_utf8_lossy(&buf[..head_end]).into_owned();
    let mut lines = head.split("\r\n");
    let mut parts = lines.next().unwrap_or("").split_whitespace();
    // リクエスト行の HTTP バージョンは HTTP/1.1 の形だけ（ほかは 400）。
    let (method, path) = match (parts.next(), parts.next(), parts.next(), parts.next()) {
        (Some(method), Some(path), Some("HTTP/1.1"), None) => (method, path),
        _ => return Err(bad_request()),
    };

    let mut headers = Vec::new();
    for line in lines {
        if line.is_empty() {
            continue;
        }
        if headers.len() >= MAX_HEADER_LINES {
            return Err(headers_too_large());
        }
        let Some((name, value)) = line.split_once(':') else {
            return Err(bad_request());
        };
        // ヘッダー名は RFC 9110 の token だけ（空・空白・区切り文字入りは 400）。
        if name.is_empty() || !name.bytes().all(is_tchar) {
            return Err(bad_request());
        }
        headers.push((name.to_ascii_lowercase(), value.trim().to_owned()));
    }

    let mut content_length: Option<usize> = None;
    let mut content_type = None;
    for (name, value) in &headers {
        match name.as_str() {
            "content-length" => {
                // ASCII 数字だけを受け付ける（負・+付き・非数字・空は 400）。
                if value.is_empty() || !value.bytes().all(|b| b.is_ascii_digit()) {
                    return Err(bad_request());
                }
                let len: usize = value.parse().map_err(|_| bad_request())?;
                if content_length.replace(len).is_some() {
                    return Err(bad_request()); // 重複は断る
                }
            }
            "content-type" => content_type = content_type.or(Some(value.as_str())),
            "transfer-encoding" => return Err(bad_request()), // chunked は非対応
            _ => {}
        }
    }
    // HTTP/1.1 では Content-Length が無い要求の本文は空。ブラウザの GET と
    // preflight（OPTIONS）は通常 Content-Length を付けない。
    let content_length = content_length.unwrap_or(0);

    let is_upload = accept_uploads
        && method == "POST"
        && uploads::is_form(content_type)
        && match_path(
            pelway_contract::message::CHANNEL_MESSAGES_PATH,
            &route_path(path).split('/').collect::<Vec<_>>(),
        )
        .is_some();
    let max_body = if is_upload {
        uploads::MAX_UPLOAD_BYTES
    } else {
        MAX_BODY_BYTES
    };
    if content_length > max_body {
        // 本文を読み込む前に 413 を返す（QA 18:21 の2点目）。
        // 応答後に読み捨てる残り。大きすぎる（>1 MiB）場合は読み捨てない。
        let already = buf.len().saturating_sub(head_end + 4);
        let remaining = content_length.saturating_sub(already);
        let mut resp =
            Response::error(413, &HttpError::PayloadTooLarge, log::Code::PayloadTooLarge);
        resp.drain_after_write = (content_length <= DRAIN_LIMIT_BYTES).then_some(remaining);
        return Err(resp);
    }

    let mut body = buf[head_end + 4..].to_vec();
    let mut upload = None;
    if is_upload {
        let stream = stream.try_clone().map_err(|_| internal_error())?;
        let deadline = deadline_at(std::time::Instant::now(), attachments::TRANSFER_DEADLINE);
        let body = std::mem::take(&mut body);
        upload = Some(uploads::Upload::new(stream, body, content_length, deadline));
    }
    while upload.is_none() && body.len() < content_length {
        // 本文の読み取りにも同じ全体期限をかける（リード決定 2026-11-09 20:36）。
        let n = read_once(stream, &mut chunk, deadline)?;
        if n == 0 {
            return Err(bad_request());
        }
        body.extend_from_slice(&chunk[..n]);
    }
    body.truncate(content_length);

    Ok(Request {
        method: method.to_owned(),
        path: path.to_owned(),
        headers,
        body,
        upload: upload.map(RefCell::new),
    })
}

fn header<'a>(req: &'a Request, name: &str) -> Option<&'a str> {
    req.headers
        .iter()
        .find(|(n, _)| n == name)
        .map(|(_, v)| v.as_str())
}

/// クエリパラメータの値（簡単な `?a=b&c=d` の形だけ。URL デコードはしない。
/// 合成の利用者 ID は ASCII の想定）。
fn query_param(path: &str, key: &str) -> Option<String> {
    let (_, query) = path.split_once('?')?;
    query.split('&').find_map(|pair| {
        let (k, v) = pair.split_once('=')?;
        (k == key).then(|| v.to_owned())
    })
}

/// `query_param` に加えて値の `%XX` をデコードする——POST の `x-pelway-member-id`
/// （素の値）と GET の `actor` が同じ人を指すため。member_id だけに使う。
/// 最初の一致の値だけを見る（後続の同名パラメータで decode 失敗を回避させない）。
/// 値が UTF-8 として無効なら `None` で、呼び出し側は 400 を返す。
/// デコード後の前後の空白は削る——POST のヘッダー値解析が OWS を `trim` するため、
/// 削らないと前後に空白を含む member_id で GET と POST が別人になる。
fn query_param_decoded(path: &str, key: &str) -> Option<String> {
    let (_, query) = path.split_once('?')?;
    let v = query.split('&').find_map(|pair| {
        let (k, v) = pair.split_once('=')?;
        (k == key).then_some(v)
    })?;
    pct_decode(v).map(|s| s.trim().to_owned())
}

/// `%XX` をデコードする（`+` はクライアントが `%20` を送る前提で扱わない）。
/// `%` の後に 2 桁の hex が続かない場合は `%` をそのまま残す。デコード結果が
/// UTF-8 でない場合は `None`（lossy 変換すると別の ID と衝突するため）。
fn pct_decode(v: &str) -> Option<String> {
    let mut out = Vec::with_capacity(v.len());
    let b = v.as_bytes();
    let mut i = 0;
    while i < b.len() {
        let n = (i + 2 < b.len() && b[i] == b'%')
            .then(|| {
                (b[i + 1] as char)
                    .to_digit(16)
                    .zip((b[i + 2] as char).to_digit(16))
            })
            .flatten();
        match n {
            Some((h, l)) => {
                out.push((h * 16 + l) as u8);
                i += 3;
            }
            None => {
                out.push(b[i]);
                i += 1;
            }
        }
    }
    String::from_utf8(out).ok()
}

/// サーバーが付ける現在時刻（UNIX エポックからのミリ秒）。保存部の正本の時刻は
/// すべてこの値（要求の値は正本にしない）。
fn now_ms() -> u64 {
    log::unix_millis(SystemTime::now())
}

/// 要求のパスから、経路の判定に使わないクエリを除く。
fn route_path(path: &str) -> &str {
    path.split_once('?').map_or(path, |(path, _)| path)
}

/// パステンプレート（`/v1/approvals/{card_id}/comments` など）と経路のセグメントを
/// 照合する。`{name}` は空でなければどの値にも一致し、出現順に返す。契約の経路定数と
/// サーバーの経路の一致を構造的に保つ（経路を文字列リテラルで書き写さない。Issue #91）。
fn match_path<'a>(template: &str, segments: &[&'a str]) -> Option<Vec<&'a str>> {
    let tmpl: Vec<&str> = template.split('/').collect();
    if tmpl.len() != segments.len() {
        return None;
    }
    let mut params = Vec::new();
    for (t, s) in tmpl.iter().zip(segments) {
        if t.starts_with('{') && t.ends_with('}') {
            if s.is_empty() {
                return None;
            }
            params.push(*s);
        } else if *t != *s {
            return None;
        }
    }
    Some(params)
}

/// CORS の preflight・actual request を経路処理の前に検査する。
/// Origin の照合は値があるときに行う（同一オリジン GET ではブラウザも省略する）。
/// Host の照合は Origin の有無にかかわらず行い、ループバックの許可リスト外は
/// DNS rebinding の要求として経路処理の前に拒否する。Host の無い要求はブラウザから
/// 送れないため検査しない。
fn route(
    req: &Request,
    ledger: &SharedLedger,
    store: &SharedDataStore,
    logger: &log::Logger,
    integrations: &Integrations,
    admission: &Admission,
) -> (Response, log::Route) {
    if let Some(host) = header(req, "host")
        && !host_allowed(host, admission.bind_port)
    {
        return (
            host_not_allowed().with_header("Vary", "Origin"),
            log::Route::Unknown,
        );
    }
    if req.method == "OPTIONS" && header(req, "access-control-request-method").is_some() {
        return (handle_preflight(req, &admission.cors), log::Route::Unknown);
    }

    let origin = header(req, "origin");
    if let Some(origin) = origin
        && !admission.cors.allows(origin)
    {
        return (
            origin_not_allowed().with_header("Vary", "Origin"),
            log::Route::Unknown,
        );
    }

    let (mut response, route) = match admission.safe_mode {
        Some(reason) => (route_safe_mode(req, reason), log::Route::Unknown),
        None => route_inner(req, ledger, store, logger, integrations),
    };
    // 応答は Origin の有無で変わる（ACAO の付与）ため、すべての経路応答に
    // `Vary: Origin` を付ける。付けないと共有キャッシュが Origin なしの応答を
    // 許可 Origin 付きの要求へ再利用しうる（fetch spec の CORS とキャッシュの節）。
    response = response.with_header("Vary", "Origin");
    if let Some(origin) = origin {
        response = response.with_header("Access-Control-Allow-Origin", origin);
    }
    (response, route)
}

fn route_safe_mode(req: &Request, reason: SafeModeReason) -> Response {
    let path = req.path.split('?').next().unwrap_or("");
    if req.method == "GET" && path == SERVER_STATUS_PATH {
        return Response::json(200, &ServerStatus::SafeMode { reason });
    }
    let error = HttpError::SafeMode;
    Response::error(error.http_status(), &error, log::Code::SafeMode)
}

fn requested_headers_allowed(value: Option<&str>) -> bool {
    const ALLOWED: [&str; 3] = ["content-type", "x-pelway-member-id", "x-pelway-member-kind"];
    value.is_none_or(|value| {
        !value.trim().is_empty()
            && value.split(',').map(str::trim).all(|name| {
                ALLOWED
                    .iter()
                    .any(|allowed| name.eq_ignore_ascii_case(allowed))
            })
    })
}

fn handle_preflight(req: &Request, cors: &CorsConfig) -> Response {
    let Some(origin) = header(req, "origin") else {
        return origin_not_allowed();
    };
    if !cors.allows(origin) {
        return origin_not_allowed();
    }
    if !matches!(
        header(req, "access-control-request-method"),
        Some("GET" | "POST")
    ) {
        return Response::error(
            405,
            &HttpError::MethodNotAllowed,
            log::Code::MethodNotAllowed,
        );
    }
    if !requested_headers_allowed(header(req, "access-control-request-headers")) {
        return bad_request();
    }
    Response::empty(204)
        .with_header("Access-Control-Allow-Origin", origin)
        .with_header("Access-Control-Allow-Methods", CORS_ALLOW_METHODS)
        .with_header("Access-Control-Allow-Headers", CORS_ALLOW_HEADERS)
        .with_header(
            "Vary",
            "Origin, Access-Control-Request-Method, Access-Control-Request-Headers",
        )
}

fn route_inner(
    req: &Request,
    ledger: &SharedLedger,
    store: &SharedDataStore,
    logger: &log::Logger,
    integrations: &Integrations,
) -> (Response, log::Route) {
    let path = route_path(&req.path);
    let segments: Vec<&str> = path.split('/').collect();
    let method = if req.method == "POST" {
        log::Method::Post
    } else {
        log::Method::Other
    };
    // 契約の経路定数（pelway-contract）と照合する。comments/approve は仕様 04 §3 の
    // `POST /v1/approvals/{id}/decide` をデモ向けに 2 API に分けたもの。
    // handoffs は #89 の Bot → Bot 受け渡し。
    let approval = if let Some(params) =
        match_path(pelway_contract::approval::COMMENTS_PATH, &segments)
    {
        params.first().map(|&card| (card, log::Route::Comments))
    } else if let Some(params) = match_path(pelway_contract::approval::APPROVE_PATH, &segments) {
        params.first().map(|&card| (card, log::Route::Approve))
    } else if let Some(params) = match_path(pelway_contract::approval::REVISE_PATH, &segments) {
        params.first().map(|&card| (card, log::Route::Revise))
    } else if let Some(params) = match_path(pelway_contract::approval::OUTCOME_PATH, &segments) {
        params.first().map(|&card| (card, log::Route::Outcome))
    } else if let Some(params) = match_path(pelway_contract::approval::CARD_PATH, &segments) {
        params.first().map(|&card| (card, log::Route::Card))
    } else if let Some(params) = match_path(pelway_contract::handoff::HANDOFFS_PATH, &segments) {
        params.first().map(|&card| (card, log::Route::Handoffs))
    } else if let Some(params) = match_path(pelway_contract::assignee::ASSIGNEE_PATH, &segments) {
        params.first().map(|&card| (card, log::Route::Assignee))
    } else if let Some(params) = match_path(pelway_contract::assignee::HANDOVER_PATH, &segments) {
        params.first().map(|&card| (card, log::Route::Handover))
    } else {
        None
    };
    if let Some((card, route_kind)) = approval {
        // 要求を受けた: 経路・メソッド・経路の card_id（仮名化）だけ。
        logger.emit(log::Event::RequestReceived {
            route: route_kind,
            method,
            card: Some(logger.id(card)),
        });
        let resp = match (route_kind, req.method.as_str()) {
            (log::Route::Comments, "POST") => handle_comments(req, card, ledger, logger),
            (log::Route::Approve, "POST") => {
                handle_approve(req, card, ledger, logger, integrations.mailer.as_deref())
            }
            (log::Route::Revise, "POST") => handle_revise(req, card, ledger, logger),
            (log::Route::Outcome, "POST") => handle_confirm_outcome(req, card, ledger, logger),
            (log::Route::Card, "GET") => {
                handle_get_card(req, card, ledger, logger, integrations.mailer.as_deref())
            }
            (log::Route::Handoffs, "POST") => handle_handoffs(req, card, ledger, logger),
            (log::Route::Assignee, "POST") => {
                handle_change_assignee(req, card, ledger, store, logger)
            }
            (log::Route::Handover, "GET") => handle_get_handover(req, card, ledger, logger),
            _ => Response::error(
                405,
                &HttpError::MethodNotAllowed,
                log::Code::MethodNotAllowed,
            ),
        };
        return (resp, route_kind);
    }
    // A/B 決定の判断待ち（#328）: `POST|GET /v1/workspaces/{workspace_id}/decisions`、
    // `POST /v1/decisions/{decision_id}/decide`。経路は契約のテンプレート定数と
    // 照合する（経路を書き写さない。Issue #91）。送信承認 API とは別の経路。
    if let Some(params) = match_path(pelway_contract::decision::DECISIONS_PATH, &segments) {
        let workspace = params[0];
        logger.emit(log::Event::RequestReceived {
            route: log::Route::Decisions,
            method,
            card: None,
        });
        let resp = match req.method.as_str() {
            "POST" => handle_create_decision(req, workspace, store, ledger, logger),
            "GET" => handle_list_decisions(req, workspace, ledger, logger),
            _ => Response::error(
                405,
                &HttpError::MethodNotAllowed,
                log::Code::MethodNotAllowed,
            ),
        };
        return (resp, log::Route::Decisions);
    }
    if let Some(params) = match_path(pelway_contract::decision::DECIDE_PATH, &segments) {
        let decision = params[0];
        logger.emit(log::Event::RequestReceived {
            route: log::Route::Decide,
            method,
            card: None,
        });
        let resp = match req.method.as_str() {
            "POST" => handle_decide(
                req,
                decision,
                ledger,
                logger,
                integrations.runner.as_deref(),
            ),
            _ => Response::error(
                405,
                &HttpError::MethodNotAllowed,
                log::Code::MethodNotAllowed,
            ),
        };
        return (resp, log::Route::Decide);
    }
    // チャンネルとメッセージ（#327。経路は契約の定数と照合。Issue #91）。
    if let Some(params) = match_path(pelway_contract::message::CHANNELS_PATH, &segments) {
        let workspace = params[0];
        logger.emit(log::Event::RequestReceived {
            route: log::Route::Channels,
            method,
            card: None,
        });
        let resp = match req.method.as_str() {
            "GET" => handle_list_channels(req, workspace, store, logger),
            _ => Response::error(
                405,
                &HttpError::MethodNotAllowed,
                log::Code::MethodNotAllowed,
            ),
        };
        return (resp, log::Route::Channels);
    }
    if let Some(params) = match_path(
        pelway_contract::message::CHANNEL_REPLY_GUARD_SETTINGS_PATH,
        &segments,
    ) {
        let channel = params[0];
        logger.emit(log::Event::RequestReceived {
            route: log::Route::ReplyGuardSettings,
            method,
            card: None,
        });
        let resp = match req.method.as_str() {
            "GET" => handle_get_reply_guard_settings(req, channel, store),
            "POST" => handle_set_reply_guard_settings(req, channel, store),
            _ => Response::error(
                405,
                &HttpError::MethodNotAllowed,
                log::Code::MethodNotAllowed,
            ),
        };
        return (resp, log::Route::ReplyGuardSettings);
    }
    if let Some(params) = match_path(pelway_contract::message::CHANNEL_MESSAGES_PATH, &segments) {
        let channel = params[0];
        logger.emit(log::Event::RequestReceived {
            route: log::Route::Messages,
            method,
            card: None,
        });
        let resp = match req.method.as_str() {
            "POST" => handle_post_message(req, channel, store, logger, integrations),
            "GET" => {
                let attachments = integrations.attachments.as_ref();
                handle_list_channel_messages(req, channel, store, logger, attachments)
            }
            _ => Response::error(
                405,
                &HttpError::MethodNotAllowed,
                log::Code::MethodNotAllowed,
            ),
        };
        return (resp, log::Route::Messages);
    }
    if let Some(params) = match_path(pelway_contract::approval::CHANNEL_APPROVALS_PATH, &segments) {
        logger.emit(log::Event::RequestReceived {
            route: log::Route::ChannelApprovals,
            method,
            card: None,
        });
        let resp = match req.method.as_str() {
            "GET" => handle_list_channel_approvals(req, params[0], store, ledger, logger),
            _ => HttpError::MethodNotAllowed.response(log::Code::MethodNotAllowed),
        };
        return (resp, log::Route::ChannelApprovals);
    }
    if let Some(params) = match_path(
        pelway_contract::bot_status::CHANNEL_BOT_STATUS_PATH,
        &segments,
    ) {
        logger.emit(log::Event::RequestReceived {
            route: log::Route::BotStatus,
            method,
            card: None,
        });
        let runner = integrations.runner.as_deref();
        let resp = match req.method.as_str() {
            "GET" => handle_bot_status(req, params[0], store, ledger, runner, logger),
            _ => HttpError::MethodNotAllowed.response(log::Code::MethodNotAllowed),
        };
        return (resp, log::Route::BotStatus);
    }
    if let Some(params) = match_path(pelway_contract::message::CHANNEL_ATTACHMENT_PATH, &segments) {
        logger.emit(log::Event::RequestReceived {
            route: log::Route::Attachment,
            method,
            card: None,
        });
        let attachments = integrations.attachments.as_ref();
        let resp = match req.method.as_str() {
            "GET" => {
                attachments::handle_download(req, params[0], params[1], store, logger, attachments)
            }
            _ => HttpError::MethodNotAllowed.response(log::Code::MethodNotAllowed),
        };
        return (resp, log::Route::Attachment);
    }
    if let Some(params) = match_path(pelway_contract::message::CHANNEL_PATH, &segments) {
        let channel = params[0];
        logger.emit(log::Event::RequestReceived {
            route: log::Route::Channel,
            method,
            card: None,
        });
        let resp = match req.method.as_str() {
            "GET" => handle_get_channel(req, channel, store, logger),
            _ => Response::error(
                405,
                &HttpError::MethodNotAllowed,
                log::Code::MethodNotAllowed,
            ),
        };
        return (resp, log::Route::Channel);
    }
    if path == SERVER_STATUS_PATH {
        logger.emit(log::Event::RequestReceived {
            route: log::Route::ServerStatus,
            method,
            card: None,
        });
        let resp = match req.method.as_str() {
            "GET" => Response::json(
                200,
                &ServerStatus::Ready {
                    llm: integrations.runner.as_ref().map(|r| r.llm_mode()),
                },
            ),
            _ => Response::error(
                405,
                &HttpError::MethodNotAllowed,
                log::Code::MethodNotAllowed,
            ),
        };
        return (resp, log::Route::ServerStatus);
    }
    // 仮の経路（QA-GDPR-02）: /v1/workspaces/{workspace_id}/communication-basis-records
    // （POST 作成・GET 一覧）、.../{basis_id}/withdraw（POST 撤回 = 取得と同じ1操作）、
    // /v1/workspaces/{workspace_id}/communication-use-policies（POST 作成・GET 一覧）。
    if segments.len() >= 5
        && segments[1] == "v1"
        && segments[2] == "workspaces"
        && !segments[3].is_empty()
    {
        let workspace = segments[3];
        let route_kind = if segments.len() == 5 && segments[4] == "communication-basis-records" {
            Some(log::Route::BasisRecords)
        } else if segments.len() == 7
            && segments[4] == "communication-basis-records"
            && !segments[5].is_empty()
            && segments[6] == "withdraw"
        {
            Some(log::Route::BasisWithdrawal)
        } else if segments.len() == 5 && segments[4] == "communication-use-policies" {
            Some(log::Route::UsePolicies)
        } else if segments.len() == 5 && segments[4] == "inbox" {
            Some(log::Route::Inbox)
        } else {
            None
        };
        if let Some(route_kind) = route_kind {
            // 要求を受けた: 経路・メソッドだけ（この経路に card_id は無い）。
            logger.emit(log::Event::RequestReceived {
                route: route_kind,
                method,
                card: None,
            });
            let resp = match (route_kind, req.method.as_str()) {
                (log::Route::BasisRecords, "POST") => {
                    handle_create_basis_record(req, workspace, store, logger)
                }
                (log::Route::BasisRecords, "GET") => {
                    handle_list_basis_records(req, workspace, store, logger)
                }
                (log::Route::BasisWithdrawal, "POST") => {
                    handle_withdraw_basis_record(req, workspace, segments[5], store, logger)
                }
                (log::Route::UsePolicies, "POST") => {
                    handle_create_use_policy(req, workspace, store, logger)
                }
                (log::Route::UsePolicies, "GET") => {
                    handle_list_use_policies(req, workspace, store, logger)
                }
                (log::Route::Inbox, "GET") => handle_inbox(req, workspace, ledger, logger),
                _ => Response::error(
                    405,
                    &HttpError::MethodNotAllowed,
                    log::Code::MethodNotAllowed,
                ),
            };
            return (resp, route_kind);
        }
    }
    logger.emit(log::Event::RequestReceived {
        route: log::Route::Unknown,
        method,
        card: None,
    });
    (
        Response::error(404, &HttpError::NotFound, log::Code::NotFound),
        log::Route::Unknown,
    )
}

/// 契約のコメント保存エラー → 拒否ログの結果コード。
fn comment_error_code(e: &pelway_contract::approval::CommentError) -> log::Code {
    use pelway_contract::approval::CommentError as E;
    match e {
        E::CardNotFound => log::Code::CardNotFound,
        E::Unavailable => log::Code::Internal,
        E::EmptyBody => log::Code::EmptyBody,
        E::TooLong { .. } => log::Code::TooLong,
        E::NotAwaitingApproval { .. } => log::Code::NotAwaitingApproval,
    }
}

/// 契約の承認エラー → 拒否ログの結果コード。
fn approve_error_code(e: &pelway_contract::approval::ApproveError) -> log::Code {
    use pelway_contract::approval::ApproveError as E;
    match e {
        E::CardNotFound => log::Code::CardNotFound,
        E::Unavailable => log::Code::Internal,
        E::CardIdMismatch => log::Code::CardIdMismatch,
        E::NotDecider => log::Code::NotDecider,
        E::VersionConflict { .. } => log::Code::VersionConflict,
        E::SnapshotMismatch => log::Code::SnapshotMismatch,
        E::SendRouteMismatch => log::Code::SendRouteMismatch,
        E::NotAwaitingApproval { .. } => log::Code::NotAwaitingApproval,
        E::ApprovalInProgress => log::Code::ApprovalInProgress,
        E::IdempotencyKeyReused => log::Code::IdempotencyKeyReused,
        E::NotHuman => log::Code::NotHuman,
        E::Expired => log::Code::Expired,
        E::RecipientNotAnAddress => log::Code::RecipientNotAnAddress,
        E::RecipientNotAllowed => log::Code::RecipientNotAllowed,
        E::SenderMismatch => log::Code::SenderMismatch,
        E::MailContentUnsupported => log::Code::MailContentUnsupported,
    }
}

/// 契約の改訂エラー → 拒否ログの結果コード（#332）。
fn revise_error_code(e: &ReviseError) -> log::Code {
    match e {
        ReviseError::CardNotFound => log::Code::CardNotFound,
        ReviseError::Unavailable => log::Code::Internal,
        ReviseError::CardIdMismatch => log::Code::CardIdMismatch,
        ReviseError::NotDecider => log::Code::NotDecider,
        ReviseError::NotAwaitingApproval { .. } => log::Code::NotAwaitingApproval,
        ReviseError::VersionConflict { .. } => log::Code::VersionConflict,
        ReviseError::EmptyBody => log::Code::EmptyBody,
    }
}

/// 契約の確定エラー → 拒否ログの結果コード（#1436）。
fn confirm_outcome_error_code(e: &ConfirmOutcomeError) -> log::Code {
    use ConfirmOutcomeError as E;
    match e {
        E::CardNotFound => log::Code::CardNotFound,
        E::Unavailable => log::Code::Internal,
        E::CardIdMismatch => log::Code::CardIdMismatch,
        E::NotDecider => log::Code::NotDecider,
        E::NotHuman => log::Code::NotHuman,
        E::AlreadyConfirmed => log::Code::AlreadyConfirmed,
        E::NotOutcomeUnknown { .. } => log::Code::NotOutcomeUnknown,
        E::VersionConflict { .. } => log::Code::VersionConflict,
        E::EmptyBasis => log::Code::EmptyBody,
        E::BasisTooLong { .. } => log::Code::TooLong,
    }
}

/// 契約の受け渡しエラー → 拒否ログの結果コード（#89）。
fn handoff_error_code(e: &pelway_contract::handoff::HandoffError) -> log::Code {
    use pelway_contract::handoff::HandoffError as E;
    match e {
        E::CardNotFound => log::Code::CardNotFound,
        E::Unavailable => log::Code::Internal,
        E::CardIdMismatch => log::Code::CardIdMismatch,
        E::NotCurrentDecider { .. } => log::Code::NotCurrentDecider,
        E::SelfHandoff => log::Code::SelfHandoff,
    }
}

/// 契約の担当変更エラー → 拒否ログの結果コード（#335）。
fn assignee_error_code(e: &AssigneeError) -> log::Code {
    match e {
        AssigneeError::CardNotFound => log::Code::CardNotFound,
        AssigneeError::CardIdMismatch => log::Code::CardIdMismatch,
        AssigneeError::NotHuman => log::Code::NotHuman,
        AssigneeError::NotCurrentAssignee { .. } => log::Code::NotCurrentAssignee,
        AssigneeError::SameAssignee => log::Code::SameAssignee,
        AssigneeError::InvalidAssignee => log::Code::InvalidAssignee,
    }
}

/// 契約の判断待ち作成エラー → 拒否ログの結果コード（#328）。
fn create_decision_error_code(e: &CreateDecisionError) -> log::Code {
    match e {
        CreateDecisionError::EmptyQuestion => log::Code::EmptyQuestion,
        CreateDecisionError::TooFewOptions { .. } => log::Code::TooFewOptions,
        CreateDecisionError::InvalidOptionId { .. } => log::Code::InvalidOptionId,
        CreateDecisionError::EmptyOptionBody { .. } => log::Code::EmptyOptionBody,
    }
}

/// 契約の決定確定エラー → 拒否ログの結果コード（#328）。
fn decide_error_code(e: &DecisionError) -> log::Code {
    match e {
        DecisionError::DecisionNotFound => log::Code::DecisionNotFound,
        DecisionError::DecisionIdMismatch => log::Code::DecisionIdMismatch,
        DecisionError::NotDecider => log::Code::NotDecider,
        DecisionError::VersionConflict { .. } => log::Code::VersionConflict,
        DecisionError::UnknownOption { .. } => log::Code::UnknownOption,
        DecisionError::AlreadyDecided => log::Code::AlreadyDecided,
    }
}

fn handle_comments(
    req: &Request,
    path_card: &str,
    ledger: &SharedLedger,
    logger: &log::Logger,
) -> Response {
    // 認証は無い（デモ用）。合成ヘッダーで要求者を受ける。
    let Some(member_id) = header(req, MEMBER_ID_HEADER).filter(|v| !v.is_empty()) else {
        return bad_request();
    };
    let Some(kind) = header(req, MEMBER_KIND_HEADER) else {
        return bad_request();
    };
    // 種類は仕様 04 §2 の 4 値（MemberKind::parse が serde のワイヤ値と同じ対応を持つ）。
    let Some(member_kind) = MemberKind::parse(kind) else {
        return bad_request();
    };

    let Ok(save_req) = serde_json::from_slice::<SaveCommentRequest>(&req.body) else {
        return bad_request();
    };
    // comments には契約側に check_path 相当が無いため、HTTP 層で同じ 422 にする。
    if save_req.card_id.as_str() != path_card {
        return Response::error(422, &HttpError::CardIdMismatch, log::Code::CardIdMismatch);
    }

    // 保存はロックを持ったまま 1 回で行う。
    match ledger.lock() {
        Ok(mut ledger) => {
            // ログ用の仮名 ID を先に作る（save_req はこの後動かす）。
            let card_pid = logger.id(save_req.card_id.as_str());
            let author_pid = logger.id(member_id);
            match ledger.save_comment(MemberId::from(member_id), member_kind, save_req) {
                Ok(saved) => {
                    // コメントを保存した: カード・書き手（ともに仮名化）と種別だけ。
                    logger.emit(log::Event::CommentSaved {
                        card: card_pid,
                        author: author_pid,
                        member_kind: member_kind.into(),
                    });
                    Response::json(200, &saved)
                }
                Err(CommentError::Unavailable) => internal_error(),
                Err(e) => Response::error(e.http_status(), &e, comment_error_code(&e)),
            }
        }
        Err(_) => internal_error(),
    }
}

fn handle_approve(
    req: &Request,
    path_card: &str,
    ledger: &SharedLedger,
    logger: &log::Logger,
    mailer: Option<&mail::Mailer>,
) -> Response {
    // 認証は無い（デモ用）。合成ヘッダーで承認する人を受ける（#86）。
    // 台帳がカードの承認者であることを確かめ、違えば 403 で断る。
    let Some(member_id) = header(req, MEMBER_ID_HEADER).filter(|v| !v.is_empty()) else {
        return bad_request();
    };
    let Some(kind) = header(req, MEMBER_KIND_HEADER) else {
        return bad_request();
    };
    // 種類は仕様 04 §2 の 4 値（MemberKind::parse が serde のワイヤ値と同じ対応を持つ）。
    // 承認者との一致は member_id だけで見る。kind は、外部へ送るときに人であることを見る。
    let Some(member_kind) = MemberKind::parse(kind) else {
        return bad_request();
    };

    let Ok(approve_req) = serde_json::from_slice::<ApproveRequest>(&req.body) else {
        return bad_request();
    };
    // 経路と本文の card_id は既存の check_path に従う。
    if let Err(e) = approve_req.check_path(&pelway_contract::ids::CardId::from(path_card)) {
        return Response::error(e.http_status(), &e, approve_error_code(&e));
    }

    let shared = ledger;
    match ledger.lock() {
        Ok(mut ledger) => {
            let card = ledger.card(&approve_req.card_id);
            if let Some(mailer) = card.and_then(|c| mail::mailer_for(mailer, c)) {
                let operator = MemberId::from(member_id);
                let result = mail::approve_and_send(
                    mailer,
                    shared,
                    ledger,
                    &approve_req,
                    &operator,
                    member_kind,
                );
                return mail_response(result, logger);
            }
            // 予約から模擬送信・完了までをロックを持ったまま行い、割り込みを許さない。
            // 冪等リプレイ（再送）では send_log が増えない。この要求で新しい
            // 疑似送信が行われたときだけ承認・模擬送信の出来事を出す。
            let sends_before = ledger.send_log().len();
            let operator = MemberId::from(member_id);
            match ledger.approve(approve_req, &operator) {
                Ok(outcome) => {
                    if ledger.send_log().len() > sends_before {
                        let card_pid = logger.id(outcome.card_id.as_str());
                        logger.emit(log::Event::Approved {
                            card: card_pid.clone(),
                        });
                        if let Some(send) = &outcome.simulated_send_id {
                            logger.emit(log::Event::SimulatedSend {
                                card: card_pid,
                                send: logger.id(send.as_str()),
                            });
                        }
                    }
                    Response::json(200, &outcome)
                }
                Err(ApproveError::Unavailable) => internal_error(),
                Err(e) => Response::error(e.http_status(), &e, approve_error_code(&e)),
            }
        }
        Err(_) => internal_error(),
    }
}

/// 本物の送信をした承認の応答。送信の結果が何であっても、記録できていれば 200 で、
/// 結果はカードの状態で伝える。
fn mail_response(result: Result<mail::Approved, ApproveError>, logger: &log::Logger) -> Response {
    match result {
        Ok((outcome, sent)) => {
            if let Some(sent) = sent {
                let card = logger.id(outcome.card_id.as_str());
                logger.emit(log::Event::Approved { card: card.clone() });
                logger.emit(log::Event::MailSend {
                    card,
                    outcome: match sent {
                        SendOutcome::Accepted { .. } => log::MailOutcome::Accepted,
                        SendOutcome::NotSent(_) => log::MailOutcome::NotSent,
                        SendOutcome::Unknown(_) => log::MailOutcome::Unknown,
                    },
                });
            }
            Response::json(200, &outcome)
        }
        Err(ApproveError::Unavailable) => internal_error(),
        Err(e) => Response::error(e.http_status(), &e, approve_error_code(&e)),
    }
}

/// 「直す」（#332）: `POST /v1/approvals/{card_id}/revise`。本文を差し替えて版を上げ、
/// 前の版への承認を無効にする。身元・版・状態の検査は台帳が行う。
fn handle_revise(
    req: &Request,
    path_card: &str,
    ledger: &SharedLedger,
    logger: &log::Logger,
) -> Response {
    // 合成ヘッダーの受け取りは approve と同じ（kind は形式だけ検証する）。
    let Some(member_id) = header(req, MEMBER_ID_HEADER).filter(|v| !v.is_empty()) else {
        return bad_request();
    };
    if header(req, MEMBER_KIND_HEADER)
        .and_then(MemberKind::parse)
        .is_none()
    {
        return bad_request();
    }
    let Ok(revise_req) = serde_json::from_slice::<ReviseRequest>(&req.body) else {
        return bad_request();
    };
    let result = if revise_req.card_id.as_str() == path_card {
        let Ok(mut ledger) = ledger.lock() else {
            return internal_error();
        };
        ledger.revise_body(revise_req, &MemberId::from(member_id))
    } else {
        Err(ReviseError::CardIdMismatch)
    };
    match result {
        Ok(outcome) => {
            logger.emit(log::Event::CardRevised {
                card: logger.id(path_card),
                actor: logger.id(member_id),
            });
            Response::json(200, &outcome)
        }
        Err(ReviseError::Unavailable) => internal_error(),
        Err(e) => Response::error(e.http_status(), &e, revise_error_code(&e)),
    }
}

/// 結果不明の確定（#1436）: `POST /v1/approvals/{card_id}/outcome`。身元・種類・版・
/// 状態の検査と、同じ確定の再送の扱いは台帳が行う。
fn handle_confirm_outcome(
    req: &Request,
    path_card: &str,
    ledger: &SharedLedger,
    logger: &log::Logger,
) -> Response {
    let Some(member_id) = header(req, MEMBER_ID_HEADER).filter(|v| !v.is_empty()) else {
        return bad_request();
    };
    let Some(kind) = header(req, MEMBER_KIND_HEADER).and_then(MemberKind::parse) else {
        return bad_request();
    };
    let Ok(confirm_req) = serde_json::from_slice::<ConfirmOutcomeRequest>(&req.body) else {
        return bad_request();
    };
    if confirm_req.card_id.as_str() != path_card {
        let e = ConfirmOutcomeError::CardIdMismatch;
        return Response::error(e.http_status(), &e, confirm_outcome_error_code(&e));
    }
    let Ok(mut ledger) = ledger.lock() else {
        return internal_error();
    };
    let version = |l: &ApprovalLedger| l.card(&CardId::from(path_card)).map(|c| c.card_version);
    let before = version(&ledger);
    match ledger.confirm_outcome(confirm_req, &MemberId::from(member_id), kind, now_ms()) {
        Ok(response) => {
            // 再送では版が動かない。
            if version(&ledger) != before {
                logger.emit(log::Event::OutcomeConfirmed {
                    card: logger.id(path_card),
                    actor: logger.id(member_id),
                });
            }
            Response::json(200, &response)
        }
        Err(ConfirmOutcomeError::Unavailable) => internal_error(),
        Err(e) => Response::error(e.http_status(), &e, confirm_outcome_error_code(&e)),
    }
}

/// 承認カードの読み取り（#332）: `GET /v1/approvals/{card_id}?actor={member_id}`。
/// 応答は [`ApprovalCardDetail`]。actor は
/// 記録用で、閲覧の可否は検査しない（認証の無いデモ用）。
fn handle_get_card(
    req: &Request,
    path_card: &str,
    ledger: &SharedLedger,
    logger: &log::Logger,
    mailer: Option<&mail::Mailer>,
) -> Response {
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    let Ok(ledger) = ledger.lock() else {
        return internal_error();
    };
    match ledger.card(&CardId::from(path_card)) {
        Some(card) => {
            logger.emit(log::Event::CardRead {
                card: logger.id(path_card),
                actor: logger.id(&actor),
            });
            let detail = ApprovalCardDetail {
                card: card.clone(),
                send_route: mail::send_route(mailer, card),
            };
            Response::json(200, &detail)
        }
        None => Response::error(404, &ReviseError::CardNotFound, log::Code::CardNotFound),
    }
}

/// 受け渡し（#89）: `POST /v1/approvals/{card_id}/handoffs`。Bot → Bot のタスクの
/// 受け渡しを、引き継ぎの 5 項目を持つ記録としてサーバーを通して行う。
///
/// - 受け入れも拒否（段数の上限・同じ 2 者の行き来）も **200 で返す**。拒否は
///   「依頼者にタスクを戻し、チャンネルへ知らせた」という業務結果であり、
///   HTTP の失敗（4xx）ではない（本文の `result` で受け入れ `"accepted"` と
///   拒否 `"refused"` を区別する）。
/// - 検査の失敗（カード無し・現在の担当でない・自己受け渡し・経路と本文の
///   card_id の不一致）は 4xx で、カードも受け渡し記録も変えない。
fn handle_handoffs(
    req: &Request,
    path_card: &str,
    ledger: &SharedLedger,
    logger: &log::Logger,
) -> Response {
    let Ok(handoff_req) = serde_json::from_slice::<HandoffRequest>(&req.body) else {
        return bad_request();
    };
    // 経路と本文の card_id は契約の check_path に従う。
    if let Err(e) = handoff_req.check_path(&pelway_contract::ids::CardId::from(path_card)) {
        return Response::error(e.http_status(), &e, handoff_error_code(&e));
    }

    // 検査・段数の計上・担当の移動（拒否時の依頼者への戻しを含む）を
    // ロックを持ったまま 1 回で行う。受け入れ・拒否どちらも 200 で、
    // 本文の `result`（accepted / refused）で区別する。
    match ledger.lock() {
        Ok(mut ledger) => match ledger.hand_off(handoff_req, now_ms()) {
            Ok(HandoffDecision::Accepted { record }) => {
                // 受け入れた: カード・from・to（仮名化）と段数（数値）だけ。
                logger.emit(log::Event::HandoffAccepted {
                    card: logger.id(record.card_id.as_str()),
                    from: logger.id(record.from.as_str()),
                    to: logger.id(record.to.as_str()),
                    depth: record.depth,
                });
                Response::json(200, &HandoffDecision::Accepted { record })
            }
            Ok(HandoffDecision::Refused { refusal }) => {
                // 拒否した: 担当を依頼者に戻した。通知の中身（本文・宛先）は
                // ログに出さない。
                logger.emit(log::Event::HandoffRefused {
                    card: logger.id(path_card),
                    from: logger.id(refusal.notification.from.as_str()),
                    to: logger.id(refusal.notification.to.as_str()),
                    depth: refusal.notification.depth,
                });
                Response::json(200, &HandoffDecision::Refused { refusal })
            }
            Err(HandoffError::Unavailable) => internal_error(),
            Err(e) => Response::error(e.http_status(), &e, handoff_error_code(&e)),
        },
        Err(_) => internal_error(),
    }
}

/// 担当変更（#335）。今の担当かどうかなどの検査は台帳が行う。ここでは、次の担当が
/// カードのチャンネルにいるかを保存部で調べて渡す。
fn handle_change_assignee(
    req: &Request,
    path_card: &str,
    ledger: &SharedLedger,
    store: &SharedDataStore,
    logger: &log::Logger,
) -> Response {
    let Some(member_id) = header(req, MEMBER_ID_HEADER).filter(|v| !v.is_empty()) else {
        return bad_request();
    };
    let Some(kind) = header(req, MEMBER_KIND_HEADER).and_then(MemberKind::parse) else {
        return bad_request();
    };
    let Ok(change_req) = serde_json::from_slice::<ChangeAssigneeRequest>(&req.body) else {
        return bad_request();
    };
    let reject = |e: &AssigneeError| Response::error(e.http_status(), e, assignee_error_code(e));
    if change_req.card_id.as_str() != path_card {
        return reject(&AssigneeError::CardIdMismatch);
    }
    // 台帳と保存部のロックは重ねない。カードのチャンネルは後から変わらない。
    let channel_id = match ledger.lock() {
        Ok(ledger) => ledger
            .card(&change_req.card_id)
            .map(|c| c.channel_id.clone()),
        Err(_) => return internal_error(),
    };
    let Some(channel_id) = channel_id else {
        return reject(&AssigneeError::CardNotFound);
    };
    let to_kind = match store.lock() {
        Ok(store) => store.channel(&channel_id).and_then(|c| {
            let member = c.members.iter().find(|m| m.member_id == change_req.to);
            member.map(|m| m.member_kind)
        }),
        Err(_) => return internal_error(),
    };
    let Ok(mut ledger) = ledger.lock() else {
        return internal_error();
    };
    let operator = MemberId::from(member_id);
    match ledger.change_assignee(change_req, &operator, kind, to_kind, now_ms()) {
        Ok(change) => {
            logger.emit(log::Event::AssigneeChanged {
                card: logger.id(path_card),
                from: logger.id(change.from.as_str()),
                to: logger.id(change.to.as_str()),
            });
            Response::json(200, &change)
        }
        Err(e) => reject(&e),
    }
}

/// 引き継ぎ欄の読み取り（#335）。actor の扱いは [`handle_get_card`] と同じ。
fn handle_get_handover(
    req: &Request,
    path_card: &str,
    ledger: &SharedLedger,
    logger: &log::Logger,
) -> Response {
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    let Ok(ledger) = ledger.lock() else {
        return internal_error();
    };
    let Some(handover) = ledger.handover(&CardId::from(path_card)) else {
        let e = AssigneeError::CardNotFound;
        return Response::error(e.http_status(), &e, assignee_error_code(&e));
    };
    logger.emit(log::Event::HandoverRead {
        card: logger.id(path_card),
        actor: logger.id(&actor),
    });
    Response::json(200, &handover)
}

/// 根拠記録の作成（QA-GDPR-02 の仮の経路）。要求からは ID・時刻・status・epoch を
/// 受け取らない（`deny_unknown_fields` で拒否）。正本はすべてサーバーが付ける。
/// `scope` と参照列（`*_ref`）は保存部が合成の参照形式だけを受け付け、形式に合わない
/// 値（本文や人物情報の自由文)は 400 で拒否する（作成応答・一覧に出さない）。
fn handle_create_basis_record(
    req: &Request,
    workspace: &str,
    store: &SharedDataStore,
    logger: &log::Logger,
) -> Response {
    let Ok(input) = serde_json::from_slice::<CreateBasisRecordRequest>(&req.body) else {
        return bad_request();
    };
    let workspace_pid = logger.id(workspace);
    let actor_pid = logger.id(input.actor.as_str());
    let Ok(mut store) = store.lock() else {
        return internal_error();
    };
    let record = match store.create_basis_record(
        &WorkspaceId::from(workspace),
        NewBasisRecord::from(input),
        now_ms(),
    ) {
        Ok(record) => record,
        // 参照形式以外の値(本文等の複製)は保存しない。列名は応答に出さない。
        Err(StoreError::InvalidReference { .. }) => return bad_request(),
        // create で NotFound・Conflict・ReplyGuardBlocked は起こらない(網羅のための安全側)。
        Err(
            StoreError::NotFound
            | StoreError::Conflict
            | StoreError::Unavailable
            | StoreError::ReplyGuardBlocked,
        ) => return internal_error(),
    };
    // 保存した: 仮名 ID・種別だけ。参照列（evidence_ref 等）の中身は出さない。
    logger.emit(log::Event::BasisRecordSaved {
        workspace: workspace_pid,
        basis: logger.id(record.basis_id.as_str()),
        actor: actor_pid,
        purpose: record.purpose_id,
    });
    Response::json(200, &record)
}

/// 根拠記録の読み取り（一覧）。合成の利用者 ID（actor）はクエリで受け取る（引数扱い）。
fn handle_list_basis_records(
    req: &Request,
    workspace: &str,
    store: &SharedDataStore,
    logger: &log::Logger,
) -> Response {
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    let workspace_pid = logger.id(workspace);
    let actor_pid = logger.id(&actor);
    let Ok(store) = store.lock() else {
        return internal_error();
    };
    let records = store.basis_records(&WorkspaceId::from(workspace));
    logger.emit(log::Event::BasisRecordsListed {
        workspace: workspace_pid,
        actor: actor_pid,
    });
    Response::json(200, &records)
}

/// 根拠記録の撤回（取得と同じ1操作の POST 1 回）。epoch を進め、`withdrawn_at`・
/// status をサーバー値で更新する。撤回後の読取・検索・AI 入力の拒否は QA-GDPR-03
/// の範囲（ここでは実装しない）。
fn handle_withdraw_basis_record(
    req: &Request,
    workspace: &str,
    basis_id: &str,
    store: &SharedDataStore,
    logger: &log::Logger,
) -> Response {
    let Ok(input) = serde_json::from_slice::<WithdrawBasisRecordRequest>(&req.body) else {
        return bad_request();
    };
    let workspace_pid = logger.id(workspace);
    let basis_pid = logger.id(basis_id);
    let actor_pid = logger.id(input.actor.as_str());
    let Ok(mut store) = store.lock() else {
        return internal_error();
    };
    match store.withdraw_basis_record(
        &WorkspaceId::from(workspace),
        &BasisId::from(basis_id),
        input.withdrawal_method_ref,
        now_ms(),
    ) {
        Ok(record) => {
            logger.emit(log::Event::BasisWithdrawn {
                workspace: workspace_pid,
                basis: basis_pid,
                actor: actor_pid,
                epoch: record.epoch,
            });
            Response::json(200, &record)
        }
        // 撤回方法の参照が合成の参照形式でなければ 400(状態は変えていない)。
        Err(StoreError::InvalidReference { .. }) => bad_request(),
        Err(StoreError::NotFound) => {
            Response::error(404, &HttpError::NotFound, log::Code::NotFound)
        }
        // 撤回で Conflict・ReplyGuardBlocked は起こらない(網羅のための安全側)。
        Err(StoreError::Conflict | StoreError::Unavailable | StoreError::ReplyGuardBlocked) => {
            internal_error()
        }
    }
}

/// 利用方針の作成（QA-GDPR-02 の仮の経路）。version・時刻はサーバー付け。
/// 変更前の版は保存部に証拠として残る。`source_scope` と `retention_policy_ref` は
/// 保存部が合成の参照形式だけを受け付け、形式に合わない値は 400 で拒否する。
fn handle_create_use_policy(
    req: &Request,
    workspace: &str,
    store: &SharedDataStore,
    logger: &log::Logger,
) -> Response {
    let Ok(input) = serde_json::from_slice::<CreateUsePolicyRequest>(&req.body) else {
        return bad_request();
    };
    let workspace_pid = logger.id(workspace);
    let actor_pid = logger.id(input.actor.as_str());
    let Ok(mut store) = store.lock() else {
        return internal_error();
    };
    let policy = match store.create_use_policy(
        &WorkspaceId::from(workspace),
        NewUsePolicy::from(input),
        now_ms(),
    ) {
        Ok(policy) => policy,
        Err(StoreError::InvalidReference { .. }) => return bad_request(),
        // create で NotFound・Conflict・ReplyGuardBlocked は起こらない(網羅のための安全側)。
        Err(
            StoreError::NotFound
            | StoreError::Conflict
            | StoreError::Unavailable
            | StoreError::ReplyGuardBlocked,
        ) => return internal_error(),
    };
    logger.emit(log::Event::UsePolicySaved {
        workspace: workspace_pid,
        actor: actor_pid,
        purpose: policy.purpose_id,
        version: policy.version,
    });
    Response::json(200, &policy)
}

/// 利用方針の読み取り（一覧。変更前の版を含む）。actor はクエリで受け取る。
fn handle_list_use_policies(
    req: &Request,
    workspace: &str,
    store: &SharedDataStore,
    logger: &log::Logger,
) -> Response {
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    let workspace_pid = logger.id(workspace);
    let actor_pid = logger.id(&actor);
    let Ok(store) = store.lock() else {
        return internal_error();
    };
    let policies = store.use_policies(&WorkspaceId::from(workspace));
    logger.emit(log::Event::UsePoliciesListed {
        workspace: workspace_pid,
        actor: actor_pid,
    });
    Response::json(200, &policies)
}

/// チャンネルの承認カードの ID の一覧（#1623）。
fn handle_list_channel_approvals(
    req: &Request,
    channel: &str,
    store: &SharedDataStore,
    ledger: &SharedLedger,
    logger: &log::Logger,
) -> Response {
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    let channel_id = ChannelId::from(channel);
    // 保存部と台帳のロックは重ねない。
    match store.lock() {
        Ok(store) => {
            let actor = MemberId::from(actor.as_str());
            if store.readable_channel(&actor, &channel_id).is_none() {
                return attachments::not_found();
            }
        }
        Err(_) => return internal_error(),
    }
    let Ok(ledger) = ledger.lock() else {
        return internal_error();
    };
    let ids = ledger.channel_card_ids(&channel_id);
    logger.emit(log::Event::ChannelApprovalsListed {
        channel: logger.id(channel),
        actor: logger.id(&actor),
    });
    Response::json(200, &ids)
}

/// チャンネルの AI Bot の状態（#1747）。
/// 判断待ちの記録はどの AI Bot のものかを持たないので、このサーバーが動かす AI Bot の分とする。
/// 動かしていない AI Bot は待機中になる。
fn handle_bot_status(
    req: &Request,
    channel: &str,
    store: &SharedDataStore,
    ledger: &SharedLedger,
    runner: Option<&pelway_runner::Runner>,
    logger: &log::Logger,
) -> Response {
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    let channel_id = ChannelId::from(channel);
    let bots: Vec<MemberId> = {
        let Ok(store) = store.lock() else {
            return internal_error();
        };
        let actor = MemberId::from(actor.as_str());
        let Some(channel) = store.readable_channel(&actor, &channel_id) else {
            return attachments::not_found();
        };
        let members = channel.members.iter();
        members
            .filter(|m| m.member_kind == MemberKind::Bot)
            .map(|m| m.member_id.clone())
            .collect()
    };
    let mut statuses = Vec::with_capacity(bots.len());
    for member_id in bots {
        let (mut working, mut waiting) = (0, 0);
        if let Some(runner) = runner.filter(|r| r.bot_member_id() == &member_id) {
            // 作業中を先に数える。逆だと、間に案ができた依頼がどちらにも入らない。
            let Some(count) = runner.working_count(&channel_id) else {
                return internal_error();
            };
            let Ok(ledger) = ledger.lock() else {
                return internal_error();
            };
            working = u32::try_from(count).unwrap_or(u32::MAX);
            waiting = u32::try_from(ledger.channel_waiting_count(&channel_id)).unwrap_or(u32::MAX);
        }
        statuses.push(BotStatus {
            member_id,
            working,
            waiting,
        });
    }
    logger.emit(log::Event::BotStatusRead {
        channel: logger.id(channel),
        actor: logger.id(&actor),
    });
    Response::json(200, &statuses)
}

/// 判断待ち一覧の読み取り（#88 の仮の経路 `GET /v1/workspaces/{id}/inbox`）。
/// 一覧用のデータは保存せず、台帳の承認カード（状態のテーブル）を検索して
/// その場で組み立てる（[`pelway_contract::inbox::build_inbox`]）。表示対象の
/// メンバーはクエリ `actor`（合成の利用者 ID。QA-GDPR-02 の仮経路と同じ受け取り）。
fn handle_inbox(
    req: &Request,
    workspace: &str,
    ledger: &SharedLedger,
    logger: &log::Logger,
) -> Response {
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    let workspace_pid = logger.id(workspace);
    let actor_pid = logger.id(&actor);
    let Ok(ledger) = ledger.lock() else {
        return internal_error();
    };
    let inbox = ledger.inbox(
        &WorkspaceId::from(workspace),
        &MemberId::from(actor.as_str()),
    );
    logger.emit(log::Event::InboxListed {
        workspace: workspace_pid,
        actor: actor_pid,
    });
    Response::json(200, &inbox)
}

/// A/B 決定の判断待ちの作成（#328）。`decision_id`・`version`・`waiting_since` は
/// サーバーが付ける（要求に入れても `deny_unknown_fields` で 400）。workspace は
/// 経路から取り、本文の値とは照合しない（本文には workspace 欄が無い）。
/// 作る人は合成ヘッダーで受け、対象チャンネルを読めなければ 404。
/// 論点・選択肢の検査は台帳の [`ApprovalLedger::create_decision`] が行う。
fn handle_create_decision(
    req: &Request,
    workspace: &str,
    store: &SharedDataStore,
    ledger: &SharedLedger,
    logger: &log::Logger,
) -> Response {
    let Some((member_id, _)) = member_headers(req) else {
        return bad_request();
    };
    let Ok(input) = serde_json::from_slice::<CreateDecisionRequest>(&req.body) else {
        return bad_request();
    };
    // 保存部と台帳のロックは重ねない。
    match store.lock() {
        Ok(store) => {
            let channel = store.readable_channel(&MemberId::from(member_id), &input.channel_id);
            if channel.is_none_or(|channel| channel.workspace_id.as_str() != workspace) {
                return attachments::not_found();
            }
        }
        Err(_) => return internal_error(),
    }
    let workspace_pid = logger.id(workspace);
    let Ok(mut ledger) = ledger.lock() else {
        return internal_error();
    };
    match ledger.create_decision(WorkspaceId::from(workspace), input, now_ms()) {
        Ok(card) => {
            // 判断待ちを作った: workspace・判断待ち・決定者（仮名化）だけ。
            // 論点・選択肢の本文はログに出さない。
            logger.emit(log::Event::DecisionCreated {
                workspace: workspace_pid,
                decision: logger.id(card.decision_id.as_str()),
                decider: logger.id(card.decider.as_str()),
            });
            Response::json(200, card)
        }
        Err(e) => Response::error(e.http_status(), &e, create_decision_error_code(&e)),
    }
}

/// A/B 決定の確定（#328）。確定要求を出す人（操作者）は合成ヘッダーで受け、
/// 台帳が判断待ちの決定者であることを確かめる（違えば 403 `not_decider`）。
/// 版の検査・確定後の変更の拒否・同じ選択の冪等リプレイは台帳が行う。
fn handle_decide(
    req: &Request,
    path_decision: &str,
    ledger: &SharedLedger,
    logger: &log::Logger,
    runner: Option<&pelway_runner::Runner>,
) -> Response {
    // 認証は無い（デモ用）。合成ヘッダーで確定する人を受ける（approve と同じ受け取り）。
    let Some(member_id) = header(req, MEMBER_ID_HEADER).filter(|v| !v.is_empty()) else {
        return bad_request();
    };
    let Some(kind) = header(req, MEMBER_KIND_HEADER) else {
        return bad_request();
    };
    // 種類は仕様 04 §2 の 4 値。身元の検査（決定者との一致）は member_id だけで行い、
    // kind は形式だけ検証する。
    if MemberKind::parse(kind).is_none() {
        return bad_request();
    }

    let Ok(decide_req) = serde_json::from_slice::<DecideRequest>(&req.body) else {
        return bad_request();
    };
    // 経路と本文の decision_id の一致は HTTP 層で確かめる（comments と同じ 422）。
    if decide_req.decision_id.as_str() != path_decision {
        let e = DecisionError::DecisionIdMismatch;
        return Response::error(e.http_status(), &e, decide_error_code(&e));
    }

    // 検査・確定・決定記録の保存をロックを持ったまま 1 回で行う。
    let Ok(mut ledger) = ledger.lock() else {
        return internal_error();
    };
    // この要求で新しく確定したときだけ出来事を出す（冪等リプレイでは出さない。
    // approve の疑似送信と同じ考え方）。
    let card = ledger.decision(&decide_req.decision_id);
    let was_pending = card.is_some_and(|c| c.outcome.is_none());
    // runner への通知に渡す依頼メッセージ参照（ロックを離してから使う）。
    let request_message_id = card.map(|c| c.request_message_id.clone());
    let operator = MemberId::from(member_id);
    let decided = ledger.decide(decide_req, &operator, now_ms());
    drop(ledger);
    match decided {
        Ok(outcome) => {
            if was_pending {
                // 確定した: 判断待ち・決定者（仮名化）だけ。選んだ選択肢の中身は出さない。
                logger.emit(log::Event::DecisionConfirmed {
                    decision: logger.id(outcome.decision_id.as_str()),
                    decider: logger.id(outcome.decider.as_str()),
                });
                // 新しく確定した決定だけ runner に知らせ、メール下書きの生成を
                // 進める（#330）。台帳のロックを離してから呼ぶ。
                if let (Some(runner), Some(request_message_id)) = (runner, request_message_id) {
                    runner.on_decision_made(&request_message_id, &outcome);
                }
            }
            Response::json(200, &outcome)
        }
        Err(e) => Response::error(e.http_status(), &e, decide_error_code(&e)),
    }
}

/// A/B 決定の判断待ち一覧（#328）。一覧用のデータは保存せず、台帳の判断待ち
/// （状態のテーブル）を検索してその場で組み立てる。表示対象のメンバーはクエリ
/// `actor`（inbox と同じ受け取り）。確定済みは出ない。待ち時間は台帳が
/// `waiting_since` から出す（期限ではない）。
fn handle_list_decisions(
    req: &Request,
    workspace: &str,
    ledger: &SharedLedger,
    logger: &log::Logger,
) -> Response {
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    let workspace_pid = logger.id(workspace);
    let actor_pid = logger.id(&actor);
    let Ok(ledger) = ledger.lock() else {
        return internal_error();
    };
    let items = ledger.pending_decisions(
        &WorkspaceId::from(workspace),
        &MemberId::from(actor.as_str()),
        now_ms(),
    );
    logger.emit(log::Event::DecisionsListed {
        workspace: workspace_pid,
        actor: actor_pid,
    });
    Response::json(200, &items)
}

/// チャンネル一覧（#327）。`GET /v1/workspaces/{workspace_id}/channels`。
/// actor はクエリ（ほかの GET 経路と同じ）。参加していないチャンネルの見せ方は
/// [`DataStore::listed_channels`]。未知の workspace では空の一覧。
fn handle_list_channels(
    req: &Request,
    workspace: &str,
    store: &SharedDataStore,
    logger: &log::Logger,
) -> Response {
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    let workspace_pid = logger.id(workspace);
    let actor_pid = logger.id(&actor);
    let Ok(store) = store.lock() else {
        return internal_error();
    };
    let actor = MemberId::from(actor.as_str());
    let channels = store.listed_channels(&actor, &WorkspaceId::from(workspace));
    logger.emit(log::Event::ChannelsListed {
        workspace: workspace_pid,
        actor: actor_pid,
    });
    Response::json(200, &channels)
}

/// チャンネル情報（#327）。`GET /v1/channels/{channel_id}`。無いチャンネルと、actor に見せない
/// チャンネルは 404。
fn handle_get_channel(
    req: &Request,
    path_channel: &str,
    store: &SharedDataStore,
    logger: &log::Logger,
) -> Response {
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    let channel_pid = logger.id(path_channel);
    let actor_pid = logger.id(&actor);
    let Ok(store) = store.lock() else {
        return internal_error();
    };
    let actor = MemberId::from(actor.as_str());
    match store.listed_channel(&actor, &ChannelId::from(path_channel)) {
        Some(channel) => {
            logger.emit(log::Event::ChannelRead {
                channel: channel_pid,
                actor: actor_pid,
            });
            Response::json(200, &channel)
        }
        None => Response::error(404, &HttpError::NotFound, log::Code::NotFound),
    }
}

fn member_headers(req: &Request) -> Option<(&str, MemberKind)> {
    let id = header(req, MEMBER_ID_HEADER).filter(|v| !v.is_empty())?;
    let kind = MemberKind::parse(header(req, MEMBER_KIND_HEADER)?)?;
    Some((id, kind))
}

/// reply-guard のチャンネル設定の変更（#453）。チャンネル管理者とみなされる
/// 人間の操作者だけ。操作者の ID と種別の組はサーバー側のメンバー記録と照合し、
/// 緩和できるのは大量貼り付けの観点だけ（緩和対象外の検査は [`ReplyGuardSettings`]
/// 側の適用で保つ）。
fn handle_set_reply_guard_settings(
    req: &Request,
    path_channel: &str,
    store: &SharedDataStore,
) -> Response {
    let Some((member_id, member_kind)) = member_headers(req) else {
        return bad_request();
    };
    let Ok(settings) = serde_json::from_slice::<ReplyGuardSettings>(&req.body) else {
        return bad_request();
    };
    let Ok(mut store) = store.lock() else {
        return internal_error();
    };
    let channel_id = ChannelId::from(path_channel);
    match store.set_reply_guard_settings(
        &channel_id,
        &MemberId::from(member_id),
        member_kind,
        settings,
    ) {
        Ok(settings) => Response::json(200, &settings),
        Err(error) => reply_guard_settings_error(error),
    }
}

/// reply-guard の今の設定と、最後に設定した操作者（#1690）。見られるのは、
/// 変更できる操作者と同じ。
fn handle_get_reply_guard_settings(
    req: &Request,
    path_channel: &str,
    store: &SharedDataStore,
) -> Response {
    let Some((member_id, member_kind)) = member_headers(req) else {
        return bad_request();
    };
    let Ok(store) = store.lock() else {
        return internal_error();
    };
    match store.reply_guard_settings_state(
        &ChannelId::from(path_channel),
        &MemberId::from(member_id),
        member_kind,
    ) {
        Ok(state) => Response::json(200, &state),
        Err(error) => reply_guard_settings_error(error),
    }
}

fn reply_guard_settings_error(error: ReplyGuardSettingsError) -> Response {
    match error {
        ReplyGuardSettingsError::ChannelNotFound => {
            Response::error(404, &HttpError::NotFound, log::Code::NotFound)
        }
        ReplyGuardSettingsError::Forbidden => {
            Response::error(403, &HttpError::Forbidden, log::Code::Forbidden)
        }
    }
}

/// メッセージ投稿（#327。04 §3 の `POST /v1/channels/{id}/messages`）。投稿者は
/// 合成ヘッダー、`purpose_id` は P01（指定参加者への保存・配送）に固定。
/// 無いチャンネルと、投稿者が参加していないチャンネルは 404。同じ `client_msg_id` の再送は冪等、
/// 違う内容は 409。添付を付けた投稿は、参加している人だけができる（[`uploads::check_uploader`]）。
fn handle_post_message(
    req: &Request,
    path_channel: &str,
    store: &SharedDataStore,
    logger: &log::Logger,
    integrations: &Integrations,
) -> Response {
    let Some((member_id, member_kind)) = member_headers(req) else {
        return bad_request();
    };
    let channel_id = ChannelId::from(path_channel);
    let author_id = MemberId::from(member_id);
    let check_uploader = |store: &DataStore| {
        let channel = store.readable_channel(&author_id, &channel_id);
        uploads::check_uploader(channel, &author_id, member_kind)
    };

    let (post_req, files) = match (&req.upload, &integrations.attachments) {
        (Some(upload), Some(attachments)) => {
            // 本文を読む前に確かめる。
            let checked = match store.lock() {
                Ok(store) => check_uploader(&store),
                Err(_) => return internal_error(),
            };
            let received = checked.and_then(|workspace_id| {
                let is_sent = |message: &PostMessageRequest| {
                    store.lock().is_ok_and(|store| {
                        store.is_sent(&workspace_id, &author_id, &message.client_msg_id)
                    })
                };
                attachments.receive(&workspace_id, uploads::content_type(req), upload, is_sent)
            });
            match received {
                Ok(received) => received,
                Err(response) => return response,
            }
        }
        _ => match serde_json::from_slice::<PostMessageRequest>(&req.body) {
            Ok(post_req) => (post_req, vec![]),
            Err(_) => return bad_request(),
        },
    };
    let channel_pid = logger.id(path_channel);
    let author_pid = logger.id(member_id);
    let (response, posted) = {
        let Ok(mut store) = store.lock() else {
            return internal_error();
        };
        // 受け取っている間に、メンバーから外れたかもしれない。
        if req.upload.is_some()
            && let Err(response) = check_uploader(&store)
        {
            return response;
        }
        let Some((workspace_id, channel_id)) = store
            .readable_channel(&author_id, &channel_id)
            .map(|c| (c.workspace_id.clone(), c.channel_id.clone()))
        else {
            return Response::error(404, &HttpError::NotFound, log::Code::NotFound);
        };
        // PostgreSQL の TEXT は NUL を保存できない。保存先の有無で結果が変わらないように、ここで断る。
        let texts = [
            Some(post_req.body.as_str()),
            Some(post_req.client_msg_id.as_str()),
            post_req.thread_root.as_ref().map(|id| id.as_str()),
        ];
        if texts.into_iter().flatten().any(|text| text.contains('\0')) {
            return bad_request();
        }
        let input = NewMessage {
            workspace_id,
            channel_id,
            author_id,
            member_kind,
            purpose_id: PurposeId::P01,
            body: post_req.body,
            thread_root: post_req.thread_root,
            client_msg_id: Some(post_req.client_msg_id),
            attachments: files
                .iter()
                .map(|(name, staged)| NewAttachment {
                    name: name.clone(),
                    staged: staged.id().clone(),
                    origin_ref: None,
                })
                .collect(),
        };
        match store.post_message(input, now_ms()) {
            Ok(message) => {
                // ログは仮名と種別だけ（本文・client_msg_id は出さない）。
                logger.emit(log::Event::MessagePosted {
                    channel: channel_pid,
                    author: author_pid,
                    member_kind: member_kind.into(),
                });
                (Response::json(200, &message), Some(message))
            }
            // 同じ client_msg_id の再投稿だが内容が違う（04 §2 の 409）。
            Err(StoreError::Conflict) => (
                Response::error(409, &HttpError::Conflict, log::Code::Conflict),
                None,
            ),
            // 検査で止めた発言は保存しない。AI へ返すのは固定の汎用文だけで、
            // 分類・パターン・一致位置・元の本文は応答にもログにも入れない。
            Err(StoreError::ReplyGuardBlocked) => (
                Response::error(
                    422,
                    &HttpError::ReplyGuardBlocked {
                        message: REPLY_GUARD_AI_REJECTION,
                    },
                    log::Code::ReplyGuardBlocked,
                ),
                None,
            ),
            // Unavailable は保存先で確定できなかった投稿。同じ client_msg_id で送り直せる。
            // NotFound は、チャンネルがあるのに workspace が未登録という内部の不整合。
            Err(StoreError::Unavailable | StoreError::NotFound) => (internal_error(), None),
            // 使えない一時添付か転送元を指した投稿。一時添付の ID はサーバーがこの要求の中で
            // 付けるので、いまの入口からは起こらない。
            Err(StoreError::InvalidReference { .. }) => (bad_request(), None),
        }
    };
    // runner-lite（#329）: 保存が済んでロックを離してからメンションを通知する。
    // runner の LLM 呼び出しがこのロックを長く持つことはない。
    if let (Some(runner), Some(message)) = (&integrations.runner, posted) {
        let _ = runner.on_message_posted(&message);
    }
    response
}

/// メッセージ取得（#327）。`after_seq` より後・`before_seq` より前を seq の
/// 昇順で最大 `limit` 件返す（ポーリングは `after_seq` で差分だけを取る）。
/// 数値でないクエリは 400、無いチャンネルと actor が参加していないチャンネルは 404。
/// actor がいま読めない発言と添付の参照は除く。
fn handle_list_channel_messages(
    req: &Request,
    path_channel: &str,
    store: &SharedDataStore,
    logger: &log::Logger,
    attachments: Option<&attachments::Attachments>,
) -> Response {
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    let channel_pid = logger.id(path_channel);
    let actor_pid = logger.id(&actor);
    let actor_id = MemberId::from(actor.as_str());
    let mut after_seq = None;
    let mut before_seq = None;
    let mut limit = None;
    for (key, slot) in [
        ("after_seq", &mut after_seq),
        ("before_seq", &mut before_seq),
        ("limit", &mut limit),
    ] {
        if let Some(v) = query_param(&req.path, key) {
            let Ok(n) = v.parse::<u64>() else {
                return bad_request();
            };
            *slot = Some(n);
        }
    }
    let Ok(store) = store.lock() else {
        return internal_error();
    };
    let channel_id = ChannelId::from(path_channel);
    let Some(messages) = store.readable_messages(&actor_id, &channel_id, after_seq, before_seq)
    else {
        return attachments::not_found();
    };
    let messages: Vec<_> = messages
        .take(limit.unwrap_or(u64::MAX) as usize)
        .map(|message| {
            if message.attachments.is_empty() {
                return Cow::Borrowed(message);
            }
            let mut shown = message.clone();
            shown.attachments.retain(|saved| {
                attachments
                    .is_some_and(|a| a.readable(&store, &actor_id, message, &saved.attachment_id))
            });
            Cow::Owned(shown)
        })
        .collect();
    logger.emit(log::Event::MessagesListed {
        channel: channel_pid,
        actor: actor_pid,
    });
    Response::json(200, &messages)
}

fn reason_phrase(status: u16) -> &'static str {
    match status {
        200 => "OK",
        204 => "No Content",
        400 => "Bad Request",
        403 => "Forbidden",
        404 => "Not Found",
        405 => "Method Not Allowed",
        408 => "Request Timeout",
        409 => "Conflict",
        413 => "Payload Too Large",
        415 => "Unsupported Media Type",
        422 => "Unprocessable Entity",
        431 => "Request Header Fields Too Large",
        500 => "Internal Server Error",
        503 => "Service Unavailable",
        507 => "Insufficient Storage",
        _ => "Unknown",
    }
}

fn write_response(stream: &mut TcpStream, resp: &Response) {
    let mut head = format!(
        "HTTP/1.1 {} {}\r\n",
        resp.status,
        reason_phrase(resp.status)
    );
    if resp.json_content_type {
        head.push_str("Content-Type: application/json\r\n");
    }
    for (name, value) in &resp.headers {
        head.push_str(&format!("{name}: {value}\r\n"));
    }
    // RFC 9110 §8.6: 204（と 1xx）に Content-Length を送ってはならない。
    // このサーバーが 204 を返すのは preflight だけで、本文は常に空。
    if resp.status != 204 {
        head.push_str(&format!("Content-Length: {}\r\n", resp.body.len()));
    }
    head.push_str("Connection: close\r\n\r\n");
    let _ = stream.write_all(head.as_bytes());
    // 受け取らない相手に、同時に送る数とメモリを持たせ続けない。
    let deadline = deadline_at(std::time::Instant::now(), attachments::TRANSFER_DEADLINE);
    let mut rest = resp.body.as_slice();
    while !rest.is_empty() {
        let left = deadline.saturating_duration_since(std::time::Instant::now());
        if left.is_zero() || stream.set_write_timeout(Some(left)).is_err() {
            break;
        }
        match stream.write(rest) {
            Ok(sent) if sent > 0 => rest = &rest[sent..],
            Err(err) if err.kind() == std::io::ErrorKind::Interrupted => {}
            _ => break,
        }
    }
    let _ = stream.flush();
    // 応答を先に届かせる（Connection: close）。読み捨てはこの後。
    let _ = stream.shutdown(std::net::Shutdown::Write);
}

#[cfg(test)]
mod tests {
    use std::sync::{Arc, Mutex};

    use pelway_contract::ledger::ApprovalLedger;

    use super::{ServeError, SharedLedger, serve_with_logger_salt_from};
    use crate::log::{LogSink, MemorySink};

    // (s2) salt の取得が失敗する状態では、ログ付きのサーバー起動は Err を返し、
    // 待ち受けを始めない（salt の取得は bind より前。フォールバックなし）。
    // 元は結合テスト（tests/no_body_logs.rs）だったが、salt の採取元を受けるこの入口を
    // クレート外に公開しない（pub(crate)）形にしたため、ここに移した。
    #[test]
    fn serve_with_failing_salt_source_returns_err_without_listening() {
        let ledger: SharedLedger = Arc::new(Mutex::new(ApprovalLedger::new()));
        let sink = Arc::new(MemorySink::new());
        let res = serve_with_logger_salt_from(
            "127.0.0.1:0".parse().unwrap(),
            Arc::clone(&ledger),
            Arc::clone(&sink) as Arc<dyn LogSink>,
            || Err(std::io::ErrorKind::NotFound.into()),
        );
        // Err の時点でリスナーは立っていない（salt の取得は bind の前。
        // Ok が返る場合のみ待ち受けを始める）。
        let err = res
            .map(|_| ())
            .expect_err("salt の取得に失敗したら起動は Err");
        match err {
            ServeError::Io(e) => {
                assert_eq!(e.kind(), std::io::ErrorKind::NotFound);
            }
            other => panic!("salt 由来の Io エラーではない: {other:?}"),
        }
        assert!(sink.lines().is_empty());
    }

    // GET の `actor` クエリは %XX をデコードしてから member_id と照合する
    // （POST の x-pelway-member-id（素の値）と同じ人を指す。#333 PR-1 点検）。
    #[test]
    fn query_param_decodes_percent_encoding() {
        assert_eq!(
            super::query_param_decoded("/p?actor=m%2Bops", "actor").as_deref(),
            Some("m+ops")
        );
        assert_eq!(
            super::query_param_decoded("/p?actor=%2", "actor").as_deref(),
            Some("%2")
        );
        // %FF は UTF-8 として無効 → None（lossy なら U+FFFD になり別 ID と衝突する）
        assert_eq!(super::query_param_decoded("/p?actor=m%FF", "actor"), None);
        // 最初の一致が decode 失敗なら後続の同名パラメータで回避できない
        assert_eq!(
            super::query_param_decoded("/p?actor=m%FF&actor=m%2Bops", "actor"),
            None
        );
        // デコード後の前後の空白は削る（POST ヘッダーの OWS trim と同じ結果にする）
        assert_eq!(
            super::query_param_decoded("/p?actor=%20m%2Bops%20", "actor").as_deref(),
            Some("m+ops")
        );
        // member_id 以外のパラメータは decode しない（素の `query_param` のまま）
        assert_eq!(
            super::query_param("/p?limit=%FF", "limit").as_deref(),
            Some("%FF")
        );
    }

    /// 生の HTTP/1.1 POST を 1 回送り、(状態コード, 本文) を返す。接続先はループバックだけ。
    fn http_post(
        addr: std::net::SocketAddr,
        path: &str,
        headers: &[(&str, &str)],
        body: &[u8],
    ) -> (u16, String) {
        use std::io::{Read, Write};
        use std::net::{Shutdown, TcpStream};

        let mut stream = TcpStream::connect(addr).expect("connect 127.0.0.1");
        let mut req = format!("POST {path} HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n");
        for (k, v) in headers {
            req.push_str(&format!("{k}: {v}\r\n"));
        }
        req.push_str(&format!("Content-Length: {}\r\n\r\n", body.len()));
        stream.write_all(req.as_bytes()).expect("write head");
        stream.write_all(body).expect("write body");
        let _ = stream.shutdown(Shutdown::Write);
        let mut buf = String::new();
        stream.read_to_string(&mut buf).expect("read response");
        let status = buf
            .split_whitespace()
            .nth(1)
            .and_then(|s| s.parse().ok())
            .expect("status line");
        let resp_body = buf.split("\r\n\r\n").nth(1).unwrap_or("").to_owned();
        (status, resp_body)
    }

    // (s5) 本番の入口の実体（serve_with_logger_urandom から呼ばれる
    // serve_with_logger_salt_from）が、渡された salt を本当に
    // 仮名化に使っていること。決まった中身の 32 バイトの salt を渡して入口から
    // ログを出し、ログの仮名が同じ salt で別に計算した仮名と一致することを確かめる。
    // （入口が受け取った salt を捨てて 0 埋めの salt を Logger に渡す改変では落ちる。）
    #[test]
    fn entry_uses_given_salt_for_log_pseudonyms() {
        use pelway_contract::pseudonym::pseudonymize;

        // 決まった中身の salt（32 バイト）。
        const KNOWN_SALT: &[u8; crate::log::SALT_BYTES] = b"known-salt-for-entry-test-012345";

        let ledger: SharedLedger = Arc::new(Mutex::new(ApprovalLedger::new()));
        let sink = Arc::new(MemorySink::new());
        let server = serve_with_logger_salt_from(
            "127.0.0.1:0".parse().unwrap(),
            Arc::clone(&ledger),
            Arc::clone(&sink) as Arc<dyn LogSink>,
            || Ok(*KNOWN_SALT),
        )
        .expect("serve with known salt");
        let addr = server.local_addr();

        // 入口からログを出す。本文を不正な JSON にして 400 になる要求でも、
        // request_received の card 仮名は出る（route が要求受け付け時点で出す）。
        // 経路は契約の定数（COMMENTS_PATH）から作る。
        let (status, _) = http_post(
            addr,
            &pelway_contract::approval::comments_path(&"card-s5-entry".into()),
            &[
                ("x-pelway-member-id", "m-human-s5"),
                ("x-pelway-member-kind", "human"),
            ],
            b"not-json",
        );
        assert_eq!(status, 400);

        let lines = sink.lines();
        let joined = lines.join("\n");
        assert!(!joined.is_empty(), "入口からログが出ていない");
        assert!(
            !joined.contains("card-s5-entry"),
            "生の card_id がログにある: {joined}"
        );
        // 同じ salt で別に計算した仮名と、ログの request_received の仮名が一致する。
        let expected = pseudonymize(KNOWN_SALT, "card-s5-entry");
        let mut request_card = None;
        for line in &lines {
            let v: serde_json::Value = serde_json::from_str(line).expect("each log line is JSON");
            if v["kind"] == "request_received" {
                request_card = v["card"].as_str().map(str::to_owned);
            }
        }
        let request_card = request_card.expect("request_received がある");
        assert_eq!(
            request_card, expected,
            "入口のログの仮名が同じ salt で別に計算した仮名と一致しない"
        );
    }
}
