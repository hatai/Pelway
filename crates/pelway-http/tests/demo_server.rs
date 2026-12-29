//! デモ用サーバー起動口（#590）の結合テスト。実際の実行バイナリを子プロセスで
//! 起動し、既定の固定ポート・環境変数・seed・再起動・台本モードを HTTP で確かめる。

#[path = "../../pelway-db/tests/common/mod.rs"]
mod common;
mod mail_mock;

use std::io::{BufRead, BufReader, Read, Write};
use std::net::{Shutdown, SocketAddr, TcpStream};
use std::process::{Child, Command, Stdio};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use pelway_contract::approval::{Decider, approve_path, card_path, comments_path, revise_path};
use pelway_contract::decision::{decide_path, decisions_path};
use pelway_contract::ids::{CardId, ChannelId, DecisionId, WorkspaceId};
use pelway_contract::ledger::{ApprovalLedger, NewCard};
use pelway_contract::message::{channel_messages_path, channel_path, channels_path};
use pelway_contract::server_status::SERVER_STATUS_PATH;
use pelway_contract::snapshot::ActionPayload;
use pelway_contract::store::{DEMO_CHANNEL_ID, DEMO_WORKSPACE_ID};
use pelway_contract::task::ActionKind;
use pelway_db::chat::ChatDb;
use pelway_http::mail::{
    ACCOUNT_ENV, ALLOWED_ENV, DATABASE_URL_ENV, DRAFT_RECIPIENT_ENV, ENABLED_ENV, FROM_ENV,
    LOOPBACK_ENV, TOKEN_ENV,
};
use serde_json::{Value, json};
use sqlx::migrate::Migrate;
use sqlx::{Connection, PgConnection};

/// 既定の固定ポートを使うテスト同士が同時に起動しないようにする。
static PROCESS_LOCK: Mutex<()> = Mutex::new(());

/// 起動した子プロセス。捨てるときに必ず止める（テスト失敗で残さない）。
struct DemoServer {
    child: Child,
    addr: SocketAddr,
    ready: String,
}

