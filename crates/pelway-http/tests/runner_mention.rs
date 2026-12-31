//! runner-lite（#329）の HTTP 経路の結合テスト。`POST /v1/channels/{id}/messages`
//! でハル宛てのメンションを投稿すると runner がタスクを起こし、bot の投稿と
//! 判断待ちまで進むことを確かめる。LLM はフェイク（実提供元には接続しない）。
//! 続けて、できた承認カードを直し、承認し、疑似送信するまでを確かめる（#332）。

mod mail_mock;

use std::io::{Read, Write};
use std::net::{Shutdown, SocketAddr, TcpStream};
use std::sync::mpsc::{Receiver, channel};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use pelway_contract::approval::{approve_path, card_path, revise_path};
use pelway_contract::assignee::{assignee_path, handover_path};
use pelway_contract::bot_status::channel_bot_status_path;
use pelway_contract::decision::{decide_path, decisions_path};
use pelway_contract::ids::{CardId, ChannelId, DecisionId, MemberId, WorkspaceId};
use pelway_contract::ledger::ApprovalLedger;
use pelway_contract::member::MemberKind;
use pelway_contract::message::channel_messages_path;
use pelway_contract::store::{
    DEMO_CHANNEL_ID, DEMO_HAL_MEMBER_ID, DEMO_WORKSPACE_ID, DataStore, PurposeId,
};
use pelway_contract::task::TaskState;
use pelway_http::mail::Mailer;
use pelway_http::{SharedDataStore, SharedLedger, serve_with_mailer, serve_with_store_and_runner};
use pelway_llm::{ChatReply, ChatRequest, EmbedReply, LlmError, LlmGateway, Usage};
use pelway_runner::{Runner, RunnerConfig, RunnerTaskId, SIMULATED_ACCOUNT};
use serde_json::{Value, json};

fn now() -> u64 {
    u64::try_from(
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .expect("system clock")
            .as_millis(),
    )
    .unwrap_or(u64::MAX)
}

/// 要求スキーマに合う固定の応答を返すフェイクの gateway（下書き要求には
/// 下書き JSON、それ以外は A/B JSON）。
/// 文言は runner の台本の応答と変えてある。同じにすると、応答を使えず台本に落ちても合格する。
struct FakeGateway {
    draft_to: &'static str,
    /// 届いた要求。
    requests: Arc<Mutex<Vec<ChatRequest>>>,
}

impl FakeGateway {
    fn new(draft_to: &'static str) -> Self {
        Self {
            draft_to,
            requests: Arc::default(),
        }
    }
}

/// 下書きの応答スキーマか（required に `subject` を含むか）で応答を切り分ける。
fn is_draft_schema(req: &ChatRequest) -> bool {
    req.schema
        .as_ref()
        .and_then(|s| s.get("required"))
        .and_then(|r| r.as_array())
        .is_some_and(|a| a.iter().any(|v| v == "subject"))
}

impl LlmGateway for FakeGateway {
    async fn chat(&self, req: ChatRequest) -> Result<ChatReply, LlmError> {
        let text = if is_draft_schema(&req) {
            json!({
                "to": self.draft_to,
                "subject": "案件B 納期変更のお願い",
                "body": "お世話になっております。納期を10日延ばす案で調整させていただけますでしょうか。",
            })
            .to_string()
        } else {
            r#"{"option_a": "納期を10日延ばす案", "option_b": "先に半分を納める案"}"#.to_owned()
        };
        self.requests.lock().expect("requests").push(req);
        Ok(ChatReply {
            text,
            usage: Usage::default(),
        })
    }

    async fn embed(&self, _texts: Vec<String>) -> Result<EmbedReply, LlmError> {
        Err(LlmError::NotSent("embed は使わない".to_owned()))
    }
}

fn http(
    addr: SocketAddr,
    method: &str,
    path: &str,
    headers: &[(&str, &str)],
    body: &[u8],
) -> (u16, Value) {
    let response = http_text(addr, method, path, headers, body);
    let status = response
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("status line");
    let body = response.split_once("\r\n\r\n").map_or("", |(_, b)| b);
    (status, serde_json::from_str(body).unwrap_or(Value::Null))
}

