//! CORS の Origin 許可リスト（#817）の結合試験。実際の HTTP/1.1 要求を送り、
//! preflight・actual request・Origin 無しの要求を確かめる。

use std::collections::HashMap;
use std::io::{Read, Write};
use std::net::{Shutdown, SocketAddr, TcpStream};
use std::sync::{Arc, Mutex};

use pelway_contract::ids::WorkspaceId;
use pelway_contract::ledger::ApprovalLedger;
use pelway_contract::message::channels_path;
use pelway_contract::store::DEMO_WORKSPACE_ID;
use pelway_http::{
    CORS_ALLOWED_ORIGINS_ENV, CorsConfig, SharedLedger, serve, serve_with_cors_config,
};

fn ledger() -> SharedLedger {
    Arc::new(Mutex::new(ApprovalLedger::new()))
}

fn spawn(cors: CorsConfig) -> SocketAddr {
    serve_with_cors_config("127.0.0.1:0".parse().unwrap(), ledger(), cors)
        .expect("serve on 127.0.0.1:0")
        .local_addr()
}

/// 生の HTTP/1.1 要求を 1 回送り、(状態コード, ヘッダー, 本文) を返す。
fn http(
    addr: SocketAddr,
    method: &str,
    path: &str,
    headers: &[(&str, &str)],
) -> (u16, HashMap<String, String>, String) {
    let mut stream = TcpStream::connect(addr).expect("connect");
    let mut req = format!("{method} {path} HTTP/1.1\r\nHost: demo.local\r\nConnection: close\r\n");
    for (k, v) in headers {
        req.push_str(&format!("{k}: {v}\r\n"));
    }
    req.push_str("Content-Length: 0\r\n\r\n");
    stream.write_all(req.as_bytes()).expect("write request");
    let _ = stream.shutdown(Shutdown::Write);
    let mut buf = String::new();
    stream.read_to_string(&mut buf).expect("read response");
    let status = buf
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("status line");
    let (head, body) = buf.split_once("\r\n\r\n").expect("response head");
    let headers = head
        .lines()
        .skip(1)
        .filter_map(|line| line.split_once(':'))
        .map(|(k, v)| (k.to_ascii_lowercase(), v.trim().to_owned()))
        .collect();
    (status, headers, body.to_owned())
}

fn http_without_content_length(
    addr: SocketAddr,
    method: &str,
    path: &str,
    headers: &[(&str, &str)],
) -> (u16, HashMap<String, String>, String) {
    let mut stream = TcpStream::connect(addr).expect("connect");
    let mut req = format!("{method} {path} HTTP/1.1\r\nHost: demo.local\r\nConnection: close\r\n");
    for (k, v) in headers {
        req.push_str(&format!("{k}: {v}\r\n"));
    }
    req.push_str("\r\n");
    stream.write_all(req.as_bytes()).expect("write request");
    let _ = stream.shutdown(Shutdown::Write);
    let mut buf = String::new();
    stream.read_to_string(&mut buf).expect("read response");
    let status = buf
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("status line");
    let (head, body) = buf.split_once("\r\n\r\n").expect("response head");
    let headers = head
        .lines()
        .skip(1)
        .filter_map(|line| line.split_once(':'))
        .map(|(k, v)| (k.to_ascii_lowercase(), v.trim().to_owned()))
        .collect();
    (status, headers, body.to_owned())
}

fn cors(origins: &[&str]) -> CorsConfig {
    CorsConfig::new(origins.iter().map(|s| (*s).to_owned())).expect("valid test origins")
}

