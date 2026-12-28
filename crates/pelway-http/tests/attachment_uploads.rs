//! 添付を付けた発言の受け取り（#460）の振る舞い。規則の正本は `docs/technical.md`
//! 「添付の保存（提案）」。

mod attachment_fixture;

use std::path::PathBuf;
use std::time::{Duration, Instant};

use attachment_fixture::*;
use pelway_at_rest::vault::MAX_ATTACHMENT_BYTES;
use pelway_contract::message::channel_messages_path;
use serde_json::json;

const BOUNDARY: &str = "synthetic-boundary";

fn message_json(key: &str) -> String {
    json!({"client_msg_id": key, "body": "添付します", "thread_root": null}).to_string()
}

fn form(key: &str, files: &[(&str, &[u8])]) -> Vec<u8> {
    let mut form = format!(
        "--{BOUNDARY}\r\nContent-Disposition: form-data; name=\"message\"\r\n\r\n{}",
        message_json(key)
    )
    .into_bytes();
    for (name, bytes) in files {
        let head = format!(
            "\r\n--{BOUNDARY}\r\nContent-Disposition: form-data; name=\"file\"; \
             filename=\"{name}\"\r\nContent-Type: text/html\r\n\r\n"
        );
        form.extend(head.into_bytes());
        form.extend(*bytes);
    }
    form.extend(format!("\r\n--{BOUNDARY}--\r\n").into_bytes());
    form
}

fn upload_head(channel: &str, member: &str, kind: &str) -> String {
    format!(
        "POST {} HTTP/1.1\r\nx-pelway-member-id: {member}\r\nx-pelway-member-kind: {kind}\r\n\
         Content-Type: multipart/form-data; boundary={BOUNDARY}\r\n",
        channel_messages_path(&channel.into())
    )
}

impl Fixture {
    fn upload(&self, member: &str, key: &str, files: &[(&str, &[u8])]) -> Reply {
        self.send(&upload_head(CH, member, "human"), &form(key, files))
    }

    fn assert_nothing_saved(&self) {
        assert_eq!(self.list(CH, AUTHOR), json!([]));
        assert_eq!(self.files(), Vec::<PathBuf>::new());
    }

    fn files(&self) -> Vec<PathBuf> {
        let mut dirs = vec![self.root.clone()];
        let mut files = Vec::new();
        while let Some(dir) = dirs.pop() {
            for entry in std::fs::read_dir(dir).expect("read_dir") {
                let path = entry.expect("entry").path();
                if path.is_dir() {
                    dirs.push(path);
                } else {
                    files.push(path);
                }
            }
        }
        files
    }
}

#[test]
fn members_download_exactly_what_was_uploaded() {
    let f = fixture("roundtrip");
    // 1 回の読み取りに収まらない大きさにする。
    let large = b"0123456789abcde\n".repeat(20_000);
    let posted = f.upload(AUTHOR, "c-1", &[(NAME, BYTES), ("big.txt", &large)]);
    assert_eq!(posted.status, 200, "{:?}", posted.json());
    let listed = f.list(CH, READER);
    assert_eq!(listed, json!([posted.json()]));
    let refs = listed[0]["attachments"].as_array().expect("attachments");
    assert_eq!(refs[0]["name"], NAME);
    assert_eq!(refs.len(), 2);
    for (saved, bytes) in refs.iter().zip([BYTES, &large]) {
        let reply = f.download(CH, saved["attachment_id"].as_str().unwrap(), READER);
        assert_eq!(reply.status, 200);
        assert!(reply.body == bytes, "中身が違う");
    }
}

#[test]
fn query_does_not_change_how_an_upload_is_read() {
    let f = fixture("query");
    let head = upload_head(CH, AUTHOR, "human").replace(" HTTP/1.1", "?v=1 HTTP/1.1");
    let large = vec![b'a'; 100 * 1024];
    let posted = f.send(&head, &form("c-1", &[("a.txt", &large)]));
    assert_eq!(posted.status, 200);
    assert_eq!(posted.json()["attachments"][0]["size"], large.len());
}