/// 応答を、ヘッダーも含めてそのまま返す。
fn http_text(
    addr: SocketAddr,
    method: &str,
    path: &str,
    headers: &[(&str, &str)],
    body: &[u8],
) -> String {
    let mut stream = TcpStream::connect(addr).expect("connect");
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
    buf
}

/// 操作者 `member` の合成ヘッダー付きで JSON を送る。
fn post_as(addr: SocketAddr, path: &str, member: &str, body: &Value) -> (u16, Value) {
    let headers = [
        ("x-pelway-member-id", member),
        ("x-pelway-member-kind", "human"),
    ];
    http(addr, "POST", path, &headers, body.to_string().as_bytes())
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
        std::thread::sleep(Duration::from_millis(5));
    }
}

/// デモ seed とフェイクの LLM の runner を付けたサーバーを立てる。
fn start_server() -> (SocketAddr, SharedLedger, SharedDataStore, Arc<Runner>) {
    start_server_with(FakeGateway::new("B社 ご担当者"), None)
}

fn start_server_with(
    gateway: impl LlmGateway + 'static,
    mailer: Option<Mailer>,
) -> (SocketAddr, SharedLedger, SharedDataStore, Arc<Runner>) {
    let store: SharedDataStore = Arc::new(Mutex::new(DataStore::new_demo_seeded(now())));
    let ledger: SharedLedger = Arc::new(Mutex::new(ApprovalLedger::new()));
    let account = mailer
        .as_ref()
        .map_or(SIMULATED_ACCOUNT, Mailer::from_address)
        .to_owned();
    let runner = Arc::new(Runner::new(
        RunnerConfig {
            bot_member_id: MemberId::from(DEMO_HAL_MEMBER_ID),
            decider: MemberId::from("m-yamamoto"),
            llm_basis: PurposeId::P06,
            llm_timeout: Duration::from_secs(30),
            account,
            draft_recipient: None,
        },
        Arc::clone(&store),
        Arc::clone(&ledger),
        Arc::new(gateway),
    ));
    let server = serve_with_mailer(
        "127.0.0.1:0".parse().unwrap(),
        Arc::clone(&ledger),
        Arc::clone(&store),
        Some(runner.clone()),
        mailer,
    )
    .expect("serve");
    (server.local_addr(), ledger, store, runner)
}

/// 田中がハル宛てのメンションを投稿する。
fn post_mention(addr: SocketAddr) {
    let path = channel_messages_path(&ChannelId::from(DEMO_CHANNEL_ID));
    let mention = json!({"client_msg_id": "cm-mention-http-1", "body": "@ハル 納期延長の案を2つ作って", "thread_root": null});
    assert_eq!(post_as(addr, &path, "m-tanaka", &mention).0, 200);
}

/// 山本が案A で決定を確定する。
fn decide_a(addr: SocketAddr, decision_id: &DecisionId, version: u64) {
    let body = json!({"decision_id": decision_id.as_str(), "version": version, "option_id": "a"});
    let (status, _) = post_as(addr, &decide_path(decision_id), "m-yamamoto", &body);
    assert_eq!(status, 200, "決定の確定");
}

