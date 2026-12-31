//! CORS の Origin 許可リスト（#817）の結合試験。生の HTTP/1.1 要求で確かめる。

use std::collections::HashMap;
use std::env::VarError;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{Shutdown, SocketAddr, TcpStream};
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};

use pelway_contract::decision::decisions_path;
use pelway_contract::ids::WorkspaceId;
use pelway_contract::ledger::ApprovalLedger;
use pelway_contract::message::channels_path;
use pelway_contract::store::DEMO_WORKSPACE_ID;
use pelway_http::{CORS_ALLOWED_ORIGINS_ENV, CorsConfig, SharedLedger, serve_with_cors_config};

fn ledger() -> SharedLedger {
    Arc::new(Mutex::new(ApprovalLedger::new()))
}

fn spawn(cors: CorsConfig) -> SocketAddr {
    serve_with_cors_config("127.0.0.1:0".parse().unwrap(), ledger(), cors)
        .expect("serve on 127.0.0.1:0")
        .local_addr()
}

type Res = (u16, HashMap<String, String>, String);

/// 生の HTTP/1.1 要求を 1 回送り、(状態コード, ヘッダー, 本文) を返す。`host` は Host
/// の値（`None` で付けない）、`body` は `Some` で実長の Content-Length 付き（`None` で省略）。
fn raw_http(
    addr: SocketAddr,
    method: &str,
    path: &str,
    host: Option<&str>,
    headers: &[(&str, &str)],
    body: Option<&[u8]>,
) -> Res {
    let mut stream = TcpStream::connect(addr).expect("connect");
    let mut req = format!("{method} {path} HTTP/1.1\r\n");
    if let Some(host) = host {
        req.push_str(&format!("Host: {host}\r\n"));
    }
    req.push_str("Connection: close\r\n");
    for (k, v) in headers {
        req.push_str(&format!("{k}: {v}\r\n"));
    }
    if let Some(body) = body {
        req.push_str(&format!("Content-Length: {}\r\n", body.len()));
    }
    req.push_str("\r\n");
    stream.write_all(req.as_bytes()).expect("write request");
    if let Some(body) = body {
        stream.write_all(body).expect("write body");
    }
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

fn http(addr: SocketAddr, method: &str, path: &str, headers: &[(&str, &str)]) -> Res {
    // ブラウザは body の無い要求で Content-Length を省略するため、その形で送る。
    raw_http(addr, method, path, Some("127.0.0.1"), headers, None)
}

const MEMBER: [(&str, &str); 3] = [
    ("Content-Type", "application/json"),
    ("x-pelway-member-id", "m-tanaka"),
    ("x-pelway-member-kind", "human"),
];

fn post_decision(addr: SocketAddr, headers: &[(&str, &str)]) -> Res {
    let decisions = decisions_path(&WorkspaceId::from(DEMO_WORKSPACE_ID));
    let json = r#"{"channel_id":"ch-demo-anken-b","request_message_id":"msg-cors-01","requester":"m-cors","decider":"m-cors-d","question":"cors 拒否の検査","options":[{"option_id":"a","body":"案A"},{"option_id":"b","body":"案B"}]}"#;
    raw_http(
        addr,
        "POST",
        &decisions,
        Some("127.0.0.1"),
        headers,
        Some(json.as_bytes()),
    )
}

fn cors(origins: &[&str]) -> CorsConfig {
    CorsConfig::new(origins.iter().map(|s| (*s).to_owned())).expect("valid test origins")
}

fn preflight_headers(origin: &str) -> [(&'static str, &str); 3] {
    [
        ("Origin", origin),
        ("Access-Control-Request-Method", "POST"),
        (
            "Access-Control-Request-Headers",
            "x-pelway-member-id, x-pelway-member-kind, content-type",
        ),
    ]
}

fn channels_get_path() -> String {
    format!(
        "{}?actor=m-tanaka",
        channels_path(&WorkspaceId::from(DEMO_WORKSPACE_ID))
    )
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
        Ok("pelway://app, https://demo.example".to_owned())
    })
    .expect("valid env value");
    assert!(config.allows("https://demo.example"));
    assert!(!config.allows("http://localhost:5173"), "既定を置き換える");

    let parse = |value: &str| CorsConfig::from_vars(|_| Ok(value.to_owned()));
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
        assert!(parse(value).is_err(), "{value:?} は拒否する");
    }
    assert!(
        CorsConfig::from_vars(|_| Err(VarError::NotPresent)).is_ok(),
        "未設定は既定値"
    );
}

