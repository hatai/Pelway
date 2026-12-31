//! チャンネルとメッセージ。04 §2・§3 の `messages` と `POST/GET /v1/channels/{id}/messages`。

use crate::ids::{AttachmentId, ChannelId, ClientMsgId, MemberId, MessageId, WorkspaceId};
use crate::member::{ChannelMember, MemberKind};

/// チャンネル一覧 API のパス（workspace ごとの集合。一覧は `GET`）。
/// デモでは workspace の下に置く（判断待ち一覧 `DECISIONS_PATH` と同じ形）。
pub const CHANNELS_PATH: &str = "/v1/workspaces/{workspace_id}/channels";

/// チャンネル情報 API のパス（`GET`。channel を直接指す経路）。
pub const CHANNEL_PATH: &str = "/v1/channels/{channel_id}";

/// メッセージの投稿・取得 API のパス（04 §3 の
/// `POST/GET /v1/channels/{id}/messages`。投稿は `POST`、取得は `GET`）。
pub const CHANNEL_MESSAGES_PATH: &str = "/v1/channels/{channel_id}/messages";

/// 発言の添付をダウンロードする API のパス（`GET`）。添付は発言の投稿と同じ要求で送るので、
/// アップロードだけの経路は無い。
pub const CHANNEL_ATTACHMENT_PATH: &str = "/v1/channels/{channel_id}/attachments/{attachment_id}";

/// reply-guard のチャンネル設定 API のパス（#453。緩和の変更は `POST`）。
pub const CHANNEL_REPLY_GUARD_SETTINGS_PATH: &str =
    "/v1/channels/{channel_id}/reply-guard-settings";

/// [`CHANNELS_PATH`] の `{workspace_id}` を差し替えて、要求に使う実際の経路を作る。
/// サーバー（`pelway-http`）の経路判定もテストもこの関数で経路を作り、
/// 文字列リテラルで書き写さない（Issue #91）。
#[must_use]
pub fn channels_path(workspace_id: &WorkspaceId) -> String {
    CHANNELS_PATH.replace("{workspace_id}", workspace_id.as_str())
}

/// [`CHANNEL_PATH`] の `{channel_id}` を差し替えて、要求に使う実際の経路を作る。
#[must_use]
pub fn channel_path(channel_id: &ChannelId) -> String {
    CHANNEL_PATH.replace("{channel_id}", channel_id.as_str())
}

/// [`CHANNEL_MESSAGES_PATH`] の `{channel_id}` を差し替えて、要求に使う実際の
/// 経路を作る。
#[must_use]
pub fn channel_messages_path(channel_id: &ChannelId) -> String {
    CHANNEL_MESSAGES_PATH.replace("{channel_id}", channel_id.as_str())
}

/// [`CHANNEL_ATTACHMENT_PATH`] の `{channel_id}` と `{attachment_id}` を差し替えて、要求に使う
/// 実際の経路を作る。
#[must_use]
pub fn channel_attachment_path(channel_id: &ChannelId, attachment_id: &AttachmentId) -> String {
    CHANNEL_ATTACHMENT_PATH
        .replace("{channel_id}", channel_id.as_str())
        .replace("{attachment_id}", attachment_id.as_str())
}

/// [`CHANNEL_REPLY_GUARD_SETTINGS_PATH`] の `{channel_id}` を差し替えて、要求に使う実際の
/// 経路を作る。
#[must_use]
pub fn channel_reply_guard_settings_path(channel_id: &ChannelId) -> String {
    CHANNEL_REPLY_GUARD_SETTINGS_PATH.replace("{channel_id}", channel_id.as_str())
}

/// チャンネルにだれが参加できるか。発言は、どちらでも参加者だけが読める。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(rename_all = "snake_case"))]
pub enum ChannelVisibility {
    /// 会社のメンバーが見つけて、自分で参加できる。
    Public,
    /// 参加者のほかには、あることも伝えない。
    Private,
}

impl ChannelVisibility {
    /// ワイヤと保存先での値。[`ChannelVisibility::parse`] とペア。
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Public => "public",
            Self::Private => "private",
        }
    }

    /// 未知の値は `None`。
    #[must_use]
    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "public" => Some(Self::Public),
            "private" => Some(Self::Private),
            _ => None,
        }
    }
}

/// チャンネル。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct Channel {
    pub workspace_id: WorkspaceId,
    pub channel_id: ChannelId,
    pub name: String,
    pub visibility: ChannelVisibility,
    /// 空なら説明なし。
    pub description: String,
    pub members: Vec<ChannelMember>,
}

/// 参加していない人に見せる、公開チャンネルの要約。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ChannelSummary {
    pub workspace_id: WorkspaceId,
    pub channel_id: ChannelId,
    pub name: String,
    pub description: String,
    pub member_count: usize,
}

/// チャンネルの一覧の 1 件と、チャンネル情報の応答。見る人が参加しているかで中身が変わる。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(
    feature = "serde",
    serde(tag = "membership", rename_all = "snake_case")
)]
pub enum ChannelListing {
    Joined(Channel),
    NotJoined(ChannelSummary),
}

/// 保存済みメッセージ。`seq` はチャンネル内の発言順（04 §4）。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct Message {
    pub message_id: MessageId,
    pub channel_id: ChannelId,
    pub seq: u64,
    pub author_id: MemberId,
    /// 必須。発言者が人か AI かを UI が表示に使う。
    pub member_kind: MemberKind,
    pub client_msg_id: ClientMsgId,
    pub body: String,
    pub thread_root: Option<MessageId>,
    /// UTC の RFC 3339 文字列（06 §1：保存時刻は UTC）。
    pub created_at: String,
}

/// `POST /v1/channels/{channel_id}/messages` の入力。
/// 同じ `client_msg_id` の再送は同じ結果、本文が違えば 409（04 §2）。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct PostMessageRequest {
    pub client_msg_id: ClientMsgId,
    pub body: String,
    pub thread_root: Option<MessageId>,
}

/// `GET /v1/channels/{channel_id}/messages` のクエリ。
#[derive(Debug, Clone, PartialEq, Eq, Default)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ListMessagesQuery {
    pub before_seq: Option<u64>,
    pub after_seq: Option<u64>,
    pub limit: Option<u32>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn path_helpers_build_expected_paths() {
        assert_eq!(
            channels_path(&"ws-1".into()),
            "/v1/workspaces/ws-1/channels"
        );
        assert_eq!(channel_path(&"ch-1".into()), "/v1/channels/ch-1");
        assert_eq!(
            channel_messages_path(&"ch-1".into()),
            "/v1/channels/ch-1/messages"
        );
        assert_eq!(
            channel_reply_guard_settings_path(&"ch-1".into()),
            "/v1/channels/ch-1/reply-guard-settings"
        );
        assert_eq!(
            channel_attachment_path(&"ch-1".into(), &"att-1".into()),
            "/v1/channels/ch-1/attachments/att-1"
        );
        assert!(channels_path(&"ws-1".into()).starts_with("/v1/workspaces/"));
    }
}