#[test]
fn posted_mention_to_bot_runs_task_to_pending_decision() {
    let (addr, ledger, store, runner) = start_server();
    post_mention(addr);

    // メンションからタスクが作られ、bot の進捗・案の投稿、判断待ちまで進む
    // （最初のタスクの採番は task-00000001）。
    let task_id = RunnerTaskId("task-00000001".to_owned());
    assert!(wait_until(|| {
        runner
            .task(&task_id)
            .is_some_and(|t| t.state == TaskState::AwaitingDecision)
    }));
    let bot_posts: Vec<String> = store
        .lock()
        .expect("store")
        .channel_messages(&ChannelId::from(DEMO_CHANNEL_ID))
        .into_iter()
        .filter(|m| m.member_kind == MemberKind::Bot)
        .map(|m| m.body.clone())
        .collect();
    assert!(
        bot_posts
            .iter()
            .any(|b| b == "依頼を受け付けました。A/B 案を作成しています。"),
        "進捗の1行が出る: {bot_posts:?}"
    );
    assert!(
        bot_posts
            .iter()
            .any(|b| b.contains("案A: 納期を10日延ばす案")
                && b.contains("案B: 先に半分を納める案")),
        "A/B 案が投稿される: {bot_posts:?}"
    );
    let pending = ledger.lock().expect("ledger").pending_decisions(
        &WorkspaceId::from(DEMO_WORKSPACE_ID),
        &MemberId::from("m-yamamoto"),
        now(),
    );
    assert_eq!(pending.len(), 1, "判断待ちが T3a の仕組みで作られる");

    // 山本が案Aを決定すると（#330）、runner がメール下書きを生成して
    // AwaitingSendApproval まで進む。
    let item = &pending[0];
    decide_a(addr, &item.decision_id, item.version);
    assert!(wait_until(|| {
        runner
            .task(&task_id)
            .is_some_and(|t| t.state == TaskState::AwaitingSendApproval)
    }));
    let task = runner.task(&task_id).expect("task");
    let draft = task.draft.as_ref().expect("下書きのデータ");
    assert_eq!(draft.to, "B社 ご担当者");
    assert!(draft.body.contains("納期を10日延ばす案"));
    let bot_posts: Vec<String> = store
        .lock()
        .expect("store")
        .channel_messages(&ChannelId::from(DEMO_CHANNEL_ID))
        .into_iter()
        .filter(|m| m.member_kind == MemberKind::Bot)
        .map(|m| m.body.clone())
        .collect();
    assert!(
        bot_posts
            .iter()
            .any(|b| b.contains("メール下書き") && b.contains(&draft.subject)),
        "下書きが投稿される: {bot_posts:?}"
    );

    // 決定の一覧経路も残っていること（経路の退行を見る）。
    let (status, _) = http(
        addr,
        "GET",
        &format!(
            "{}?actor=m-yamamoto",
            decisions_path(&WorkspaceId::from(DEMO_WORKSPACE_ID))
        ),
        &[],
        &[],
    );
    assert_eq!(status, 200);
}

/// LLM に届く runner 付きの入口も、待ち受けは 127.0.0.1 だけ。外部アドレスの
/// 設定では起動せず（`NotLoopback`）、runner の LLM 経路は外から届かない。
#[test]
fn runner_entry_refuses_non_loopback_listen() {
    let store: SharedDataStore = Arc::new(Mutex::new(DataStore::new_demo_seeded(now())));
    let ledger: SharedLedger = Arc::new(Mutex::new(ApprovalLedger::new()));
    let config = RunnerConfig {
        bot_member_id: MemberId::from(DEMO_HAL_MEMBER_ID),
        decider: MemberId::from("m-yamamoto"),
        llm_basis: PurposeId::P06,
        llm_timeout: Duration::from_secs(30),
        account: SIMULATED_ACCOUNT.to_owned(),
        draft_recipient: None,
    };
    let runner = Arc::new(Runner::new(
        config,
        Arc::clone(&store),
        Arc::clone(&ledger),
        Arc::new(FakeGateway::new("B社 ご担当者")),
    ));
    let serve = |addr: &str| {
        let addr: SocketAddr = addr.parse().unwrap();
        serve_with_store_and_runner(
            addr,
            Arc::clone(&ledger),
            Arc::clone(&store),
            Arc::clone(&runner),
        )
    };
    let reject_inputs: Vec<String> = std::iter::once("[::1]:0".to_owned())
        .chain(
            include_str!("fixtures/non-loopback-addrs.txt")
                .lines()
                .map(|ip| format!("{ip}:0")),
        )
        .collect();
    for bad in &reject_inputs {
        let err = serve(bad)
            .err()
            .unwrap_or_else(|| panic!("{bad} で起動してしまう"));
        assert!(
            matches!(err, pelway_http::ServeError::NotLoopback(_)),
            "{bad}: {err}"
        );
    }
    let server = serve("127.0.0.1:0").expect("loopback では起動する");
    assert_eq!(server.local_addr().ip().to_string(), "127.0.0.1");
}

