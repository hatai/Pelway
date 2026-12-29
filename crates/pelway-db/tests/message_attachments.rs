//! #459: 添付の表 `message_attachments` の列・外部キー・値の制約。
//! 仕様は docs/technical.md「添付の保存（提案）」。会社をまたぐ読み書きは tests/rls.rs。

mod common;

use common::TestDb;
use pelway_contract::ids::WorkspaceId;
use pelway_db::begin_workspace_tx;
use sqlx::PgConnection;

const WS_A: &str = "ws_att_alpha";
const WS_B: &str = "ws_att_beta";

const FOREIGN_KEY: &str = "23503";
const UNIQUE: &str = "23505";
const CHECK: &str = "23514";

/// 両方の会社に同じ ID の発言 `msg-both` を、A だけに `msg-a` を置く。
async fn seeded() -> Option<TestDb> {
    let Some(db) = TestDb::new().await else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return None;
    };
    sqlx::raw_sql(
        "INSERT INTO workspaces (id, name) VALUES ('ws_att_alpha', 'a'), ('ws_att_beta', 'b');
         INSERT INTO channels (workspace_id, id, name)
         VALUES ('ws_att_alpha', 'ch', 'ch'), ('ws_att_beta', 'ch', 'ch');
         INSERT INTO messages (workspace_id, channel_id, id, seq, author, body)
         VALUES ('ws_att_alpha', 'ch', 'msg-both', 1, 'm', ''),
                ('ws_att_alpha', 'ch', 'msg-a', 2, 'm', ''),
                ('ws_att_beta', 'ch', 'msg-both', 1, 'm', '');",
    )
    .execute(&db.admin)
    .await
    .expect("発言の登録に失敗した");
    Some(db)
}

#[derive(Clone)]
struct Row<'a> {
    workspace: &'a str,
    id: &'a str,
    message: &'a str,
    content_hash: String,
    storage_key: String,
    size: i64,
    encryption: &'a str,
    origin_kind: &'a str,
    origin_ref: Option<&'a str>,
}

impl<'a> Row<'a> {
    fn upload(workspace: &'a str, id: &'a str, message: &'a str) -> Self {
        Self {
            workspace,
            id,
            message,
            content_hash: format!("sha256:{}", "0a".repeat(32)),
            storage_key: format!("workspaces/{workspace}/attachments/{id}"),
            size: 0,
            encryption: "plain",
            origin_kind: "human_upload",
            origin_ref: None,
        }
    }

    fn forward(workspace: &'a str, id: &'a str, message: &'a str, origin: &'a str) -> Self {
        Self {
            origin_kind: "bot_forward",
            origin_ref: Some(origin),
            ..Self::upload(workspace, id, message)
        }
    }

    async fn insert(&self, conn: &mut PgConnection) -> Result<(), sqlx::Error> {
        sqlx::query(
            "INSERT INTO message_attachments \
             (workspace_id, attachment_id, message_id, name, content_hash, storage_key, \
              mime, size, encryption, origin_kind, origin_ref, inspect_result) \
             VALUES ($1, $2, $3, '見積.txt', $4, $5, 'text/plain', $6, $7, $8, $9, 'x')",
        )
        .bind(self.workspace)
        .bind(self.id)
        .bind(self.message)
        .bind(&self.content_hash)
        .bind(&self.storage_key)
        .bind(self.size)
        .bind(self.encryption)
        .bind(self.origin_kind)
        .bind(self.origin_ref)
        .execute(conn)
        .await
        .map(|_| ())
    }

    /// 行の会社として、アプリのロールで 1 行だけ入れて確定する。
    async fn save(&self, db: &TestDb) -> Result<(), sqlx::Error> {
        let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(self.workspace)).await?;
        self.insert(&mut tx).await?;
        tx.commit().await
    }

    async fn rejected_with(&self, db: &TestDb) -> String {
        let err = self.save(db).await.expect_err("拒否されるべき行が入った");
        let db_err = err.as_database_error().expect("DB のエラーであるべき");
        db_err.code().expect("SQLSTATE があるべき").into_owned()
    }
}

async fn delete(db: &TestDb, sql: &'static str) -> Result<u64, sqlx::Error> {
    let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(WS_A)).await?;
    let done = sqlx::query(sql).execute(&mut *tx).await?;
    tx.commit().await?;
    Ok(done.rows_affected())
}

#[tokio::test]
async fn table_has_the_columns_of_the_specification() {
    let Some(db) = seeded().await else { return };
    let columns: Vec<(String, String, String)> = sqlx::query_as(
        "SELECT column_name::text, data_type::text, is_nullable::text \
         FROM information_schema.columns WHERE table_name = 'message_attachments' \
         ORDER BY ordinal_position",
    )
    .fetch_all(&db.owner)
    .await
    .expect("列の一覧の取得に失敗した");
    let expected = [
        ("workspace_id", "text", "NO"),
        ("attachment_id", "text", "NO"),
        ("message_id", "text", "NO"),
        ("name", "text", "NO"),
        ("content_hash", "text", "NO"),
        ("storage_key", "text", "NO"),
        ("mime", "text", "NO"),
        ("size", "bigint", "NO"),
        ("encryption", "text", "NO"),
        ("origin_kind", "text", "NO"),
        ("origin_ref", "text", "YES"),
        ("inspect_result", "text", "NO"),
        ("created_at", "timestamp with time zone", "NO"),
        ("position", "integer", "NO"),
    ]
    .map(|(name, ty, null)| (name.to_owned(), ty.to_owned(), null.to_owned()));
    assert_eq!(columns, expected);
    db.dispose().await;
}

