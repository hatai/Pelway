//! 承認したメールの本物の送信（#1438）の結合テスト。送り先はループバックの模擬サーバー
//! だけで、外部のネットワークに出ない。

#[path = "../../pelway-db/tests/common/mod.rs"]
mod common;
mod mail_mock;

use std::collections::BTreeMap;
use std::ffi::OsString;
use std::io::{Read, Write};
use std::net::{Shutdown, SocketAddr, TcpStream};
use std::sync::{Arc, Mutex, mpsc};
use std::time::Duration;

use mail_mock::{MailMock, Reply};
use pelway_contract::approval::{ApprovalCard, Decider, approve_path, card_path, comments_path};
use pelway_contract::ids::{CardId, WorkspaceId};
use pelway_contract::ledger::{ApprovalLedger, CardPersistence, NewCard};
use pelway_contract::snapshot::ActionPayload;
use pelway_contract::store::{
    ChatPersistence, DataStore, PersistError, SavedChat, StoredWorkspace,
};
use pelway_contract::task::{ActionKind, TaskState};
use pelway_db::chat::ChatDb;
use pelway_http::mail::{
    ACCOUNT_ENV, ALLOWED_ENV, DATABASE_URL_ENV, ENABLED_ENV, FROM_ENV, LOOPBACK_ENV, Mailer,
    TOKEN_ENV,
};
use pelway_http::{SharedLedger, serve_with_mailer};
use pelway_mail::MailClient;
use serde_json::{Value, json};

const WS: &str = "ws-synthetic";
const CARD: &str = "card-mail";
const OTHER_CARD: &str = "card-other";
const APPROVER: &str = "m-approver";
const FROM: &str = "sender@example.invalid";
const TO: &str = "allowed@example.invalid";

fn payload(to: &str) -> ActionPayload {
    ActionPayload {
        action_kind: ActionKind::CustomerSend,
        recipient: to.to_owned(),
        body: "合成データの本文\n2 行目".to_owned(),
        attachments: Vec::new(),
        account: FROM.to_owned(),
        scope: Vec::new(),
        reference_version: None,
        integration_version: None,
        subject: Some("合成データの件名".to_owned()),
    }
}

fn new_card(id: &str, payload: ActionPayload, deadline: Option<u64>) -> NewCard {
    NewCard {
        workspace_id: WS.into(),
        channel_id: "ch-synthetic".into(),
        card_id: id.into(),
        payload,
        requester: "m-requester".into(),
        decider: Decider::Member(APPROVER.into()),
        deadline,
    }
}

fn ledger_with(payload: ActionPayload) -> SharedLedger {
    let mut ledger = ApprovalLedger::new();
    ledger
        .create_card(new_card(CARD, payload, None))
        .expect("new card");
    Arc::new(Mutex::new(ledger))
}

fn mailer(mock: &MailMock, allowed: &[&str]) -> Mailer {
    let client =
        MailClient::for_loopback(mock.addr, "acct0synthetic", "tok", Duration::from_secs(5))
            .expect("client");
    Mailer::new(client, FROM, allowed).expect("mailer")
}

fn serve(ledger: &SharedLedger, mailer: Option<Mailer>) -> SocketAddr {
    let store = Arc::new(Mutex::new(DataStore::new_demo_seeded(0)));
    let addr = "127.0.0.1:0".parse().unwrap();
    serve_with_mailer(addr, Arc::clone(ledger), store, None, mailer)
        .expect("serve")
        .local_addr()
}

fn http(addr: SocketAddr, method: &str, path: &str, kind: &str, body: &str) -> (u16, Value) {
    let mut stream = TcpStream::connect(addr).expect("connect");
    stream
        .set_read_timeout(Some(Duration::from_secs(10)))
        .expect("read timeout");
    write!(
        stream,
        "{method} {path} HTTP/1.1\r\nHost: 127.0.0.1\r\nx-pelway-member-id: {APPROVER}\r\n\
         x-pelway-member-kind: {kind}\r\nContent-Length: {}\r\n\r\n{body}",
        body.len()
    )
    .expect("write");
    let _ = stream.shutdown(Shutdown::Write);
    let mut buf = String::new();
    stream.read_to_string(&mut buf).expect("read response");
    let status = buf.split_whitespace().nth(1).and_then(|s| s.parse().ok());
    let body = buf.split_once("\r\n\r\n").map_or("", |(_, b)| b);
    (
        status.expect("status"),
        serde_json::from_str(body).unwrap_or(Value::Null),
    )
}

