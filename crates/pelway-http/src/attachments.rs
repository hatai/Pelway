//! 添付の読める人の判定とダウンロード（#460）。規則の正本は `docs/technical.md`
//! 「添付の保存（提案）」。

use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Duration;

use pelway_at_rest::publish::OriginKind;
use pelway_at_rest::vault::AttachmentVault;
use pelway_contract::ids::{AttachmentId, ChannelId, MemberId};
use pelway_contract::store::{DataStore, StoredMessage};

use crate::{
    HttpError, Request, Response, SharedDataStore, bad_request, internal_error, log,
    query_param_decoded,
};

/// 添付の本文を受け取る期限と、応答の本文を送る期限。それぞれ、始めてからの全体にかける。
pub(crate) const TRANSFER_DEADLINE: Duration = Duration::from_secs(120);
/// 同時に受け取る数と、同時に送る数の上限。送るときは 1 件を全部メモリに読む（#1701）。
const CONCURRENT_TRANSFERS: usize = 4;
/// サーバーに付ける、添付の保存層と設定。
#[derive(Clone)]
pub struct Attachments {
    pub(crate) vault: Arc<AttachmentVault>,
    downloads_enabled: bool,
    pub(crate) uploads: Slots,
    downloads: Slots,
}

impl Attachments {
    /// ダウンロードは有効で始める。
    #[must_use]
    pub fn new(vault: Arc<AttachmentVault>) -> Self {
        Self {
            vault,
            downloads_enabled: true,
            uploads: Slots::new(CONCURRENT_TRANSFERS),
            downloads: Slots::new(CONCURRENT_TRANSFERS),
        }
    }

    /// ダウンロードの有効・無効を切り替える。
    #[must_use]
    pub fn with_downloads(mut self, enabled: bool) -> Self {
        self.downloads_enabled = enabled;
        self
    }

    /// `actor` が `message` の添付 `id` をいま読めるか。転送された添付は、元の発言も読めるときだけ。
    pub(crate) fn readable(
        &self,
        store: &DataStore,
        actor: &MemberId,
        message: &StoredMessage,
        id: &AttachmentId,
    ) -> bool {
        let workspace_id = &message.workspace_id;
        let Some(row) = self.vault.row(workspace_id, id) else {
            return false;
        };
        if !store.can_read(actor, message) {
            return false;
        }
        if row.origin_kind != OriginKind::BotForward {
            return true;
        }
        let origin = row
            .origin_ref
            .and_then(|id| self.vault.row(workspace_id, &id));
        origin.is_some_and(|origin| {
            let messages = store.messages(workspace_id);
            let mut messages = messages.into_iter();
            messages.any(|m| m.message_id == origin.message_id && store.can_read(actor, m))
        })
    }
}

/// 添付のダウンロード。読めない添付は、無い添付と同じ応答にする。
pub(crate) fn handle_download(
    req: &Request,
    path_channel: &str,
    path_attachment: &str,
    store: &SharedDataStore,
    logger: &log::Logger,
    attachments: Option<&Attachments>,
) -> Response {
    let Some(attachments) = attachments else {
        return not_found();
    };
    let Some(actor) = query_param_decoded(&req.path, "actor").filter(|a| !a.is_empty()) else {
        return bad_request();
    };
    if !attachments.downloads_enabled {
        return HttpError::Forbidden.response(log::Code::Forbidden);
    }
    let actor_id = MemberId::from(actor.as_str());
    let found = {
        let Ok(store) = store.lock() else {
            return internal_error();
        };
        let messages = store.channel_messages(&ChannelId::from(path_channel));
        messages.into_iter().find_map(|message| {
            let mut saved = message.attachments.iter();
            let saved = saved.find(|a| a.attachment_id.as_str() == path_attachment)?;
            attachments
                .readable(&store, &actor_id, message, &saved.attachment_id)
                .then(|| (message.workspace_id.clone(), saved.clone()))
        })
    };
    let Some((workspace_id, saved)) = found else {
        return not_found();
    };
    let Some(slot) = attachments.downloads.acquire() else {
        return busy();
    };
    let bytes = match attachments.vault.read(&workspace_id, &saved.attachment_id) {
        Ok(bytes) => bytes,
        Err(err) => {
            tracing::error!(error = %err, "添付を読めない");
            return internal_error();
        }
    };
    logger.emit(log::Event::AttachmentRead {
        channel: logger.id(path_channel),
        actor: logger.id(&actor),
    });
    Response {
        body: bytes,
        _slot: Some(slot),
        ..Response::empty(200)
    }
    .with_header("Content-Type", saved.mime)
    .with_header("Content-Disposition", disposition(&saved.name))
    .with_header("X-Content-Type-Options", "nosniff")
    // 端末のキャッシュから、権限の検査を通らずに読ませない。
    .with_header("Cache-Control", "no-store")
}

pub(crate) fn not_found() -> Response {
    HttpError::NotFound.response(log::Code::NotFound)
}

pub(crate) fn busy() -> Response {
    HttpError::Busy.response(log::Code::Busy)
}

/// 表示名から作る `Content-Disposition`（RFC 6266 の `filename*`）。
fn disposition(name: &str) -> String {
    let unsafe_char = |c: char| c.is_control() || matches!(c, '"' | '\'' | '/' | '\\');
    let name = name.replace(unsafe_char, "");
    let name = if name.chars().all(|c| c == '.') {
        "attachment"
    } else {
        &name
    };
    let mut value = "attachment; filename*=UTF-8''".to_owned();
    for byte in name.bytes() {
        if byte.is_ascii_alphanumeric() || matches!(byte, b'.' | b'-' | b'_') {
            value.push(char::from(byte));
        } else {
            value.push_str(&format!("%{byte:02X}"));
        }
    }
    value
}

/// 同時に使える数の残り。
#[derive(Clone)]
pub(crate) struct Slots(Arc<AtomicUsize>);

/// 使っている 1 つ分。破棄すると返す。
pub(crate) struct Slot(Slots);

impl Slots {
    fn new(count: usize) -> Self {
        Self(Arc::new(AtomicUsize::new(count)))
    }

    pub(crate) fn acquire(&self) -> Option<Slot> {
        let take = |left: usize| left.checked_sub(1);
        let taken = self.0.try_update(Ordering::AcqRel, Ordering::Acquire, take);
        taken.ok().map(|_| Slot(self.clone()))
    }
}

impl Drop for Slot {
    fn drop(&mut self) {
        self.0.0.fetch_add(1, Ordering::AcqRel);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn disposition_never_carries_header_or_path_syntax() {
        for (name, expected) in [
            ("a\r\nSet-Cookie: x.txt", "aSet-Cookie%3A%20x.txt"),
            ("../..\\etc/pass'wd\".txt", "....etcpasswd.txt"),
            ("..", "attachment"),
            ("/", "attachment"),
            ("100%;.txt", "100%25%3B.txt"),
        ] {
            let expected = format!("attachment; filename*=UTF-8''{expected}");
            assert_eq!(disposition(name), expected);
        }
    }

    #[test]
    fn slots_are_returned_on_drop() {
        let slots = Slots::new(2);
        let held = (slots.acquire(), slots.acquire());
        assert!(held.0.is_some() && held.1.is_some());
        assert!(slots.acquire().is_none());
        drop(held.0);
        assert!(slots.acquire().is_some());
    }
}