#[test]
fn resending_is_idempotent_and_changed_attachments_conflict() {
    let f = fixture("resend");
    // 同じ中身を 2 回付けても、別の添付になる。
    let twice: &[(&str, &[u8])] = &[(NAME, BYTES), (NAME, BYTES)];
    let first = f.upload(AUTHOR, "c-1", twice).json();
    let ids = [0, 1].map(|i| first["attachments"][i]["attachment_id"].clone());
    assert_ne!(ids[0], ids[1]);
    assert_eq!(f.upload(AUTHOR, "c-1", twice).json(), first);
    let changed = f.upload(AUTHOR, "c-1", &[(NAME, BYTES), (NAME, b"other")]);
    assert_eq!(changed.code(), (409, "conflict".to_owned()));
    assert_eq!(f.list(CH, AUTHOR), json!([first]));
    assert_eq!(f.files().len(), 2, "送り直した分が残っている");
}

#[test]
fn full_workspace_still_confirms_what_was_already_sent() {
    let f = fixture("full");
    let dir = f.root.join("workspaces/ws-a/attachments");
    std::fs::create_dir_all(&dir).expect("dir");
    // 最初の 1 件だけが入る空きを残す。
    let old = std::fs::File::create(dir.join("old")).expect("create");
    old.set_len(10 * 1024 * 1024 * 1024 - MAX_ATTACHMENT_BYTES)
        .expect("set_len");
    let first = f.upload(AUTHOR, "c-1", &[(NAME, BYTES)]);
    assert_eq!(first.status, 200);
    let full = f.upload(AUTHOR, "c-2", &[(NAME, BYTES)]);
    assert_eq!(full.code(), (507, "quota_exceeded".to_owned()));
    let resent = f.upload(AUTHOR, "c-1", &[(NAME, BYTES)]);
    assert_eq!((resent.status, resent.json()), (200, first.json()));
    for changed in [&[(NAME, &b"other"[..])][..], &[("b.txt", BYTES)], &[]] {
        let reply = f.upload(AUTHOR, "c-1", changed);
        assert_eq!(reply.code(), (409, "conflict".to_owned()));
    }
    // 同じ ID でも、投稿者が違えば別の投稿。
    assert_eq!(f.upload(READER, "c-1", &[(NAME, BYTES)]).status, 507);
    assert_eq!(f.list(CH, AUTHOR), json!([first.json()]));
    assert_eq!(f.files().len(), 2);
}

#[test]
fn only_recorded_human_members_can_attach() {
    let f = fixture("authors");
    let body = form("c-1", &[(NAME, BYTES)]);
    for (channel, member, kind, status) in [
        (CH, BOT, "bot", 403),
        (CH, BOT, "human", 403),
        (CH, AUTHOR, "bot", 403),
        (CH, NEIGHBOR, "human", 404),
        (CH, FOREIGNER, "human", 404),
        ("ch-absent", AUTHOR, "human", 404),
    ] {
        let reply = f.send(&upload_head(channel, member, kind), &body);
        assert_eq!(reply.status, status, "{channel} {member} {kind}");
    }
    f.assert_nothing_saved();
}

#[test]
fn refused_uploads_leave_nothing_behind() {
    let f = fixture("refused");
    let too_large = vec![b'a'; MAX_ATTACHMENT_BYTES as usize + 1];
    let good: (&str, &[u8]) = (NAME, BYTES);
    for (bad, status, code) in [
        (("big.txt", &too_large[..]), 413, "payload_too_large"),
        (("a.exe", b"MZ\x00\x01"), 415, "unsupported_media_type"),
        // 種類は中身から決める。
        (("a.txt", b"%PDF-1.7"), 415, "unsupported_media_type"),
        (("empty.txt", b""), 415, "unsupported_media_type"),
        (("", BYTES), 400, "bad_request"),
    ] {
        let reply = f.upload(AUTHOR, "c-1", &[good, bad]);
        assert_eq!(reply.code(), (status, code.to_owned()), "{}", bad.0);
    }
    // 宣言された長さだけで断る。本文は送らない。
    let head = upload_head(CH, AUTHOR, "human");
    let declared = open(f.addr, &head, 2 * too_large.len(), b"");
    let reply = finish(declared);
    assert_eq!(reply.code(), (413, "payload_too_large".to_owned()));
    f.assert_nothing_saved();
}

#[test]
fn one_message_carries_at_most_ten_attachments() {
    let f = fixture("count");
    let eleven = [(NAME, BYTES); 11];
    let refused = (413, "payload_too_large".to_owned());
    assert_eq!(f.upload(AUTHOR, "c-1", &eleven).code(), refused);
    f.assert_nothing_saved();
    assert_eq!(f.upload(AUTHOR, "c-1", &eleven[1..]).status, 200);
    // 確定済みの発言の再送でも、件数を超えたら断る。
    assert_eq!(f.upload(AUTHOR, "c-1", &eleven).code(), refused);
    assert_eq!(f.files().len(), 10);
}