/// 承認者が今の版を見て作る、承認の要求。
fn approval(ledger: &SharedLedger, key: &str) -> String {
    approval_seeing(ledger, "loopback", key)
}

/// 送り方が `route` だと見せられて作る、承認の要求。
fn approval_seeing(ledger: &SharedLedger, route: &str, key: &str) -> String {
    let ledger = ledger.lock().expect("ledger");
    let card = ledger.card(&CARD.into()).expect("card");
    json!({
        "card_id": CARD,
        "card_version": card.card_version,
        "snapshot_hash": card.snapshot_hash,
        "send_route": route,
        "idempotency_key": format!("real-send-key-000{key}"),
    })
    .to_string()
}

fn post_approve(addr: SocketAddr, body: &str) -> (u16, Value) {
    http(addr, "POST", &approve_path(&CARD.into()), "human", body)
}

fn card(ledger: &SharedLedger) -> ApprovalCard {
    let ledger = ledger.lock().expect("ledger");
    ledger.card(&CARD.into()).expect("card").clone()
}

#[test]
fn approval_without_a_mailer_stays_simulated() {
    let mock = MailMock::start(Reply::Accept);
    let vars = |name: &str| match name {
        LOOPBACK_ENV => Some(mock.addr.to_string().into()),
        _ => None,
    };
    let disabled = Mailer::from_vars(vars).expect("設定なしは正しい");
    assert!(disabled.is_none());
    let ledger = ledger_with(payload(TO));
    let addr = serve(&ledger, disabled);
    let (status, outcome) = post_approve(addr, &approval_seeing(&ledger, "simulated", "1"));
    assert_eq!(status, 200, "{outcome}");
    assert!(outcome["simulated_send_id"].is_string(), "{outcome}");
    assert_eq!(mock.requests().len(), 0);
}

#[test]
fn card_tells_how_an_approval_would_be_sent() {
    let mock = MailMock::start(Reply::Accept);
    let route = |payload: ActionPayload, mailer: Option<Mailer>| {
        let addr = serve(&ledger_with(payload), mailer);
        let path = format!("{}?actor={APPROVER}", card_path(&CARD.into()));
        let (status, mut card) = http(addr, "GET", &path, "human", "");
        assert_eq!((status, &card["card_id"]), (200, &json!(CARD)));
        card["send_route"].take()
    };
    let live = MailClient::new("acct0synthetic", "tok").expect("client");
    let live = Mailer::new(live, FROM, &[TO]).expect("mailer");
    let handoff = ActionPayload {
        action_kind: ActionKind::AgentHandoff,
        ..payload(TO)
    };
    let simulated = json!({"kind": "simulated"});
    assert_eq!(route(payload(TO), None), simulated);
    assert_eq!(
        route(handoff, Some(mailer(&mock, &[TO]))),
        simulated,
        "メールでない操作"
    );
    assert_eq!(
        route(payload(TO), Some(mailer(&mock, &[TO]))),
        json!({"kind": "loopback", "from": FROM})
    );
    assert_eq!(
        route(payload(TO), Some(live)),
        json!({"kind": "live", "from": FROM})
    );
}

