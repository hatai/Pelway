//! データベースを安全に使えないときに、書かずに断ること（ADR 0024、#790）。

mod common;

use common::TestDb;
use pelway_contract::server_status::SafeModeReason;
use pelway_db::chat::{ChatDb, OpenError};
use tokio::runtime::Runtime;

fn with_db(test: impl FnOnce(&Runtime, &TestDb)) {
    let runtime = Runtime::new().expect("ランタイムを作れる");
    let Some(db) = runtime.block_on(TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    test(&runtime, &db);
    runtime.block_on(db.dispose());
}

fn execute(runtime: &Runtime, db: &TestDb, sql: &str) {
    runtime
        .block_on(sqlx::raw_sql(sqlx::AssertSqlSafe(sql)).execute(&db.owner))
        .unwrap_or_else(|err| panic!("{sql}: {err}"));
}

fn refusal(db: &TestDb) -> (SafeModeReason, String) {
    match ChatDb::connect(&db.url()) {
        Err(OpenError::Unsafe(reason, detail)) => (reason, detail.to_string()),
        other => panic!("安全に使えないとして断ること: {other:?}"),
    }
}

/// 読み取り専用のデータベースでは、書こうとした時点で別の理由の失敗になる。
#[test]
fn newer_database_is_refused_without_writing() {
    with_db(|runtime, db| {
        execute(
            runtime,
            db,
            "INSERT INTO _sqlx_migrations (version, description, success, checksum, execution_time) \
             VALUES (9999, 'from newer server', true, '', 0); \
             DO $$ BEGIN EXECUTE format( \
             'ALTER DATABASE %I SET default_transaction_read_only = on', current_database()); END $$",
        );
        let (reason, detail) = refusal(db);
        assert_eq!(reason, SafeModeReason::DbTooNew, "{detail}");
        assert!(detail.contains("9999"), "運用者には版を伝える: {detail}");
    });
}

#[test]
fn failed_migration_is_refused() {
    with_db(|runtime, db| {
        execute(runtime, db, "UPDATE _sqlx_migrations SET checksum = ''");
        assert_eq!(refusal(db).0, SafeModeReason::MigrationFailed);
    });
}

#[test]
fn database_without_migrations_is_migrated() {
    with_db(|runtime, db| {
        execute(
            runtime,
            db,
            "DROP SCHEMA public CASCADE; CREATE SCHEMA public",
        );
        // ロールはクラスタで共有するので、ほかの試験の移行と同時に走らせない（common の番号）。
        let guard = runtime.block_on(async {
            let url = std::env::var("PELWAY_DATABASE_URL").expect("設定済み");
            let mut conn = <sqlx::PgConnection as sqlx::Connection>::connect(&url)
                .await
                .expect("接続できる");
            sqlx::query("SELECT pg_advisory_lock(4210100)")
                .execute(&mut conn)
                .await
                .expect("lock を取れる");
            conn
        });
        ChatDb::connect(&db.url()).expect("空のデータベースには移行を当てて開く");
        drop(guard);
    });
}