// ---- 承認カード（#332） ----

/// 模擬サーバーへ送るサーバーで、AI が下書きした承認カードができるまで進める。
/// サーバー、カード、承認の要求を返す。
fn draft_mail_card(
    mock: &mail_mock::MailMock,
    token: &str,
    gateway: FakeGateway,
) -> (SocketAddr, CardId, Value) {
    let to = gateway.draft_to;
    let client =
        pelway_mail::MailClient::for_loopback(mock.addr, "acct0", token, Duration::from_secs(5))
            .expect("client");
    let mailer = Mailer::new(client, "from@example.invalid", &[to]).expect("mailer");
    let (addr, ledger, _store, runner) = start_server_with(gateway, Some(mailer));
    post_mention(addr);
    let decider = MemberId::from("m-yamamoto");
    let workspace = WorkspaceId::from(DEMO_WORKSPACE_ID);
    let mut pending = Vec::new();
    assert!(wait_until(|| {
        let ledger = ledger.lock().expect("ledger");
        pending = ledger.pending_decisions(&workspace, &decider, now());
        !pending.is_empty()
    }));
    decide_a(addr, &pending[0].decision_id, pending[0].version);
    let task_id = RunnerTaskId("task-00000001".to_owned());
    assert!(wait_until(|| {
        runner
            .task(&task_id)
            .is_some_and(|t| t.state == TaskState::AwaitingSendApproval)
    }));
    let ledger = ledger.lock().expect("ledger");
    let inbox = ledger.inbox(&workspace, &decider);
    let card_id = inbox.needs_my_decision[0].card_id.clone();
    let card = ledger.card(&card_id).expect("card");
    let approval = json!({
        "card_id": card_id.as_str(),
        "card_version": card.card_version,
        "snapshot_hash": card.snapshot_hash,
        "send_route": "loopback",
        "idempotency_key": "approve-draft-mail-0001",
    });
    (addr, card_id, approval)
}

// #1438: 許可した宛先の下書きを AI が作っても、人が承認するまで本物の送信は始まらない。
#[test]
fn bot_messages_alone_never_send_mail() {
    let mock = mail_mock::MailMock::start(mail_mock::Reply::Accept);
    let gateway = FakeGateway::new("allowed@example.invalid");
    let (addr, card_id, approval) = draft_mail_card(&mock, "tok", gateway);
    assert_eq!(mock.requests().len(), 0, "承認するまで送らない");

    let (status, outcome) = post_as(addr, &approve_path(&card_id), "m-yamamoto", &approval);
    assert_eq!(status, 200, "{outcome}");
    assert_eq!(mock.requests().len(), 1, "承認すると 1 通だけ送る");
}

