//! 送信と結果の分類の結合試験。接続先はループバックの模擬サーバーだけで、
//! 外部のネットワークに出ない。

use std::net::SocketAddr;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use pelway_mail::{ConfigError, Mail, MailClient, NotSentReason, SendOutcome, UnknownReason};
use serde_json::{Value, json};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpSocket, TcpStream};

const ACCOUNT: &str = "acct0synthetic";
const OPERATION_ID: &str = "op-synthetic-0001";
const TOKEN: &str = "PELWAY-CANARY-TOKEN-3H7K";
const TO: &str = "canary-to-9d2f@example.invalid";
const SUBJECT: &str = "PELWAY-CANARY-SUBJECT-6T1P";
const BODY: &str = "PELWAY-CANARY-BODY-8M4Q";

fn mail() -> Mail {
    Mail {
        from: "sender@example.invalid".to_owned(),
        to: TO.to_owned(),
        subject: SUBJECT.to_owned(),
        body: BODY.to_owned(),
    }
}

/// 模擬サーバーの振る舞い。
enum Reply {
    /// 番号・追加のヘッダー・本文を返す。
    Http(u16, String, String),
    /// `Content-Length` より短い本文で切る。
    Truncated(u16, String),
    /// 応答せずに閉じる。
    Close,
    /// 待ってから 200 を返す。
    Late(Duration),
}

struct Mock {
    addr: SocketAddr,
    requests: Arc<Mutex<Vec<String>>>,
}

impl Mock {
    async fn start(reply: Reply) -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let requests = Arc::new(Mutex::new(Vec::new()));
        let log = Arc::clone(&requests);
        tokio::spawn(async move {
            while let Ok((mut stream, _)) = listener.accept().await {
                let request = read_request(&mut stream).await;
                log.lock().unwrap().push(request);
                respond(&mut stream, &reply).await;
            }
        });
        Self { addr, requests }
    }

    fn client(&self) -> MailClient {
        client(self.addr, Duration::from_secs(5))
    }

    fn count(&self) -> usize {
        self.requests.lock().unwrap().len()
    }
}

fn client(addr: SocketAddr, timeout: Duration) -> MailClient {
    MailClient::for_loopback(addr, ACCOUNT, TOKEN, timeout).unwrap()
}

async fn read_request(stream: &mut TcpStream) -> String {
    let mut buf = Vec::new();
    let mut chunk = [0u8; 4096];
    loop {
        let text = String::from_utf8_lossy(&buf).into_owned();
        if let Some((head, body)) = text.split_once("\r\n\r\n") {
            let want: usize = head
                .lines()
                .find_map(|l| {
                    let (name, value) = l.split_once(':')?;
                    name.eq_ignore_ascii_case("content-length")
                        .then(|| value.trim().parse().unwrap())
                })
                .unwrap_or(0);
            if body.len() >= want {
                return text;
            }
        }
        let n = stream.read(&mut chunk).await.unwrap();
        assert!(n > 0, "要求の途中で切れた");
        buf.extend_from_slice(&chunk[..n]);
    }
}

async fn respond(stream: &mut TcpStream, reply: &Reply) {
    let (status, headers, body, length) = match reply {
        Reply::Http(status, headers, body) => (*status, headers.clone(), body.clone(), body.len()),
        Reply::Truncated(status, body) => (*status, String::new(), body.clone(), body.len() + 10),
        Reply::Close => return,
        Reply::Late(wait) => {
            tokio::time::sleep(*wait).await;
            let body = accepted("delivered");
            (200, String::new(), body.clone(), body.len())
        }
    };
    let response = format!(
        "HTTP/1.1 {status} X\r\nContent-Length: {length}\r\nConnection: close\r\n{headers}\r\n{body}"
    );
    // 時間切れの試験では、相手が先に閉じている。
    let _ = stream.write_all(response.as_bytes()).await;
}

/// 200 の本文。`list` の一覧にだけ宛先を入れる。
fn delivery(lists: &[&str], address: &str) -> String {
    let mut result = json!({
        "message_id": "<msg-1@example.invalid>",
        "delivered": [], "queued": [], "permanent_bounces": [], "suppressed_recipients": [],
    });
    for list in lists {
        result[*list] = json!([address]);
    }
    json!({"success": true, "errors": [], "messages": [], "result": result}).to_string()
}

fn accepted(list: &str) -> String {
    delivery(&[list], TO)
}

fn failure(codes: &[u32]) -> String {
    let errors: Vec<Value> = codes
        .iter()
        .map(|c| json!({"code": c, "message": "email.sending.error"}))
        .collect();
    json!({"success": false, "errors": errors, "messages": [], "result": null}).to_string()
}