#[test]
fn a_send_route_the_approver_did_not_see_is_refused() {
    let mock = MailMock::start(Reply::Accept);
    let live = || {
        let client = MailClient::new("acct0synthetic", "tok").expect("client");
        Mailer::new(client, FROM, &[TO]).expect("mailer")
    };
    let modes = [
        ("simulated", None),
        ("loopback", Some(mailer(&mock, &[TO]))),
        ("live", Some(live())),
    ];
    for (now, mailer) in modes {
        let ledger = ledger_with(payload(TO));
        let addr = serve(&ledger, mailer);
        let before = card(&ledger);
        let sent = mock.requests().len();
        for seen in ["simulated", "loopback", "live"] {
            if seen == now {
                continue;
            }
            let (status, error) = post_approve(addr, &approval_seeing(&ledger, seen, "1"));
            assert_eq!(
                (status, &error["code"]),
                (409, &json!("send_route_mismatch")),
                "見ていた送り方 {seen}、今の送り方 {now}"
            );
            assert_eq!(card(&ledger), before);
        }
        assert!(ledger.lock().expect("ledger").send_log().is_empty());
        assert_eq!(mock.requests().len(), sent);
        // 断った承認は、同じキーで今の送り方として出し直せる。本物の提供元へは送らない。
        if now != "live" {
            let (status, outcome) = post_approve(addr, &approval_seeing(&ledger, now, "1"));
            assert_eq!(status, 200, "{outcome}");
        }
    }
    assert_eq!(mock.requests().len(), 1);
}

#[test]
#[cfg_attr(windows, ignore = "/dev/urandom を読むため、Windows では動かない")]
fn approved_version_is_what_the_provider_receives_once() {
    let mock = MailMock::start(Reply::Accept);
    let ledger = ledger_with(payload("allowed@Example.INVALID"));
    let addr = serve(&ledger, Some(mailer(&mock, &["allowed@EXAMPLE.invalid"])));
    let req = approval(&ledger, "1");
    let (status, first) = post_approve(addr, &req);
    assert_eq!(
        (status, &first["state"]),
        (200, &json!("sent_awaiting_reply"))
    );
    assert_eq!(first["simulated_send_id"], Value::Null);
    assert_eq!(post_approve(addr, &req), (200, first), "同じキーの再送");

    let requests = mock.requests();
    assert_eq!(requests.len(), 1);
    let (head, body) = &requests[0];
    let card = card(&ledger);
    assert_eq!(card.send_attempts.len(), 1);
    let attempt = &card.send_attempts[0];
    assert_eq!(body["from"], FROM);
    assert_eq!(body["to"], attempt.payload.recipient);
    assert_eq!(body["subject"], json!(attempt.payload.subject));
    assert_eq!(body["text"], attempt.payload.body);
    assert_eq!(
        body["headers"]["X-Pelway-Operation-Id"],
        attempt.operation_id.as_str()
    );
    assert!(head.starts_with("POST "), "{head}");
}

/// 承認しても送らず、カードも変えない。
fn assert_refused(payload: ActionPayload, allowed: &[&str], status: u16, code: &str) {
    let mock = MailMock::start(Reply::Accept);
    let ledger = ledger_with(payload);
    let addr = serve(&ledger, Some(mailer(&mock, allowed)));
    let before = card(&ledger);
    let (got, error) = post_approve(addr, &approval(&ledger, "1"));
    assert_eq!((got, &error["code"]), (status, &json!(code)));
    assert_eq!(card(&ledger), before);
    assert_eq!(mock.requests().len(), 0);
}

#[test]
fn a_card_with_another_sender_is_refused() {
    let mut other = payload(TO);
    other.account = "other@example.invalid".to_owned();
    assert_refused(other, &[TO], 422, "sender_mismatch");
}

#[test]
fn recipients_outside_the_allow_list_are_refused() {
    for to in [
        "other@example.invalid",
        "Allowed@example.invalid",
        "allowed@sub.example.invalid",
    ] {
        assert_refused(payload(to), &[TO], 422, "recipient_not_allowed");
    }
}

#[test]
fn recipients_that_are_not_a_single_address_are_refused() {
    for to in [
        "B社 ご担当者",
        "allowed@example.invalid\r\nBcc: x@example.invalid",
        "allowed@example.invalid\n",
        "allowed@example.invalid\0",
        "allowed@example.invalid,x@example.invalid",
        "名前 <allowed@example.invalid>",
        " allowed@example.invalid",
        "@example.invalid",
        "allowed@",
    ] {
        assert_refused(payload(to), &[TO], 422, "recipient_not_an_address");
    }
    // 許可リストの側にも、こうした値は入れられない。
    let mock = MailMock::start(Reply::Accept);
    for bad in ["allowed@example.invalid\n", "B社 ご担当者"] {
        let client = MailClient::for_loopback(mock.addr, "a", "t", Duration::from_secs(1));
        let error = Mailer::new(client.expect("client"), FROM, &[bad]).expect_err("使えない値");
        assert!(!error.contains(bad), "値を出さない: {error}");
    }
}