impl Drop for DemoServer {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

/// 生の HTTP/1.1 要求を 1 回送り、(状態コード, 本文) を返す。
fn http(
    addr: SocketAddr,
    method: &str,
    path: &str,
    headers: &[(&str, &str)],
    body: &[u8],
) -> (u16, String) {
    let mut stream = TcpStream::connect(addr).expect("connect");
    stream
        .set_read_timeout(Some(Duration::from_secs(2)))
        .expect("read timeout");
    stream
        .set_write_timeout(Some(Duration::from_secs(2)))
        .expect("write timeout");
    let mut req = format!("{method} {path} HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n");
    for (k, v) in headers {
        req.push_str(&format!("{k}: {v}\r\n"));
    }
    req.push_str(&format!("Content-Length: {}\r\n\r\n", body.len()));
    stream.write_all(req.as_bytes()).expect("write head");
    stream.write_all(body).expect("write body");
    let _ = stream.shutdown(Shutdown::Write);
    let mut buf = String::new();
    stream.read_to_string(&mut buf).expect("read response");
    let status = buf
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("status line");
    let resp_body = buf.split("\r\n\r\n").nth(1).unwrap_or("").to_owned();
    (status, resp_body)
}

fn get_json(addr: SocketAddr, path: &str, actor: &str) -> (u16, Value) {
    let sep = if path.contains('?') { "&" } else { "?" };
    let (status, body) = http(addr, "GET", &format!("{path}{sep}actor={actor}"), &[], b"");
    (status, serde_json::from_str(&body).unwrap_or(Value::Null))
}

fn post_message(addr: SocketAddr, client_msg_id: &str, body: &str) -> (u16, String) {
    http(
        addr,
        "POST",
        &channel_messages_path(&ChannelId::from(DEMO_CHANNEL_ID)),
        &[
            ("x-pelway-member-id", "m-tanaka"),
            ("x-pelway-member-kind", "human"),
        ],
        json!({"client_msg_id": client_msg_id, "body": body, "thread_root": null})
            .to_string()
            .as_bytes(),
    )
}

fn messages_path() -> String {
    channel_messages_path(&ChannelId::from(DEMO_CHANNEL_ID))
}

fn message_bodies(addr: SocketAddr) -> Vec<String> {
    let (status, json) = get_json(addr, &messages_path(), "m-tanaka");
    assert_eq!(status, 200, "{json}");
    json.as_array()
        .expect("messages is an array")
        .iter()
        .map(|m| m["body"].as_str().expect("body").to_owned())
        .collect()
}

/// 実行バイナリのコマンドを作る。LLM・起動口に関わる環境はテストごとに明示し、
/// 外側の環境には依存しない。
fn demo_server_command() -> Command {
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_pelway-demo-server"));
    cmd.env_remove("PELWAY_DEMO_BIND_ADDR")
        .env_remove("PELWAY_DEMO_DATABASE_URL")
        // mise.toml の既定（ランダムポート）が環境にあっても、デモ用の固定既定値を
        // 上書きしないことを確かめる。起動口が読むのは PELWAY_DEMO_BIND_ADDR だけ。
        .env("PELWAY_BIND_ADDR", "127.0.0.1:0")
        .env_remove(pelway_runner::demo::API_KEY_ENV)
        .env_remove(pelway_runner::demo::MODE_ENV)
        .env_remove("PELWAY_LLM_KEY_ENV")
        .env_remove("PELWAY_LLM_PROVIDER")
        .env_remove("PELWAY_LLM_BASE_URL")
        .env_remove("PELWAY_LLM_CUSTOM_BASE_URL")
        .env_remove("PELWAY_LLM_CHAT_MODEL")
        .env_remove("PELWAY_LLM_EMBED_MODEL")
        .env_remove("PELWAY_LLM_RESPONSE_FORMAT")
        .env_remove("PELWAY_LLM_TIMEOUT_SECS")
        .env_remove("PELWAY_LLM_BASIS")
        .env_remove(ENABLED_ENV)
        .env_remove(DRAFT_RECIPIENT_ENV);
    cmd
}

/// 実バイナリを起動し、1 行目の readiness から待ち受けアドレスを読む。
fn spawn_server(bind_addr: Option<&str>) -> DemoServer {
    spawn_command(demo_server_command(), bind_addr)
}

fn spawn_command(mut cmd: Command, bind_addr: Option<&str>) -> DemoServer {
    cmd.stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    if let Some(value) = bind_addr {
        cmd.env("PELWAY_DEMO_BIND_ADDR", value);
    }
    let mut child = cmd.spawn().expect("spawn pelway-demo-server");
    let stdout = child.stdout.take().expect("stdout pipe");
    let mut reader = BufReader::new(stdout);
    let mut ready = String::new();
    let read = reader.read_line(&mut ready).expect("read readiness");
    assert!(read > 0, "readiness line is missing: {ready:?}");
    let addr_text = ready
        .split_whitespace()
        .find_map(|part| part.strip_prefix("addr="))
        .unwrap_or_else(|| panic!("readiness has no addr: {ready:?}"));
    let addr = addr_text.parse().expect("readiness addr parses");
    DemoServer { child, addr, ready }
}

/// 起動が失敗するはずの設定で、2 秒以内に非零終了し、その理由が
/// 非ループバックの拒否であることを確かめる。
fn spawn_expect_startup_failure(bind_addr: &str) {
    let mut cmd = demo_server_command();
    cmd.stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .env("PELWAY_DEMO_BIND_ADDR", bind_addr);
    let mut child = cmd.spawn().expect("spawn pelway-demo-server");
    let mut stderr = child.stderr.take().expect("stderr pipe");
    let deadline = Instant::now() + Duration::from_secs(2);
    loop {
        if let Some(status) = child.try_wait().expect("try_wait") {
            assert!(!status.success(), "startup unexpectedly succeeded");
            let mut err = String::new();
            stderr.read_to_string(&mut err).expect("read stderr");
            assert!(
                err.contains("must be exactly 127.0.0.1"),
                "startup failed for a reason other than loopback rejection: {err}"
            );
            return;
        }
        if Instant::now() > deadline {
            let _ = child.kill();
            let _ = child.wait();
            panic!("process did not exit after invalid bind addr");
        }
        std::thread::sleep(Duration::from_millis(10));
    }
}

/// いま空いているポートを一度だけ借りて番号を返す（カスタム値の待ち受けを
/// 固定値で確かめるため。返した後に競合する可能性は残るが、テスト開始までの
/// 間は短い）。
fn unused_port() -> u16 {
    std::net::TcpListener::bind("127.0.0.1:0")
        .expect("bind ephemeral")
        .local_addr()
        .expect("local addr")
        .port()
}

fn wait_until(mut f: impl FnMut() -> bool) -> bool {
    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        if f() {
            return true;
        }
        if Instant::now() > deadline {
            return false;
        }
        std::thread::sleep(Duration::from_millis(10));
    }
}

