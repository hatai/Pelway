//! 安全モードの応答（ADR 0024、#790）。データベースを使わずに確かめる。

use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream};

use pelway_contract::approval::{approve_path, card_path};
use pelway_contract::ids::{CardId, ChannelId, WorkspaceId};
use pelway_contract::message::{channel_messages_path, channels_path};
use pelway_contract::server_status::{SERVER_STATUS_PATH, SafeModeReason};
use pelway_contract::store::{DEMO_CHANNEL_ID, DEMO_WORKSPACE_ID};
use pelway_http::{Server, serve_safe_mode, serve_with_store};

const ORIGIN: &str = "pelway://app";

/// 応答の（状態行、ヘッダー全体、本文）。
fn http(addr: SocketAddr, method: &str, path: &str, extra: &str) -> (String, String, String) {
    let mut stream = TcpStream::connect(addr).expect("connect");
    write!(
        stream,
        "{method} {path} HTTP/1.1\r\nHost: 127.0.0.1\r\nOrigin: {ORIGIN}\r\n{extra}\r\n"
    )
    .expect("write");
    let mut text = String::new();
    stream.read_to_string(&mut text).expect("read");
    let (head, body) = text.split_once("\r\n\r\n").expect("head");
    let (line, headers) = head.split_once("\r\n").expect("status line");
    (line.to_owned(), headers.to_owned(), body.to_owned())
}

fn safe_mode(reason: SafeModeReason) -> Server {
    serve_safe_mode("127.0.0.1:0".parse().unwrap(), reason).expect("serve")
}

#[test]
fn status_returns_only_the_reason_word() {
    for (reason, word) in [
        (SafeModeReason::DbTooNew, "db_too_new"),
        (SafeModeReason::MigrationFailed, "migration_failed"),
        (SafeModeReason::LoadFailed, "load_failed"),
    ] {
        let (line, _, body) = http(
            safe_mode(reason).local_addr(),
            "GET",
            SERVER_STATUS_PATH,
            "",
        );
        assert_eq!(line, "HTTP/1.1 200 OK");
        assert_eq!(
            body,
            format!(r#"{{"status":"safe_mode","reason":"{word}"}}"#)
        );
    }
}

#[test]
fn other_routes_are_refused_with_503() {
    let addr = safe_mode(SafeModeReason::DbTooNew).local_addr();
    let channels = channels_path(&WorkspaceId::from(DEMO_WORKSPACE_ID));
    let messages = channel_messages_path(&ChannelId::from(DEMO_CHANNEL_ID));
    let card = CardId::from("card-1");
    for (method, path) in [
        ("GET", format!("{channels}?actor=m-tanaka")),
        ("GET", format!("{messages}?actor=m-tanaka")),
        ("POST", messages),
        ("GET", card_path(&card)),
        ("POST", approve_path(&card)),
        ("POST", SERVER_STATUS_PATH.to_owned()),
        ("GET", "/no-such-route".to_owned()),
    ] {
        let (line, headers, body) = http(addr, method, &path, "");
        assert_eq!(line, "HTTP/1.1 503 Service Unavailable", "{method} {path}");
        assert_eq!(body, r#"{"code":"safe_mode"}"#, "{method} {path}");
        // 画面が応答を読めるように、CORS のヘッダーは通常どおり付ける。
        let allow = format!("Access-Control-Allow-Origin: {ORIGIN}");
        assert!(headers.contains(&allow), "{method} {path}: {headers}");
    }
    let preflight = "Access-Control-Request-Method: GET\r\n";
    let (line, _, _) = http(addr, "OPTIONS", &channels, preflight);
    assert_eq!(line, "HTTP/1.1 204 No Content");
}

#[test]
fn normal_server_reports_ready() {
    let server = serve_with_store(
        "127.0.0.1:0".parse().unwrap(),
        Default::default(),
        Default::default(),
    )
    .expect("serve");
    let (line, _, body) = http(server.local_addr(), "GET", SERVER_STATUS_PATH, "");
    assert_eq!(line, "HTTP/1.1 200 OK");
    assert_eq!(body, r#"{"status":"ready","llm":null}"#);
    let (line, _, _) = http(server.local_addr(), "POST", SERVER_STATUS_PATH, "");
    assert_eq!(line, "HTTP/1.1 405 Method Not Allowed");
}