// #1429: 提供元のトークンは提供元にだけ渡し、画面への応答と AI への入力に出さない。
#[test]
fn mail_token_reaches_only_the_provider() {
    const TOKEN: &str = "PELWAY-CANARY-TOKEN-8R2M";
    for reply in [mail_mock::Reply::Accept, mail_mock::Reply::Close] {
        let mock = mail_mock::MailMock::start(reply);
        let gateway = FakeGateway::new("allowed@example.invalid");
        let llm_requests = Arc::clone(&gateway.requests);
        let (addr, card_id, approval) = draft_mail_card(&mock, TOKEN, gateway);
        let headers = [
            ("x-pelway-member-id", "m-yamamoto"),
            ("x-pelway-member-kind", "human"),
        ];
        let approve = |key: &str| {
            let mut approval = approval.clone();
            approval["idempotency_key"] = json!(key);
            let body = approval.to_string();
            http_text(
                addr,
                "POST",
                &approve_path(&card_id),
                &headers,
                body.as_bytes(),
            )
        };
        let workspace = WorkspaceId::from(DEMO_WORKSPACE_ID);
        let mut responses = vec![
            approve("approve-canary-000001"),
            approve("approve-canary-000002"),
        ];
        for path in [
            card_path(&card_id),
            handover_path(&card_id),
            channel_messages_path(&ChannelId::from(DEMO_CHANNEL_ID)),
            decisions_path(&workspace),
            format!("/v1/workspaces/{DEMO_WORKSPACE_ID}/inbox"),
        ] {
            let path = format!("{path}?actor=m-yamamoto");
            let response = http_text(addr, "GET", &path, &headers, b"");
            assert!(response.starts_with("HTTP/1.1 200"), "{path}: {response}");
            responses.push(response);
        }

        // 目印が実際に使われ、応答と入力を捕まえられていることも確かめる。
        let sent = mock.requests();
        assert_eq!(sent.len(), 1);
        assert!(sent[0].0.contains(TOKEN), "提供元には渡す");
        assert!(responses[0].starts_with("HTTP/1.1 200"), "{}", responses[0]);
        assert!(responses[1].starts_with("HTTP/1.1 409"), "{}", responses[1]);
        let llm_requests = llm_requests.lock().expect("requests");
        assert_eq!(llm_requests.len(), 2, "案と下書きの 2 回");
        let llm_input = format!("{llm_requests:?}");
        assert!(llm_input.contains("納期延長の案"), "{llm_input}");
        for text in responses.iter().chain([&llm_input]) {
            assert_eq!(text.matches(TOKEN).count(), 0, "{text}");
        }
    }
}

