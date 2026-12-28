//! 空・空白だけの会社 ID を持つ行を、どの表も拒否すること（#493）。
//!
//! 挿入は RLS を受けない所有者で行う。アプリ用ロールでは RLS が先に拒否し、
//! 制約が効いているかを確かめられないため。

mod common;

use common::TestDb;
use sqlx::postgres::PgPoolOptions;
use sqlx::{AssertSqlSafe, PgPool};

const MIGRATION_VERSION: i64 = 8;

/// 会社 ID を持つ表、空白の会社 ID を拒否する制約、`$1` を会社 ID にして 1 行足す文。
/// ほかの列は正しい値にする。
const INSERTS: &[(&str, &str, &str)] = &[
    (
        "workspaces",
        "workspaces_id_not_blank",
        "INSERT INTO workspaces (id, name) VALUES ($1, 'n')",
    ),
    (
        "channels",
        "channels_workspace_id_not_blank",
        "INSERT INTO channels (workspace_id, id, name) VALUES ($1, 'ch', 'n')",
    ),
    (
        "messages",
        "messages_workspace_id_not_blank",
        "INSERT INTO messages (workspace_id, channel_id, id, seq, author, body) \
         VALUES ($1, 'ch', 'm', 1, 'a', 'b')",
    ),
    (
        "channel_members",
        "channel_members_workspace_id_not_blank",
        "INSERT INTO channel_members \
         (workspace_id, channel_id, member_id, position, display_name, member_kind) \
         VALUES ($1, 'ch', 'mem', 0, 'n', 'human')",
    ),
    (
        "approval_cards",
        "approval_cards_workspace_id_not_blank",
        "INSERT INTO approval_cards (workspace_id, card_id, card) VALUES ($1, 'c', '{}')",
    ),
    // 空白の会社 ID の発言を作れないので、添付の行も作れない。
    (
        "message_attachments",
        "message_attachments_workspace_id_message_id_fkey",
        "INSERT INTO message_attachments \
         (workspace_id, attachment_id, message_id, name, content_hash, storage_key, mime, \
          size, encryption, origin_kind, inspect_result) \
         VALUES ($1, 'att', 'm', 'n', 'sha256:' || repeat('0', 64), \
          'workspaces/' || $1 || '/attachments/x', 'text/plain', 0, 'plain', \
          'human_upload', 'ok')",
    ),
    // 固定値だけを受け付ける。
    (
        "admin_audit_events",
        "admin_audit_events_workspace_id_check",
        "INSERT INTO admin_audit_events \
         (workspace_id, at_ms, actor, subject, reason, kind, result, snapshot_hash, \
          policy_version, prev_hash, hash) \
         VALUES ($1, 0, 'a', 's', 'r', 'admin-op-intent', 'x', \
          decode(repeat('00', 32), 'hex'), 1, \
          decode(repeat('00', 32), 'hex'), decode(repeat('00', 32), 'hex'))",
    ),
];

async fn assert_rejected(owner: &PgPool, value: &str) {
    for (table, constraint, sql) in INSERTS {
        let err = sqlx::query(*sql)
            .bind(value)
            .execute(owner)
            .await
            .expect_err(&format!("{table} は {value:?} を拒否すること"));
        assert_eq!(
            err.as_database_error().and_then(|e| e.constraint()),
            Some(*constraint),
            "{table} は {value:?} を会社 ID の制約で拒否すること: {err}"
        );
    }
}

/// `workspace_id` を持つ表を足したら、`INSERTS` にも足して制約を確かめること。
#[tokio::test]
async fn workspace_id_tables_are_all_covered() {
    let Some(db) = TestDb::new().await else {
        return;
    };
    let mut actual: Vec<String> = sqlx::query_scalar(
        "SELECT c.table_name::text FROM information_schema.columns c \
         JOIN information_schema.tables t USING (table_schema, table_name) \
         WHERE c.table_schema = 'public' AND c.column_name = 'workspace_id' \
           AND t.table_type = 'BASE TABLE'",
    )
    .fetch_all(&db.owner)
    .await
    .expect("表の一覧を読めること");
    // 会社の表だけは、会社 ID の列の名前が id。
    actual.push("workspaces".to_owned());
    actual.sort();
    let mut covered: Vec<&str> = INSERTS.iter().map(|(table, ..)| *table).collect();
    covered.sort_unstable();
    assert_eq!(actual, covered);
    db.dispose().await;
}

#[tokio::test]
async fn workspace_id_empty_rejected() {
    let Some(db) = TestDb::new().await else {
        return;
    };
    assert_rejected(&db.owner, "").await;
    db.dispose().await;
}

