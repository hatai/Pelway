//! #1696: 発言の添付の行の保存。`DataStore`・`AttachmentVault`・`ChatDb` をつないで確かめる。

mod common;

use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use common::TestDb;
use pelway_at_rest::publish::{AttachmentRow, InspectResult, OriginKind};
use pelway_at_rest::vault::{AttachmentVault, StagedUpload};
use pelway_contract::ids::{AttachmentId, ClientMsgId, WorkspaceId};
use pelway_contract::member::MemberKind;
use pelway_contract::message::{Channel, ChannelVisibility};
use pelway_contract::store::{
    AttachmentStorage, ChatPersistence, DataStore, NewAttachment, NewMessage, PersistError,
    PurposeId, SavedChat, StoreError, StoredMessage, StoredWorkspace,
};
use pelway_db::chat::ChatDb;
use tokio::runtime::Runtime;

const WS_A: &str = "ws_files_alpha";
const WS_B: &str = "ws_files_beta";

struct Volume(PathBuf);

impl Drop for Volume {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

/// PostgreSQL があるときだけ `test` を動かす。`ChatDb` は自分のランタイムで待つので、
/// テスト本体は非同期の外で動かす。
fn with_db(label: &str, test: impl FnOnce(&Runtime, &TestDb, &Path)) {
    let runtime = Runtime::new().expect("ランタイムを作れる");
    let Some(db) = runtime.block_on(TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    let root = std::env::temp_dir().join(format!("pelway-db-{label}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(&root).expect("temp root");
    let volume = Volume(root);
    test(&runtime, &db, &volume.0);
    runtime.block_on(db.dispose());
}

/// 起動した直後のサーバーと同じ、保存先と保存層の付いた保存部。
struct Opened {
    vault: Arc<AttachmentVault>,
    store: DataStore,
}

fn open_vault(volume: &Path) -> Arc<AttachmentVault> {
    Arc::new(AttachmentVault::open(volume, &["text/plain"]).expect("vault"))
}

fn open(db: &TestDb, volume: &Path) -> Opened {
    open_with(db, volume, |chat_db| Box::new(chat_db))
}

fn open_with(
    db: &TestDb,
    volume: &Path,
    wrap: impl FnOnce(ChatDb) -> Box<dyn ChatPersistence>,
) -> Opened {
    let vault = open_vault(volume);
    let chat_db = ChatDb::connect(&db.url()).expect("接続できる");
    let mut store = DataStore::new();
    store.ensure_workspace(&WS_A.into(), 1);
    let chat_db = wrap(chat_db.with_attachments(vault.clone()));
    store.attach_persistence(chat_db).expect("attach");
    store.attach_attachment_storage(vault.clone());
    if store.channels(&WS_A.into()).is_empty() {
        store.add_channel(channel(WS_A)).expect("channel");
    }
    Opened { vault, store }
}

fn channel(workspace: &str) -> Channel {
    Channel {
        workspace_id: workspace.into(),
        channel_id: "ch-1".into(),
        name: "案件".to_owned(),
        visibility: ChannelVisibility::Private,
        description: String::new(),
        members: vec![],
    }
}

impl Opened {
    fn stage(&self, bytes: &str) -> StagedUpload {
        let len = Some(bytes.len() as u64);
        let staged = self.vault.stage(&WS_A.into(), len, bytes.as_bytes());
        staged.expect("stage")
    }

    /// `files`（表示名と中身）を付けて投稿する。
    fn post(&mut self, key: &str, files: &[(&str, &str)]) -> Result<StoredMessage, StoreError> {
        let staged: Vec<_> = files.iter().map(|(_, bytes)| self.stage(bytes)).collect();
        let named = files.iter().zip(&staged);
        let attachments = named.map(|((name, _), staged)| attachment(name, staged, None));
        let input = message(MemberKind::Human, key, attachments.collect());
        self.store.post_message(input, 1_798_182_133_457)
    }

    fn listed(&self) -> Vec<StoredMessage> {
        let messages = self.store.channel_messages(&"ch-1".into());
        messages.into_iter().cloned().collect()
    }

    fn read(&self, id: &AttachmentId) -> String {
        let bytes = self.vault.read(&WS_A.into(), id).expect("read");
        String::from_utf8(bytes).expect("UTF-8")
    }
}

fn message(kind: MemberKind, key: &str, attachments: Vec<NewAttachment>) -> NewMessage {
    NewMessage {
        workspace_id: WS_A.into(),
        channel_id: "ch-1".into(),
        author_id: "m-1".into(),
        member_kind: kind,
        purpose_id: PurposeId::P01,
        body: "添付します".to_owned(),
        thread_root: None,
        client_msg_id: Some(ClientMsgId::from(key)),
        attachments,
    }
}

fn attachment(name: &str, staged: &StagedUpload, origin: Option<&AttachmentId>) -> NewAttachment {
    NewAttachment {
        name: name.to_owned(),
        staged: staged.id().clone(),
        origin_ref: origin.cloned(),
    }
}

/// 行の全項目。`AttachmentRow` はログに出ないよう `Debug` を持たないので、比べる形に直す。
fn columns(row: Option<AttachmentRow>) -> String {
    let row = row.expect("行がある");
    format!(
        "{:?}",
        (
            (
                row.attachment_id,
                row.workspace_id,
                row.message_id,
                row.name
            ),
            (row.content_hash, row.storage_key, row.mime, row.size),
            (row.encryption, row.origin_kind, row.origin_ref),
            (row.inspect_result, row.created_at),
        )
    )
}

async fn count(db: &TestDb, table: &str) -> i64 {
    let sql = format!("SELECT count(*) FROM {table}");
    let sql = sqlx::AssertSqlSafe(sql.as_str());
    let count = sqlx::query_scalar(sql).fetch_one(&db.owner).await;
    count.expect("数えられる")
}

#[test]
fn attachments_survive_reopening() {
    // 添付の ID は乱数なので、ID の順に戻すと、この並びにはまずならない。
    let files = ["h", "b", "g", "a", "f", "c", "e", "d"];
    let files = files.map(|name| (name, format!("{name} の中身\n")));
    let files = files
        .each_ref()
        .map(|(name, bytes)| (*name, bytes.as_str()));
    with_db("reopen", |_, db, volume| {
        let mut before = open(db, volume);
        let posted = before.post("cm-1", &files).expect("投稿できる");
        let origin = &posted.attachments[0].attachment_id;
        let staged = before.stage(files[0].1);
        let forward = vec![attachment("転送", &staged, Some(origin))];
        let forward = message(MemberKind::Bot, "cm-2", forward);
        before.store.post_message(forward, 2).expect("転送できる");
        drop(staged);
        let saved = before.listed();
        let refs = || saved.iter().flat_map(|m| &m.attachments);
        let rows = |vault: &AttachmentVault| -> Vec<_> {
            let row = |id| columns(vault.row(&WS_A.into(), id));
            refs().map(|saved| row(&saved.attachment_id)).collect()
        };
        let rows_before = rows(&before.vault);
        drop(before);

        let mut after = open(db, volume);
        assert_eq!(after.listed(), saved);
        assert_eq!(rows(&after.vault), rows_before);
        for (saved, (name, bytes)) in saved[0].attachments.iter().zip(files) {
            assert_eq!(saved.name, name);
            assert_eq!(after.read(&saved.attachment_id), bytes);
        }
        let row = after.vault.row(&WS_A.into(), origin).expect("行がある");
        assert!(row.origin_kind == OriginKind::HumanUpload);
        assert_eq!(after.post("cm-1", &files), Ok(posted), "再送は冪等");
        assert_eq!(after.listed(), saved);

        // 保存層を付けていなくても、読んだ発言から添付が黙って消えることはない。
        let bare = ChatDb::connect(&db.url()).expect("接続できる");
        let loaded = bare.load(&WS_A.into()).expect("読める").expect("ある");
        assert_eq!(loaded.messages, saved);
    });
}

#[test]
fn message_and_attachment_rows_are_saved_together() {
    with_db("atomic", |runtime, db, volume| {
        let mut opened = open(db, volume);
        let rows = || {
            let counts = async { [count(db, "messages").await, count(db, ROWS).await] };
            runtime.block_on(counts)
        };
        const ROWS: &str = "message_attachments";
        let alter = |sql: &'static str| {
            let done = runtime.block_on(sqlx::query(sql).execute(&db.owner));
            done.expect("制約を変えられる");
        };
        let files = [("a.txt", "1 件目"), ("refused.txt", "2 件目")];

        alter("ALTER TABLE message_attachments ADD CONSTRAINT fault CHECK (name <> 'refused.txt')");
        let refused = opened.post("cm-1", &files);
        assert_eq!(refused, Err(StoreError::Unavailable));
        assert_eq!(rows(), [0, 0], "2 件目の添付の行を書けない");
        alter("ALTER TABLE message_attachments DROP CONSTRAINT fault");

        alter("ALTER TABLE messages ADD CONSTRAINT fault CHECK (client_msg_id <> 'cm-1')");
        let refused = opened.post("cm-1", &files);
        assert_eq!(refused, Err(StoreError::Unavailable));
        assert_eq!(rows(), [0, 0], "発言の行を書けない");
        alter("ALTER TABLE messages DROP CONSTRAINT fault");

        let posted = opened.post("cm-1", &files).expect("送り直せる");
        assert_eq!(rows(), [1, 2]);
        assert_eq!(opened.listed(), [posted]);
    });
}

/// 印が立っているとき、確定した後に応答を失う保存先。
#[derive(Debug)]
struct LosesReply(ChatDb, Arc<AtomicBool>);

impl ChatPersistence for LosesReply {
    fn load(&self, workspace_id: &WorkspaceId) -> Result<Option<SavedChat>, PersistError> {
        self.0.load(workspace_id)
    }
    fn save(&self, chat: &SavedChat) -> Result<(), PersistError> {
        self.0.save(chat)?;
        if self.1.swap(false, Ordering::Relaxed) {
            return Err(PersistError("reply lost".to_owned()));
        }
        Ok(())
    }
}

#[test]
fn resend_after_an_unknown_commit_does_not_duplicate() {
    with_db("unknown", |runtime, db, volume| {
        let lose = Arc::new(AtomicBool::new(false));
        let mut opened = open_with(db, volume, |chat_db| {
            Box::new(LosesReply(chat_db, lose.clone()))
        });
        let files = [("a.txt", "1 件目"), ("b.txt", "2 件目")];
        lose.store(true, Ordering::Relaxed);
        let unknown = opened.post("cm-1", &files);
        assert_eq!(unknown, Err(StoreError::Unavailable));

        let posted = opened.post("cm-1", &files).expect("確定済みの発言を返す");
        assert_eq!(posted.attachments.len(), 2);
        assert_eq!(opened.listed(), std::slice::from_ref(&posted));
        assert_eq!(opened.read(&posted.attachments[1].attachment_id), "2 件目");
        runtime.block_on(async {
            assert_eq!(count(db, "messages").await, 1);
            assert_eq!(count(db, "message_attachments").await, 2);
        });
        drop(opened);
        assert_eq!(open(db, volume).listed(), [posted]);
    });
}

/// どちらの会社も、同じ ID の発言に添付を 1 件持つ。
#[test]
fn other_workspaces_attachment_rows_are_not_loaded() {
    with_db("tenant", |_, db, volume| {
        let vault = open_vault(volume);
        let connect = |vault| {
            let chat_db = ChatDb::connect(&db.url()).expect("接続できる");
            chat_db.with_attachments(vault)
        };
        let chat_db = connect(vault.clone());
        let chats = [WS_A, WS_B].map(|workspace| {
            let id = WorkspaceId::from(workspace);
            let staged = vault.stage(&id, None, workspace.as_bytes());
            let staged = staged.expect("stage");
            let mut message = StoredMessage {
                message_id: "msg-00000001".into(),
                workspace_id: id.clone(),
                channel_id: "ch-1".into(),
                seq: 1,
                author_id: "m-1".into(),
                member_kind: MemberKind::Human,
                purpose_id: PurposeId::P01,
                body: String::new(),
                thread_root: None,
                client_msg_id: None,
                attachments: vec![],
                created_at: 1,
            };
            let new = [attachment(workspace, &staged, None)];
            message.attachments = vault.publish(&message, &new).expect("publish");
            let chat = SavedChat {
                workspace: StoredWorkspace {
                    workspace_id: id,
                    created_at: 1,
                },
                channels: vec![channel(workspace)],
                messages: vec![message],
            };
            chat_db.save(&chat).expect("保存できる");
            chat
        });
        drop((chat_db, vault));

        let vault = open_vault(volume);
        let chat_db = connect(vault.clone());
        let [a, b] = chats;
        let id = |chat: &SavedChat| chat.messages[0].attachments[0].attachment_id.clone();
        assert_eq!(chat_db.load(&WS_A.into()), Ok(Some(a.clone())));
        assert!(vault.row(&WS_A.into(), &id(&a)).is_some());
        for workspace in [WS_A, WS_B] {
            assert!(vault.row(&workspace.into(), &id(&b)).is_none());
        }
        assert_eq!(chat_db.load(&WS_B.into()), Ok(Some(b)));
    });
}

/// 検査結果の値を足した版が書いた行を、その値を知らない版で読む場合（#1864）。
#[test]
fn unknown_inspect_result_does_not_block_loading() {
    const UNKNOWN: &str = "written_by_newer_server";
    with_db("inspect", |runtime, db, volume| {
        let mut before = open(db, volume);
        let files = [("a.txt", "1 件目"), ("b.txt", "2 件目")];
        let posted = before.post("cm-1", &files).expect("投稿できる");
        before.post("cm-2", &[]).expect("投稿できる");
        let saved = before.listed();
        drop(before);
        let [unknown, known] = [0, 1].map(|at| &posted.attachments[at].attachment_id);
        let update = "UPDATE message_attachments SET inspect_result = $1 WHERE attachment_id = $2";
        let update = sqlx::query(update).bind(UNKNOWN).bind(unknown.as_str());
        let updated = runtime.block_on(update.execute(&db.owner));
        assert_eq!(updated.expect("書ける").rows_affected(), 1);

        let mut after = open(db, volume);
        assert_eq!(after.store.channels(&WS_A.into()), [&channel(WS_A)]);
        assert_eq!(after.listed(), saved);
        let result = |id| {
            let row = after.vault.row(&WS_A.into(), id).expect("行がある");
            row.inspect_result
        };
        assert_ne!(result(unknown), InspectResult::NotInspected);
        assert_eq!(result(unknown).as_str(), UNKNOWN, "元の値を保つ");
        assert_eq!(result(known), InspectResult::NotInspected);

        after.post("cm-3", &[]).expect("続けて投稿できる");
        let stored = "SELECT inspect_result FROM message_attachments ORDER BY position";
        let stored = sqlx::query_scalar::<_, String>(stored).fetch_all(&db.owner);
        let stored = runtime.block_on(stored).expect("読める");
        assert_eq!(stored, [UNKNOWN, "not_inspected"]);
    });
}

/// 前の書き込みの確定が、読み直している途中で終わる場合。
#[test]
fn load_does_not_mix_states_before_and_after_a_commit() {
    with_db("snapshot", |runtime, db, volume| {
        drop(open(db, volume));
        // 発言の表をロックし、読み込みを途中で止める。
        let mut writer = runtime.block_on(db.owner.begin()).expect("begin");
        let write = sqlx::raw_sql(
            "LOCK TABLE messages IN ACCESS EXCLUSIVE MODE;
             INSERT INTO messages
                 (workspace_id, channel_id, id, seq, author, body, member_kind, purpose_id)
             VALUES ('ws_files_alpha', 'ch-1', 'msg-00000001', 1, 'm-1', '', 'human', 'P01');
             INSERT INTO message_attachments
                 (workspace_id, attachment_id, message_id, name, content_hash, storage_key, mime,
                  size, encryption, origin_kind, inspect_result)
             VALUES ('ws_files_alpha', 'att-1', 'msg-00000001', 'a.txt',
                     'sha256:' || repeat('0', 64), 'workspaces/ws_files_alpha/attachments/att-1',
                     'text/plain', 1, 'plain', 'human_upload', 'not_inspected');",
        );
        runtime
            .block_on(write.execute(&mut *writer))
            .expect("書ける");

        let chat_db = ChatDb::connect(&db.url()).expect("接続できる");
        let reader = chat_db.clone();
        let loading = std::thread::spawn(move || reader.load(&WS_A.into()));
        runtime.block_on(async {
            let waiting = "SELECT count(*) FROM pg_locks WHERE NOT granted \
                           AND relation = 'messages'::regclass";
            while sqlx::query_scalar::<_, i64>(waiting)
                .fetch_one(&db.admin)
                .await
                .expect("ロックを調べられる")
                == 0
            {
                assert!(!loading.is_finished(), "読み込みがロックを待たない");
                tokio::time::sleep(std::time::Duration::from_millis(10)).await;
            }
            writer.commit().await.expect("確定できる");
        });
        let during = loading
            .join()
            .expect("join")
            .expect("読める")
            .expect("ある");
        let after = chat_db.load(&WS_A.into()).expect("読める").expect("ある");
        assert_eq!(after.messages[0].attachments.len(), 1);
        for message in &during.messages {
            assert_eq!(message.attachments.len(), 1, "添付の無い発言に見える");
        }
    });
}