/// デモ台本の、依頼 → A/B 案 → 案A の決定 → メール下書き → 承認カード → 直す → 旧版の承認の拒否 →
/// 再承認 → 疑似送信を通し、サーバーと、疑似送信したカードと本文を返す。利用者と同じく HTTP だけで
/// 操作し、結果も HTTP で読む。失効・重なり・拒否の細かい確認は `http.rs` にある。
fn run_demo_until_sent() -> (SocketAddr, CardId, String) {
    let (addr, ..) = start_server();
    let get = |path: &str| {
        let (status, json) = http(addr, "GET", &format!("{path}?actor=m-yamamoto"), &[], b"");
        assert_eq!(status, 200, "{path}: {json}");
        json
    };
    let hal_said = |parts: &[&str]| {
        let messages = get(&channel_messages_path(&ChannelId::from(DEMO_CHANNEL_ID)));
        messages.as_array().expect("messages").iter().any(|m| {
            let body = m["body"].as_str().expect("body");
            m["author_id"] == DEMO_HAL_MEMBER_ID && parts.iter().all(|part| body.contains(part))
        })
    };
    post_mention(addr);
    let pending = decisions_path(&WorkspaceId::from(DEMO_WORKSPACE_ID));
    let mut decision = Value::Null;
    assert!(wait_until(|| {
        decision = get(&pending)[0].clone();
        decision.is_object()
    }));
    let options = ["案A: 納期を10日延ばす案", "案B: 先に半分を納める案"];
    assert!(wait_until(|| hal_said(&options)), "A/B 案が会話に出る");
    let id = DecisionId::from(decision["decision_id"].as_str().expect("decision_id"));
    decide_a(addr, &id, decision["version"].as_u64().expect("version"));

    let inbox_path = format!("/v1/workspaces/{DEMO_WORKSPACE_ID}/inbox");
    let mut inbox = Value::Null;
    assert!(
        wait_until(|| {
            inbox = get(&inbox_path)["needs_my_decision"].clone();
            inbox[0]["card_id"].is_string()
        }),
        "下書きの承認カードが判断待ちに出る"
    );
    assert_eq!(inbox.as_array().map(Vec::len), Some(1));
    let card_id = CardId::from(inbox[0]["card_id"].as_str().expect("card_id"));
    assert!(
        wait_until(|| hal_said(&["メール下書き", "案件B 納期変更のお願い"])),
        "下書きが会話に出る"
    );
    let sends = || {
        get(&handover_path(&card_id))["sent"]
            .as_array()
            .map(Vec::len)
    };

    // 宛先と本文が下書きの中身で固定されている。
    let card = get(&card_path(&card_id));
    assert_eq!(card["state"], "awaiting_send_approval");
    assert_eq!(card["card_version"], 1);
    assert_eq!(card["requester"], "m-tanaka");
    assert_eq!(card["decider"], "m-yamamoto");
    let payload = &card["payload"];
    assert_eq!(payload["action_kind"], "customer_send");
    assert_eq!(payload["recipient"], "B社 ご担当者");
    assert_eq!(payload["subject"], "案件B 納期変更のお願い");
    let body = payload["body"].as_str().expect("body");
    assert!(body.contains("納期を10日延ばす案"), "{body}");
    assert_eq!(sends(), Some(0), "承認するまで送らない");

    let new_body = format!("{body}。");
    let request = json!({"card_id": card_id.as_str(), "card_version": 1, "body": new_body});
    let (status, revised) = post_as(addr, &revise_path(&card_id), "m-yamamoto", &request);
    assert_eq!(status, 200, "{revised}");
    let approve = |seen: &Value, key: &str| {
        let request = json!({
            "card_id": card_id.as_str(),
            "card_version": seen["card_version"],
            "snapshot_hash": seen["snapshot_hash"],
            "send_route": "simulated",
            "idempotency_key": key,
        });
        post_as(addr, &approve_path(&card_id), "m-yamamoto", &request)
    };
    let (status, refused) = approve(&card, "approve-old-version-0001");
    assert_eq!(
        (status, &refused["code"]),
        (409, &json!("version_conflict"))
    );
    assert_eq!(sends(), Some(0));
    let (status, outcome) = approve(&revised, "approve-new-version-0001");
    assert_eq!(status, 200, "{outcome}");
    assert_eq!(outcome["state"], "sent_awaiting_reply");
    assert_eq!(outcome["recipient"], "B社 ご担当者");
    assert_eq!(outcome["body"], new_body);
    assert_eq!(sends(), Some(1));
    (addr, card_id, new_body)
}

/// デモ台本の全体（#391）。疑似送信まで通した後、担当を田中から佐藤へ変える（#335）。
/// 引き継ぎ欄は実際の決定と送信から組み立てられ、担当を変えても待ち先と承認者は変わらない。
#[test]
fn demo_script_runs_over_http_from_request_to_handover() {
    let (addr, card_id, sent_body) = run_demo_until_sent();
    let handover = || {
        let path = format!("{}?actor=m-sato", handover_path(&card_id));
        let (status, json) = http(addr, "GET", &path, &[], b"");
        assert_eq!(status, 200, "{json}");
        json
    };
    let before = handover();
    assert_eq!(before["assignee"], "m-tanaka", "最初の担当は依頼した人");
    assert_eq!(before["assignee_changes"], json!([]));

    let change = |member: &str, to: &str| {
        let body = json!({"card_id": card_id.as_str(), "to": to});
        post_as(addr, &assignee_path(&card_id), member, &body)
    };
    let (status, changed) = change("m-tanaka", "m-sato");
    assert_eq!(status, 200, "{changed}");
    assert_eq!(changed["from"], "m-tanaka");
    assert_eq!(changed["to"], "m-sato");

    let after = handover();
    assert_eq!(after["assignee"], "m-sato");
    assert_eq!(after["assignee_changes"], json!([changed]));

    let decisions = after["decisions"].as_array().expect("decisions");
    assert_eq!(decisions.len(), 1);
    assert_eq!(decisions[0]["selected"]["option_id"], "a");
    assert_eq!(decisions[0]["selected"]["body"], "納期を10日延ばす案");
    assert_eq!(decisions[0]["decider"], "m-yamamoto");

    let sent = after["sent"].as_array().expect("sent");
    assert_eq!(sent.len(), 1);
    assert_eq!(sent[0]["simulated"], true);
    assert_eq!(sent[0]["route"], "simulated");
    assert_eq!(sent[0]["payload"]["recipient"], "B社 ご担当者");
    assert_eq!(sent[0]["payload"]["subject"], "案件B 納期変更のお願い");
    assert_eq!(sent[0]["payload"]["body"], sent_body, "直した後の本文");

    assert_eq!(after["current_state"], "sent_awaiting_reply");
    let customer = json!({"kind": "recipient", "recipient": "B社 ご担当者"});
    assert_eq!(after["waiting_on"], customer);
    for key in ["decisions", "sent", "current_state", "waiting_on"] {
        assert_eq!(before[key], after[key], "担当変更で {key} は変わらない");
    }
    let card_url = format!("{}?actor=m-sato", card_path(&card_id));
    let card = http(addr, "GET", &card_url, &[], b"").1;
    assert_eq!(card["decider"], "m-yamamoto", "承認者は変わらない");

    // もう担当でない田中は変えられず、今の担当が分かる。
    let (status, refused) = change("m-tanaka", "m-yamamoto");
    assert_eq!(status, 409);
    assert_eq!(
        refused,
        json!({"code": "not_current_assignee", "current": "m-sato"})
    );
    assert_eq!(handover(), after, "断った要求は何も変えない");
}

