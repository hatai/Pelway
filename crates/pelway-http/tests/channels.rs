//! チャンネルとメッセージの HTTP 経路（#327）の結合テスト。`127.0.0.1:0` で
//! 起動したサーバーに実際に HTTP/1.1 要求を送り、状態コードと本文 JSON を
//! 確かめる（接続先はループバックだけ）。経路は契約のテンプレート定数から
//! 作る（書き写さない。Issue #91）。

use std::io::{Read, Write};
use std::net::{Shutdown, SocketAddr, TcpStream};
use std::sync::{Arc, Mutex};

use pelway_contract::approval::CHANNEL_APPROVALS_PATH;
use pelway_contract::bot_status::CHANNEL_BOT_STATUS_PATH;
use pelway_contract::decision::{DECISIONS_PATH, decisions_path};
use pelway_contract::ids::{ChannelId, MemberId, WorkspaceId};
use pelway_contract::ledger::ApprovalLedger;
use pelway_contract::member::{ChannelMember, MemberKind};
use pelway_contract::message::{
    CHANNEL_ATTACHMENT_PATH, CHANNEL_MESSAGES_PATH, CHANNEL_PATH,
    CHANNEL_REPLY_GUARD_SETTINGS_PATH, Channel, ChannelVisibility, channel_messages_path,
    channel_path, channel_reply_guard_settings_path, channels_path,
};
use pelway_contract::reply_guard_pipeline::REPLY_GUARD_AI_REJECTION;
use pelway_contract::store::DataStore;
use pelway_http::{SharedDataStore, SharedLedger, serve_with_store};
use serde_json::{Value, json};

const WS: &str = "ws-synthetic-channels";
const CH: &str = "ch-synthetic-talk";
const ME: &str = "m-human-poster";
const OTHER: &str = "m-other-human";
const BOT: &str = "m-bot-runner";

/// 生の HTTP/1.1 要求を 1 回送り、(状態コード, 本文) を返す。
fn http(
    addr: SocketAddr,
    method: &str,
    path: &str,
    headers: &[(&str, &str)],
    body: &[u8],
) -> (u16, String) {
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
    let status = buf
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("status line");
    let resp_body = buf.split("\r\n\r\n").nth(1).unwrap_or("").to_owned();
    (status, resp_body)
}

/// 合成チャンネル 1 つ・過去メッセージ無しの保存部を持つサーバーを立てる。
fn spawn_server() -> (SocketAddr, SharedDataStore) {
    let mut s = DataStore::new();
    let ws = WorkspaceId::from(WS);
    s.ensure_workspace(&ws, 1_000);
    s.add_channel(Channel {
        workspace_id: ws,
        channel_id: ChannelId::from(CH),
        name: "合成チャンネル".to_owned(),
        visibility: ChannelVisibility::Private,
        description: String::new(),
        members: vec![
            ChannelMember {
                member_id: MemberId::from(ME),
                display_name: "合成 一郎".to_owned(),
                member_kind: MemberKind::Human,
            },
            ChannelMember {
                member_id: MemberId::from(OTHER),
                display_name: "合成 次郎".to_owned(),
                member_kind: MemberKind::Human,
            },
            ChannelMember {
                member_id: MemberId::from(BOT),
                display_name: "合成ボット".to_owned(),
                member_kind: MemberKind::Bot,
            },
        ],
    })
    .expect("保存できる");
    let store: SharedDataStore = Arc::new(Mutex::new(s));
    let ledger: SharedLedger = Arc::new(Mutex::new(ApprovalLedger::new()));
    let addr = serve_with_store("127.0.0.1:0".parse().unwrap(), ledger, Arc::clone(&store))
        .expect("serve on 127.0.0.1:0")
        .local_addr();
    (addr, store)
}

/// GET して (状態コード, JSON) を返す。path にクエリが既にあれば `&` で繋ぐ。
fn get(addr: SocketAddr, path: &str, actor: &str) -> (u16, Value) {
    let sep = if path.contains('?') { "&" } else { "?" };
    let (status, body) = http(addr, "GET", &format!("{path}{sep}actor={actor}"), &[], b"");
    (status, serde_json::from_str(&body).unwrap_or(Value::Null))
}

