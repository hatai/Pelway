//! reply-guard を発言の保存部へ組み込む部品（#453）。検査は [`crate::reply_guard`]、
//! ここでは AI への固定文・人への通知・最小の監査と連続投稿の上限を扱う。

use std::collections::{HashMap, VecDeque};
use std::fmt;
use std::sync::Arc;

use hmac::{Hmac, KeyInit, Mac};
use sha2::Sha256;

use crate::ids::{ChannelId, MemberId};
use crate::reply_guard::{ReplyGuardClass, ReplyGuardPattern, ReplyGuardSettings};
use crate::store::TsMs;

/// AI へ返す固定の汎用文。理由・パターン・一致位置・本文を含めない。
pub const REPLY_GUARD_AI_REJECTION: &str =
    "この発言は投稿できませんでした。内容を見直してください。";

/// 連続投稿の上限。runner の通常の流れ（1 依頼 4 件程度）を止めにくい値とする。
pub mod rate_limits {
    /// 1 つの投稿者が 1 つのチャンネルへ投稿できる件数。
    pub const BOT_POSTS_PER_WINDOW: usize = 20;
    /// 1 つの投稿者が全チャンネルを合わせて投稿できる件数。多数のチャンネルへ
    /// ばらまく暴走を止める。
    pub const BOT_POSTS_PER_WINDOW_ALL_CHANNELS: usize = 60;
    pub const WINDOW_MS: u64 = 60_000;
}

/// メモリに残す遮断の記録の上限。超えた分は古い順に捨て、捨てた件数を数える。
pub mod retention {
    pub const AUDIT_ENTRIES_MAX: usize = 10_000;
    pub const NOTICES_MAX: usize = 200;
    /// 残す通知の本文の合計（バイト）。
    pub const NOTICE_BODY_BYTES_MAX: usize = 1024 * 1024;
}

/// 上限つきの監査の記録。追記と、上限を超えた古い記録の破棄だけを行う。
#[derive(Debug, Default)]
pub(crate) struct AuditLog {
    pub(crate) entries: VecDeque<ReplyGuardAuditEntry>,
    pub(crate) dropped: u64,
}

impl AuditLog {
    pub(crate) fn push(&mut self, entry: ReplyGuardAuditEntry) {
        self.entries.push_back(entry);
        if self.entries.len() > retention::AUDIT_ENTRIES_MAX {
            self.entries.pop_front();
            self.dropped += 1;
        }
    }
}

/// 上限つきの通知の記録。件数と本文の合計の両方で抑える。
#[derive(Debug, Default)]
pub(crate) struct NoticeLog {
    pub(crate) entries: VecDeque<ReplyGuardNotice>,
    pub(crate) dropped: u64,
    body_bytes: usize,
}

impl NoticeLog {
    pub(crate) fn push(&mut self, notice: ReplyGuardNotice) {
        // 1 件で上限を超える本文のために、残っている通知をすべて捨てない。
        if notice.body.len() > retention::NOTICE_BODY_BYTES_MAX {
            self.dropped += 1;
            return;
        }
        self.body_bytes += notice.body.len();
        self.entries.push_back(notice);
        while self.entries.len() > retention::NOTICES_MAX
            || self.body_bytes > retention::NOTICE_BODY_BYTES_MAX
        {
            let oldest = self.entries.pop_front();
            self.body_bytes -= oldest.map_or(0, |notice| notice.body.len());
            self.dropped += 1;
        }
    }
}

/// チャンネルの今の緩和設定と、最後に設定した操作者。
#[derive(Debug, Clone, PartialEq, Eq, Default)]
#[cfg_attr(feature = "serde", derive(serde::Serialize))]
pub struct ReplyGuardSettingsState {
    #[cfg_attr(feature = "serde", serde(flatten))]
    pub settings: ReplyGuardSettings,
    /// 一度も設定されていなければ `None`（既定の設定）。
    pub last_changed_by: Option<MemberId>,
}

/// 人への通知。元の本文を持つのは、管理者が止めた内容を確認するため。
/// 画面でのマスクは表示側の責務とし、記録は受け入れ条件どおり本文を保持する。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReplyGuardNotice {
    pub recipient: MemberId,
    pub class: ReplyGuardClass,
    pub pattern: ReplyGuardPattern,
    /// 根拠を代表する印の位置（本文のバイトオフセット）。
    pub match_at: usize,
    /// 止めた発言の元の本文。
    pub body: String,
}

/// 通知の送り先。通知画面や外部基盤へ差し替えられる口。
pub trait ReplyGuardNotifier: fmt::Debug + Send + Sync {
    fn notify(&self, notice: &ReplyGuardNotice);
}

pub type SharedReplyGuardNotifier = Arc<dyn ReplyGuardNotifier>;

/// 監査ログの 1 件。理由コードと本文の鍵付き hash だけを持つ。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReplyGuardAuditEntry {
    pub reason_code: &'static str,
    pub body_hash: String,
}

/// 監査 hash の鍵。`Debug` には出さない。
#[derive(Clone, Copy, PartialEq, Eq)]
pub struct ReplyGuardAuditKey([u8; 32]);

impl From<[u8; 32]> for ReplyGuardAuditKey {
    fn from(bytes: [u8; 32]) -> Self {
        Self(bytes)
    }
}

impl Default for ReplyGuardAuditKey {
    /// 保存部単体の開発用固定値。HTTP サーバーは起動ごとのランダムな鍵を注入する。
    fn default() -> Self {
        Self([0x72; 32])
    }
}