#[test]
fn content_that_mail_cannot_carry_is_refused() {
    let no_subject = ActionPayload {
        subject: None,
        ..payload(TO)
    };
    let attached = ActionPayload {
        attachments: vec!["file-1".to_owned()],
        ..payload(TO)
    };
    for payload in [no_subject, attached] {
        assert_refused(payload, &[TO], 422, "mail_content_unsupported");
    }
}

#[test]
fn bots_and_expired_cards_cannot_send() {
    let mock = MailMock::start(Reply::Accept);
    let ledger = ledger_with(payload(TO));
    let addr = serve(&ledger, Some(mailer(&mock, &[TO])));
    let path = approve_path(&CARD.into());
    let (status, error) = http(addr, "POST", &path, "bot", &approval(&ledger, "1"));
    assert_eq!((status, &error["code"]), (403, &json!("not_human")));

    let mut expired = ApprovalLedger::new();
    expired
        .create_card(new_card(CARD, payload(TO), Some(1)))
        .expect("new card");
    let expired = Arc::new(Mutex::new(expired));
    let addr = serve(&expired, Some(mailer(&mock, &[TO])));
    let (status, error) = post_approve(addr, &approval(&expired, "1"));
    assert_eq!((status, &error["code"]), (409, &json!("expired")));
    assert_eq!(mock.requests().len(), 0);
}

#[test]
fn changing_the_content_after_reading_it_blocks_the_send() {
    let changes: [fn(&mut ActionPayload); 3] = [
        |p| p.subject = Some("別の件名".to_owned()),
        |p| p.body = "別の本文".to_owned(),
        |p| p.recipient = "second@example.invalid".to_owned(),
    ];
    for change in changes {
        let mock = MailMock::start(Reply::Accept);
        let ledger = ledger_with(payload(TO));
        let addr = serve(
            &ledger,
            Some(mailer(&mock, &[TO, "second@example.invalid"])),
        );
        let seen = approval(&ledger, "1");
        let mut changed = payload(TO);
        change(&mut changed);
        ledger
            .lock()
            .expect("ledger")
            .revise_snapshot(&CARD.into(), changed)
            .expect("revise");
        let (status, error) = post_approve(addr, &seen);
        assert_eq!((status, &error["code"]), (409, &json!("version_conflict")));
        assert_eq!(mock.requests().len(), 0);
    }
}

#[test]
#[cfg_attr(windows, ignore = "/dev/urandom を読むため、Windows では動かない")]
fn other_requests_are_served_while_the_provider_is_slow() {
    let (go, wait) = mpsc::channel();
    let mock = MailMock::start(Reply::AcceptAfter(wait));
    let ledger = ledger_with(payload(TO));
    ledger
        .lock()
        .expect("ledger")
        .create_card(new_card(OTHER_CARD, payload(TO), None))
        .expect("new card");
    let addr = serve(&ledger, Some(mailer(&mock, &[TO])));
    let req = approval(&ledger, "1");
    let first = std::thread::spawn({
        let req = req.clone();
        move || post_approve(addr, &req)
    });
    while mock.requests().is_empty() {
        assert!(!first.is_finished(), "提供元に届く前に終わった");
        std::thread::sleep(Duration::from_millis(5));
    }

    // 提供元はまだ応答していない。
    let read = |id: &str| {
        let path = format!("{}?actor={APPROVER}", card_path(&CardId::from(id)));
        http(addr, "GET", &path, "human", "")
    };
    assert_eq!(read(OTHER_CARD).0, 200);
    assert_eq!(read(CARD).1["state"], "sending");
    let comment = json!({"card_id": OTHER_CARD, "body": "確認しました"}).to_string();
    let path = comments_path(&OTHER_CARD.into());
    assert_eq!(http(addr, "POST", &path, "human", &comment).0, 200);
    let (status, error) = post_approve(addr, &req);
    assert_eq!(
        (status, &error["code"]),
        (409, &json!("approval_in_progress"))
    );
    let (status, error) = post_approve(addr, &approval(&ledger, "2"));
    assert_eq!(
        (status, &error["code"]),
        (409, &json!("not_awaiting_approval"))
    );

    go.send(()).expect("signal");
    assert_eq!(first.join().expect("approve").0, 200);
    assert_eq!(mock.requests().len(), 1);
}