/// 1 通送り、結果を返す。どの場合も、届いた要求が 1 件であることを確かめる。
async fn send_to(reply: Reply) -> SendOutcome {
    let mock = Mock::start(reply).await;
    let outcome = mock.client().send(&mail(), OPERATION_ID).await;
    assert_eq!(mock.count(), 1, "要求は 1 件だけ");
    outcome
}

async fn http(status: u16, body: impl Into<String>) -> SendOutcome {
    send_to(Reply::Http(status, String::new(), body.into())).await
}

fn unexpected(status: u16) -> SendOutcome {
    SendOutcome::Unknown(UnknownReason::UnexpectedResponse { status })
}

fn unreadable(status: u16) -> SendOutcome {
    SendOutcome::Unknown(UnknownReason::UnreadableResponse { status })
}

#[tokio::test]
async fn delivered_or_queued_is_accepted_with_the_message_id() {
    let want = SendOutcome::Accepted {
        message_id: "<msg-1@example.invalid>".to_owned(),
    };
    for list in ["delivered", "queued"] {
        assert_eq!(http(200, accepted(list)).await, want, "{list}");
    }
    let upper = delivery(&["delivered"], &TO.to_uppercase());
    assert_eq!(http(200, upper).await, want, "大文字小文字の違い");
}

#[tokio::test]
async fn bounced_or_suppressed_is_not_sent_with_the_reason() {
    for (list, reason) in [
        ("permanent_bounces", NotSentReason::Bounced),
        ("suppressed_recipients", NotSentReason::Suppressed),
    ] {
        let got = http(200, accepted(list)).await;
        assert_eq!(got, SendOutcome::NotSent(reason), "{list}");
    }
}

#[tokio::test]
async fn unreadable_success_is_unknown() {
    for body in [
        "",
        "<html></html>",
        r#"{"success":true}"#,
        &failure(&[10001]),
        &accepted("delivered").replace("\"success\":true", "\"success\":false"),
        &"x".repeat(70 * 1024),
    ] {
        assert_eq!(http(200, body).await, unreadable(200), "{:.40}", body);
    }
    let cut = send_to(Reply::Truncated(200, accepted("delivered"))).await;
    assert_eq!(cut, unreadable(200));
}

#[tokio::test]
async fn response_is_read_up_to_the_limit() {
    const LIMIT: usize = 64 * 1024;
    // JSON の後ろの空白は、中身を変えずに長さだけを変える。
    let json = accepted("delivered");
    let padded = |len: usize| json.clone() + &" ".repeat(len - json.len());
    let at_limit = http(200, padded(LIMIT)).await;
    assert!(
        matches!(at_limit, SendOutcome::Accepted { .. }),
        "{at_limit:?}"
    );
    assert_eq!(http(200, padded(LIMIT + 1)).await, unreadable(200));
}

/// 接続を閉じずに待つサーバーへ続けて送っても、前の接続を使い回さない。
#[tokio::test]
async fn each_send_opens_its_own_connection() {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let client = client(listener.local_addr().unwrap(), Duration::from_secs(5));
    // (接続の番号, 要求) の記録。
    let requests = Arc::new(Mutex::new(Vec::new()));
    let log = Arc::clone(&requests);
    tokio::spawn(async move {
        let mut connection = 0;
        loop {
            let (mut stream, _) = listener.accept().await.unwrap();
            let log = Arc::clone(&log);
            tokio::spawn(async move {
                let body = accepted("delivered");
                let response = format!(
                    "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body}",
                    body.len()
                );
                while stream.readable().await.is_ok() {
                    let mut probe = [0u8; 1];
                    if !matches!(stream.peek(&mut probe).await, Ok(n) if n > 0) {
                        return;
                    }
                    read_request(&mut stream).await;
                    log.lock().unwrap().push(connection);
                    stream.write_all(response.as_bytes()).await.unwrap();
                }
            });
            connection += 1;
        }
    });
    for _ in 0..2 {
        let outcome = client.send(&mail(), OPERATION_ID).await;
        assert!(
            matches!(outcome, SendOutcome::Accepted { .. }),
            "{outcome:?}"
        );
    }
    assert_eq!(*requests.lock().unwrap(), [0, 1]);
}

#[tokio::test]
async fn missing_or_contradicting_recipient_is_unknown() {
    for body in [
        delivery(&[], TO),
        delivery(&["delivered"], "someone-else@example.invalid"),
        delivery(&["delivered", "permanent_bounces"], TO),
        delivery(&["queued", "suppressed_recipients"], TO),
    ] {
        let got = http(200, body.as_str()).await;
        assert_eq!(
            got,
            SendOutcome::Unknown(UnknownReason::RecipientUnclear),
            "{body}"
        );
    }
}

