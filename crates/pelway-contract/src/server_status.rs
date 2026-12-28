//! サーバーの状態。データベースを安全に使えないときの安全モード（ADR 0024、#790）と、台本モード（#336）。

/// サーバーの状態を問う API のパス（`GET`）。安全モードでも応じる唯一の経路。
pub const SERVER_STATUS_PATH: &str = "/v1/server/status";

/// サーバーの状態。エラーの文・パス・接続先を入れる欄は持たせない。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(tag = "status", rename_all = "snake_case"))]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
pub enum ServerStatus {
    Ready {
        /// AI Bot の応答の出どころ。AI Bot を動かしていないサーバーでは `None`。
        llm: Option<LlmMode>,
    },
    /// データベースを使わずに止まっている。ほかの API はすべて断る。
    SafeMode { reason: SafeModeReason },
}

/// AI Bot の応答の出どころ。提供元の名前や接続先は載せない。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
pub enum LlmMode {
    /// 台本モード。LLM を呼ばず、固定の応答を返す。
    Script,
    /// LLM を呼ぶ。失敗した呼び出しだけ、固定の応答で進める。
    Live,
}

impl LlmMode {
    /// 応答に出すのと同じ語。
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Script => "script",
            Self::Live => "live",
        }
    }
}

/// 安全モードに入った理由の語。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
pub enum SafeModeReason {
    /// データベースの移行の版が、サーバーの知る最新より新しい。
    DbTooNew,
    /// 移行の版を確かめられないか、移行を当てられなかった。
    MigrationFailed,
    /// 移行は済んだが、保存した内容を読み戻せなかった。空のデータベースに初期状態を
    /// 保存できなかったときも含む。
    LoadFailed,
}

impl SafeModeReason {
    /// 応答に出すのと同じ語。
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Self::DbTooNew => "db_too_new",
            Self::MigrationFailed => "migration_failed",
            Self::LoadFailed => "load_failed",
        }
    }
}
