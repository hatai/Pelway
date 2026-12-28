//! 添付の読める人の判定とダウンロード（#460）の振る舞い。規則の正本は `docs/technical.md`
//! 「添付の保存（提案）」。

mod attachment_fixture;

use std::io::Write;
use std::sync::{Arc, Mutex};

use attachment_fixture::*;
use pelway_contract::member::MemberKind;

impl Fixture {
    fn remove_member(&self, member: &str) {
        let mut store = self.store.lock().unwrap();
        let removed = store.remove_member(&CH.into(), &member.into());
        removed.expect("remove_member");
    }
}

#[test]
fn members_download_the_saved_bytes_as_a_file() {
    let f = fixture("download");
    let id = f.attach();
    let listed = f.list(CH, READER);
    assert_eq!(listed[0]["attachments"][0]["attachment_id"], id);
    let reply = f.download(CH, &id, READER);
    assert_eq!((reply.status, &reply.body[..]), (200, BYTES));
    for header in [
        "Content-Type: text/plain",
        "X-Content-Type-Options: nosniff",
        "Cache-Control: no-store",
        "Content-Disposition: attachment; \
         filename*=UTF-8''%E8%A6%8B%E7%A9%8D%20%F0%9F%93%84.txt",
    ] {
        let mut lines = reply.head.split("\r\n");
        assert!(lines.any(|line| line == header), "{header}: {}", reply.head);
    }
}

#[test]
fn outsiders_cannot_tell_that_an_attachment_exists() {
    let f = fixture("outsiders");
    let id = f.attach();
    let absent = f.download(CH, "att-absent", READER);
    assert_eq!(absent.code(), (404, "not_found".to_owned()));
    for (channel, actor) in [
        (CH, NEIGHBOR),
        (CH, FOREIGNER),
        (CH, "m-unknown"),
        // 自分が読めるチャンネルの経路に、他所の添付の ID を入れる。
        (OTHER_CH, NEIGHBOR),
        (OTHER_CH, READER),
        (FOREIGN_CH, FOREIGNER),
        ("ch-absent", READER),
    ] {
        let reply = f.download(channel, &id, actor);
        assert_eq!(reply.head, absent.head, "{channel} {actor}");
        assert_eq!(reply.body, absent.body, "{channel} {actor}");
    }
    for actor in [NEIGHBOR, FOREIGNER, "m-unknown"] {
        let listed = f.list(CH, actor);
        assert_eq!(listed[0].get("attachments"), None, "{actor}");
    }
    let key = format!("workspaces%2Fws-a%2Fattachments%2F{id}");
    assert_eq!(f.download(CH, &key, NEIGHBOR).status, 404);
}

#[test]
fn removed_member_loses_access_at_once() {
    let f = fixture("removed");
    let id = f.attach();
    assert_eq!(f.download(CH, &id, READER).status, 200);
    f.remove_member(READER);
    assert_eq!(f.download(CH, &id, READER).status, 404);
    assert_eq!(f.list(CH, READER)[0].get("attachments"), None);
    assert_eq!(f.download(CH, &id, AUTHOR).status, 200);
}

#[test]
fn guest_reads_only_the_allowed_history() {
    let f = fixture("guest");
    let (before, after) = (f.attach(), f.attach());
    let mut store = f.store.lock().unwrap();
    store.limit_history(&CH.into(), &GUEST.into(), 2).unwrap();
    drop(store);
    assert_eq!(f.download(CH, &before, GUEST).status, 404);
    assert_eq!(f.download(CH, &after, GUEST).status, 200);
    let listed = f.list(CH, GUEST);
    assert_eq!(listed[0].get("attachments"), None);
    assert_eq!(listed[1]["attachments"][0]["attachment_id"], after);
}

#[test]
fn forwarded_attachment_needs_the_original_to_be_readable() {
    let f = fixture("forward");
    let origin = f.attach();
    let id = &f.attach_as(OTHER_CH, BOT, MemberKind::Bot, Some(&origin));
    assert_eq!(f.download(OTHER_CH, id, READER).status, 200);
    assert_eq!(f.download(OTHER_CH, id, NEIGHBOR).status, 404);
    assert_eq!(f.list(OTHER_CH, NEIGHBOR)[0].get("attachments"), None);
    f.remove_member(READER);
    assert_eq!(f.download(OTHER_CH, id, READER).status, 404);
}

#[test]
fn forwarded_attachment_is_hidden_when_the_original_file_is_gone() {
    let f = fixture("forward-lost");
    let origin = f.attach();
    let id = &f.attach_as(OTHER_CH, BOT, MemberKind::Bot, Some(&origin));
    assert_eq!(f.download(OTHER_CH, id, READER).status, 200);
    let file = f.root.join("workspaces/ws-a/attachments").join(&origin);
    std::fs::remove_file(file).expect("remove original");
    let absent = f.download(OTHER_CH, "att-absent", READER);
    let hidden = f.download(OTHER_CH, id, READER);
    assert_eq!((hidden.head, hidden.body), (absent.head, absent.body));
    assert_eq!(f.list(OTHER_CH, READER)[0].get("attachments"), None);
}

#[test]
fn downloads_can_be_turned_off() {
    let f = fixture_with("off", |attachments| attachments.with_downloads(false));
    let id = f.attach();
    for id in [&id, "att-absent"] {
        let reply = f.download(CH, id, READER);
        assert_eq!(reply.code(), (403, "forbidden".to_owned()));
    }
}

/// `tracing` の出力をためる。
#[derive(Clone, Default)]
struct Captured(Arc<Mutex<Vec<u8>>>);

impl Write for Captured {
    fn write(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
        self.0.lock().unwrap().write(bytes)
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

#[test]
fn responses_and_logs_hide_content_and_internal_columns() {
    let captured = Captured::default();
    let writer = captured.clone();
    tracing_subscriber::fmt()
        .with_max_level(tracing::Level::TRACE)
        .with_writer(move || writer.clone())
        .init();
    let f = fixture("secrets");
    let id = f.attach();
    let listed = f.list(CH, READER).to_string();
    let downloaded = f.download(CH, &id, READER);
    assert_eq!(downloaded.status, 200);
    // 保存先を壊し、読めない失敗もログに出させる。
    std::fs::remove_dir_all(&f.root).expect("remove volume");
    let unreadable = f.download(CH, &id, READER);
    assert_eq!(unreadable.code(), (500, "internal".to_owned()));

    let events = f.sink.lines().join("\n");
    assert!(events.contains("attachment_read"), "{events}");
    let traced = String::from_utf8(captured.0.lock().unwrap().clone()).unwrap();
    assert!(traced.contains("ERROR"), "{traced}");
    let failed = format!("{}{}", unreadable.head, unreadable.json());
    let root = f.root.to_str().unwrap();
    for text in [&events, &traced, &listed, &downloaded.head, &failed] {
        for secret in [
            "CANARY",
            "workspaces/",
            root,
            "storage_key",
            "origin_ref",
            "inspect_result",
        ] {
            assert!(!text.contains(secret), "{secret}: {text}");
        }
    }
    for text in [&events, &traced] {
        assert!(!text.contains(&id) && !text.contains("見積"), "{text}");
    }
}