#[tokio::test]
async fn listed_rejections_are_not_sent_with_the_code() {
    for (status, code) in [
        (400, 10001),
        (400, 10205),
        (401, 10101),
        (403, 10208),
        (404, 10000),
        (409, 10206),
        (429, 10004),
    ] {
        assert_eq!(
            http(status, failure(&[code])).await,
            SendOutcome::NotSent(NotSentReason::Rejected { status, code })
        );
    }
}

#[tokio::test]
async fn rejections_outside_the_list_are_unknown() {
    for status in [400, 401, 403, 404, 409, 429] {
        assert_eq!(http(status, "<html></html>").await, unexpected(status));
    }
    // 一覧に無いコード、番号とコードの組違い、混在、エラーが空。
    for codes in [&[99999][..], &[10208], &[10001, 99999], &[]] {
        assert_eq!(
            http(400, failure(codes)).await,
            unexpected(400),
            "{codes:?}"
        );
    }
    let cut = send_to(Reply::Truncated(403, failure(&[10208]))).await;
    assert_eq!(cut, unreadable(403));
}

#[tokio::test]
async fn server_errors_are_unknown_even_with_a_listed_body() {
    for (status, code) in [(500, 10002), (500, 10003), (503, 10100)] {
        assert_eq!(http(status, failure(&[code])).await, unexpected(status));
    }
}

#[tokio::test]
async fn lost_or_late_response_is_unknown_and_not_retried() {
    let no_response = SendOutcome::Unknown(UnknownReason::NoResponse);
    assert_eq!(send_to(Reply::Close).await, no_response);

    let mock = Mock::start(Reply::Late(Duration::from_millis(600))).await;
    let client = client(mock.addr, Duration::from_millis(200));
    assert_eq!(client.send(&mail(), OPERATION_ID).await, no_response);
    // 遅れて再送が来ないことも見る。
    tokio::time::sleep(Duration::from_millis(800)).await;
    assert_eq!(mock.count(), 1);
}

#[tokio::test]
async fn refused_connection_is_not_sent() {
    let refused = Refused::start();
    let got = client(refused.addr, Duration::from_secs(5))
        .send(&mail(), OPERATION_ID)
        .await;
    assert_eq!(got, SendOutcome::NotSent(NotSentReason::ConnectFailed));
}

/// 接続を拒む宛先。`bind` だけして待ち受けないソケットを持ち続ける。閉じた
/// `127.0.0.1:0` のポートは並行する試験のサーバーが待ち受けることがある。
struct Refused {
    addr: SocketAddr,
    _socket: TcpSocket,
}

impl Refused {
    fn start() -> Self {
        let socket = TcpSocket::new_v4().unwrap();
        // `SO_REUSEADDR` を持つ待ち受け（std の `TcpListener::bind` など）とポートを共有しない。
        socket.set_reuseaddr(false).unwrap();
        socket.bind("127.0.0.1:0".parse().unwrap()).unwrap();
        let addr = socket.local_addr().unwrap();
        Self {
            addr,
            _socket: socket,
        }
    }
}

#[tokio::test]
async fn refused_address_stays_reserved() {
    let refused = Refused::start();
    // std の `TcpListener` は `SO_REUSEADDR` を立てて待ち受ける。
    assert!(matches!(
        std::net::TcpListener::bind(refused.addr)
            .unwrap_err()
            .kind(),
        std::io::ErrorKind::AddrInUse
    ));
}

#[tokio::test]
async fn redirects_are_not_followed() {
    for status in [302, 307, 308] {
        let target = Mock::start(Reply::Http(200, String::new(), accepted("delivered"))).await;
        let location = format!("Location: http://{}/elsewhere\r\n", target.addr);
        let got = send_to(Reply::Http(status, location, String::new())).await;
        assert_eq!(got, unexpected(status));
        assert_eq!(target.count(), 0, "転送先に要求を出さない");
    }
}

#[tokio::test]
async fn request_carries_the_mail_and_the_operation_id() {
    let mock = Mock::start(Reply::Http(200, String::new(), accepted("delivered"))).await;
    mock.client().send(&mail(), OPERATION_ID).await;
    let request = mock.requests.lock().unwrap()[0].clone();
    let (head, body) = request.split_once("\r\n\r\n").unwrap();
    assert!(head.starts_with(&format!(
        "POST /accounts/{ACCOUNT}/email/sending/send HTTP/1.1"
    )));
    assert!(head.contains(&format!("Bearer {TOKEN}")));
    assert_eq!(
        serde_json::from_str::<Value>(body).unwrap(),
        json!({
            "from": "sender@example.invalid", "to": TO, "subject": SUBJECT, "text": BODY,
            "headers": {"X-Pelway-Operation-Id": OPERATION_ID},
        })
    );
}