/// カードの保存先の偽物。`fail` の間は保存に失敗する。
#[derive(Debug, Clone, Default)]
struct Disk {
    cards: Arc<Mutex<BTreeMap<String, ApprovalCard>>>,
    fail: Arc<Mutex<bool>>,
}

impl Disk {
    /// サーバーを起動し直したときの台帳。
    fn open(&self) -> SharedLedger {
        let mut ledger = ApprovalLedger::new();
        ledger
            .attach_persistence(Box::new(self.clone()), &[WS.into()])
            .expect("attach");
        Arc::new(Mutex::new(ledger))
    }
}

impl CardPersistence for Disk {
    fn load(&self, _: &WorkspaceId) -> Result<Vec<ApprovalCard>, PersistError> {
        Ok(self.cards.lock().unwrap().values().cloned().collect())
    }

    fn save(&self, card: &ApprovalCard) -> Result<(), PersistError> {
        if *self.fail.lock().unwrap() {
            return Err(PersistError("synthetic".to_owned()));
        }
        let id = card.card_id.as_str().to_owned();
        self.cards.lock().unwrap().insert(id, card.clone());
        Ok(())
    }
}

#[test]
fn nothing_is_sent_unless_the_start_is_saved() {
    let mock = MailMock::start(Reply::Accept);
    let disk = Disk::default();
    let ledger = disk.open();
    ledger
        .lock()
        .expect("ledger")
        .create_card(new_card(CARD, payload(TO), None))
        .expect("new card");
    let addr = serve(&ledger, Some(mailer(&mock, &[TO])));
    *disk.fail.lock().unwrap() = true;
    let (status, error) = post_approve(addr, &approval(&ledger, "1"));
    assert_eq!((status, &error["code"]), (500, &json!("internal")));
    assert_eq!(card(&ledger).state, TaskState::AwaitingSendApproval);
    assert_eq!(mock.requests().len(), 0);
}

#[test]
#[cfg_attr(windows, ignore = "/dev/urandom を読むため、Windows では動かない")]
fn an_unknown_outcome_is_never_sent_again_even_after_a_restart() {
    let mock = MailMock::start(Reply::Close);
    let disk = Disk::default();
    let ledger = disk.open();
    ledger
        .lock()
        .expect("ledger")
        .create_card(new_card(CARD, payload(TO), None))
        .expect("new card");
    let addr = serve(&ledger, Some(mailer(&mock, &[TO])));
    let req = approval(&ledger, "1");
    let (status, outcome) = post_approve(addr, &req);
    assert_eq!(
        (status, &outcome["state"]),
        (200, &json!("outcome_unknown"))
    );
    assert_eq!(post_approve(addr, &req), (200, outcome));

    let ledger = disk.open();
    let addr = serve(&ledger, Some(mailer(&mock, &[TO])));
    assert_eq!(post_approve(addr, &req).0, 409, "前の要求の再送");
    let (status, error) = post_approve(addr, &approval(&ledger, "2"));
    assert_eq!(
        (status, &error["code"]),
        (409, &json!("not_awaiting_approval"))
    );
    assert_eq!(mock.requests().len(), 1);
}

