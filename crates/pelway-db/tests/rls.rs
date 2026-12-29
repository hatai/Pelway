//! Issue #100 の受け入れ条件ごとの結合テスト。
//!
//! - AC1: トランザクションごとに現在の `workspace_id` を設定し、各テーブルの
//!   ポリシーで絞り込む（読みも書きも自ワークスペースだけ）。
//! - AC2: 接続プールで `workspace_id` の設定が次の利用者に持ち越されない。
//! - AC3: ポリシーを回避する管理用のロールをアプリ用ロールと分ける
//!   （横断的な読み書きができる。その利用の監査は #149）。
//! - AC4: アプリが絞り込みを書き忘れても、別のワークスペースの行が返らない。
//!
//! 会社が未設定・空白だけのときは、空の結果ではなくエラーになることも確かめる（#495）。
//!
//! ポリシーの定義（pg_policies）ではなく、実際に返る行で確かめる。カタログの
//! 検査は通っても実行時に漏れていることはあり得るため。

mod common;

use common::TestDb;
use pelway_contract::ids::WorkspaceId;
use pelway_db::{WORKSPACE_SETTING, begin_workspace_tx};
use sqlx::AssertSqlSafe;

const WS_A: &str = "ws_rls_alpha";
const WS_B: &str = "ws_rls_beta";

async fn test_db() -> Option<TestDb> {
    TestDb::new().await
}

fn skip() {
    eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
}

/// 会社が未設定・空白だけのために断られたこと。ほかのエラー（権限が無いなど）と区別する。
fn assert_workspace_required<T: std::fmt::Debug>(result: sqlx::Result<T>, context: &str) {
    let err = result.expect_err(&format!("{context}: エラーになるべき"));
    let code = err.as_database_error().and_then(|e| e.code());
    assert_eq!(code.as_deref(), Some("55000"), "{context}: {err}");
    assert!(
        err.to_string().contains(WORKSPACE_SETTING),
        "{context}: 何が未設定かが分かること: {err}"
    );
}

/// RLS をかけたすべての表。後から足した表も漏らさないよう、カタログから拾う。
async fn rls_tables(owner: &sqlx::PgPool) -> Vec<String> {
    let tables: Vec<String> = sqlx::query_scalar(
        "SELECT relname::text FROM pg_class \
         WHERE relnamespace = 'public'::regnamespace AND relrowsecurity ORDER BY relname",
    )
    .fetch_all(owner)
    .await
    .expect("表の一覧の取得に失敗した");
    assert!(tables.iter().any(|t| t == "workspaces"), "{tables:?}");
    tables
}

/// 両ワークスペースの行を管理ロールで登録する。チャンネルは A に 2 つ、B に 1 つ。
async fn seed_via_admin(admin: &sqlx::PgPool) {
    let mut tx = admin
        .begin()
        .await
        .expect("管理ロールのトランザクション開始に失敗した");
    sqlx::query("INSERT INTO workspaces (id, name) VALUES ($1, $1), ($2, $2)")
        .bind(WS_A)
        .bind(WS_B)
        .execute(&mut *tx)
        .await
        .expect("ワークスペースの登録に失敗した");
    sqlx::query(
        "INSERT INTO channels (workspace_id, id, name) VALUES \
         ($1, 'ch_a1', 'a1'), ($1, 'ch_a2', 'a2'), ($2, 'ch_b1', 'b1')",
    )
    .bind(WS_A)
    .bind(WS_B)
    .execute(&mut *tx)
    .await
    .expect("チャンネルの登録に失敗した");
    tx.commit().await.expect("シードのコミットに失敗した");
}

