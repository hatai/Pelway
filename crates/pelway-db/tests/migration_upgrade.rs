//! 行の入った古いスキーマの DB を、最新の移行まで上げられること（#789）。
//!
//! 移行の番号ごとに、その番号までのスキーマを出荷済みとみなす。行は、番号 1 つを
//! 当てるたびに `fixtures/upgrade_rows/<番号>.sql` から入れる。表か列を足す移行には、
//! 同じ番号のファイルを足し、`ws-a` と `ws-b` の両方の行を入れる。

mod common;

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use common::TestDb;
use pelway_contract::ids::WorkspaceId;
use pelway_contract::message::ChannelVisibility;
use pelway_contract::store::ChatPersistence;
use pelway_db::chat::ChatDb;
use sqlx::migrate::Migrator;
use sqlx::{AssertSqlSafe, PgPool, Row};

/// テナントの行を持たず、RLS をかけない表（理由は `0004_admin_audit.sql`）。
const NOT_TENANT_TABLES: &[&str] = &["admin_audit_events"];

/// 表の定義。適用で変わりうるものを 1 行ずつの JSON にする。
const SCHEMA: &str = "\
    SELECT row_to_json(c)::text FROM information_schema.columns c WHERE table_schema = 'public' \
    UNION ALL SELECT row_to_json(i)::text FROM pg_indexes i WHERE schemaname = 'public' \
    UNION ALL SELECT row_to_json(p)::text FROM pg_policies p WHERE schemaname = 'public' \
    UNION ALL SELECT json_build_array(conrelid::regclass, conname, convalidated, \
        pg_get_constraintdef(oid))::text \
        FROM pg_constraint WHERE connamespace = 'public'::regnamespace \
    UNION ALL SELECT json_build_array(relname, relkind, relacl::text, relrowsecurity, \
        relforcerowsecurity)::text FROM pg_class WHERE relnamespace = 'public'::regnamespace \
    UNION ALL SELECT json_build_array(proname, pg_get_function_identity_arguments(oid), \
        prosrc, proacl::text)::text FROM pg_proc WHERE pronamespace = 'public'::regnamespace \
    UNION ALL SELECT pg_get_triggerdef(oid) FROM pg_trigger WHERE NOT tgisinternal \
    ORDER BY 1";

/// 表の名前から、列の名前（引用符付き）への対応。
type Tables = BTreeMap<String, Vec<String>>;

fn crate_path(rel: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join(rel)
}

async fn strings(owner: &PgPool, sql: &str) -> Vec<String> {
    sqlx::query_scalar(AssertSqlSafe(sql))
        .fetch_all(owner)
        .await
        .unwrap_or_else(|e| panic!("{sql}: {e}"))
}

/// 移行の記録の表も含む、すべての表。
async fn tables(owner: &PgPool) -> Tables {
    let rows = sqlx::query(
        "SELECT c.relname::text, quote_ident(a.attname) FROM pg_class c \
         JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped \
         WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p') \
         ORDER BY c.relname, a.attnum",
    )
    .fetch_all(owner)
    .await
    .expect("表を調べられること");
    let mut out = Tables::new();
    for row in rows {
        out.entry(row.get(0)).or_default().push(row.get(1));
    }
    out
}

/// `tables` の表と列だけを読む。上げた後に足された列は比べない。
async fn rows(owner: &PgPool, tables: &Tables) -> BTreeMap<String, Vec<String>> {
    let mut out = BTreeMap::new();
    for (table, columns) in tables {
        let sql = format!(
            "SELECT row_to_json(r)::text FROM (SELECT {} FROM {table}) r ORDER BY 1",
            columns.join(", ")
        );
        out.insert(table.clone(), strings(owner, &sql).await);
    }
    out
}

