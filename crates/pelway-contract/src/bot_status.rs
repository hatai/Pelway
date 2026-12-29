//! チャンネルの AI Bot が今なにをしているか（#1747）。依頼や下書きの本文と宛先を入れる欄は持たせない。

use crate::ids::{ChannelId, MemberId};

/// チャンネルの AI Bot の状態の一覧（`GET`、クエリ `actor` が必須）。参加者にだけ返す。
pub const CHANNEL_BOT_STATUS_PATH: &str = "/v1/channels/{channel_id}/bot-status";

/// [`CHANNEL_BOT_STATUS_PATH`] の `{channel_id}` を差し替えて、要求に使う実際の経路を作る。
#[must_use]
pub fn channel_bot_status_path(channel_id: &ChannelId) -> String {
    CHANNEL_BOT_STATUS_PATH.replace("{channel_id}", channel_id.as_str())
}

/// AI Bot 1 体の状態。依頼は並行して進むので、作業中と判断待ちは同時にありうる。どちらも 0 なら待機中。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
pub struct BotStatus {
    pub member_id: MemberId,
    /// 案か下書きを作っている依頼の数。
    pub working: u32,
    /// 人の判断（A/B 案の決定、メールの承認、送信結果の確定）を待っているものの数。
    pub waiting: u32,
}