#[test]
fn cors_config_env_not_unicode_is_startup_error() {
    // 未設定だけが既定値に落ちる。UTF-8 でない設定値は既定へ戻さず起動失敗にする（設定値はエラーに出さない）。
    let err = CorsConfig::from_vars(|_| Err(VarError::NotUnicode("not-shown".into())))
        .expect_err("NotUnicode は起動失敗");
    assert!(
        !err.to_string().contains("not-shown"),
        "設定値をエラーに出さない"
    );
}

#[test]
fn cors_config_origin_syntax_accepts_ipv6_and_rejects_bad_port_and_brackets() {
    for value in ["http://[::1]:5173", "http://[::1]"] {
        assert!(
            CorsConfig::new([value]).is_ok(),
            "{value} は正当な IPv6 リテラル"
        );
    }
    for value in [
        "http://localhost:65536",
        "http://localhost:999999",
        "http://[localhost]:5173",
        "http://[not-an-ip]:5173",
    ] {
        assert!(CorsConfig::new([value]).is_err(), "{value} は拒否する");
    }
}

#[test]
fn preflight_allows_listed_origin() {
    let addr = spawn(cors(&["pelway://app"]));
    let preflight = preflight_headers("pelway://app");
    let (status, headers, body) = http(addr, "OPTIONS", "/v1/anything", &preflight);

    assert_eq!(status, 204);
    assert_eq!(body, "");
    assert!(headers["access-control-allow-origin"] == "pelway://app");
    assert!(headers["access-control-allow-methods"] == "GET, POST");
    let ah = &headers["access-control-allow-headers"];
    assert!(ah == "content-type, x-pelway-member-id, x-pelway-member-kind");
    let vary = &headers["vary"];
    assert!(vary == "Origin, Access-Control-Request-Method, Access-Control-Request-Headers");
}

#[test]
fn disallowed_origin_is_rejected_before_routing() {
    let addr = spawn(cors(&["pelway://app"]));
    let preflight = preflight_headers("https://evil.example");
    let (status, headers, body) = http(addr, "OPTIONS", "/v1/anything", &preflight);
    assert_eq!(status, 403);
    assert!(!headers.contains_key("access-control-allow-origin"));
    assert!(body.contains("origin_not_allowed"));

    let path = channels_get_path();
    let evil = [("Origin", "https://evil.example")];
    let (status, headers, body) = http(addr, "GET", &path, &evil);
    assert_eq!(status, 403);
    assert!(!headers.contains_key("access-control-allow-origin"));
    assert!(body.contains("origin_not_allowed"));

    // 実 POST は handle_preflight を経由しないため実経路で確かめる。投稿が保存されないことは一覧で見る。
    let decisions = decisions_path(&WorkspaceId::from(DEMO_WORKSPACE_ID));
    // fixture の有効性: Origin 無しの同じ POST は 200 で保存される。
    let (status, _, _) = post_decision(addr, &MEMBER);
    assert_eq!(status, 200);

    let evil_post = [
        ("Origin", "https://evil.example"),
        MEMBER[0],
        MEMBER[1],
        MEMBER[2],
    ];
    let (status, headers, body) = post_decision(addr, &evil_post);
    assert_eq!(status, 403);
    assert!(!headers.contains_key("access-control-allow-origin"));
    assert!(body.contains("origin_not_allowed"));

    let (status, _, body) = http(addr, "GET", &format!("{decisions}?actor=m-cors-d"), &[]);
    assert_eq!(status, 200);
    assert_eq!(body.matches("cors 拒否の検査").count(), 1, "{body}");
}
#[test]
fn actual_requests_echo_only_allowed_origin_and_requests_without_origin_still_work() {
    let addr = spawn(cors(&["pelway://app"]));
    let path = channels_get_path();

    let (status, headers, _) = http(addr, "GET", &path, &[("Origin", "pelway://app")]);
    assert_eq!(status, 200);
    assert!(headers["access-control-allow-origin"] == "pelway://app");

    let (status, headers, _) = http(addr, "GET", &path, &[]);
    assert_eq!(status, 200);
    assert!(!headers.contains_key("access-control-allow-origin"));
}

/// 起動した子プロセス。捨てるときに必ず止める（テスト失敗で残さない）。
struct ChildServer(Child);