/// AC1: workspace トランザクションの中では、現在の `workspace_id` の行だけが
/// 読め、書ける。他ワークスペースへの書き込みはポリシーの WITH CHECK で拒否される。
#[tokio::test]
async fn workspace_tx_reads_and_writes_only_current_workspace() {
    let Some(db) = test_db().await else {
        skip();
        return;
    };
    seed_via_admin(&db.admin).await;

    let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(WS_A))
        .await
        .expect("workspace トランザクションの開始に失敗した");
    let ids: Vec<String> = sqlx::query_scalar("SELECT id FROM channels ORDER BY id")
        .fetch_all(&mut *tx)
        .await
        .expect("チャンネル一覧の取得に失敗した");
    assert_eq!(ids, ["ch_a1", "ch_a2"], "自ワークスペースの行だけ返る");

    sqlx::query("INSERT INTO channels (workspace_id, id, name) VALUES ($1, 'ch_a3', 'a3')")
        .bind(WS_A)
        .execute(&mut *tx)
        .await
        .expect("自ワークスペースへの挿入は受け付けられる");

    let err = sqlx::query("INSERT INTO channels (workspace_id, id, name) VALUES ($1, 'b9', 'b9')")
        .bind(WS_B)
        .execute(&mut *tx)
        .await
        .expect_err("他ワークスペースへの挿入は拒否されるべき");
    assert!(
        err.to_string().contains("row-level security"),
        "RLS の拒否であるべき: {err}"
    );

    tx.commit().await.expect("コミットに失敗した");
    db.dispose().await;
}

/// AC2: トランザクションで設定した `workspace_id` は、コミット後に同じ物理接続を
/// 借り直した次の利用者に持ち越されない。未設定のまま読めばエラーになる。
#[tokio::test]
async fn pooled_connection_does_not_carry_workspace_setting_to_next_user() {
    let Some(db) = test_db().await else {
        skip();
        return;
    };
    seed_via_admin(&db.admin).await;

    // アプリプールは物理接続 1 本。最初の利用者のトランザクション。
    {
        let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(WS_A))
            .await
            .expect("workspace トランザクションの開始に失敗した");
        let n: i64 = sqlx::query_scalar("SELECT count(*) FROM channels")
            .fetch_one(&mut *tx)
            .await
            .expect("チャンネル数の取得に失敗した");
        assert_eq!(n, 2);
        tx.commit().await.expect("コミットに失敗した");
    }

    // 次の利用者: 同じ物理接続をプールから借り直し、workspace_id を設定せずに読む。
    let mut conn = db.app.acquire().await.expect("接続の借用に失敗した");
    let read = sqlx::query_scalar::<_, i64>("SELECT count(*) FROM channels")
        .fetch_one(&mut *conn)
        .await;
    assert_workspace_required(read, "設定が次の利用者に持ち越されてはならない");
    let setting: Option<String> = sqlx::query_scalar("SELECT current_setting($1, true)")
        .bind(WORKSPACE_SETTING)
        .fetch_one(&mut *conn)
        .await
        .expect("現在値の取得に失敗した");
    assert!(
        setting.as_deref().unwrap_or("").is_empty(),
        "設定はトランザクションの外へ漏れてはならない（PostgreSQL のプレースホルダ\
         GUC は戻るとき空文字列になることがある）: {setting:?}"
    );
    drop(conn);

    // 別ワークスペースの利用者が同じ接続を使っても、前の利用者の設定は残っていない。
    let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(WS_B))
        .await
        .expect("workspace トランザクションの開始に失敗した");
    let ids: Vec<String> = sqlx::query_scalar("SELECT id FROM channels ORDER BY id")
        .fetch_all(&mut *tx)
        .await
        .expect("チャンネル一覧の取得に失敗した");
    assert_eq!(ids, ["ch_b1"]);
    tx.commit().await.expect("コミットに失敗した");
    db.dispose().await;
}

