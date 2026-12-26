//! ロックを取れない移行が、上限の時間で失敗し、もう一度走らせると成功すること（#1566）。
//! 規則は MIGRATIONS.md の「ロック待ちの上限」。

mod common;

use std::path::Path;
use std::time::Duration;

use common::TestDb;
use sqlx::migrate::{MigrateError, Migrator};
use sqlx::{Connection, PgConnection};

/// 1 回の起動として、新しい接続で移行を走らせる。sqlx は移行が失敗したとき自分の
/// advisory lock を放さないため、接続を閉じて放す。
async fn run_once(migrator: &Migrator, url: &str) -> Result<(), MigrateError> {
    let mut conn = PgConnection::connect(url).await.expect("接続できること");
    let result = tokio::time::timeout(Duration::from_secs(30), migrator.run(&mut conn))
        .await
        .expect("ロック待ちが上限で終わること");
    conn.close().await.expect("接続を閉じられること");
    result
}

async fn probe_column_exists(db: &TestDb) -> bool {
    sqlx::query_scalar(
        "SELECT EXISTS (SELECT 1 FROM information_schema.columns \
         WHERE table_name = 'workspaces' AND column_name = 'lock_probe')",
    )
    .fetch_one(&db.owner)
    .await
    .expect("列を調べられること")
}

#[tokio::test]
async fn blocked_migration_fails_at_lock_timeout_and_succeeds_on_retry() {
    let Some(db) = TestDb::new().await else {
        return;
    };
    let dir =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/migrations_with_lock_timeout");
    let mut migrator = Migrator::new(dir).await.expect("移行を読めること");
    // 適用済みの本物の移行は、この fixture には無い。
    migrator.set_ignore_missing(true);
    let url = db.url();

    // 読み取りが残したロックだけでも、ALTER TABLE は待たされる。
    let mut reader = db.owner.begin().await.expect("開始できること");
    sqlx::query("LOCK TABLE workspaces IN ACCESS SHARE MODE")
        .execute(&mut *reader)
        .await
        .expect("ロックを取れること");

    let err = run_once(&migrator, &url)
        .await
        .expect_err("ロックを取れない間は失敗すること");
    let MigrateError::ExecuteMigration(source, 9001) = &err else {
        panic!("移行の実行の失敗であること: {err:?}");
    };
    let code = source.as_database_error().and_then(|e| e.code());
    assert_eq!(code.as_deref(), Some("55P03"), "lock_not_available: {err}");
    assert!(!probe_column_exists(&db).await, "途中の変更が残らないこと");

    reader.rollback().await.expect("ロックを放せること");
    run_once(&migrator, &url)
        .await
        .expect("もう一度走らせると成功すること");
    assert!(probe_column_exists(&db).await);
    db.dispose().await;
}