// 受け入れ条件1・3: 既定は loopback の固定ポートで、seed 入りのチャンネルと
// メッセージが HTTP GET に返る。
#[test]
fn default_addr_is_fixed_loopback_and_seed_is_served() {
    let _guard = PROCESS_LOCK.lock().expect("process lock");
    let server = spawn_server(None);
    assert_eq!(server.addr, "127.0.0.1:8787".parse().unwrap());
    assert!(
        server.ready.contains("pid="),
        "readiness has pid: {}",
        server.ready
    );

    let path = channels_path(&WorkspaceId::from(DEMO_WORKSPACE_ID));
    let (status, channels) = get_json(server.addr, &path, "m-tanaka");
    assert_eq!(status, 200, "{channels}");
    let channels = channels.as_array().expect("channels is an array");
    assert_eq!(channels.len(), 1, "{channels:?}");
    assert_eq!(channels[0]["channel_id"], DEMO_CHANNEL_ID);
    assert_eq!(channels[0]["name"], "案件B");

    let info_path = channel_path(&ChannelId::from(DEMO_CHANNEL_ID));
    let (status, info) = get_json(server.addr, &info_path, "m-tanaka");
    assert_eq!(status, 200, "{info}");
    assert_eq!(info["channel_id"], DEMO_CHANNEL_ID);
    assert_eq!(info["name"], "案件B");
    assert!(
        info["members"]
            .as_array()
            .expect("members is an array")
            .iter()
            .any(|m| m["display_name"] == "ハル" && m["member_kind"] == "bot"),
        "seeded bot member is served: {info}"
    );

    let bodies = message_bodies(server.addr);
    assert_eq!(
        bodies,
        vec![
            "案件B、顧客から納期延長の相談が来ています",
            "B社の受け入れテストの準備が遅れていて、今の納期では確認が終わらないそうです",
            "開発は予定どおりです。納期を延ばす間も、テスト環境は残せます",
            "返事は今日のうちにしたいです。案が出たら私が決めます",
            "了解です。ハルに案を出してもらいます",
        ]
    );
}

// 受け入れ条件2: PELWAY_DEMO_BIND_ADDR で待ち受けを変えられ、loopback 以外は拒否する。
#[test]
fn env_bind_addr_is_used_and_non_loopback_is_rejected() {
    let _guard = PROCESS_LOCK.lock().expect("process lock");
    let port = unused_port();
    let bind = format!("127.0.0.1:{port}");
    let server = spawn_server(Some(&bind));
    assert_eq!(
        server.addr,
        bind.parse().unwrap(),
        "env override is used exactly"
    );
    drop(server);

    let non_loopback = format!(
        "{}:8787",
        include_str!("fixtures/non-loopback-addrs.txt")
            .lines()
            .next()
            .unwrap()
    );
    spawn_expect_startup_failure(&non_loopback);
}

// 受け入れ条件4: 投稿してからプロセスを止め、再起動すると seed の初期状態へ戻る。
#[test]
fn restart_restores_initial_state() {
    let _guard = PROCESS_LOCK.lock().expect("process lock");
    let initial = {
        let server = spawn_server(Some("127.0.0.1:0"));
        let before = message_bodies(server.addr);
        let (status, resp) = post_message(server.addr, "cm-restart-check", "再起動で消える投稿");
        assert_eq!(status, 200, "{resp}");
        let after = message_bodies(server.addr);
        assert!(
            after.contains(&"再起動で消える投稿".to_owned()),
            "{after:?}"
        );
        before
    };

    let server = spawn_server(Some("127.0.0.1:0"));
    let restarted = message_bodies(server.addr);
    assert_eq!(restarted, initial, "restart returns to seeded GET state");
    assert!(!restarted.contains(&"再起動で消える投稿".to_owned()));
}

fn server_status(addr: SocketAddr) -> Value {
    let (status, body) = http(addr, "GET", SERVER_STATUS_PATH, &[], b"");
    assert_eq!(status, 200, "{body}");
    serde_json::from_str(&body).expect("status json")
}

// #336: キーがあっても台本モードに切り替えられ、状態の API で画面に知らせる。
// 接続先は、誰も待ち受けていない loopback にする（メンションを送らないので、つなぎもしない）。
#[test]
fn script_mode_can_be_chosen_with_a_key_and_is_reported() {
    let _guard = PROCESS_LOCK.lock().expect("process lock");
    for (mode, word) in [(Some("script"), "script"), (None, "live")] {
        let mut cmd = demo_server_command();
        cmd.env(pelway_runner::demo::API_KEY_ENV, "synthetic-key")
            .env("PELWAY_LLM_CUSTOM_BASE_URL", "http://127.0.0.1:9");
        if let Some(mode) = mode {
            cmd.env(pelway_runner::demo::MODE_ENV, mode);
        }
        let server = spawn_command(cmd, Some("127.0.0.1:0"));
        let expected = format!(" llm={word} ");
        assert!(server.ready.contains(&expected), "{}", server.ready);
        assert_eq!(
            server_status(server.addr),
            json!({"status": "ready", "llm": word})
        );
    }
}