/// 空の DB に `target` までの移行を当て、番号ごとの行を入れて、入れた表を返す。
async fn build_shipped(owner: &PgPool, migrator: &Migrator, target: i64) -> Tables {
    for version in migrator.iter().map(|m| m.version).filter(|v| *v <= target) {
        migrator
            .run_to(version, owner)
            .await
            .unwrap_or_else(|e| panic!("{version} まで当てられること: {e}"));
        let file = crate_path(&format!("tests/fixtures/upgrade_rows/{version:04}.sql"));
        if file.exists() {
            let sql = std::fs::read_to_string(&file).expect("行のファイルを読めること");
            sqlx::raw_sql(AssertSqlSafe(sql))
                .execute(owner)
                .await
                .unwrap_or_else(|e| panic!("{}: {e}", file.display()));
        }
    }
    let mut shipped = tables(owner).await;
    shipped.remove("_sqlx_migrations");
    for (table, columns) in &shipped {
        for column in columns {
            let filled = strings(
                owner,
                &format!("SELECT 'x' FROM {table} WHERE {column} IS NOT NULL LIMIT 1"),
            )
            .await;
            assert!(
                !filled.is_empty(),
                "{target} の {table}.{column} に値が無い。fixtures/upgrade_rows/ に行を足す"
            );
        }
    }
    shipped
}

/// CHECK と外部キーを作り直し、今ある行をすべて確かめさせる。
async fn recheck_constraints(owner: &PgPool, from: i64) {
    let statements = strings(
        owner,
        "SELECT format('ALTER TABLE %s DROP CONSTRAINT %I, ADD CONSTRAINT %I %s', \
             conrelid::regclass, conname, conname, \
             regexp_replace(pg_get_constraintdef(oid), ' NOT VALID$', '')) \
         FROM pg_constraint \
         WHERE connamespace = 'public'::regnamespace AND contype IN ('c', 'f') AND conrelid <> 0",
    )
    .await;
    assert!(!statements.is_empty(), "確かめる制約があること");
    let mut tx = owner.begin().await.expect("開始できること");
    for sql in statements {
        sqlx::query(AssertSqlSafe(sql.as_str()))
            .execute(&mut *tx)
            .await
            .unwrap_or_else(|e| panic!("{from} から上げた後の制約: {sql}: {e}"));
    }
    tx.rollback().await.expect("戻せること");
}

/// すべてのテナントの表で、アプリのロールが自社の行だけを読み書きできること。
async fn check_rls(db: &TestDb, shipped: &Tables, from: i64) {
    for table in tables(&db.owner).await.into_keys() {
        if table == "_sqlx_migrations" || NOT_TENANT_TABLES.contains(&table.as_str()) {
            continue;
        }
        let key = if table == "workspaces" {
            "id"
        } else {
            "workspace_id"
        };
        let context = format!("{from} から上げた後の {table}");
        let flags: bool = sqlx::query_scalar(
            "SELECT relrowsecurity AND relforcerowsecurity FROM pg_class \
             WHERE relnamespace = 'public'::regnamespace AND relname = $1",
        )
        .bind(&table)
        .fetch_one(&db.owner)
        .await
        .expect("RLS の設定を調べられること");
        assert!(flags, "{context}: RLS が有効で、強制されていること");

        let unset = sqlx::query(AssertSqlSafe(format!("SELECT 1 FROM {table}")))
            .fetch_all(&db.app)
            .await
            .expect_err("会社が未設定なら断られること");
        let code = unset.as_database_error().and_then(|e| e.code());
        assert_eq!(code.as_deref(), Some("55000"), "{context}: {unset}");

        for (own, other) in [("ws-a", "ws-b"), ("ws-b", "ws-a")] {
            let expected: i64 = sqlx::query_scalar(AssertSqlSafe(format!(
                "SELECT count(*) FROM {table} WHERE {key} = $1"
            )))
            .bind(own)
            .fetch_one(&db.owner)
            .await
            .expect("数えられること");
            if shipped.contains_key(&table) {
                assert!(expected > 0, "{context}: {own} の行を入れてあること");
            }
            let mut tx = pelway_db::begin_workspace_tx(&db.app, &WorkspaceId::from(own))
                .await
                .expect("開始できること");
            let visible: Vec<String> =
                sqlx::query_scalar(AssertSqlSafe(format!("SELECT {key} FROM {table}")))
                    .fetch_all(&mut *tx)
                    .await
                    .expect("読めること");
            assert_eq!(visible.len() as i64, expected, "{context}: {own} の行の数");
            assert!(
                visible.iter().all(|ws| ws == own),
                "{context}: {own} の行だけが見えること"
            );
            // 権限が無くて書けない場合と区別するため、先に自社の値で書けることを見る。
            let update = format!("UPDATE {table} SET {key} = $1");
            let written = sqlx::query(AssertSqlSafe(update.as_str()))
                .bind(own)
                .execute(&mut *tx)
                .await
                .unwrap_or_else(|e| panic!("{context}: 自社の行を書けること: {e}"));
            assert_eq!(written.rows_affected() as i64, expected, "{context}");
            if expected > 0 {
                let err = sqlx::query(AssertSqlSafe(update.as_str()))
                    .bind(other)
                    .execute(&mut *tx)
                    .await
                    .expect_err("他社の行にする書き込みは断られること");
                let code = err.as_database_error().and_then(|e| e.code());
                assert_eq!(code.as_deref(), Some("42501"), "{context}: {err}");
            }
            tx.rollback().await.expect("戻せること");
        }
    }
}