/// 空白の範囲は Rust の `str::trim` と同じ（Unicode の `White_Space`）。
#[tokio::test]
async fn workspace_id_blank_rejected() {
    let Some(db) = TestDb::new().await else {
        return;
    };
    let blanks: Vec<char> = ('\0'..=char::MAX).filter(|c| c.is_whitespace()).collect();
    for required in [' ', '\u{3000}', '\t', '\n', '\r'] {
        assert!(blanks.contains(&required), "{required:?}");
    }
    for c in &blanks {
        assert_rejected(&db.owner, &c.to_string()).await;
    }
    assert_rejected(&db.owner, &blanks.iter().collect::<String>()).await;
    db.dispose().await;
}

/// 空白以外の文字が 1 つでもあれば、どの表も受け付ける。
#[tokio::test]
async fn workspace_id_with_visible_character_accepted() {
    let Some(db) = TestDb::new().await else {
        return;
    };
    // "v" と "u" は、制約の空白文字の書き方を誤ると空白とみなされうる。
    for id in ["ws_a", "v", "u", "0", "会社", " \u{3000}x\t"] {
        for (table, _, sql) in INSERTS {
            if *table == "admin_audit_events" {
                continue; // 固定値だけを受け付ける。admin_audit.rs が確かめる。
            }
            sqlx::query(*sql)
                .bind(id)
                .execute(&db.owner)
                .await
                .unwrap_or_else(|e| panic!("{table} は {id:?} を受け付けること: {e}"));
        }
    }
    db.dispose().await;
}

/// 1 回の起動として移行を走らせる。sqlx は失敗したとき自分の advisory lock を
/// 放さないため、接続を閉じて放す。
async fn migrate_once(url: &str) -> Result<(), sqlx::migrate::MigrateError> {
    let pool = PgPoolOptions::new()
        .max_connections(1)
        .connect(url)
        .await
        .expect("接続できること");
    let result = pelway_db::migrate(&pool).await;
    pool.close().await;
    result
}

async fn not_blank_constraints(owner: &PgPool) -> Vec<(String, String)> {
    sqlx::query_as(
        "SELECT conrelid::regclass::text, conname::text FROM pg_constraint \
         WHERE contype = 'c' AND conname LIKE '%id\\_not\\_blank' ORDER BY 1",
    )
    .fetch_all(owner)
    .await
    .expect("制約を読めること")
}

/// 既存の空白の行があると移行は変更を残さずに止まり、行を直せば次の起動で通る。
#[tokio::test]
async fn migration_stops_on_existing_blank_workspace_id() {
    let Some(db) = TestDb::new().await else {
        return;
    };
    // この移行を適用する前の状態に戻す。
    let applied = not_blank_constraints(&db.owner).await;
    assert_eq!(applied.len(), 5, "{applied:?}");
    for (table, name) in &applied {
        let sql = format!("ALTER TABLE {table} DROP CONSTRAINT {name}");
        sqlx::query(AssertSqlSafe(sql.as_str()))
            .execute(&db.owner)
            .await
            .expect("制約を外せること");
    }
    let undone = sqlx::query("DELETE FROM _sqlx_migrations WHERE version = $1")
        .bind(MIGRATION_VERSION)
        .execute(&db.owner)
        .await
        .expect("適用の記録を消せること");
    assert_eq!(undone.rows_affected(), 1);
    sqlx::query("INSERT INTO workspaces (id, name) VALUES ('ws_a', 'n'), (E'\\u3000', 'n')")
        .execute(&db.owner)
        .await
        .expect("制約が無ければ空白の行も入ること");

    let err = migrate_once(&db.url()).await.expect_err("移行が止まること");
    assert!(
        err.to_string().contains("workspaces_id_not_blank"),
        "どの表の制約で止まったかが分かること: {err}"
    );
    assert_eq!(
        not_blank_constraints(&db.owner).await,
        [],
        "変更が残らないこと"
    );
    let rows: i64 = sqlx::query_scalar("SELECT count(*) FROM workspaces")
        .fetch_one(&db.owner)
        .await
        .expect("行を数えられること");
    assert_eq!(rows, 2, "行を消さないこと");

    sqlx::query("DELETE FROM workspaces WHERE id = E'\\u3000'")
        .execute(&db.owner)
        .await
        .expect("空白の行を消せること");
    migrate_once(&db.url()).await.expect("直した後は通ること");
    assert_eq!(not_blank_constraints(&db.owner).await, applied);
    db.dispose().await;
}