#[test]
fn malformed_forms_are_bad_requests() {
    let f = fixture("malformed");
    let head = upload_head(CH, AUTHOR, "human");
    let good = String::from_utf8(form("c-1", &[("a.txt", b"text")])).unwrap();
    let only_file = &good[good.find("\r\n--").unwrap() + 2..];
    for (label, body) in [
        ("空", String::new()),
        ("区切りが無い", "text".repeat(10)),
        ("発言が無い", only_file.to_owned()),
        (
            "終わりの区切りが無い",
            good.replace(&format!("{BOUNDARY}--"), ""),
        ),
        (
            "終わりの区切りの行に余計な文字",
            good.replace("--\r\n", "--x\r\n"),
        ),
        ("知らない項目", good.replace("\"file\"", "\"other\"")),
        ("サーバーが決める値", good.replace("\"body\"", "\"staged\"")),
    ] {
        assert_eq!(f.send(&head, body.as_bytes()).status, 400, "{label}");
    }
    // 終わりの区切りまで届いても、宣言された長さの前に切れたら保存しない。
    let cut = open(f.addr, &head, good.len() + 1, good.as_bytes());
    cut.shutdown(std::net::Shutdown::Write).expect("shutdown");
    assert_eq!(finish(cut).status, 400);
    let no_boundary = head.replace("; boundary=", "; other=");
    assert_eq!(f.send(&no_boundary, good.as_bytes()).status, 400);
    let foreign_origin = format!("{head}Origin: http://evil.example\r\n");
    assert_eq!(f.send(&foreign_origin, good.as_bytes()).status, 403);
    f.assert_nothing_saved();
}

#[test]
fn stalled_uploads_are_bounded() {
    let f = fixture("stalled");
    let head = upload_head(CH, AUTHOR, "human");
    let part = form("c-stalled", &[(NAME, BYTES)]);
    let stall = || open(f.addr, &head, part.len(), &part[..part.len() / 2]);
    let stalled: Vec<_> = (0..4).map(|_| stall()).collect();
    let until = |status| {
        let limit = Instant::now() + Duration::from_secs(2);
        while f.upload(AUTHOR, "c-probe", &[(NAME, BYTES)]).status != status {
            assert!(Instant::now() < limit, "{status} にならない");
            std::thread::sleep(Duration::from_millis(20));
        }
    };
    until(503);
    drop(stalled);
    until(200);
    // 送り手が止まったら、受け取りを打ち切る。
    assert_eq!(finish(stall()).code(), (408, "request_timeout".to_owned()));
}

#[test]
fn upload_failures_hide_content_and_storage_key() {
    let captured = capture_tracing();
    let f = fixture("upload-secrets");
    let posted = f.upload(AUTHOR, "c-1", &[(NAME, BYTES)]);
    assert_eq!(posted.status, 200);
    let refused = f.upload(AUTHOR, "c-2", &[("a.txt", b"MZ\0CANARY")]);
    assert_eq!(refused.status, 415);
    std::fs::remove_dir_all(&f.root).expect("remove volume");
    std::fs::write(&f.root, b"").expect("block volume");
    let unwritable = f.upload(AUTHOR, "c-3", &[(NAME, BYTES)]);
    std::fs::remove_file(&f.root).expect("unblock");
    assert_eq!(unwritable.code(), (500, "internal".to_owned()));
    let events = f.sink.lines().join("\n");
    assert!(events.contains("message_posted"), "{events}");
    let traced = captured.text();
    assert!(traced.contains("ERROR"), "{traced}");
    for text in [&events, &traced] {
        assert!(!text.contains("見積"), "{text}");
    }
    let replies = [posted, refused, unwritable].map(|r| format!("{}{}", r.head, r.json()));
    for text in replies.iter().chain([&events, &traced]) {
        for secret in ["CANARY", "workspaces/", f.root.to_str().unwrap()] {
            assert!(!text.contains(secret), "{secret}: {text}");
        }
        for column in ["storage_key", "origin_ref", "inspect_result"] {
            assert!(!text.contains(column), "{column}: {text}");
        }
    }
}