/// 担当変更の拒否（#335）。どれも担当を変えない。
#[test]
fn invalid_assignee_changes_are_refused() {
    let (addr, card_id, _) = run_demo_until_sent();
    let path = assignee_path(&card_id);
    let to = |member: &str| json!({"card_id": card_id.as_str(), "to": member});
    let refused = |path: &str, body: &Value, status: u16, code: &str| {
        let (got, json) = post_as(addr, path, "m-tanaka", body);
        assert_eq!((got, json["code"].as_str()), (status, Some(code)), "{body}");
    };
    refused(&path, &to("m-tanaka"), 422, "same_assignee");
    refused(&path, &to("m-nobody"), 422, "invalid_assignee");
    refused(&path, &to(DEMO_HAL_MEMBER_ID), 422, "invalid_assignee");
    refused(&path, &json!({"to": "m-sato"}), 400, "bad_request");
    let other = CardId::from("card-absent");
    refused(
        &assignee_path(&other),
        &to("m-sato"),
        422,
        "card_id_mismatch",
    );
    let absent = json!({"card_id": "card-absent", "to": "m-sato"});
    refused(&assignee_path(&other), &absent, 404, "card_not_found");

    let body = to("m-sato").to_string();
    let bot = [
        ("x-pelway-member-id", "m-tanaka"),
        ("x-pelway-member-kind", "bot"),
    ];
    let (status, json) = http(addr, "POST", &path, &bot, body.as_bytes());
    assert_eq!((status, json["code"].as_str()), (403, Some("not_human")));
    let (status, _) = http(addr, "POST", &path, &[], body.as_bytes());
    assert_eq!(status, 400, "操作者のヘッダーが無い");

    let read = |card: &CardId, query: &str| {
        let path = format!("{}{query}", handover_path(card));
        http(addr, "GET", &path, &[], b"")
    };
    assert_eq!(read(&other, "?actor=m-sato").0, 404);
    assert_eq!(read(&card_id, "").0, 400, "actor が無い");
    let (_, handover) = read(&card_id, "?actor=m-sato");
    assert_eq!(handover["assignee"], "m-tanaka");
    assert_eq!(handover["assignee_changes"], json!([]));
}

// ---- AI Bot の状態（#1747） ----

/// 合図が来るまで応答を返さない gateway。作業中の状態を、時間に頼らずに確かめる。
struct HeldGateway {
    inner: FakeGateway,
    release: Mutex<Receiver<()>>,
}