// 受け入れ条件5: LLM API キーが無くても起動し、メンションには台本の応答が載る。
#[test]
fn missing_llm_key_starts_script_mode_and_mention_returns_script() {
    let _guard = PROCESS_LOCK.lock().expect("process lock");
    let server = spawn_server(Some("127.0.0.1:0"));
    assert!(
        server.ready.contains("llm=script"),
        "readiness says script mode: {}",
        server.ready
    );
    assert_eq!(
        server_status(server.addr),
        json!({"status": "ready", "llm": "script"})
    );

    let (status, resp) = post_message(
        server.addr,
        "cm-mention-script",
        "@ハル 納期延長の案を2つ作って",
    );
    assert_eq!(status, 200, "{resp}");
    assert!(
        wait_until(|| {
            let bodies = message_bodies(server.addr);
            bodies.iter().any(|b| b.contains("依頼を受け付けました"))
                && bodies.iter().any(|b| {
                    b.contains("案A: 納期を2週間延ばす案")
                        && b.contains("案B: 範囲を絞って納期を守る案")
                })
        }),
        "scripted A/B response appears: {:?}",
        message_bodies(server.addr)
    );
}

// #549: 保存先のデータベースを渡すと、プロセスを止めて起動し直しても
// チャンネルと発言が残り、続きの seq で投稿できる。
#[test]
fn restart_keeps_channels_and_messages_with_database() {
    let rt = tokio::runtime::Runtime::new().expect("runtime");
    let Some(db) = rt.block_on(common::TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    let spawn = || {
        let mut cmd = demo_server_command();
        cmd.env("PELWAY_DEMO_DATABASE_URL", db.url());
        spawn_command(cmd, Some("127.0.0.1:0"))
    };
    let read = |addr| {
        let channels = channels_path(&WorkspaceId::from(DEMO_WORKSPACE_ID));
        (
            get_json(addr, &channels, "m-tanaka"),
            get_json(addr, &messages_path(), "m-tanaka"),
        )
    };

    let server = spawn();
    assert!(server.ready.contains("store=postgres"), "{}", server.ready);
    let (status, posted) = post_message(server.addr, "cm-persist-1", "再起動でも残る投稿");
    assert_eq!(status, 200, "{posted}");
    let before = read(server.addr);
    drop(server);

    let server = spawn();
    assert_eq!(read(server.addr), before, "再起動の前と同じ内容が返る");
    let (status, resent) = post_message(server.addr, "cm-persist-1", "再起動でも残る投稿");
    assert_eq!((status, resent), (200, posted.clone()), "再送は冪等");
    let (status, next) = post_message(server.addr, "cm-persist-2", "次の投稿");
    assert_eq!(status, 200, "{next}");
    let seq = |text: &str| serde_json::from_str::<Value>(text).expect("json")["seq"].as_u64();
    assert_eq!(seq(&next), seq(&posted).map(|n| n + 1));
    drop(server);
    rt.block_on(db.dispose());
}

/// 本物の送信を有効にしたときの送信元。
const MAIL_FROM: &str = "sender@example.invalid";

/// 宛先がアドレスの承認カードを、サーバーの外から保存先に作る。
fn save_card(url: &str, id: &CardId) {
    let mut ledger = ApprovalLedger::new();
    ledger
        .attach_persistence(Box::new(ChatDb::connect(url).expect("connect")), &[])
        .expect("attach");
    ledger
        .create_card(NewCard {
            workspace_id: DEMO_WORKSPACE_ID.into(),
            channel_id: DEMO_CHANNEL_ID.into(),
            card_id: id.clone(),
            payload: ActionPayload {
                action_kind: ActionKind::CustomerSend,
                recipient: "customer@example.invalid".to_owned(),
                body: "合成データの本文".to_owned(),
                attachments: Vec::new(),
                account: MAIL_FROM.to_owned(),
                scope: Vec::new(),
                reference_version: None,
                integration_version: None,
                subject: Some("件名".to_owned()),
            },
            requester: "m-tanaka".into(),
            decider: Decider::Member("m-yamamoto".into()),
            deadline: None,
        })
        .expect("new card");
}

/// 本物の送信を有効にする変数を揃える。送り先は `loopback`。
fn enable_mail(cmd: &mut Command, url: &str, loopback: &str) {
    cmd.env(ENABLED_ENV, "true")
        .env(DATABASE_URL_ENV, url)
        .env(TOKEN_ENV, "canary-token")
        .env(ACCOUNT_ENV, "acct0synthetic")
        .env(FROM_ENV, MAIL_FROM)
        .env(ALLOWED_ENV, "customer@example.invalid")
        .env(LOOPBACK_ENV, loopback);
}

// #1438: 本物の送信を有効にして足りない設定があれば、疑似送信に落ちずに起動をやめる。
#[test]
fn incomplete_mail_settings_fail_startup() {
    let run = |name: &str, value: &str| {
        let mut cmd = demo_server_command();
        enable_mail(&mut cmd, "postgres://synthetic", "127.0.0.1:1");
        let output = cmd
            .stdin(Stdio::null())
            .env("PELWAY_DEMO_BIND_ADDR", "127.0.0.1:0")
            .env(name, value)
            .output()
            .expect("run pelway-demo-server");
        assert!(!output.status.success(), "{name}");
        assert!(output.stdout.is_empty(), "待ち受けを始めない: {name}");
        String::from_utf8_lossy(&output.stderr).into_owned()
    };
    for name in [ALLOWED_ENV, FROM_ENV, DATABASE_URL_ENV, LOOPBACK_ENV] {
        let err = run(name, "");
        assert!(err.contains(name), "{err}");
        assert!(!err.contains("canary-token"), "{err}");
    }
    // #1730: 下書きの宛先は、送信が有効で、許可リストにあるときだけ使える。
    const OTHER: &str = "other@example.invalid";
    let err = run(DRAFT_RECIPIENT_ENV, OTHER);
    assert!(
        err.contains(DRAFT_RECIPIENT_ENV) && err.contains(ALLOWED_ENV),
        "{err}"
    );
    assert!(!err.contains("example.invalid"), "{err}");
    let output = demo_server_command()
        .stdin(Stdio::null())
        .env("PELWAY_DEMO_BIND_ADDR", "127.0.0.1:0")
        .env(DRAFT_RECIPIENT_ENV, OTHER)
        .output()
        .expect("run pelway-demo-server");
    assert!(!output.status.success() && output.stdout.is_empty());
    let err = String::from_utf8_lossy(&output.stderr);
    assert!(
        err.contains(DRAFT_RECIPIENT_ENV) && err.contains(ENABLED_ENV),
        "{err}"
    );
    assert!(!err.contains("example.invalid"), "{err}");
    let err = run(LOOPBACK_ENV, "192.0.2.1:80");
    assert!(err.contains("PELWAY_MAIL_LOOPBACK_ADDR"), "{err}");
}

// #1438: 応答が得られなかった送信は、サーバーを起動し直しても、もう一度は出ない。
#[test]
fn unknown_mail_outcome_is_not_sent_again_after_restart() {
    let rt = tokio::runtime::Runtime::new().expect("runtime");
    let Some(db) = rt.block_on(common::TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    let mock = mail_mock::MailMock::start(mail_mock::Reply::Close);
    let spawn = || {
        let mut cmd = demo_server_command();
        enable_mail(&mut cmd, &db.url(), &mock.addr.to_string());
        spawn_command(cmd, Some("127.0.0.1:0"))
    };
    let id = CardId::from("card-mail-restart");
    drop(spawn());
    save_card(&db.url(), &id);
    let approve = |server: &DemoServer, key: &str| {
        let (_, card) = get_json(server.addr, &card_path(&id), "m-yamamoto");
        let body = json!({
            "card_id": id,
            "card_version": card["card_version"],
            "snapshot_hash": card["snapshot_hash"],
            "send_route": card["send_route"]["kind"],
            "idempotency_key": key,
        });
        let headers = [
            ("x-pelway-member-id", "m-yamamoto"),
            ("x-pelway-member-kind", "human"),
        ];
        let body = body.to_string();
        http(
            server.addr,
            "POST",
            &approve_path(&id),
            &headers,
            body.as_bytes(),
        )
    };

    let mut server = spawn();
    assert!(server.ready.contains("mail=loopback"), "{}", server.ready);
    let (status, body) = approve(&server, "mail-restart-000001");
    assert_eq!(status, 200, "{body}");
    assert!(body.contains("outcome_unknown"), "{body}");
    server.child.kill().expect("kill");
    let mut log = String::new();
    let mut stderr = server.child.stderr.take().expect("stderr");
    stderr.read_to_string(&mut log).expect("read stderr");
    assert!(log.contains("mail send finished"), "{log}");
    for secret in ["canary-token", "example.invalid", "件名", "合成データ"] {
        assert!(!log.contains(secret), "{log}");
    }

    let server = spawn();
    let (status, body) = approve(&server, "mail-restart-000002");
    assert_eq!(status, 409, "{body}");
    let requests = mock.requests();
    assert_eq!(requests.len(), 1);
    assert!(
        !format!("{requests:?}").contains("canary-token"),
        "模擬サーバーに本物のトークンを渡さない"
    );
    drop(server);
    rt.block_on(db.dispose());
}

// #1529: 同じデータベースを使うサーバーは 1 つだけ。強制終了の後はそのまま起動でき、
// lock の接続だけを失ったサーバーは終了する。
#[test]
fn database_is_used_by_one_server_at_a_time() {
    let rt = tokio::runtime::Runtime::new().expect("runtime");
    let Some(db) = rt.block_on(common::TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    let command = |mail: bool| {
        let mut cmd = demo_server_command();
        cmd.env(DATABASE_URL_ENV, db.url());
        if mail {
            enable_mail(&mut cmd, &db.url(), "127.0.0.1:1");
        }
        cmd
    };
    let mut first = spawn_command(command(false), Some("127.0.0.1:0"));
    for mail in [false, true] {
        let second = command(mail)
            .stdin(Stdio::null())
            .env("PELWAY_DEMO_BIND_ADDR", "127.0.0.1:0")
            .output()
            .expect("run pelway-demo-server");
        assert!(!second.status.success(), "mail={mail}");
        assert!(second.stdout.is_empty(), "待ち受けを始めない: mail={mail}");
        let err = String::from_utf8_lossy(&second.stderr);
        assert!(err.contains("別のサーバーが使っています"), "{err}");
    }
    assert!(!message_bodies(first.addr).is_empty(), "1 つ目は動き続ける");

    first.child.kill().expect("kill");
    let mut next = spawn_command(command(true), Some("127.0.0.1:0"));
    // 標準エラーの読み手がいなくても終了する。
    drop(next.child.stderr.take());

    let cut: Vec<bool> = rt
        .block_on(
            sqlx::query_scalar(
                "SELECT pg_terminate_backend(pid) FROM pg_locks \
                 WHERE locktype = 'advisory' AND granted AND database = \
                 (SELECT oid FROM pg_database WHERE datname = current_database())",
            )
            .fetch_all(&db.owner),
        )
        .expect("terminate");
    assert_eq!(cut, [true], "lock を持つ接続は 1 つ");
    let mut status = None;
    assert!(
        wait_until(|| {
            status = next.child.try_wait().expect("try_wait");
            status.is_some()
        }),
        "lock を失ったサーバーは終了する"
    );
    assert!(!status.expect("status").success());
    drop(spawn_command(command(false), Some("127.0.0.1:0")));
    rt.block_on(db.dispose());
}

// #1529、#1730: 本物の送信が有効なとき、台本モードの下書きから作るカードも、サーバーの
// 送信元から設定した宛先へ送れる。
#[test]
fn drafted_card_is_sent_to_the_configured_recipient() {
    let rt = tokio::runtime::Runtime::new().expect("runtime");
    let Some(db) = rt.block_on(common::TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    const TO: &str = "customer@example.invalid";
    let mock = mail_mock::MailMock::start(mail_mock::Reply::Accept);
    let mut cmd = demo_server_command();
    enable_mail(&mut cmd, &db.url(), &mock.addr.to_string());
    cmd.env(DRAFT_RECIPIENT_ENV, TO);
    let server = spawn_command(cmd, Some("127.0.0.1:0"));
    let (status, body) = post_message(server.addr, "cm-sender", "@ハル 納期延長の案を2つ作って");
    assert_eq!(status, 200, "{body}");
    let workspace = WorkspaceId::from(DEMO_WORKSPACE_ID);
    let mut decision = Value::Null;
    assert!(wait_until(|| {
        decision = get_json(server.addr, &decisions_path(&workspace), "m-yamamoto").1[0].clone();
        decision.is_object()
    }));
    let id = DecisionId::from(decision["decision_id"].as_str().expect("decision_id"));
    let headers = [
        ("x-pelway-member-id", "m-yamamoto"),
        ("x-pelway-member-kind", "human"),
    ];
    let request = json!({"decision_id": id, "version": decision["version"], "option_id": "a"});
    let request = request.to_string();
    let (status, body) = http(
        server.addr,
        "POST",
        &decide_path(&id),
        &headers,
        request.as_bytes(),
    );
    assert_eq!(status, 200, "{body}");
    let inbox_path = format!("/v1/workspaces/{DEMO_WORKSPACE_ID}/inbox");
    let mut card_id = Value::Null;
    assert!(wait_until(|| {
        let (_, inbox) = get_json(server.addr, &inbox_path, "m-yamamoto");
        card_id = inbox["needs_my_decision"][0]["card_id"].clone();
        card_id.is_string()
    }));
    let card_id = CardId::from(card_id.as_str().expect("card_id"));
    let (_, card) = get_json(server.addr, &card_path(&card_id), "m-yamamoto");
    assert_eq!(card["payload"]["account"], MAIL_FROM, "{card}");
    assert_eq!(card["payload"]["recipient"], TO, "{card}");
    let request = json!({
        "card_id": card_id,
        "card_version": card["card_version"],
        "snapshot_hash": card["snapshot_hash"],
        "send_route": card["send_route"]["kind"],
        "idempotency_key": "mail-drafted-000001",
    });
    let request = request.to_string();
    let (status, body) = http(
        server.addr,
        "POST",
        &approve_path(&card_id),
        &headers,
        request.as_bytes(),
    );
    assert_eq!(status, 200, "{body}");
    let requests = mock.requests();
    assert_eq!(requests.len(), 1);
    assert_eq!(requests[0].1["to"], TO, "{requests:?}");
    drop(server);
    rt.block_on(db.dispose());
}

// #1481: 承認カードが、直した本文・コメント・承認の結果ごと再起動の後も残る。
#[test]
fn restart_keeps_approval_card_with_database() {
    let rt = tokio::runtime::Runtime::new().expect("runtime");
    let Some(db) = rt.block_on(common::TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    let spawn = || {
        let mut cmd = demo_server_command();
        cmd.env("PELWAY_DEMO_DATABASE_URL", db.url());
        spawn_command(cmd, Some("127.0.0.1:0"))
    };
    let id = CardId::from("card-restart");
    let read = |addr| {
        let (status, card) = get_json(addr, &card_path(&id), "m-yamamoto");
        assert_eq!(status, 200, "{card}");
        card
    };
    let post = |addr, path: &str, body: Value| {
        let headers = [
            ("x-pelway-member-id", "m-yamamoto"),
            ("x-pelway-member-kind", "human"),
        ];
        let (status, text) = http(addr, "POST", path, &headers, body.to_string().as_bytes());
        assert_eq!(status, 200, "{text}");
    };

    // 最初の起動で workspace が保存される。
    drop(spawn());
    save_card(&db.url(), &id);

    let server = spawn();
    let revise = json!({"card_id": id, "card_version": 1, "body": "直した本文"});
    post(server.addr, &revise_path(&id), revise);
    let comment = json!({"card_id": id, "body": "確認しました"});
    post(server.addr, &comments_path(&id), comment);
    let edited = read(server.addr);
    drop(server);

    let server = spawn();
    assert_eq!(read(server.addr), edited, "再起動の前と同じカードが返る");
    let approve = json!({
        "card_id": id,
        "card_version": edited["card_version"],
        "snapshot_hash": edited["snapshot_hash"],
        "send_route": "simulated",
        "idempotency_key": "restart-approve-0001",
    });
    post(server.addr, &approve_path(&id), approve);
    let sent = read(server.addr);
    assert_eq!(sent["state"], "sent_awaiting_reply");
    drop(server);

    let server = spawn();
    assert_eq!(read(server.addr), sent);
    drop(server);
    rt.block_on(db.dispose());
}

// #549: 保存先に接続できないとき、メモリだけの状態で起動してしまわない。
#[test]
fn unreachable_database_fails_startup_without_showing_password() {
    let url = format!("postgres://demo:canary-pw@127.0.0.1:{}/x", unused_port());
    let output = demo_server_command()
        .stdin(Stdio::null())
        .env("PELWAY_DEMO_BIND_ADDR", "127.0.0.1:0")
        .env("PELWAY_DEMO_DATABASE_URL", url)
        .output()
        .expect("run pelway-demo-server");
    let err = String::from_utf8_lossy(&output.stderr);
    assert!(!output.status.success(), "{err}");
    assert!(output.stdout.is_empty(), "待ち受けを始めない");
    assert!(err.contains("PELWAY_DEMO_DATABASE_URL"), "{err}");
    assert!(!err.contains("canary-pw"), "{err}");
}

// #790: データベースを安全に使えないときは、理由の語だけを返す安全モードで動く。
#[test]
fn unsafe_database_starts_safe_mode_with_reason_word_only() {
    let rt = tokio::runtime::Runtime::new().expect("runtime");
    let Some(db) = rt.block_on(common::TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    let execute = |sql: &'static str| {
        rt.block_on(sqlx::raw_sql(sql).execute(&db.owner))
            .unwrap_or_else(|err| panic!("{sql}: {err}"));
    };
    // サーバーの接続だけを数えられるように名前を付ける。
    let app_name = format!("safe-mode-{}", std::process::id());
    let url = db.url();
    let sep = if url.contains('?') { '&' } else { '?' };
    let url = format!("{url}{sep}application_name={app_name}");
    let spawn = || {
        let mut cmd = demo_server_command();
        cmd.env(DATABASE_URL_ENV, &url);
        spawn_command(cmd, Some("127.0.0.1:0"))
    };
    let server_connections = || -> i64 {
        let count = "SELECT count(*) FROM pg_stat_activity WHERE application_name = $1";
        rt.block_on(
            sqlx::query_scalar(count)
                .bind(&app_name)
                .fetch_one(&db.owner),
        )
        .expect("count connections")
    };
    drop(spawn());

    // どれも 2 つ目の SQL で元に戻る。
    for (reason, damage, repair) in [
        // 承認台帳の読み込みだけが失敗する。保存部は読み込みに成功し、接続を持っている。
        (
            "load_failed",
            "INSERT INTO approval_cards (workspace_id, card_id, card) \
             SELECT id, 'broken', '{}' FROM workspaces",
            "DELETE FROM approval_cards WHERE card_id = 'broken'",
        ),
        (
            "load_failed",
            "UPDATE workspaces SET created_at = created_at - interval '1000 years'",
            "UPDATE workspaces SET created_at = created_at + interval '1000 years'",
        ),
        (
            "migration_failed",
            "UPDATE _sqlx_migrations SET checksum = checksum || '\\x00' WHERE version = 1",
            "UPDATE _sqlx_migrations SET checksum = substr(checksum, 1, length(checksum) - 1) \
             WHERE version = 1",
        ),
        (
            "db_too_new",
            "INSERT INTO _sqlx_migrations (version, description, success, checksum, execution_time) \
             VALUES (9999, 'from newer server', true, '', 0)",
            "DELETE FROM _sqlx_migrations WHERE version = 9999",
        ),
    ] {
        execute(damage);
        let server = spawn();
        assert_eq!(
            server.ready,
            format!(
                "pelway-demo-server safe-mode addr={} pid={} reason={reason}\n",
                server.addr,
                server.child.id()
            )
        );
        let (status, body) = http(server.addr, "GET", SERVER_STATUS_PATH, &[], b"");
        let expected = format!(r#"{{"status":"safe_mode","reason":"{reason}"}}"#);
        assert_eq!((status, body), (200, expected));
        let (status, body) = post_message(server.addr, "cm-safe-mode", "保存されない投稿");
        assert_eq!((status, body.as_str()), (503, r#"{"code":"safe_mode"}"#));

        assert!(
            wait_until(|| server_connections() == 0),
            "接続を残さない: {reason}"
        );

        // データベースを放しているので、直せば安全モードのサーバーを止めなくても使える。
        execute(repair);
        let repaired = spawn();
        assert!(
            repaired.ready.contains("store=postgres"),
            "{}",
            repaired.ready
        );
        assert!(!message_bodies(repaired.addr).contains(&"保存されない投稿".to_owned()));
        drop(repaired);
        drop(server);
    }
    rt.block_on(db.dispose());
}

// #790: 起動の途中でデータベースとの接続が切れたときは、起動し直せば直るので、安全モードに
// 留まらずに終了する。
#[test]
fn connection_lost_during_startup_exits_instead_of_safe_mode() {
    let rt = tokio::runtime::Runtime::new().expect("runtime");
    let Some(db) = rt.block_on(common::TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    let _context = rt.enter();
    let mut migrating = rt
        .block_on(PgConnection::connect(&db.url()))
        .expect("connect");
    rt.block_on(migrating.lock()).expect("migration lock");
    let mut child = demo_server_command()
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .env("PELWAY_DEMO_BIND_ADDR", "127.0.0.1:0")
        .env(DATABASE_URL_ENV, db.url())
        .spawn()
        .expect("spawn pelway-demo-server");

    // 移行の lock を待っているサーバーの接続を、データベースの再起動のようにすべて切る。
    // `pg_locks` は実行中に変わるので、観察と切断を分けて、観察した pid を明示する。
    let lock_rows = "SELECT pid, granted FROM pg_locks l \
         JOIN pg_database d ON d.oid = l.database \
         WHERE l.locktype = 'advisory' AND d.datname = current_database() \
         AND l.pid <> pg_backend_pid() ORDER BY pid";
    let mut observed = Vec::new();
    let ready = wait_until(|| {
        let rows: Vec<(i32, bool)> = rt
            .block_on(sqlx::query_as(lock_rows).fetch_all(&mut migrating))
            .expect("pg_locks");
        observed = rows.clone();
        rows.len() == 2 && rows.iter().filter(|(_, granted)| !granted).count() == 1
    });
    let pids: Vec<i32> = if ready {
        observed.iter().map(|(pid, _)| *pid).collect()
    } else {
        Vec::new()
    };
    let cut: Vec<bool> = if pids.is_empty() {
        Vec::new()
    } else {
        rt.block_on(
            sqlx::query_scalar(
                "SELECT pg_terminate_backend(t.pid) FROM unnest($1::int[]) AS t(pid)",
            )
            .bind(&pids)
            .fetch_all(&mut migrating),
        )
        .expect("terminate")
    };
    let was_cut = ready && cut.len() == 2 && cut.iter().all(|cut| *cut);
    if !was_cut {
        let _ = child.kill();
    }
    // 安全モードに入ったときは、標準入力を閉じると正常に終わる。
    drop(child.stdin.take());
    let output = child.wait_with_output().expect("wait");
    assert!(
        was_cut,
        "lock を待つ接続と、使っている印の接続を切ること \
         (ready={ready}, observed={observed:?}, cut={cut:?}, status={:?})\nstderr:\n{}",
        output.status,
        String::from_utf8_lossy(&output.stderr)
    );
    let stdout = String::from_utf8_lossy(&output.stdout);
    assert_eq!(stdout, "", "待ち受けを始めない");
    assert!(!output.status.success());
    rt.block_on(db.dispose());
}