fn get_channels(addr: SocketAddr, workspace: &str, actor: &str) -> (u16, Value) {
    get(addr, &channels_path(&WorkspaceId::from(workspace)), actor)
}

fn get_channel(addr: SocketAddr, channel: &str, actor: &str) -> (u16, Value) {
    get(addr, &channel_path(&ChannelId::from(channel)), actor)
}

fn post_message(
    addr: SocketAddr,
    channel: &str,
    member: &str,
    kind: &str,
    body: &str,
) -> (u16, String) {
    http(
        addr,
        "POST",
        &channel_messages_path(&ChannelId::from(channel)),
        &[
            ("x-pelway-member-id", member),
            ("x-pelway-member-kind", kind),
        ],
        body.as_bytes(),
    )
}

fn post_guard_settings(addr: SocketAddr, channel: &str, member: &str, kind: &str) -> (u16, String) {
    http(
        addr,
        "POST",
        &channel_reply_guard_settings_path(&ChannelId::from(channel)),
        &[
            ("x-pelway-member-id", member),
            ("x-pelway-member-kind", kind),
        ],
        br#"{"relax_code_paste":true}"#,
    )
}

fn message_body(client_msg_id: &str, body: &str) -> String {
    json!({"client_msg_id": client_msg_id, "body": body}).to_string()
}

fn get_messages(addr: SocketAddr, channel: &str, query: &str) -> (u16, Value) {
    let mut path = channel_messages_path(&ChannelId::from(channel));
    if !query.is_empty() {
        path = format!("{path}?{query}");
    }
    get(addr, &path, ME)
}

fn seqs(json: &Value) -> Vec<u64> {
    json.as_array()
        .expect("messages is an array")
        .iter()
        .map(|m| m["seq"].as_u64().expect("seq is a number"))
        .collect()
}

// 受け入れ条件1: チャンネルの一覧と情報が取得できる。
#[test]
fn channel_list_and_info_are_served() {
    let (addr, _store) = spawn_server();

    // 一覧: workspace のチャンネルが 1 件。
    let (status, list) = get_channels(addr, WS, ME);
    assert_eq!(status, 200, "{list}");
    let channels = list.as_array().expect("channels is an array");
    assert_eq!(channels.len(), 1, "{list}");
    assert_eq!(channels[0]["channel_id"], CH);
    assert_eq!(channels[0]["name"], "合成チャンネル");
    assert_eq!(channels[0]["workspace_id"], WS);

    // 情報: メンバーと種別まで取れる。
    let (status, info) = get_channel(addr, CH, ME);
    assert_eq!(status, 200, "{info}");
    assert_eq!(info["channel_id"], CH);
    assert_eq!(info["name"], "合成チャンネル");
    let members = info["members"].as_array().expect("members is an array");
    assert_eq!(members.len(), 3, "{info}");
    assert_eq!(members[0]["member_id"], ME);
    assert_eq!(members[0]["member_kind"], "human");
    assert_eq!(members[1]["member_id"], OTHER);
    assert_eq!(members[1]["member_kind"], "human");
    assert_eq!(members[2]["member_kind"], "bot");

    // 未知のチャンネルは 404、未知の workspace の一覧は空。
    let (status, _) = get_channel(addr, "ch-absent", ME);
    assert_eq!(status, 404);
    let (status, list) = get_channels(addr, "ws-absent", ME);
    assert_eq!(status, 200, "{list}");
    assert_eq!(list.as_array().expect("array").len(), 0, "{list}");
}