impl LlmGateway for HeldGateway {
    async fn chat(&self, req: ChatRequest) -> Result<ChatReply, LlmError> {
        self.release
            .lock()
            .expect("release")
            .recv_timeout(Duration::from_secs(10))
            .expect("応答の合図");
        self.inner.chat(req).await
    }

    async fn embed(&self, texts: Vec<String>) -> Result<EmbedReply, LlmError> {
        self.inner.embed(texts).await
    }
}

fn bot_status(addr: SocketAddr, channel: &str, actor: &str) -> (u16, Value) {
    let path = channel_bot_status_path(&ChannelId::from(channel));
    http(addr, "GET", &format!("{path}?actor={actor}"), &[], &[])
}

/// 応答の全体を比べるので、依頼や下書きの本文、宛先の欄が増えると落ちる。
fn hal(working: u32, waiting: u32) -> (u16, Value) {
    let status = json!([{"member_id": DEMO_HAL_MEMBER_ID, "working": working, "waiting": waiting}]);
    (200, status)
}

#[test]
fn bot_status_follows_a_request_for_every_participant() {
    let (release, held) = channel();
    let gateway = HeldGateway {
        inner: FakeGateway::new("B社 ご担当者"),
        release: Mutex::new(held),
    };
    let (addr, ledger, _store, _runner) = start_server_with(gateway, None);
    let read = |actor: &str| bot_status(addr, DEMO_CHANNEL_ID, actor);
    assert_eq!(read("m-tanaka"), hal(0, 0), "依頼の前は待機中");

    post_mention(addr);
    assert_eq!(read("m-tanaka"), hal(1, 0), "A/B 案を作っている間");
    release.send(()).expect("release");
    assert!(wait_until(|| read("m-tanaka") == hal(0, 1)), "決定待ち");
    for actor in ["m-yamamoto", "m-sato"] {
        assert_eq!(read(actor), hal(0, 1), "{actor} にも同じ状態を返す");
    }

    let workspace = WorkspaceId::from(DEMO_WORKSPACE_ID);
    let decider = MemberId::from("m-yamamoto");
    let pending = ledger
        .lock()
        .expect("ledger")
        .pending_decisions(&workspace, &decider, now());
    decide_a(addr, &pending[0].decision_id, pending[0].version);
    assert_eq!(read("m-tanaka"), hal(1, 0), "下書きを作っている間");
    release.send(()).expect("release");
    assert!(wait_until(|| read("m-tanaka") == hal(0, 1)), "承認待ち");

    let approval = {
        let ledger = ledger.lock().expect("ledger");
        let inbox = ledger.inbox(&workspace, &decider);
        let card = ledger
            .card(&inbox.needs_my_decision[0].card_id)
            .expect("card");
        json!({
            "card_id": card.card_id.as_str(),
            "card_version": card.card_version,
            "snapshot_hash": card.snapshot_hash,
            "send_route": "simulated",
            "idempotency_key": "approve-bot-status-0001",
        })
    };
    let card_id = CardId::from(approval["card_id"].as_str().expect("card_id"));
    let (status, outcome) = post_as(addr, &approve_path(&card_id), "m-yamamoto", &approval);
    assert_eq!(status, 200, "{outcome}");
    assert_eq!(read("m-tanaka"), hal(0, 0), "送信の後は待機中に戻る");
}

#[test]
fn bot_status_is_hidden_from_non_participants() {
    let (addr, ..) = start_server();
    let absent = bot_status(addr, "ch-absent", "m-tanaka");
    assert_eq!(absent, (404, json!({"code": "not_found"})));
    let outsider = bot_status(addr, DEMO_CHANNEL_ID, "m-outsider");
    assert_eq!(outsider, absent, "チャンネルがあることも伝えない");

    let path = channel_bot_status_path(&ChannelId::from(DEMO_CHANNEL_ID));
    assert_eq!(http(addr, "GET", &path, &[], &[]).0, 400);
    let with_actor = format!("{path}?actor=m-tanaka");
    assert_eq!(http(addr, "POST", &with_actor, &[], &[]).0, 405);
}