#[tokio::test]
async fn unusable_operation_id_sends_nothing() {
    let mock = Mock::start(Reply::Close).await;
    for id in ["", "op 1", "op\r\nBcc: x", "操作", &"a".repeat(129)] {
        assert_eq!(
            mock.client().send(&mail(), id).await,
            SendOutcome::NotSent(NotSentReason::InvalidOperationId),
            "{id:?}"
        );
    }
    assert_eq!(mock.count(), 0);
}

#[test]
fn unusable_settings_are_rejected() {
    let build = |account: &str, token: &str| MailClient::new(account, token).err();
    assert_eq!(build(ACCOUNT, TOKEN), None);
    for account in ["", "a/b", "../x", "a?b"] {
        assert_eq!(build(account, TOKEN), Some(ConfigError::InvalidAccountId));
    }
    for token in ["", "a\nb"] {
        assert_eq!(build(ACCOUNT, token), Some(ConfigError::InvalidToken));
    }
    let outside: SocketAddr = "192.0.2.1:80".parse().unwrap();
    assert_eq!(
        MailClient::for_loopback(outside, ACCOUNT, TOKEN, Duration::from_secs(1)).err(),
        Some(ConfigError::NotLoopback)
    );
}

/// 接続を受け付ける枠が埋まっていて、新しい接続が確立しないサーバー。
struct FullBacklog {
    addr: SocketAddr,
    _listener: TcpListener,
    _held: Vec<TcpStream>,
}

impl FullBacklog {
    async fn start() -> Self {
        let socket = TcpSocket::new_v4().unwrap();
        socket.bind("127.0.0.1:0".parse().unwrap()).unwrap();
        let listener = socket.listen(1).unwrap();
        let addr = listener.local_addr().unwrap();
        let mut held = Vec::new();
        let wait = Duration::from_millis(200);
        while let Ok(stream) = tokio::time::timeout(wait, TcpStream::connect(addr)).await {
            held.push(stream.unwrap());
            assert!(held.len() < 64, "枠が埋まらない");
        }
        Self {
            addr,
            _listener: listener,
            _held: held,
        }
    }
}

#[derive(Clone, Default)]
struct Captured(Arc<Mutex<Vec<u8>>>);

impl std::io::Write for Captured {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        self.0.lock().unwrap().extend_from_slice(buf);
        Ok(buf.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

#[tokio::test]
async fn debug_and_logs_do_not_contain_secrets_or_mail() {
    let captured = Captured::default();
    let writer = captured.clone();
    let this_thread = std::thread::current().id();
    let subscriber = tracing_subscriber::fmt()
        .with_max_level(tracing::Level::TRACE)
        // 同じプロセスで並行するほかの試験のログは捨てる。
        .with_writer(move || match std::thread::current().id() == this_thread {
            true => writer.clone(),
            false => Captured::default(),
        })
        .finish();
    // 並行するほかの試験が先にログの有効・無効を決めても捕まえられるよう、全体に設定する。
    tracing::subscriber::set_global_default(subscriber).unwrap();
    let take_logs = || String::from_utf8(std::mem::take(&mut *captured.0.lock().unwrap())).unwrap();

    let mut text = format!("{:?}", mail());
    for reply in [
        Reply::Http(200, String::new(), accepted("delivered")),
        Reply::Http(403, String::new(), failure(&[10208])),
        Reply::Close,
    ] {
        let mock = Mock::start(reply).await;
        let client = mock.client();
        let outcome = client.send(&mail(), OPERATION_ID).await;
        text.push_str(&format!("{client:?} {outcome:?}"));
    }
    let mut logs = take_logs();
    // 接続の失敗は、期限切れとそれ以外を見分けられる。
    let refused = Refused::start();
    let full = FullBacklog::start().await;
    // Windows は拒否されても約 2 秒つなぎ直すので、拒否の側は期限を長く取る。
    for (addr, timeout, timed_out) in [(refused.addr, 20, false), (full.addr, 1, true)] {
        let got = client(addr, Duration::from_secs(timeout))
            .send(&mail(), OPERATION_ID)
            .await;
        assert_eq!(got, SendOutcome::NotSent(NotSentReason::ConnectFailed));
        let log = take_logs();
        assert!(log.contains(&format!("timed_out={timed_out}")), "{log}");
        logs.push_str(&log);
    }
    for kind in ["accepted", "not_sent", "unknown"] {
        assert!(logs.contains(kind), "ログを捕まえられていない: {kind}");
    }
    text.push_str(&logs);
    for canary in [TOKEN, TO, SUBJECT, BODY] {
        assert_eq!(text.matches(canary).count(), 0, "{canary}");
    }
}