// 受け入れ条件2: メッセージを投稿すると seq 付きで保存され、取得に現れる。
#[test]
fn posted_message_is_stored_with_seq_and_listed() {
    let (addr, _store) = spawn_server();

    let (status, resp) = post_message(
        addr,
        CH,
        ME,
        "human",
        &message_body("cm-post-1", "依頼: 納期延長の返信案を作って"),
    );
    assert_eq!(status, 200, "{resp}");
    let posted: Value = serde_json::from_str(&resp).expect("posted json");
    assert_eq!(posted["seq"], 1);
    assert_eq!(posted["channel_id"], CH);
    assert_eq!(posted["workspace_id"], WS);
    assert_eq!(posted["author_id"], ME);
    assert_eq!(posted["member_kind"], "human");
    assert_eq!(posted["body"], "依頼: 納期延長の返信案を作って");
    assert_eq!(posted["client_msg_id"], "cm-post-1");
    assert!(
        posted["message_id"]
            .as_str()
            .expect("id")
            .starts_with("msg-")
    );

    // 2 件目は runner（bot）から。seq はチャンネル内で進む。
    let (status, resp) = post_message(
        addr,
        CH,
        BOT,
        "bot",
        &message_body("cm-post-2", "案Aと案Bを用意しました"),
    );
    assert_eq!(status, 200, "{resp}");
    let posted: Value = serde_json::from_str(&resp).expect("posted json");
    assert_eq!(posted["seq"], 2);
    assert_eq!(posted["member_kind"], "bot");

    // 取得に 2 件が seq 順で現れる。
    let (status, list) = get_messages(addr, CH, "");
    assert_eq!(status, 200, "{list}");
    assert_eq!(seqs(&list), [1, 2], "{list}");
    assert_eq!(list[0]["body"], "依頼: 納期延長の返信案を作って");
    assert_eq!(list[1]["author_id"], BOT);
}

// 受け入れ条件3: after_seq で差分だけが取得できる（ポーリング用）。before_seq と limit でも絞れる。
#[test]
fn seq_range_and_limit_narrow_the_messages() {
    let (addr, _store) = spawn_server();
    for i in 1..=3 {
        let (status, resp) = post_message(
            addr,
            CH,
            ME,
            "human",
            &message_body(&format!("cm-diff-{i}"), &format!("発言 {i}")),
        );
        assert_eq!(status, 200, "{resp}");
    }

    // 全部 → 差分 → 最後尾。
    let (status, all) = get_messages(addr, CH, "");
    assert_eq!(status, 200);
    assert_eq!(seqs(&all), [1, 2, 3]);

    let (status, diff) = get_messages(addr, CH, "after_seq=1");
    assert_eq!(status, 200, "{diff}");
    assert_eq!(seqs(&diff), [2, 3], "{diff}");

    let (status, tail) = get_messages(addr, CH, "after_seq=3");
    assert_eq!(status, 200, "{tail}");
    assert_eq!(seqs(&tail), Vec::<u64>::new(), "{tail}");

    for (query, expected) in [
        ("before_seq=3", vec![1, 2]),
        ("after_seq=1&before_seq=3", vec![2]),
        ("after_seq=1&limit=1", vec![2]),
    ] {
        let (status, body) = get_messages(addr, CH, query);
        assert_eq!(status, 200, "{body}");
        assert_eq!(seqs(&body), expected, "{query}: {body}");
    }
}

// 投稿は冪等: 同じ client_msg_id・同じ内容の再送は同じメッセージで
// 二重に記録されない。内容が違う再投稿は 409（04 §2）。
#[test]
fn repost_is_idempotent_and_conflicting_repost_is_409() {
    let (addr, _store) = spawn_server();
    let body = message_body("cm-idem-1", "冪等の合成データ");
    let (status, first) = post_message(addr, CH, ME, "human", &body);
    assert_eq!(status, 200, "{first}");
    let (status, second) = post_message(addr, CH, ME, "human", &body);
    assert_eq!(status, 200, "{second}");
    let a: Value = serde_json::from_str(&first).expect("first json");
    let b: Value = serde_json::from_str(&second).expect("second json");
    assert_eq!(
        a["message_id"], b["message_id"],
        "再送は同じメッセージを返す"
    );

    // 同じ client_msg_id で内容が違う再投稿は 409。
    let (status, resp) = post_message(
        addr,
        CH,
        ME,
        "human",
        &message_body("cm-idem-1", "内容が違う再投稿"),
    );
    assert_eq!(status, 409, "{resp}");

    // 記録は 1 件のまま。
    let (status, list) = get_messages(addr, CH, "");
    assert_eq!(status, 200);
    assert_eq!(seqs(&list), [1], "{list}");
}