impl Drop for ChildServer {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

#[test]
fn default_serve_uses_default_origins_when_env_is_absent() {
    // 環境変数はプロセス全体に効き、ほかの試験のスレッドも同じプロセスで動く。この
    // プロセスの環境は変えず、子プロセスに渡す環境だけから外して通常の起動口を通す。
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_pelway-demo-server"));
    // LLM の設定なども外側の環境に依存させない。
    for (name, _) in std::env::vars_os() {
        if name.to_string_lossy().starts_with("PELWAY_") {
            cmd.env_remove(name);
        }
    }
    cmd.env_remove(CORS_ALLOWED_ORIGINS_ENV)
        .env_remove(pelway_runner::demo::API_KEY_ENV)
        .env("PELWAY_DEMO_BIND_ADDR", "127.0.0.1:0")
        // 標準入力が閉じると終わるので、試験の間は開けておく。
        .stdin(Stdio::piped())
        .stdout(Stdio::piped());
    let mut server = ChildServer(cmd.spawn().expect("spawn pelway-demo-server"));
    let mut ready = String::new();
    BufReader::new(server.0.stdout.take().expect("stdout pipe"))
        .read_line(&mut ready)
        .expect("read readiness");
    let addr = ready
        .split_whitespace()
        .find_map(|part| part.strip_prefix("addr="))
        .unwrap_or_else(|| panic!("readiness has no addr: {ready:?}"))
        .parse()
        .expect("readiness addr parses");

    let preflight = preflight_headers("pelway://app");
    let (status, headers, _) = http(addr, "OPTIONS", "/v1/anything", &preflight);
    assert_eq!(status, 204);
    assert!(headers["access-control-allow-origin"] == "pelway://app");
}

#[test]
fn host_outside_loopback_allowlist_is_rejected() {
    let addr = spawn(cors(&["pelway://app"]));
    let path = channels_get_path();

    // DNS rebinding を通ったブラウザの要求は attacker の Host を名乗る。ポートが
    // 合っていても、接尾辞でごまかしても、読み取り経路へ進めない。
    for host in [
        "attacker.example".to_owned(),
        format!("attacker.example:{}", addr.port()),
        "127.0.0.1.evil.example".to_owned(),
    ] {
        let (status, _, body) = raw_http(addr, "GET", &path, Some(&host), &[], None);
        assert_eq!(status, 403, "Host: {host} は拒否");
        assert!(body.contains("host_not_allowed"), "body: {body}");
    }

    // 既存の curl クライアントが使うループバックの Host は維持する。
    for host in [
        format!("127.0.0.1:{}", addr.port()),
        format!("localhost:{}", addr.port()),
        "127.0.0.1".to_owned(),
        "localhost".to_owned(),
    ] {
        let (status, _, _) = raw_http(addr, "GET", &path, Some(&host), &[], None);
        assert_eq!(status, 200, "Host: {host} は許す");
    }

    // Host の無い要求はブラウザからは送れない（ブラウザは必ず Host を付ける）ため、
    // 従来どおり経路処理へ進む。Content-Length の省略もこの経路で通る。
    let (status, _, _) = raw_http(addr, "GET", &path, None, &[], None);
    assert_eq!(status, 200);
}

#[test]
fn responses_vary_by_origin_even_without_origin() {
    let addr = spawn(cors(&["pelway://app"]));
    let path = channels_get_path();

    // Origin なしの応答にも Vary: Origin を付ける。付けないと共有キャッシュが
    // ACAO の無い応答を許可 Origin 付きの要求へ再利用しうる。
    let (status, headers, _) = http(addr, "GET", &path, &[]);
    assert_eq!(status, 200);
    assert_eq!(headers.get("vary").map(String::as_str), Some("Origin"));

    let (status, headers, _) = http(addr, "GET", &path, &[("Origin", "pelway://app")]);
    assert_eq!(status, 200);
    assert_eq!(headers.get("vary").map(String::as_str), Some("Origin"));
}

#[test]
fn preflight_no_content_has_no_content_length() {
    // RFC 9110 §8.6: 204 に Content-Length を送ってはならない。
    let addr = spawn(cors(&["pelway://app"]));
    let preflight = preflight_headers("pelway://app");
    let (status, headers, body) = http(addr, "OPTIONS", "/v1/anything", &preflight);
    assert_eq!(status, 204);
    assert_eq!(body, "");
    assert!(
        !headers.contains_key("content-length"),
        "204 に Content-Length を付けない: {headers:?}"
    );
}