/// AC3: ポリシーを回避する管理用のロール（BYPASSRLS）がアプリ用ロールと分かれて
/// いる。管理ロールは全ワークスペースの行を横断的に読み書きできる。
/// その利用の監査は #149 で設計し直すため、この PR では検証しない。
#[tokio::test]
async fn admin_role_is_separate_and_bypasses_policies() {
    let Some(db) = test_db().await else {
        skip();
        return;
    };
    seed_via_admin(&db.admin).await;

    // 管理ロールは全ワークスペースの行を見られる。
    let n: i64 = sqlx::query_scalar("SELECT count(*) FROM channels")
        .fetch_one(&db.admin)
        .await
        .expect("管理ロールでのチャンネル数の取得に失敗した");
    assert_eq!(n, 3, "管理ロールは全ワークスペースの行を見られる");

    // 横断の読み書きもできる（全ワークスペースの行を読み、全ワークスペースへ書く）。
    let copied = sqlx::query(
        "INSERT INTO channels (workspace_id, id, name) \
         SELECT workspace_id, 'copy_' || id, name FROM channels",
    )
    .execute(&db.admin)
    .await
    .expect("管理ロールでの横断書き込みに失敗した");
    assert_eq!(copied.rows_affected(), 3);
    let n: i64 = sqlx::query_scalar("SELECT count(*) FROM channels")
        .fetch_one(&db.owner)
        .await
        .expect("チャンネル数の取得に失敗した");
    assert_eq!(n, 6, "管理ロールは全ワークスペースの行を読み書きできる");

    // ロール属性はマイグレーションが保証する値（super / bypassrls / login）。
    // 既存ロールの揃え込み（ALTER）も同じ値に合わせる。
    let roles: Vec<(String, bool, bool, bool)> = sqlx::query_as(
        "SELECT rolname, rolsuper, rolbypassrls, rolcanlogin FROM pg_roles \
         WHERE rolname IN ('pelway_admin', 'pelway_app') ORDER BY rolname",
    )
    .fetch_all(&db.owner)
    .await
    .expect("ロール属性の取得に失敗した");
    assert_eq!(
        roles,
        vec![
            ("pelway_admin".into(), false, true, false),
            ("pelway_app".into(), false, false, false),
        ]
    );
    db.dispose().await;
}

/// AC4: WHERE 句で workspace_id を絞り込まない書き方をしても、ポリシーが他の
/// ワークスペースの行を返さない。UPDATE・DELETE も他社の行には届かない。
#[tokio::test]
async fn missing_workspace_filter_does_not_return_other_workspaces_rows() {
    let Some(db) = test_db().await else {
        skip();
        return;
    };
    seed_via_admin(&db.admin).await;

    let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(WS_B))
        .await
        .expect("workspace トランザクションの開始に失敗した");
    let ids: Vec<String> = sqlx::query_scalar("SELECT id FROM channels ORDER BY id")
        .fetch_all(&mut *tx)
        .await
        .expect("チャンネル一覧の取得に失敗した");
    assert_eq!(
        ids,
        ["ch_b1"],
        "絞り込みを書き忘れても自ワークスペースの行だけが返る"
    );

    let deleted = sqlx::query("DELETE FROM channels")
        .execute(&mut *tx)
        .await
        .expect("削除の実行に失敗した");
    assert_eq!(deleted.rows_affected(), 1, "他社の行は削除できていない");

    tx.commit().await.expect("コミットに失敗した");

    // 削除されたのは B の 1 行だけ。A の行は無事。
    let n: i64 = sqlx::query_scalar("SELECT count(*) FROM channels")
        .fetch_one(&db.owner)
        .await
        .expect("チャンネル数の取得に失敗した");
    assert_eq!(n, 2, "ワークスペース A の行は残っているべき");
    db.dispose().await;
}