impl fmt::Debug for ReplyGuardAuditKey {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("ReplyGuardAuditKey(..)")
    }
}

/// 短い秘密の総当たり照合を防ぐため、HMAC-SHA256 で本文を hash する。
pub(crate) fn keyed_body_hash(key: &ReplyGuardAuditKey, body: &str) -> String {
    let mut mac = Hmac::<Sha256>::new_from_slice(&key.0).expect("HMAC accepts any key length");
    mac.update(body.as_bytes());
    format!("hmac-sha256:{}", hex::encode(mac.finalize().into_bytes()))
}

/// 人以外の投稿者の投稿の試行時刻。時計は呼び出し側が `now` で注入する。
/// チャンネルごとの上限だけでは多数のチャンネルへのばらまきを、合計の上限だけでは
/// 無関係なチャンネルの発言が止まるのを防げないので、両方で判定する。
#[derive(Debug, Default)]
pub(crate) struct ReplyGuardRateLimiter {
    by_channel: HashMap<(MemberId, ChannelId), VecDeque<TsMs>>,
    by_member: HashMap<MemberId, VecDeque<TsMs>>,
    swept_at: TsMs,
}

impl ReplyGuardRateLimiter {
    /// 投稿の試行を 1 件数え、上限内なら通す。保存や検査の結果を待たないのは、
    /// 止めた本文だけを繰り返す暴走も連続投稿として止めるため。
    pub(crate) fn allow_attempt(&mut self, input: &crate::store::NewMessage, now: TsMs) -> bool {
        self.sweep(now);
        let key = (input.author_id.clone(), input.channel_id.clone());
        let in_channel = self.by_channel.get_mut(&key);
        let is_new_channel = in_channel.is_none();
        // 合計には数えない。数えると、1 つのチャンネルの暴走がほかの発言まで止める。
        if in_channel.is_some_and(|t| !count_attempt(t, now, rate_limits::BOT_POSTS_PER_WINDOW)) {
            return false;
        }
        let all = self.by_member.entry(input.author_id.clone()).or_default();
        if !count_attempt(all, now, rate_limits::BOT_POSTS_PER_WINDOW_ALL_CHANNELS) {
            return false;
        }
        // 合計の上限で止めた試行では記録を作らない。宛先を変え続けても記録は増えない。
        if is_new_channel {
            self.by_channel.insert(key, VecDeque::from([now]));
        }
        true
    }

    /// 窓から抜けた記録しか持たない投稿者とチャンネルを、窓 1 つにつき 1 回捨てる。
    fn sweep(&mut self, now: TsMs) {
        if now.saturating_sub(self.swept_at) < rate_limits::WINDOW_MS {
            return;
        }
        self.swept_at = now;
        let live = |times: &VecDeque<TsMs>| times.back().is_some_and(|at| !is_expired(*at, now));
        self.by_channel.retain(|_, times| live(times));
        self.by_member.retain(|_, times| live(times));
    }
}

fn is_expired(at: TsMs, now: TsMs) -> bool {
    now.checked_sub(rate_limits::WINDOW_MS)
        .is_some_and(|cutoff| at <= cutoff)
}

/// 試行を 1 件足し、窓の中の件数が `limit` 以内かを返す。
fn count_attempt(times: &mut VecDeque<TsMs>, now: TsMs, limit: usize) -> bool {
    while times.front().is_some_and(|at| is_expired(*at, now)) {
        times.pop_front();
    }
    // 上限を超えた試行も時刻に残す。残さないと、短い間隔で試し続ける Bot が
    // 最初の成功分だけ期限切れになると再び通る。保持は直近の上限件だけで足り、
    // それより古い時刻は判定に効かない。
    times.push_back(now);
    if times.len() > limit {
        times.pop_front();
        return false;
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keyed_body_hash_matches_hmac_sha256_and_key_debug_is_redacted() {
        let key = ReplyGuardAuditKey::from(*b"my secret and secure key!!!!!!!!");
        assert_eq!(
            keyed_body_hash(&key, "input message"),
            "hmac-sha256:f073d67ce2d025feecf2082f6cab520ba3f779e757d7415e17b96f207a80a9d3"
        );
        assert_eq!(format!("{key:?}"), "ReplyGuardAuditKey(..)");
    }

    #[test]
    fn rate_limiter_forgets_idle_authors_and_channels() {
        let mut limiter = ReplyGuardRateLimiter::default();
        let post = |n: u64| crate::store::NewMessage {
            workspace_id: "ws".into(),
            channel_id: format!("ch-{n}").as_str().into(),
            author_id: format!("m-{}", n / 100).as_str().into(),
            member_kind: crate::member::MemberKind::Bot,
            purpose_id: crate::store::PurposeId::P01,
            body: String::new(),
            thread_root: None,
            client_msg_id: None,
            attachments: vec![],
        };
        let all = rate_limits::BOT_POSTS_PER_WINDOW_ALL_CHANNELS;
        for n in 0..1_000 {
            limiter.allow_attempt(&post(n), 1);
        }
        assert_eq!(limiter.by_member.len(), 10);
        assert_eq!(limiter.by_channel.len(), 10 * all, "止めた宛先は残さない");
        limiter.allow_attempt(&post(0), 2 + rate_limits::WINDOW_MS);
        assert_eq!((limiter.by_member.len(), limiter.by_channel.len()), (1, 1));
    }
}