fn preflight_headers(origin: &str) -> [(&'static str, String); 3] {
    [
        ("Origin", origin.to_owned()),
        ("Access-Control-Request-Method", "POST".to_owned()),
        (
            "Access-Control-Request-Headers",
            "x-pelway-member-id, x-pelway-member-kind, content-type".to_owned(),
        ),
    ]
}

#[test]
fn cors_config_defaults_to_electron_and_dev_server() {
    let config = CorsConfig::default();
    assert!(config.allows("pelway://app"));
    assert!(config.allows("http://localhost:5173"));
    for origin in [
        "https://evil.example",
        "null",
        "pelway://app/",
        "http://localhost:5173/",
        "http://127.0.0.1:5173",
    ] {
        assert!(!config.allows(origin), "{origin} は許可しない");
    }
}

#[test]
fn cors_config_env_list_replaces_default_and_rejects_invalid() {
    let config = CorsConfig::from_vars(|name| {
        assert_eq!(name, CORS_ALLOWED_ORIGINS_ENV);
        Some("pelway://app, https://demo.example".to_owned())
    })
    .expect("valid env value");
    assert!(config.allows("https://demo.example"));
    assert!(!config.allows("http://localhost:5173"), "既定を置き換える");

    for value in [
        "*",
        "pelway://app,",
        "pelway://app,,https://demo.example",
        "pelway://app/path",
        "pelway://app?x=1",
        "pelway://app#x",
        "not a url",
        "",
    ] {
        assert!(
            CorsConfig::from_vars(|_| Some(value.to_owned())).is_err(),
            "{value:?} は拒否する"
        );
    }
    assert!(CorsConfig::from_vars(|_| None).is_ok(), "未設定は既定値");
}

#[test]
fn preflight_allows_listed_origin() {
    let addr = spawn(cors(&["pelway://app"]));
    let headers = preflight_headers("pelway://app");
    let headers_ref: Vec<(&str, &str)> = headers.iter().map(|(k, v)| (*k, v.as_str())).collect();
    let (status, headers, body) = http(addr, "OPTIONS", "/v1/anything", &headers_ref);

    assert_eq!(status, 204);
    assert_eq!(body, "");
    assert_eq!(
        headers
            .get("access-control-allow-origin")
            .map(String::as_str),
        Some("pelway://app")
    );
    assert_eq!(
        headers
            .get("access-control-allow-methods")
            .map(String::as_str),
        Some("GET, POST")
    );
    assert_eq!(
        headers
            .get("access-control-allow-headers")
            .map(String::as_str),
        Some("content-type, x-pelway-member-id, x-pelway-member-kind")
    );
    assert!(
        headers
            .get("vary")
            .is_some_and(|v| v.contains("Origin") && v.contains("Access-Control-Request-Method"))
    );
}

#[test]
fn disallowed_origin_is_rejected_before_routing() {
    let addr = spawn(cors(&["pelway://app"]));
    let preflight = preflight_headers("https://evil.example");
    let preflight_ref: Vec<(&str, &str)> =
        preflight.iter().map(|(k, v)| (*k, v.as_str())).collect();
    let (status, headers, body) = http(addr, "OPTIONS", "/v1/anything", &preflight_ref);
    assert_eq!(status, 403);
    assert!(!headers.contains_key("access-control-allow-origin"));
    assert!(body.contains("origin_not_allowed"));

    let path = format!(
        "{}?actor=m-tanaka",
        channels_path(&WorkspaceId::from(DEMO_WORKSPACE_ID))
    );
    let (status, headers, body) = http(addr, "GET", &path, &[("Origin", "https://evil.example")]);
    assert_eq!(status, 403);
    assert!(!headers.contains_key("access-control-allow-origin"));
    assert!(body.contains("origin_not_allowed"));
}

#[test]
fn actual_requests_echo_only_allowed_origin_and_requests_without_origin_still_work() {
    let addr = spawn(cors(&["pelway://app"]));
    let path = format!(
        "{}?actor=m-tanaka",
        channels_path(&WorkspaceId::from(DEMO_WORKSPACE_ID))
    );

    let (status, headers, _) = http(addr, "GET", &path, &[("Origin", "pelway://app")]);
    assert_eq!(status, 200);
    assert_eq!(
        headers
            .get("access-control-allow-origin")
            .map(String::as_str),
        Some("pelway://app")
    );

    let (status, headers, _) = http(addr, "GET", &path, &[]);
    assert_eq!(status, 200);
    assert!(!headers.contains_key("access-control-allow-origin"));
}

#[test]
fn browser_like_get_and_preflight_do_not_need_content_length() {
    let addr = spawn(cors(&["pelway://app"]));
    let path = format!(
        "{}?actor=m-tanaka",
        channels_path(&WorkspaceId::from(DEMO_WORKSPACE_ID))
    );
    let (status, _, _) =
        http_without_content_length(addr, "GET", &path, &[("Origin", "pelway://app")]);
    assert_eq!(status, 200);

    let preflight = preflight_headers("pelway://app");
    let preflight_ref: Vec<(&str, &str)> =
        preflight.iter().map(|(k, v)| (*k, v.as_str())).collect();
    let (status, _, _) =
        http_without_content_length(addr, "OPTIONS", "/v1/anything", &preflight_ref);
    assert_eq!(status, 204);
}

#[test]
fn default_serve_uses_default_origins_when_env_is_absent() {
    // CI・テスト環境では PELWAY_CORS_ALLOWED_ORIGINS を設定しない。環境変数を変えずに、
    // 既定の起動でも `pelway://app` を許すことを確かめる。
    if std::env::var_os(CORS_ALLOWED_ORIGINS_ENV).is_some() {
        return;
    }
    let addr = serve("127.0.0.1:0".parse().unwrap(), ledger())
        .expect("serve on 127.0.0.1:0")
        .local_addr();
    let preflight = preflight_headers("pelway://app");
    let preflight_ref: Vec<(&str, &str)> =
        preflight.iter().map(|(k, v)| (*k, v.as_str())).collect();
    let (status, _, _) = http(addr, "OPTIONS", "/v1/anything", &preflight_ref);
    assert_eq!(status, 204);
}
