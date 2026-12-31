//! 添付の HTTP の口（#460）のテストの土台。接続先はループバックだけ。

#![allow(dead_code)] // テストごとに使うものが違う。

use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use pelway_at_rest::vault::AttachmentVault;
use pelway_contract::member::{ChannelMember, MemberKind};
use pelway_contract::message::{
    Channel, ChannelVisibility, channel_attachment_path, channel_messages_path,
};
use pelway_contract::store::{DataStore, NewAttachment, NewMessage, PurposeId};
use pelway_http::attachments::Attachments;
use pelway_http::log::MemorySink;
use pelway_http::{SharedDataStore, serve_with_attachments};
use serde_json::Value;

pub const CH: &str = "ch-a";
pub const OTHER_CH: &str = "ch-a-other";
pub const FOREIGN_CH: &str = "ch-b";
pub const AUTHOR: &str = "m-author";
pub const READER: &str = "m-reader";
pub const GUEST: &str = "m-guest";
/// 同じ workspace の、別のチャンネルだけのメンバー。
pub const NEIGHBOR: &str = "m-neighbor";
/// 別の workspace のメンバー。
pub const FOREIGNER: &str = "m-foreigner";
pub const BOT: &str = "m-bot";
pub const BYTES: &[u8] = "PELWAY-CANARY-CONTENT-3Q8Z\r\n--not-the-boundary\r\n合成".as_bytes();
pub const NAME: &str = "見積 \u{1F4C4}.txt";

pub struct Fixture {
    pub addr: SocketAddr,
    pub root: PathBuf,
    pub vault: Arc<AttachmentVault>,
    pub store: SharedDataStore,
    pub sink: Arc<MemorySink>,
}

impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.root);
    }
}

pub struct Reply {
    pub status: u16,
    pub head: String,
    pub body: Vec<u8>,
}

impl Reply {
    pub fn json(&self) -> Value {
        serde_json::from_slice(&self.body).expect("json")
    }

    pub fn code(&self) -> (u16, String) {
        let code = self.json()["code"].as_str().unwrap_or_default().to_owned();
        (self.status, code)
    }
}

pub fn channel(workspace: &str, id: &str, members: &[(&str, MemberKind)]) -> Channel {
    let members = members.iter().map(|&(id, member_kind)| ChannelMember {
        member_id: id.into(),
        display_name: id.to_owned(),
        member_kind,
    });
    Channel {
        workspace_id: workspace.into(),
        channel_id: id.into(),
        name: id.to_owned(),
        visibility: ChannelVisibility::Private,
        description: String::new(),
        members: members.collect(),
    }
}

pub fn fixture(label: &str) -> Fixture {
    fixture_with(label, |attachments| attachments)
}

pub fn fixture_with(label: &str, configure: impl Fn(Attachments) -> Attachments) -> Fixture {
    let root = std::env::temp_dir().join(format!("pelway-http-att-{label}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(&root).expect("temp root");
    let vault = AttachmentVault::open(&root, &["text/plain"]).expect("vault");
    let vault = Arc::new(vault);
    let mut store = DataStore::new();
    for workspace in ["ws-a", "ws-b"] {
        store.ensure_workspace(&workspace.into(), 1);
    }
    let human = MemberKind::Human;
    let main = [AUTHOR, READER, GUEST].map(|id| (id, human));
    let main = [&main[..], &[(BOT, MemberKind::Bot)]].concat();
    for channel in [
        channel("ws-a", CH, &main),
        channel("ws-a", OTHER_CH, &[(NEIGHBOR, human), (READER, human)]),
        channel("ws-b", FOREIGN_CH, &[(FOREIGNER, human)]),
    ] {
        store.add_channel(channel).expect("channel");
    }
    let store: SharedDataStore = Arc::new(Mutex::new(store));
    let sink = Arc::new(MemorySink::new());
    let server = serve_with_attachments(
        "127.0.0.1:0".parse().unwrap(),
        Arc::default(),
        Arc::clone(&store),
        configure(Attachments::new(Arc::clone(&vault))),
        sink.clone(),
    );
    Fixture {
        addr: server.expect("serve").local_addr(),
        root,
        vault,
        store,
        sink,
    }
}

/// `declared` は `Content-Length`。`body` より長ければ、送り終えないままにする。
pub fn open(addr: SocketAddr, head: &str, declared: usize, body: &[u8]) -> TcpStream {
    let mut stream = TcpStream::connect(addr).expect("connect");
    let head = format!("{head}Host: 127.0.0.1\r\nContent-Length: {declared}\r\n\r\n");
    stream.write_all(head.as_bytes()).expect("head");
    stream.write_all(body).expect("body");
    stream
}

pub fn finish(mut stream: TcpStream) -> Reply {
    let mut raw = Vec::new();
    stream.read_to_end(&mut raw).expect("response");
    let end = raw.windows(4).position(|w| w == b"\r\n\r\n").expect("head");
    let head = String::from_utf8(raw[..end].to_vec()).expect("ascii head");
    Reply {
        status: head.split(' ').nth(1).unwrap().parse().unwrap(),
        head,
        body: raw[end + 4..].to_vec(),
    }
}

impl Fixture {
    pub fn send(&self, head: &str, body: &[u8]) -> Reply {
        finish(open(self.addr, head, body.len(), body))
    }

    pub fn download(&self, channel: &str, id: &str, actor: &str) -> Reply {
        let path = channel_attachment_path(&channel.into(), &id.into());
        self.send(&format!("GET {path}?actor={actor} HTTP/1.1\r\n"), b"")
    }

    pub fn list(&self, channel: &str, actor: &str) -> Value {
        let path = channel_messages_path(&channel.into());
        let head = format!("GET {path}?actor={actor} HTTP/1.1\r\n");
        self.send(&head, b"").json()
    }

    pub fn attach(&self) -> String {
        self.attach_as(CH, AUTHOR, MemberKind::Human, None)
    }

    /// 保存部に直接、添付 1 件の付いた発言を入れ、添付の ID を返す。
    pub fn attach_as(
        &self,
        channel: &str,
        author: &str,
        member_kind: MemberKind,
        origin_ref: Option<&str>,
    ) -> String {
        let staged = self.vault.stage(&"ws-a".into(), None, BYTES);
        let staged = staged.expect("stage");
        let message = NewMessage {
            workspace_id: "ws-a".into(),
            channel_id: channel.into(),
            author_id: author.into(),
            member_kind,
            purpose_id: PurposeId::P01,
            body: "添付します".to_owned(),
            thread_root: None,
            client_msg_id: None,
            attachments: vec![NewAttachment {
                name: NAME.to_owned(),
                staged: staged.id().clone(),
                origin_ref: origin_ref.map(Into::into),
            }],
        };
        let saved = self.store.lock().unwrap().add_message(message, 1);
        let saved = saved.expect("add_message");
        saved.attachments[0].attachment_id.as_str().to_owned()
    }
}

/// `tracing` の出力をためる。
#[derive(Clone, Default)]
pub struct Captured(Arc<Mutex<Vec<u8>>>);

impl Write for Captured {
    fn write(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
        self.0.lock().unwrap().write(bytes)
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

impl Captured {
    pub fn text(&self) -> String {
        String::from_utf8(self.0.lock().unwrap().clone()).unwrap()
    }
}

/// テストのプロセスで 1 回だけ呼べる。
pub fn capture_tracing() -> Captured {
    let captured = Captured::default();
    let writer = captured.clone();
    tracing_subscriber::fmt()
        .with_max_level(tracing::Level::TRACE)
        .with_writer(move || writer.clone())
        .init();
    captured
}