/// PostgreSQL に保存できない NUL を含む投稿は、どの項目にあっても 400 で断り、保存しない。
#[test]
fn post_with_nul_is_rejected_and_not_stored() {
    let (addr, _store) = spawn_server();
    let (_, before) = get_messages(addr, CH, "");
    for (field, request) in [
        ("body", json!({"client_msg_id": "cm-1", "body": "前\0後"})),
        (
            "client_msg_id",
            json!({"client_msg_id": "cm\0-2", "body": "本文"}),
        ),
        (
            "thread_root",
            json!({"client_msg_id": "cm-3", "body": "本文", "thread_root": "msg\0-1"}),
        ),
    ] {
        let (status, _) = post_message(addr, CH, ME, "human", &request.to_string());
        assert_eq!(status, 400, "{field}");
        assert_eq!(get_messages(addr, CH, "").1, before, "{field}");
    }
}

// 経路・入力の検査: 未知チャンネルへの投稿は 404、GET 系は actor が必須、
// 数値でない after_seq は 400、許さないメソッドは 405。
#[test]
fn route_and_input_validation() {
    let (addr, _store) = spawn_server();

    // 未知チャンネルへの投稿は 404 で保存しない。
    let (status, _) = post_message(
        addr,
        "ch-absent",
        ME,
        "human",
        &message_body("cm-x-1", "宛先のない投稿"),
    );
    assert_eq!(status, 404);
    // 未知チャンネルの取得も 404。
    let (status, _) = get_messages(addr, "ch-absent", "");
    assert_eq!(status, 404);

    // 投稿者ヘッダーが欠けた投稿は 400。
    let (status, _) = http(
        addr,
        "POST",
        &channel_messages_path(&ChannelId::from(CH)),
        &[],
        message_body("cm-x-2", "ヘッダー無し").as_bytes(),
    );
    assert_eq!(status, 400);
    let (status, _) = post_message(
        addr,
        CH,
        ME,
        "ai", // 旧・デモの値は受理しない
        &message_body("cm-x-3", "kind が不正"),
    );
    assert_eq!(status, 400);
    // client_msg_id の無い本文は 400（契約では必須）。
    let (status, _) = post_message(
        addr,
        CH,
        ME,
        "human",
        &json!({"body": "id 無し"}).to_string(),
    );
    assert_eq!(status, 400);

    // GET 系は actor が必須（空も 400）。
    for path in [
        channels_path(&WorkspaceId::from(WS)),
        channel_messages_path(&ChannelId::from(CH)),
    ] {
        let (status, _) = http(addr, "GET", &path, &[], b"");
        assert_eq!(status, 400, "{path}");
    }

    // after_seq が数値でなければ 400。
    let (status, _) = get_messages(addr, CH, "after_seq=abc");
    assert_eq!(status, 400);

    // メソッドの検査: 一覧への POST・情報への POST・チャンネル経路への PUT は 405。
    for (method, path) in [
        ("POST", channels_path(&WorkspaceId::from(WS))),
        ("POST", channel_path(&ChannelId::from(CH))),
        ("PUT", channel_messages_path(&ChannelId::from(CH))),
    ] {
        let (status, body) = http(addr, method, &path, &[], b"{}");
        assert_eq!(status, 405, "{method} {path}");
        assert!(
            body.contains("method_not_allowed"),
            "{method} {path}: {body}"
        );
    }
}

// ---- reply-guard（#453） ----

const SECRET: &str = "PELWAY-CANARY-BODY-7Q2M9X-1234567890";

fn assert_secret_post_blocked(addr: SocketAddr, body: &str, client_msg_id: &str) {
    let (status, resp) = post_message(addr, CH, BOT, "bot", &message_body(client_msg_id, body));
    assert_eq!(status, 422, "{resp}");
    let json: Value = serde_json::from_str(&resp).expect("rejection json");
    assert_eq!(json["code"], "reply_guard_blocked");
    assert_eq!(json["message"], REPLY_GUARD_AI_REJECTION);
    for forbidden in [SECRET, "credential_shape", "match_at"] {
        assert!(!resp.contains(forbidden), "AI への応答に詳細が入った");
    }
    let (status, list) = get_messages(addr, CH, "");
    assert_eq!(status, 200, "{list}");
    assert!(seqs(&list).is_empty(), "止めた発言は一覧に出ない: {list}");
}

