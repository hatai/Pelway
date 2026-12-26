//! reply-guard を発言の保存部へ組み込む部品（#453）。検査は [`crate::reply_guard`]、
//! ここでは AI への固定文・人への通知・最小の監査と連続投稿の上限を扱う。

use std::collections::{HashMap, VecDeque};
use std::fmt::{self, Write as _};
use std::sync::Arc;

use hmac::{Hmac, KeyInit, Mac};
use sha2::Sha256;

use crate::ids::MemberId;
use crate::reply_guard::{ReplyGuardClass, ReplyGuardPattern};
use crate::store::TsMs;

/// AI へ返す固定の汎用文。理由・パターン・一致位置・本文を含めない。
pub const REPLY_GUARD_AI_REJECTION: &str =
    "この発言は投稿できませんでした。内容を見直してください。";

/// 連続投稿の上限。runner の通常の流れ（1 依頼 4 件程度）を止めにくい値とする。
pub mod rate_limits {
    pub const BOT_POSTS_PER_WINDOW: usize = 20;
    pub const WINDOW_MS: u64 = 60_000;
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
    let digest = mac.finalize().into_bytes();
    let mut out = String::with_capacity("hmac-sha256:".len() + 64);
    out.push_str("hmac-sha256:");
    for b in digest {
        write!(out, "{b:02x}").expect("write to string");
    }
    out
}

/// Bot ごとの投稿の試行時刻。時計は呼び出し側が `now` で注入する。
#[derive(Debug, Default)]
pub(crate) struct ReplyGuardRateLimiter {
    posts: HashMap<MemberId, VecDeque<TsMs>>,
}

impl ReplyGuardRateLimiter {
    /// 投稿の試行を 1 件数え、上限内なら通す。保存や検査の結果を待たないのは、
    /// 止めた本文だけを繰り返す暴走も連続投稿として止めるため。
    pub(crate) fn allow_attempt(&mut self, input: &crate::store::NewMessage, now: TsMs) -> bool {
        let times = self.posts.entry(input.author_id.clone()).or_default();
        if let Some(cutoff) = now.checked_sub(rate_limits::WINDOW_MS) {
            while times.front().is_some_and(|at| *at <= cutoff) {
                times.pop_front();
            }
        }
        // 上限を超えた試行も時刻に残す。残さないと、短い間隔で試し続ける Bot が
        // 最初の成功分だけ期限切れになると再び通る。保持は直近の上限件だけで足り、
        // それより古い時刻は判定に効かない。
        times.push_back(now);
        if times.len() > rate_limits::BOT_POSTS_PER_WINDOW {
            times.pop_front();
            return false;
        }
        true
    }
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
}