/// サーバーの lock が切れてから気付くまでの間、同じデータベースに 2 つのサーバーが付く。
#[test]
fn two_servers_on_one_database_send_a_card_once() {
    let rt = tokio::runtime::Runtime::new().expect("runtime");
    let Some(db) = rt.block_on(common::TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    let cards = ChatDb::connect(&db.url()).expect("connect");
    let workspace = StoredWorkspace {
        workspace_id: WS.into(),
        created_at: 1,
    };
    let chat = SavedChat {
        workspace,
        channels: vec![],
        messages: vec![],
    };
    ChatPersistence::save(&cards, &chat).expect("workspace");
    let open = || {
        let mut ledger = ApprovalLedger::new();
        ledger
            .attach_persistence(Box::new(cards.clone()), &[WS.into()])
            .expect("attach");
        Arc::new(Mutex::new(ledger))
    };
    let first = open();
    first
        .lock()
        .expect("ledger")
        .create_card(new_card(CARD, payload(TO), None))
        .expect("new card");
    let second = open();

    let mock = MailMock::start(Reply::Accept);
    let send = |ledger: &SharedLedger| {
        let addr = serve(ledger, Some(mailer(&mock, &[TO])));
        post_approve(addr, &approval(ledger, "1"))
    };
    let (status, outcome) = send(&first);
    assert_eq!(status, 200, "{outcome}");
    let (status, error) = send(&second);
    assert_eq!((status, &error["code"]), (500, &json!("internal")));
    assert_eq!(mock.requests().len(), 1);
    let saved = CardPersistence::load(&cards, &WS.into()).expect("load");
    assert_eq!(saved, [card(&first)], "1 つ目の送信の記録が残る");

    drop((first, second, cards));
    rt.block_on(db.dispose());
}

#[test]
fn incomplete_settings_are_errors_that_name_the_variable() {
    let full: BTreeMap<&str, &str> = [
        (ENABLED_ENV, "true"),
        (DATABASE_URL_ENV, "postgres://synthetic"),
        (TOKEN_ENV, "canary-token"),
        (ACCOUNT_ENV, "acct0synthetic"),
        (FROM_ENV, FROM),
        (
            ALLOWED_ENV,
            "allowed@example.invalid, second@example.invalid",
        ),
    ]
    .into();
    let build =
        |vars: &BTreeMap<&str, &str>| Mailer::from_vars(|name| vars.get(name).map(OsString::from));
    let live = build(&full).expect("揃っている").expect("有効");
    assert_eq!(live.mode(), "live");

    for (name, bad) in [
        (DATABASE_URL_ENV, ""),
        (TOKEN_ENV, " "),
        (TOKEN_ENV, "canary\ntoken"),
        (ACCOUNT_ENV, ""),
        (ACCOUNT_ENV, "canary/account"),
        (FROM_ENV, ""),
        (FROM_ENV, "canary-from"),
        (ALLOWED_ENV, ""),
        (ALLOWED_ENV, " , "),
        (ALLOWED_ENV, "canary-to"),
        (ENABLED_ENV, "yes"),
        (LOOPBACK_ENV, "localhost:1"),
        (LOOPBACK_ENV, "192.0.2.1:1"),
        (LOOPBACK_ENV, ""),
        (LOOPBACK_ENV, " "),
    ] {
        let mut vars = full.clone();
        vars.insert(name, bad);
        let error = build(&vars).expect_err(name);
        assert!(error.contains(name), "{error}");
        assert!(!error.contains("canary"), "値を出さない: {error}");
    }
    let mut vars = full.clone();
    // 模擬サーバーには本物のトークンが要らない。
    vars.remove(TOKEN_ENV);
    vars.insert(LOOPBACK_ENV, "127.0.0.1:1");
    assert_eq!(build(&vars).unwrap().unwrap().mode(), "loopback");
}

#[cfg(unix)]
#[test]
fn a_setting_that_is_not_utf8_is_an_error() {
    use std::os::unix::ffi::OsStringExt as _;
    for bad in [ENABLED_ENV, LOOPBACK_ENV] {
        let error = Mailer::from_vars(|name| match name {
            _ if name == bad => Some(OsString::from_vec(vec![b'x', 0xff])),
            ENABLED_ENV => Some("true".into()),
            FROM_ENV | ALLOWED_ENV => Some(TO.into()),
            _ => Some("synthetic".into()),
        })
        .expect_err(bad);
        assert!(error.contains(bad), "{error}");
    }
}