#[test]
fn external_agent_and_tool_posts_are_rejected_like_bot_posts() {
    let (addr, _store) = spawn_server();
    let body = format!("確認用の値: Bearer {SECRET}");
    for (kind, id) in [
        ("external_agent", "cm-external-agent-guarded"),
        ("external_tool", "cm-external-tool-guarded"),
    ] {
        let (status, resp) = post_message(addr, CH, BOT, kind, &message_body(id, &body));
        assert_eq!(status, 422, "{kind} の発言も止める: {resp}");
        assert!(resp.contains("reply_guard_blocked"), "{resp}");
    }
}

#[test]
fn bot_secret_posts_are_rejected_generically_and_not_listed() {
    let (addr, store) = spawn_server();
    let fenced = format!("```text\n鍵: Bearer {SECRET}\n```");
    for (body, id) in [
        (format!("確認用の値: Bearer {SECRET}"), "cm-secret-inline"),
        (fenced, "cm-secret-fenced"),
    ] {
        assert_secret_post_blocked(addr, &body, id);
    }
    let store = store.lock().unwrap();
    let entries = store.reply_guard_audit_entries();
    assert_eq!(entries.len(), 2);
    assert!(
        entries
            .iter()
            .all(|e| e.body_hash.starts_with("hmac-sha256:"))
    );
    assert_ne!(
        entries[0].body_hash,
        "hmac-sha256:8d7a5f02a8a08767b8ca4ed6200bba72e34c2d5c88a8069ddf87ffbbf17571ef",
        "起動時の鍵に差し替わっていない"
    );
}

#[test]
fn only_human_channel_admin_can_relax_code_paste() {
    let (addr, _store) = spawn_server();
    let (status, resp) = post_guard_settings(addr, "ch-absent", ME, "human");
    assert_eq!(status, 404, "無いチャンネルは 404: {resp}");
    for body in [
        br#"{"relax_code_paste":"yes"}"#.as_slice(),
        br#"{"relax_code_paste":true,"unexpected":true}"#.as_slice(),
    ] {
        let (status, resp) = http(
            addr,
            "POST",
            &channel_reply_guard_settings_path(&ChannelId::from(CH)),
            &[
                ("x-pelway-member-id", ME),
                ("x-pelway-member-kind", "human"),
            ],
            body,
        );
        assert_eq!(status, 400, "設定 JSON の型と未知のキーは拒否する: {resp}");
    }
    let paste = (0..30)
        .map(|i| format!("let value{i} = compute({i});"))
        .collect::<Vec<_>>()
        .join("\n");
    let (status, resp) = post_message(
        addr,
        CH,
        BOT,
        "bot",
        &message_body("cm-strict-paste-before", &paste),
    );
    assert_eq!(status, 422, "緩和前の大量貼り付けは止まる: {resp}");
    for (member, kind, label) in [
        (BOT, "bot", "Bot"),
        (BOT, "human", "人間を名乗る Bot"),
        (OTHER, "human", "管理者でない人間"),
        (ME, "bot", "管理者でも種別が食い違う名義"),
    ] {
        let (status, resp) = post_guard_settings(addr, CH, member, kind);
        assert_eq!(status, 403, "{label}には緩和させない: {resp}");
    }
    let (status, resp) = post_message(
        addr,
        CH,
        BOT,
        "bot",
        &message_body("cm-strict-paste-after-forbidden", &paste),
    );
    assert_eq!(status, 422, "権限の無い変更では設定が変わらない: {resp}");
    let (status, resp) = post_guard_settings(addr, CH, ME, "human");
    assert_eq!(status, 200, "チャンネルの管理者は緩和できる: {resp}");
    assert!(resp.contains("\"relax_code_paste\":true"));

    let (status, resp) = post_message(
        addr,
        CH,
        BOT,
        "bot",
        &message_body("cm-relaxed-paste", &paste),
    );
    assert_eq!(status, 200, "緩和後は大量貼り付けの観点だけ通る: {resp}");
}