/// 最新の番号からも始める。新しい移行に行を足し忘れたら、その PR で失敗させるため。
#[tokio::test]
async fn every_shipped_schema_upgrades_to_latest_with_rows_kept() {
    let migrator = Migrator::new(crate_path("migrations"))
        .await
        .expect("移行を読めること");
    for from in migrator.iter().map(|m| m.version) {
        let mut shipped = Tables::new();
        let Some(db) = TestDb::prepared(async |owner| {
            shipped = build_shipped(owner, &migrator, from).await;
            let before = rows(owner, &shipped).await;

            pelway_db::migrate(owner)
                .await
                .unwrap_or_else(|e| panic!("{from} から最新まで上げられること: {e}"));
            assert_eq!(
                rows(owner, &shipped).await,
                before,
                "{from} から上げた後も、入れた行が残ること"
            );

            // 移行の記録の表も比べるので、当て直しがあれば分かる。
            let latest = tables(owner).await;
            let after = (strings(owner, SCHEMA).await, rows(owner, &latest).await);
            pelway_db::migrate(owner)
                .await
                .unwrap_or_else(|e| panic!("{from} から上げた後の 2 度目の移行: {e}"));
            assert_eq!(
                (strings(owner, SCHEMA).await, rows(owner, &latest).await),
                after,
                "{from} から上げた後の 2 度目の移行で、何も変わらないこと"
            );
        })
        .await
        else {
            eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
            return;
        };
        recheck_constraints(&db.owner, from).await;
        check_rls(&db, &shipped, from).await;
        db.dispose().await;
    }
}

/// `0007.sql` の検査結果の値は、このサーバーの知らない値（#1864）。
#[tokio::test]
async fn chat_loads_after_upgrading_rows_with_unknown_inspect_result() {
    let migrator = Migrator::new(crate_path("migrations"))
        .await
        .expect("移行を読めること");
    let Some(db) = TestDb::prepared(async |owner| {
        build_shipped(owner, &migrator, 7).await;
        // 0005 より前の発言は、この 2 列が NULL だと読めない（0005_chat_persistence.sql）。
        sqlx::query(
            "UPDATE messages SET member_kind = 'human', purpose_id = 'P01' \
             WHERE member_kind IS NULL",
        )
        .execute(owner)
        .await
        .expect("発言の列を埋められること");
        pelway_db::migrate(owner)
            .await
            .expect("最新まで上げられること");
    })
    .await
    else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    let url = db.url();
    // ChatDb は自分のランタイムで待つので、非同期の外で動かす。
    let loading = tokio::task::spawn_blocking(move || {
        let chat_db = ChatDb::connect(&url).expect("接続できること");
        ["ws-a", "ws-b"].map(|workspace| chat_db.load(&workspace.into()))
    });
    for chat in loading.await.expect("join") {
        let chat = chat.expect("読めること").expect("会社があること");
        let channels = chat.channels.iter();
        let channels: Vec<_> = channels
            .map(|c| (c.channel_id.as_str(), c.visibility, c.description.as_str()))
            .collect();
        // 0011 より前からあるチャンネルは、非公開になる。
        assert_eq!(channels, [("general", ChannelVisibility::Private, "")]);
        let messages = chat.messages.iter();
        let attached: Vec<_> = messages
            .map(|m| (m.message_id.as_str(), m.attachments.len()))
            .collect();
        assert_eq!(attached, [("m1", 2), ("m2", 0)]);
    }
    db.dispose().await;
}
