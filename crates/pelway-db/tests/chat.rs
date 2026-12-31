//! #549: チャンネルと発言の保存と、会社をまたぐ読み書きの拒否。

mod common;

use common::TestDb;
use pelway_contract::ids::{ChannelId, ClientMsgId, MemberId, MessageId, WorkspaceId};
use pelway_contract::member::{ChannelMember, MemberKind};
use pelway_contract::message::{Channel, ChannelVisibility};
use pelway_contract::store::{
    AttachmentRef, ChatPersistence, PurposeId, SavedChat, StoredMessage, StoredWorkspace,
};
use pelway_db::begin_workspace_tx;
use pelway_db::chat::ChatDb;
use tokio::runtime::Runtime;

const WS_A: &str = "ws_chat_alpha";
const WS_B: &str = "ws_chat_beta";

/// 同じチャンネル ID・発言 ID・`client_msg_id` を、どの会社でも使う。
fn chat(workspace: &str) -> SavedChat {
    let workspace_id = WorkspaceId::from(workspace);
    let member = |id: &str, kind| ChannelMember {
        member_id: MemberId::from(id),
        display_name: format!("{workspace} の {id}"),
        member_kind: kind,
    };
    let message = |seq: u64, kind, thread: Option<&str>, key: Option<&str>| StoredMessage {
        message_id: MessageId(format!("msg-{seq:08}")),
        workspace_id: workspace_id.clone(),
        channel_id: ChannelId::from("ch-1"),
        seq,
        author_id: MemberId::from("m-z"),
        member_kind: kind,
        purpose_id: PurposeId::P01,
        body: format!("{workspace} の発言 {seq}\n2 行目 'quote'"),
        thread_root: thread.map(MessageId::from),
        client_msg_id: key.map(ClientMsgId::from),
        attachments: vec![],
        created_at: 1_798_182_133_457 + seq,
    };
    SavedChat {
        // チャンネルも参加者も、並び順が ID の順と違っても、そのまま戻ること。
        channels: vec![
            Channel {
                workspace_id: workspace_id.clone(),
                channel_id: ChannelId::from("ch-1"),
                name: "案件".to_owned(),
                visibility: ChannelVisibility::Public,
                description: "だれでも参加できる".to_owned(),
                members: vec![
                    member("m-z", MemberKind::Human),
                    member("m-a", MemberKind::Bot),
                ],
            },
            Channel {
                workspace_id: workspace_id.clone(),
                channel_id: ChannelId::from("ch-0"),
                name: "後から足した".to_owned(),
                visibility: ChannelVisibility::Private,
                description: String::new(),
                members: vec![],
            },
        ],
        messages: vec![
            message(1, MemberKind::Human, None, Some("cm-1")),
            message(2, MemberKind::Bot, Some("msg-00000001"), None),
        ],
        workspace: StoredWorkspace {
            workspace_id,
            created_at: 1_798_182_133_001,
        },
    }
}