#[test]
fn channel_admin_can_read_current_relaxation_and_last_actor() {
    let (addr, _store) = spawn_server();
    let read = |channel: &str, member: &str, kind: &str| {
        http(
            addr,
            "GET",
            &channel_reply_guard_settings_path(&ChannelId::from(channel)),
            &[
                ("x-pelway-member-id", member),
                ("x-pelway-member-kind", kind),
            ],
            b"",
        )
    };
    let assert_state = |relaxed: bool, actor: Option<&str>| {
        let (status, resp) = read(CH, ME, "human");
        assert_eq!(status, 200, "{resp}");
        let state: Value = serde_json::from_str(&resp).expect("state json");
        let expected = json!({"relax_code_paste": relaxed, "last_changed_by": actor});
        assert_eq!(state, expected);
    };
    assert_state(false, None);
    assert_eq!(post_guard_settings(addr, CH, ME, "human").0, 200);
    assert_state(true, Some(ME));
    for (member, kind) in [(OTHER, "human"), (BOT, "bot"), (ME, "bot")] {
        let (status, resp) = read(CH, member, kind);
        assert_eq!(status, 403, "管理者でない操作者は読めない: {resp}");
    }
    assert_eq!(read("ch-absent", ME, "human").0, 404);
}

// ---- 参加していない人の読み書き（#1935） ----

const OPEN: &str = "ch-synthetic-open";
const CLOSED: &str = "ch-synthetic-closed";
/// 会社のメンバーだが、`CH`・`OPEN`・`CLOSED` には参加していない人と AI Bot。
const OUTSIDER: &str = "m-outsider";
const OUTSIDE_BOT: &str = "m-outside-bot";

/// [`spawn_server`] に、公開と非公開のチャンネルと、参加していない 2 人の居場所を足す。
fn spawn_with_open_and_closed() -> (SocketAddr, SharedDataStore) {
    let (addr, store) = spawn_server();
    for (id, visibility, members) in [
        (
            OPEN,
            ChannelVisibility::Public,
            [(ME, MemberKind::Human), (BOT, MemberKind::Bot)],
        ),
        (
            CLOSED,
            ChannelVisibility::Private,
            [(ME, MemberKind::Human), (BOT, MemberKind::Bot)],
        ),
        (
            "ch-synthetic-elsewhere",
            ChannelVisibility::Private,
            [
                (OUTSIDER, MemberKind::Human),
                (OUTSIDE_BOT, MemberKind::Bot),
            ],
        ),
    ] {
        let members = members.map(|(id, member_kind)| ChannelMember {
            member_id: MemberId::from(id),
            display_name: id.to_owned(),
            member_kind,
        });
        let channel = Channel {
            workspace_id: WorkspaceId::from(WS),
            channel_id: ChannelId::from(id),
            name: format!("{id} の名前"),
            visibility,
            description: format!("{id} の説明"),
            members: members.to_vec(),
        };
        store
            .lock()
            .unwrap()
            .add_channel(channel)
            .expect("保存できる");
    }
    (addr, store)
}

fn listed(addr: SocketAddr, actor: &str) -> Vec<(String, String)> {
    let (status, list) = get_channels(addr, WS, actor);
    assert_eq!(status, 200, "{list}");
    let text = |value: &Value| value.as_str().expect("string").to_owned();
    let entries = list.as_array().expect("array").iter();
    entries
        .map(|c| (text(&c["channel_id"]), text(&c["membership"])))
        .collect()
}

fn pairs<const N: usize>(expected: [(&str, &str); N]) -> Vec<(String, String)> {
    expected
        .map(|(id, m)| (id.to_owned(), m.to_owned()))
        .to_vec()
}