/// #459: 添付の行は、絞り込みを書き忘れても別のワークスペースから読めず、
/// 書き換えも削除も挿入もできない。
#[tokio::test]
async fn attachments_of_other_workspaces_are_not_reachable() {
    let Some(db) = test_db().await else {
        skip();
        return;
    };
    seed_via_admin(&db.admin).await;
    sqlx::raw_sql(
        "INSERT INTO messages (workspace_id, channel_id, id, seq, author, body) \
         SELECT workspace_id, id, 'msg-' || id, 1, 'm', '' FROM channels; \
         INSERT INTO message_attachments \
         (workspace_id, attachment_id, message_id, name, content_hash, storage_key, \
          mime, size, encryption, origin_kind, inspect_result) \
         SELECT workspace_id, 'att-' || id, id, 'n', 'sha256:' || repeat('0', 64), \
                'workspaces/' || workspace_id || '/attachments/att-' || id, \
                'text/plain', 1, 'plain', 'human_upload', 'x' FROM messages;",
    )
    .execute(&db.admin)
    .await
    .expect("添付の登録に失敗した");

    let ids = "SELECT attachment_id FROM message_attachments ORDER BY attachment_id";
    let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(WS_B))
        .await
        .expect("workspace トランザクションの開始に失敗した");
    let own: Vec<String> = sqlx::query_scalar(ids)
        .fetch_all(&mut *tx)
        .await
        .expect("添付の一覧の取得に失敗した");
    assert_eq!(own, ["att-msg-ch_b1"], "自ワークスペースの行だけ返る");
    for sql in [
        "UPDATE message_attachments SET name = 'changed'",
        "DELETE FROM message_attachments",
    ] {
        let done = sqlx::query(sql)
            .execute(&mut *tx)
            .await
            .expect("自ワークスペースの行の書き込みに失敗した");
        assert_eq!(done.rows_affected(), 1, "他社の行には届かない: {sql}");
    }
    let err = sqlx::query(
        "INSERT INTO message_attachments \
         (workspace_id, attachment_id, message_id, name, content_hash, storage_key, \
          mime, size, encryption, origin_kind, inspect_result) \
         VALUES ($1, 'att-x', 'msg-ch_a1', 'n', 'sha256:' || repeat('0', 64), \
                 'workspaces/' || $1 || '/attachments/att-x', \
                 'text/plain', 1, 'plain', 'human_upload', 'x')",
    )
    .bind(WS_A)
    .execute(&mut *tx)
    .await
    .expect_err("他ワークスペースへの挿入は拒否されるべき");
    assert!(
        err.to_string().contains("row-level security"),
        "RLS の拒否であるべき: {err}"
    );
    tx.rollback().await.expect("ロールバックに失敗した");
    db.dispose().await;
}

/// #495: 会社を設定し忘れた読み書きは、空の結果ではなくエラーになる。一度も設定して
/// いない接続（NULL）でも、前のトランザクションが終わった接続（空文字列に戻る）でも同じ。
#[tokio::test]
async fn rls_unset_workspace_errors() {
    let Some(db) = test_db().await else {
        skip();
        return;
    };
    seed_via_admin(&db.admin).await;

    for state in ["一度も設定していない接続", "設定が戻った後の接続"] {
        for table in rls_tables(&db.owner).await {
            let read = sqlx::query(AssertSqlSafe(format!("SELECT 1 FROM {table}")))
                .fetch_all(&db.app)
                .await;
            assert_workspace_required(read, &format!("{state}: {table}"));
        }
        for sql in [
            "INSERT INTO channels (workspace_id, id, name) VALUES ('ws_rls_alpha', 'x', 'x')",
            "UPDATE channels SET name = 'changed'",
            "DELETE FROM channels",
        ] {
            let written = sqlx::query(sql).execute(&db.app).await;
            assert_workspace_required(written, &format!("{state}: {sql}"));
        }

        // アプリプールは物理接続 1 本なので、次の周は同じ接続を使う。
        begin_workspace_tx(&db.app, &WorkspaceId::from(WS_A))
            .await
            .expect("workspace トランザクションの開始に失敗した")
            .commit()
            .await
            .expect("コミットに失敗した");
    }
    db.dispose().await;
}