#[tokio::test]
async fn message_and_origin_must_be_in_the_same_workspace() {
    let Some(db) = seeded().await else { return };
    let save = async |row: Row<'_>| row.save(&db).await.expect("正しい行は入るべき");
    save(Row::upload(WS_A, "att-a", "msg-a")).await;
    // 同じ発言に 2 つ目の添付も付けられ、同じ ID は会社ごとに別の行になる。
    save(Row::upload(WS_A, "att-both", "msg-a")).await;
    save(Row::upload(WS_B, "att-both", "msg-both")).await;
    save(Row::forward(WS_A, "att-fwd", "msg-both", "att-a")).await;

    let other_message = Row::upload(WS_B, "att-1", "msg-a");
    assert_eq!(other_message.rejected_with(&db).await, FOREIGN_KEY);
    let other_origin = Row::forward(WS_B, "att-2", "msg-both", "att-a");
    assert_eq!(other_origin.rejected_with(&db).await, FOREIGN_KEY);
    db.dispose().await;
}

#[tokio::test]
async fn deleting_the_origin_clears_only_origin_ref() {
    let Some(db) = seeded().await else { return };
    let origin = Row::upload(WS_A, "att-a", "msg-a");
    origin.save(&db).await.expect("元の添付は入るべき");
    let forward = Row::forward(WS_A, "att-fwd", "msg-both", "att-a");
    forward.save(&db).await.expect("転送した添付は入るべき");

    let deleted = delete(
        &db,
        "DELETE FROM message_attachments WHERE attachment_id = 'att-a'",
    )
    .await
    .expect("転送先が残っていても、元の行は消せるべき");
    assert_eq!(deleted, 1);
    let rest: Vec<(String, String, String, Option<String>)> = sqlx::query_as(
        "SELECT workspace_id, attachment_id, origin_kind, origin_ref FROM message_attachments",
    )
    .fetch_all(&db.owner)
    .await
    .expect("残った行の取得に失敗した");
    let expected = (
        WS_A.to_owned(),
        "att-fwd".to_owned(),
        "bot_forward".to_owned(),
        None,
    );
    assert_eq!(rest, [expected]);
    db.dispose().await;
}

#[tokio::test]
async fn message_with_attachments_cannot_be_deleted() {
    let Some(db) = seeded().await else { return };
    let row = Row::upload(WS_A, "att-a", "msg-a");
    row.save(&db).await.expect("添付は入るべき");
    let err = delete(&db, "DELETE FROM messages WHERE id = 'msg-a'")
        .await
        .expect_err("添付の残る発言は消せないべき");
    let code = err.as_database_error().and_then(|e| e.code());
    assert_eq!(code.as_deref(), Some(FOREIGN_KEY));
    db.dispose().await;
}

#[tokio::test]
async fn rows_outside_the_specification_are_rejected() {
    let Some(db) = seeded().await else { return };
    let base = Row::upload(WS_A, "att-a", "msg-a");
    base.save(&db).await.expect("元になる行は入るべき");
    let row = Row::upload(WS_A, "att-x", "msg-a");
    let hash = |content_hash: String| Row {
        content_hash,
        ..row.clone()
    };
    let key = |storage_key: &str| Row {
        storage_key: storage_key.to_owned(),
        ..row.clone()
    };
    let cases = [
        ("接頭辞の無い hash", CHECK, hash("0a".repeat(32))),
        (
            "短い hash",
            CHECK,
            hash(format!("sha256:{}", "0a".repeat(31))),
        ),
        (
            "大文字の hash",
            CHECK,
            hash(format!("sha256:{}", "0A".repeat(32))),
        ),
        (
            "別の会社の storage key",
            CHECK,
            key("workspaces/ws_att_beta/attachments/att-x"),
        ),
        ("使い回した storage key", UNIQUE, key(&base.storage_key)),
        (
            "負の大きさ",
            CHECK,
            Row {
                size: -1,
                ..row.clone()
            },
        ),
        (
            "知らない暗号化の区分",
            CHECK,
            Row {
                encryption: "unknown",
                ..row.clone()
            },
        ),
        (
            "知らない原提供元",
            CHECK,
            Row {
                origin_kind: "unknown",
                ..row.clone()
            },
        ),
        (
            "転送でないのに元を指す",
            CHECK,
            Row {
                origin_ref: Some("att-a"),
                ..row.clone()
            },
        ),
    ];
    for (what, expected, case) in &cases {
        assert_eq!(case.rejected_with(&db).await, *expected, "{what}");
    }
    row.save(&db)
        .await
        .expect("どれも変えなければ同じ行は入るべき");
    db.dispose().await;
}