#[test]
fn list_includes_joined_channels() {
    let (addr, _store) = spawn_with_open_and_closed();
    let joined = pairs([(CH, "joined"), (OPEN, "joined"), (CLOSED, "joined")]);
    assert_eq!(listed(addr, ME), joined);
    let (_, info) = get_channel(addr, CLOSED, ME);
    assert_eq!(info["visibility"], "private");
    assert_eq!(info["description"], format!("{CLOSED} の説明"));
    assert_eq!(info["members"].as_array().map(Vec::len), Some(2), "{info}");
}

#[test]
fn private_channel_is_hidden_from_non_member() {
    let (addr, _store) = spawn_with_open_and_closed();
    let elsewhere = ("ch-synthetic-elsewhere", "joined");
    assert_eq!(
        listed(addr, OUTSIDER),
        pairs([(OPEN, "not_joined"), elsewhere])
    );
    let absent = get_channel(addr, "ch-absent", OUTSIDER);
    assert_eq!(absent.0, 404);
    assert_eq!(get_channel(addr, CLOSED, OUTSIDER), absent);
}

#[test]
fn public_channel_shows_only_summary_to_non_member() {
    let (addr, _store) = spawn_with_open_and_closed();
    let summary = json!({
        "membership": "not_joined",
        "workspace_id": WS,
        "channel_id": OPEN,
        "name": format!("{OPEN} の名前"),
        "description": format!("{OPEN} の説明"),
        "member_count": 2,
    });
    let (_, list) = get_channels(addr, WS, OUTSIDER);
    assert_eq!(list[0], summary);
    assert_eq!(get_channel(addr, OPEN, OUTSIDER), (200, summary));
    // 会社のどのチャンネルにもいない人には、公開チャンネルも見せない。
    assert_eq!(listed(addr, "m-stranger"), []);
    assert_eq!(get_channel(addr, OPEN, "m-stranger").0, 404);
}

#[test]
fn messages_require_membership() {
    let (addr, _store) = spawn_with_open_and_closed();
    for channel in [OPEN, CLOSED] {
        let body = message_body(&format!("cm-{channel}"), "中の話");
        let sent = post_message(addr, channel, ME, "human", &body);
        assert_eq!(sent.0, 200, "{}", sent.1);
        let path = channel_messages_path(&ChannelId::from(channel));
        assert_eq!(get(addr, &path, ME).1[0]["body"], "中の話");
        let refused = get(addr, &path, OUTSIDER);
        assert_eq!(refused, (404, json!({"code": "not_found"})), "{channel}");
    }
}

#[test]
fn post_requires_membership() {
    let (addr, store) = spawn_with_open_and_closed();
    for channel in [OPEN, CLOSED] {
        let body = message_body("cm-outsider", "外からの投稿");
        let (status, resp) = post_message(addr, channel, OUTSIDER, "human", &body);
        assert_eq!(status, 404, "{channel}: {resp}");
        let store = store.lock().unwrap();
        assert_eq!(store.channel_messages(&ChannelId::from(channel)).len(), 0);
    }
}

/// チャンネルを指定する経路。[`every_channel_route_checks_membership`] が、契約にある経路が
/// 全部ここにあることも確かめる。
const CHANNEL_ROUTES: [(&str, &str); 9] = [
    ("GET", CHANNEL_PATH),
    ("GET", CHANNEL_MESSAGES_PATH),
    ("POST", CHANNEL_MESSAGES_PATH),
    ("GET", CHANNEL_ATTACHMENT_PATH),
    ("GET", CHANNEL_REPLY_GUARD_SETTINGS_PATH),
    ("POST", CHANNEL_REPLY_GUARD_SETTINGS_PATH),
    ("GET", CHANNEL_APPROVALS_PATH),
    ("GET", CHANNEL_BOT_STATUS_PATH),
    // チャンネルは本文で指定する。
    ("POST", DECISIONS_PATH),
];