/// #495: 行の無い表でも、同じ接続で前に使った実行計画を使い回しても、エラーになる。
/// 行を 1 つずつ比べるときにしか会社を確かめないと、比べる行が無いので 0 件が返る。
#[tokio::test]
async fn rls_unset_or_blank_workspace_errors_on_empty_tables_with_reused_plans() {
    let Some(db) = test_db().await else {
        skip();
        return;
    };
    let mut statements = Vec::new();
    for table in rls_tables(&db.owner).await {
        statements.push(format!("SELECT 1 FROM {table}"));
        statements.push(format!("DELETE FROM {table}"));
        // アプリの文と同じく会社で絞る。絞り込みが先に偽になって、確かめが省かれないこと。
        let key = if table == "workspaces" {
            "id"
        } else {
            "workspace_id"
        };
        statements.push(format!("SELECT 1 FROM {table} WHERE {key} = '{WS_A}'"));
        statements.push(format!("SELECT 1 FROM {table} WHERE {key} = $1"));
    }
    let query = |sql: &str| {
        let query = sqlx::query(AssertSqlSafe(sql));
        if sql.contains("$1") {
            query.bind(WS_A)
        } else {
            query
        }
    };
    // 索引で会社を探す計画は、行が無くても会社を求める。順に読む計画に固定する。
    // 引数のある文も、最初から計画を使い回させる。
    sqlx::raw_sql(
        "SET enable_indexscan = off; SET enable_bitmapscan = off; \
         SET plan_cache_mode = force_generic_plan",
    )
    .execute(&db.app)
    .await
    .expect("計画の設定に失敗した");
    for sql in &statements {
        let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(WS_A))
            .await
            .expect("workspace トランザクションの開始に失敗した");
        let rows = query(sql)
            .fetch_all(&mut *tx)
            .await
            .unwrap_or_else(|e| panic!("会社を設定すれば使えること: {sql}: {e}"));
        assert!(rows.is_empty(), "行を入れていないこと: {sql}");
        tx.commit().await.expect("コミットに失敗した");

        // sqlx は同じ接続の同じ文を準備済みの文として使い回す。
        let unset = query(sql).fetch_all(&db.app).await;
        assert_workspace_required(unset, &format!("未設定: {sql}"));

        let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(" \u{3000}"))
            .await
            .expect("workspace トランザクションの開始に失敗した");
        let blank = query(sql).fetch_all(&mut *tx).await;
        assert_workspace_required(blank, &format!("空白: {sql}"));
    }
    db.dispose().await;
}

/// #495: 空・空白だけの会社もエラーになる。空白の範囲は Rust の `str::trim` と同じ
/// （Unicode の `White_Space`）。
#[tokio::test]
async fn rls_blank_workspace_errors() {
    let Some(db) = test_db().await else {
        skip();
        return;
    };
    seed_via_admin(&db.admin).await;

    let whitespace: String = ('\0'..=char::MAX).filter(|c| c.is_whitespace()).collect();
    let mut blanks: Vec<String> = whitespace.chars().map(String::from).collect();
    blanks.extend([String::new(), "   ".to_owned(), whitespace]);
    let tables = rls_tables(&db.owner).await;
    for blank in &blanks {
        for table in &tables {
            let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(blank.as_str()))
                .await
                .expect("workspace トランザクションの開始に失敗した");
            let read = sqlx::query(AssertSqlSafe(format!("SELECT 1 FROM {table}")))
                .fetch_all(&mut *tx)
                .await;
            assert_workspace_required(read, &format!("{blank:?}: {table}"));
        }
    }

    // 空白以外の文字があれば、前後の空白を除かずにそのままの会社として扱う。
    for id in ["v", "u", " ws_rls_alpha", "会社"] {
        let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(id))
            .await
            .expect("workspace トランザクションの開始に失敗した");
        let n: i64 = sqlx::query_scalar("SELECT count(*) FROM channels")
            .fetch_one(&mut *tx)
            .await
            .unwrap_or_else(|e| panic!("{id:?} は空白ではない: {e}"));
        assert_eq!(n, 0, "{id:?} の行は無い");
    }
    db.dispose().await;
}
