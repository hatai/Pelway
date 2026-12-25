//! メールの提供元の模擬サーバー。ループバックだけで待ち受け、届いた要求を数える。
#![allow(dead_code)] // 試験ごとに、使う応答が違うため。

use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::sync::mpsc::Receiver;
use std::sync::{Arc, Mutex};

use serde_json::{Value, json};

pub enum Reply {
    /// 宛先を受理する。
    Accept,
    /// 要求を読んでから、応答せずに閉じる（結果不明になる）。
    Close,
    /// 合図を受け取ってから受理する。
    AcceptAfter(Receiver<()>),
}

pub struct MailMock {
    pub addr: SocketAddr,
    requests: Arc<Mutex<Vec<(String, Value)>>>,
}

impl MailMock {
    pub fn start(reply: Reply) -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind mock");
        let addr = listener.local_addr().expect("mock addr");
        let requests = Arc::new(Mutex::new(Vec::new()));
        let log = Arc::clone(&requests);
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let mut stream = stream.expect("accept");
                let (head, body) = read_request(&mut stream);
                let to = body["to"].clone();
                log.lock().expect("requests").push((head, body));
                match &reply {
                    Reply::Close => continue,
                    Reply::Accept => {}
                    Reply::AcceptAfter(go) => go.recv().expect("signal"),
                }
                let body = json!({"success": true, "errors": [], "messages": [], "result": {
                    "message_id": "msg-synthetic", "delivered": [to], "queued": [],
                    "permanent_bounces": [], "suppressed_recipients": [],
                }})
                .to_string();
                let _ = write!(
                    stream,
                    "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                );
            }
        });
        Self { addr, requests }
    }

    /// 届いた要求（ヘッダーと本文）。
    pub fn requests(&self) -> Vec<(String, Value)> {
        self.requests.lock().expect("requests").clone()
    }
}

fn read_request(stream: &mut TcpStream) -> (String, Value) {
    let mut buf = Vec::new();
    let mut chunk = [0_u8; 4096];
    loop {
        let n = stream.read(&mut chunk).expect("read request");
        assert!(n > 0, "要求の途中で切れた");
        buf.extend_from_slice(&chunk[..n]);
        let Some(end) = buf.windows(4).position(|w| w == b"\r\n\r\n") else {
            continue;
        };
        if let Ok(body) = serde_json::from_slice(&buf[end + 4..]) {
            return (String::from_utf8_lossy(&buf[..end]).into_owned(), body);
        }
    }
}