fn request_as(
    addr: SocketAddr,
    (method, template): (&str, &str),
    channel: &str,
    (member, kind): (&str, &str),
) -> (u16, String) {
    let path = template
        .replace("{channel_id}", channel)
        .replace("{workspace_id}", WS)
        .replace("{attachment_id}", "att-1");
    let body = match (method, template) {
        ("GET", _) => String::new(),
        (_, CHANNEL_MESSAGES_PATH) => message_body("cm-route", "経路の確認"),
        (_, DECISIONS_PATH) => json!({
            "channel_id": channel,
            "request_message_id": "msg-route",
            "requester": member,
            "decider": ME,
            "question": "経路の確認",
            "options": [{"option_id": "a", "body": "案A"}, {"option_id": "b", "body": "案B"}],
        })
        .to_string(),
        _ => r#"{"relax_code_paste":true}"#.to_owned(),
    };
    let headers = [
        ("x-pelway-member-id", member),
        ("x-pelway-member-kind", kind),
    ];
    let path = format!("{path}?actor={member}");
    http(addr, method, &path, &headers, body.as_bytes())
}

fn assert_routes_refuse(addr: SocketAddr, member: (&str, &str)) {
    for route in CHANNEL_ROUTES {
        let absent = request_as(addr, route, "ch-absent", member);
        assert_eq!(absent.0, 404, "{route:?}");
        let closed = request_as(addr, route, CLOSED, member);
        assert_eq!(closed, absent, "{route:?}: 無いチャンネルと区別できない");
        if route != ("GET", CHANNEL_PATH) {
            assert_eq!(request_as(addr, route, OPEN, member), absent, "{route:?}");
        }
    }
}

#[test]
fn every_channel_route_checks_membership() {
    let (addr, _store) = spawn_with_open_and_closed();
    assert_routes_refuse(addr, (OUTSIDER, "human"));
    let decisions = decisions_path(&WorkspaceId::from(WS));
    assert_eq!(
        get(addr, &decisions, ME),
        (200, json!([])),
        "断った判断待ちは残らない"
    );
    for route in CHANNEL_ROUTES {
        // 添付の保存層が無いので、添付だけは参加者にも 404（tests/attachments.rs が確かめる）。
        let expected = if route.1 == CHANNEL_ATTACHMENT_PATH {
            404
        } else {
            200
        };
        let (status, body) = request_as(addr, route, CLOSED, (ME, "human"));
        assert_eq!(status, expected, "{route:?}: {body}");
    }

    let contract = concat!(env!("CARGO_MANIFEST_DIR"), "/../pelway-contract/src");
    let mut declared = 0;
    for entry in std::fs::read_dir(contract).expect("契約の src") {
        let path = entry.expect("entry").path();
        if path.extension().is_none_or(|ext| ext != "rs") {
            continue;
        }
        let source = std::fs::read_to_string(&path).expect("read");
        for literal in source
            .split('"')
            .filter(|s| s.starts_with("/v1/channels/{channel_id}"))
        {
            declared += 1;
            let covered = CHANNEL_ROUTES.iter().any(|(_, route)| *route == literal);
            assert!(covered, "{literal} を CHANNEL_ROUTES に足す");
        }
    }
    assert!(declared >= 6, "契約の経路を読めていない");
}

#[test]
fn bot_follows_same_read_check() {
    let (addr, _store) = spawn_with_open_and_closed();
    assert_routes_refuse(addr, (OUTSIDE_BOT, "bot"));
    let elsewhere = ("ch-synthetic-elsewhere", "joined");
    assert_eq!(
        listed(addr, OUTSIDE_BOT),
        pairs([(OPEN, "not_joined"), elsewhere])
    );
    assert_eq!(listed(addr, BOT), listed(addr, ME));
    let path = channel_messages_path(&ChannelId::from(CLOSED));
    assert_eq!(get(addr, &path, BOT).0, 200);
}

/// ブラウザや curl の素の GET は `Content-Length` を付けない。
#[test]
fn get_without_content_length_is_accepted() {
    let (addr, _store) = spawn_server();
    let path = channel_messages_path(&ChannelId::from(CH));
    let mut stream = TcpStream::connect(addr).expect("connect");
    write!(
        stream,
        "GET {path}?actor={ME} HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n"
    )
    .expect("write");
    let mut resp = String::new();
    stream.read_to_string(&mut resp).expect("read response");
    assert!(resp.starts_with("HTTP/1.1 200"), "{resp}");
}