/// PostgreSQL があるときだけ `test` を動かす。`ChatDb` は自分のランタイムで待つので、
/// テスト本体は非同期の外で動かす。
fn with_db(test: impl FnOnce(&Runtime, &TestDb, ChatDb)) {
    let runtime = Runtime::new().expect("ランタイムを作れる");
    let Some(db) = runtime.block_on(TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    let chat_db = ChatDb::connect(&db.url()).expect("接続できる");
    test(&runtime, &db, chat_db);
    runtime.block_on(db.dispose());
}

#[test]
fn saved_chat_is_loaded_unchanged_and_only_for_its_workspace() {
    with_db(|_, db, chat_db| {
        let (a, b) = (chat(WS_A), chat(WS_B));
        assert_eq!(chat_db.load(&a.workspace.workspace_id), Ok(None));
        chat_db.save(&a).expect("保存できる");
        assert_eq!(chat_db.load(&b.workspace.workspace_id), Ok(None));
        chat_db.save(&b).expect("保存できる");
        drop(chat_db);

        let reopened = ChatDb::connect(&db.url()).expect("接続し直せる");
        assert_eq!(reopened.load(&a.workspace.workspace_id), Ok(Some(a)));
        assert_eq!(reopened.load(&b.workspace.workspace_id), Ok(Some(b)));
    });
}

#[test]
fn channel_visibility_survives_reload() {
    with_db(|_, db, chat_db| {
        let chat = chat(WS_A);
        chat_db.save(&chat).expect("保存できる");
        drop(chat_db);
        let reopened = ChatDb::connect(&db.url()).expect("接続し直せる");
        let loaded = reopened.load(&chat.workspace.workspace_id);
        let channels = loaded.expect("読める").expect("会社がある").channels;
        let kept: Vec<_> = channels
            .iter()
            .map(|c| (c.visibility, c.description.as_str()))
            .collect();
        let expected = [
            (ChannelVisibility::Public, "だれでも参加できる"),
            (ChannelVisibility::Private, ""),
        ];
        assert_eq!(kept, expected);
    });
}

#[test]
fn messages_with_attachments_are_refused() {
    with_db(|_, _, chat_db| {
        let mut chat = chat(WS_A);
        chat.messages[1].attachments = vec![AttachmentRef {
            attachment_id: "att-1".into(),
            name: "a.txt".to_owned(),
            mime: "text/plain".to_owned(),
            size: 1,
            content_hash: "sha256:00".to_owned(),
        }];
        chat_db.save(&chat).expect_err("添付の行を書けない");
        assert_eq!(chat_db.load(&chat.workspace.workspace_id), Ok(None));
    });
}

#[test]
fn save_is_all_or_nothing_and_rejects_duplicate_client_msg_id() {
    with_db(|_, _, chat_db| {
        let saved = chat(WS_A);
        chat_db.save(&saved).expect("保存できる");
        let [first, second] = saved.messages.as_slice() else {
            panic!("発言は 2 件");
        };
        let fresh = StoredMessage {
            message_id: MessageId::from("msg-00000003"),
            seq: 3,
            ..second.clone()
        };
        let duplicate = StoredMessage {
            message_id: MessageId::from("msg-00000004"),
            seq: 4,
            ..first.clone()
        };
        let err = chat_db
            .save(&SavedChat {
                workspace: saved.workspace.clone(),
                channels: vec![],
                messages: vec![fresh, duplicate],
            })
            .expect_err("同じ client_msg_id は拒否される");
        assert!(
            err.to_string().contains("messages_client_msg_id_key"),
            "{err}"
        );
        assert!(!err.to_string().contains("cm-1"), "値を出さない: {err}");
        assert_eq!(
            chat_db.load(&saved.workspace.workspace_id),
            Ok(Some(saved)),
            "1 件目だけが残ることはない"
        );
    });
}

/// 絞り込みを書かない SQL でも、別の会社の行は読めず、書けない。
#[test]
fn rls_blocks_other_workspaces_rows() {
    with_db(|runtime, db, chat_db| {
        chat_db.save(&chat(WS_A)).expect("保存できる");
        runtime.block_on(async {
            for table in ["channels", "channel_members", "messages"] {
                let count = format!("SELECT count(*) FROM {table}");
                let count = || sqlx::query_scalar::<_, i64>(sqlx::AssertSqlSafe(count.as_str()));
                let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(WS_B))
                    .await
                    .expect("トランザクションを開ける");
                assert_eq!(count().fetch_one(&mut *tx).await.unwrap(), 0, "{table}");
                drop(tx);
                let err = count()
                    .fetch_one(&db.app)
                    .await
                    .expect_err("workspace を設定しないと読めない");
                assert!(
                    err.to_string().contains("app.workspace_id"),
                    "{table}: {err}"
                );
                assert!(count().fetch_one(&db.owner).await.unwrap() > 0, "{table}");
            }
            for insert in [
                "INSERT INTO channel_members VALUES ($1, 'ch-1', 'm-x', 9, 'x', 'human')",
                "INSERT INTO messages (workspace_id, channel_id, id, seq, author, body) \
                 VALUES ($1, 'ch-1', 'msg-x', 9, 'm-x', 'x')",
            ] {
                let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(WS_B))
                    .await
                    .expect("トランザクションを開ける");
                let err = sqlx::query(insert)
                    .bind(WS_A)
                    .execute(&mut *tx)
                    .await
                    .expect_err("別の会社へは書けない");
                assert!(err.to_string().contains("row-level security"), "{err}");
            }
        });
    });
}
