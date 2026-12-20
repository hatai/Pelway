//! 移行の運用規則（MIGRATIONS.md、Issue #223）の確認。
//!
//! - 規則の各要素が文書に書かれていること（受け入れ条件は目視確認だが、
//!   見出しの存在はここで機械的に担保する）。
//! - deferred の印（`migrations/deferred/` サブディレクトリ）が sqlx の移行
//!   ソースに読まれないこと。ディレクトリエントリは `resolve_blocking` が
//!   無視する（sqlx-core 0.9 `migrate/source.rs`）ため、埋め込み
//!   `sqlx::migrate!` にも実行時 `Migrator` にも現れない。データベースは
//!   要らない（解決だけを行う）。

use std::path::Path;

/// SQL から `-- ...` 行コメント、`/* ... */` ブロックコメント、および
/// シングルクォートで囲まれた文字列リテラルの中身を空白に置換する。
fn strip_sql_comments_and_literals(sql: &str) -> String {
    let mut out = String::with_capacity(sql.len());
    let chars: Vec<char> = sql.chars().collect();
    let mut i = 0;
    let mut in_single_quote = false;
    while i < chars.len() {
        if in_single_quote {
            if chars[i] == '\'' {
                if i + 1 < chars.len() && chars[i + 1] == '\'' {
                    i += 2;
                    continue;
                }
                in_single_quote = false;
                out.push(' ');
            } else if chars[i] == '\n' {
                out.push('\n');
            }
            i += 1;
            continue;
        }
        if chars[i] == '\'' {
            in_single_quote = true;
            out.push(' ');
            i += 1;
            continue;
        }
        if chars[i] == '-' && i + 1 < chars.len() && chars[i + 1] == '-' {
            while i < chars.len() && chars[i] != '\n' {
                i += 1;
            }
            continue;
        }
        if chars[i] == '/' && i + 1 < chars.len() && chars[i + 1] == '*' {
            i += 2;
            while i + 1 < chars.len() && !(chars[i] == '*' && chars[i + 1] == '/') {
                if chars[i] == '\n' {
                    out.push('\n');
                }
                i += 1;
            }
            if i + 1 < chars.len() {
                i += 2;
            }
            out.push(' ');
            continue;
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

/// 空白を 1 つのスペースへ正規化した大文字 SQL に、破壊的 DDL が含まれるか検査する。
/// 昇格済み（`-- pelway:deferred-promoted`）の移行は許可する。
fn find_destructive_ddl_violations(sql: &str) -> Vec<&'static str> {
    if sql
        .lines()
        .any(|line| line.trim() == "-- pelway:deferred-promoted")
    {
        return Vec::new();
    }
    let cleaned = strip_sql_comments_and_literals(sql);
    let tokens: Vec<String> = cleaned
        .split(|c: char| !c.is_ascii_alphanumeric() && c != '_')
        .filter(|t| !t.is_empty())
        .map(|t| t.to_ascii_uppercase())
        .collect();

    let mut violations = Vec::new();
    for w in tokens.windows(2) {
        if w[0] == "DROP" && w[1] == "TABLE" {
            violations.push("DROP TABLE");
        } else if w[0] == "DROP" && w[1] == "COLUMN" {
            violations.push("DROP COLUMN");
        }
    }
    // `ALTER COLUMN <name> ... SET NOT NULL` または `ALTER COLUMN <name> ... TYPE` を検出する。
    for (idx, tok) in tokens.iter().enumerate() {
        if tok == "ALTER" && tokens.get(idx + 1).map(String::as_str) == Some("COLUMN") {
            let mut j = idx + 2;
            while j < tokens.len() {
                let t = tokens[j].as_str();
                if t == "SET"
                    && tokens.get(j + 1).map(String::as_str) == Some("NOT")
                    && tokens.get(j + 2).map(String::as_str) == Some("NULL")
                {
                    violations.push("ALTER COLUMN ... SET NOT NULL");
                    break;
                }
                if t == "TYPE" {
                    violations.push("ALTER COLUMN ... TYPE");
                    break;
                }
                // 次の ALTER / DROP / ADD 句に到達したらこの ALTER COLUMN の検査を終える。
                if t == "ALTER" || t == "DROP" || t == "ADD" {
                    break;
                }
                j += 1;
            }
        }
    }
    violations
}

/// MIGRATIONS.md が移行規則の必須要素をすべて含むこと。
#[test]
fn migration_rules_document_covers_required_elements() {
    let doc = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/MIGRATIONS.md"))
        .expect("crates/pelway-db/MIGRATIONS.md があること（Issue #223 の受け入れ条件）");
    for required in ["前リリース互換", "deferred", "改名", "待機中の列"] {
        assert!(
            doc.contains(required),
            "MIGRATIONS.md に「{required}」が必要（Issue #223 の受け入れ条件）"
        );
    }
}

/// `migrations/deferred/` の中の SQL は移行ソースに現れないこと。
#[tokio::test]
async fn deferred_subdirectory_is_not_resolved_as_migration() {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/migrations_with_deferred");
    let migrator = sqlx::migrate::Migrator::new(dir)
        .await
        .expect("解決できること");
    let versions: Vec<i64> = migrator.iter().map(|m| m.version).collect();
    assert_eq!(
        versions,
        vec![1],
        "deferred/ の中（version 2）は解決に現れてはならない"
    );
}

/// `crates/pelway-db/migrations/*.sql` の番号が 0001 からの連番で重複が無いこと。
#[test]
fn active_migrations_have_strictly_sequential_unique_versions() {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("migrations");
    let mut versions = Vec::new();
    for entry in std::fs::read_dir(&dir).expect("migrations/ を読めること") {
        let entry = entry.expect("ディレクトリエントリを読めること");
        let path = entry.path();
        if path.is_dir() || path.extension().and_then(|e| e.to_str()) != Some("sql") {
            continue;
        }
        let name = path
            .file_name()
            .and_then(|n| n.to_str())
            .expect("ファイル名が UTF-8 であること");
        let (prefix, _) = name
            .split_once('_')
            .unwrap_or_else(|| panic!("移行ファイル名に `_` が必要: {name}"));
        assert!(
            prefix.len() == 4 && prefix.bytes().all(|b| b.is_ascii_digit()),
            "移行ファイル名の先頭は 4 桁の数字であること: {name}"
        );
        let num: usize = prefix.parse().expect("4 桁の数値であること");
        versions.push((num, name.to_string()));
    }
    versions.sort();
    for (idx, (num, name)) in versions.iter().enumerate() {
        let expected = idx + 1;
        assert_eq!(
            *num, expected,
            "migrations/ の番号は 0001 からの連番で重複が無いこと（期待: {expected:04}, 実際: {name}）"
        );
    }
}

/// `crates/pelway-db/migrations/*.sql` に未注釈の破壊的 DDL が無いこと。
/// 昇格済みの移行には `-- pelway:deferred-promoted` 行を明示する。
#[test]
fn active_migrations_forbid_unannotated_destructive_ddl() {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("migrations");
    let mut violations = Vec::new();
    for entry in std::fs::read_dir(&dir).expect("migrations/ を読めること") {
        let entry = entry.expect("ディレクトリエントリを読めること");
        let path = entry.path();
        if path.is_dir() || path.extension().and_then(|e| e.to_str()) != Some("sql") {
            continue;
        }
        let name = path
            .file_name()
            .and_then(|n| n.to_str())
            .expect("ファイル名が UTF-8 であること");
        let sql = std::fs::read_to_string(&path).expect("SQL ファイルを読めること");
        for v in find_destructive_ddl_violations(&sql) {
            violations.push(format!("{name}: {v}"));
        }
    }
    assert!(
        violations.is_empty(),
        "migrations/ に未注釈の破壊的 DDL がある（migrations/deferred/ に置くか、昇格済みなら `-- pelway:deferred-promoted` を付ける）: {violations:?}"
    );
}

#[test]
fn destructive_ddl_detector_catches_violations_and_allows_safe_or_promoted_sql() {
    // コメント内の記述や通常の追加 DDL は誤検出しない。
    assert!(
        find_destructive_ddl_violations(
            "-- DROP TABLE old_items;\n/* ALTER TABLE x DROP COLUMN y; */\nCREATE TABLE items (id TEXT PRIMARY KEY);"
        )
        .is_empty()
    );
    // 文字列リテラル内の記述も誤検出しない。
    assert!(
        find_destructive_ddl_violations("INSERT INTO notes (body) VALUES ('DROP TABLE demo');")
            .is_empty()
    );
    // 破壊的 DDL をそれぞれ検出できる。
    assert_eq!(
        find_destructive_ddl_violations("DROP TABLE IF EXISTS old_items;"),
        vec!["DROP TABLE"]
    );
    assert_eq!(
        find_destructive_ddl_violations("ALTER TABLE messages DROP COLUMN legacy_flag;"),
        vec!["DROP COLUMN"]
    );
    assert_eq!(
        find_destructive_ddl_violations("ALTER TABLE messages ALTER COLUMN body SET NOT NULL;"),
        vec!["ALTER COLUMN ... SET NOT NULL"]
    );
    assert_eq!(
        find_destructive_ddl_violations("ALTER TABLE messages ALTER COLUMN seq TYPE numeric;"),
        vec!["ALTER COLUMN ... TYPE"]
    );
    // 昇格注釈付きの移行は許可する。
    assert!(
        find_destructive_ddl_violations(
            "-- pelway:deferred-promoted\nALTER TABLE messages DROP COLUMN legacy_flag;"
        )
        .is_empty()
    );
}

/// `migrations/deferred/*.sql` のファイル名が番号付きでないかを検査する。
fn is_numbered_migration_name(name: &str) -> bool {
    let digits = name.bytes().take_while(|b| b.is_ascii_digit()).count();
    if digits == 0 {
        return false;
    }
    matches!(name.as_bytes().get(digits), Some(b'_' | b'-'))
}

/// `migrations/*.sql` の全体から `workspace_id` 列を持つテナント表（`admin_audit_events`
/// を除く）を集め、`ENABLE ROW LEVEL SECURITY`・`FORCE ROW LEVEL SECURITY`・
/// `nullif(current_setting('app.workspace_id', true), '')` ポリシーの有無を検査する。
fn find_tenant_rls_violations(sql: &str) -> Vec<String> {
    let cleaned = strip_sql_comments_and_literals(sql);
    let upper_raw = sql.to_ascii_uppercase();
    let lower_raw = sql.to_ascii_lowercase();
    let mut tenant_tables = Vec::new();

    // `CREATE TABLE [IF NOT EXISTS] [public.]<name> ( ... );` を走査する。
    let mut search_from = 0;
    let upper_clean = cleaned.to_ascii_uppercase();
    while let Some(rel) = upper_clean[search_from..].find("CREATE TABLE") {
        let start = search_from + rel + "CREATE TABLE".len();
        let rest = &cleaned[start..];
        let Some(open_rel) = rest.find('(') else {
            break;
        };
        let header = rest[..open_rel].trim();
        let raw_name = header
            .split_whitespace()
            .last()
            .unwrap_or("")
            .trim_start_matches("public.");
        // 対応する閉じ括弧までを取り出す。
        let body_start = start + open_rel + 1;
        let mut depth = 1usize;
        let mut body_end = body_start;
        for (off, ch) in cleaned[body_start..].char_indices() {
            match ch {
                '(' => depth += 1,
                ')' => {
                    depth -= 1;
                    if depth == 0 {
                        body_end = body_start + off;
                        break;
                    }
                }
                _ => {}
            }
        }
        let body = &cleaned[body_start..body_end].to_ascii_lowercase();
        let is_admin_audit = raw_name.eq_ignore_ascii_case("admin_audit_events");
        let has_workspace_col = body
            .split(|c: char| !c.is_ascii_alphanumeric() && c != '_')
            .any(|t| t == "workspace_id");
        if has_workspace_col && !is_admin_audit && !raw_name.is_empty() {
            tenant_tables.push(raw_name.to_ascii_lowercase());
        }
        search_from = body_end;
    }

    let mut violations = Vec::new();
    for table in tenant_tables {
        let t_up = table.to_ascii_uppercase();
        let t_lo = table.to_ascii_lowercase();
        let enable_pat = format!("ALTER TABLE {t_up} ENABLE ROW LEVEL SECURITY");
        let force_pat = format!("ALTER TABLE {t_up} FORCE ROW LEVEL SECURITY");
        let enable_pub = format!("ALTER TABLE PUBLIC.{t_up} ENABLE ROW LEVEL SECURITY");
        let force_pub = format!("ALTER TABLE PUBLIC.{t_up} FORCE ROW LEVEL SECURITY");
        let normalized_up = upper_raw.split_whitespace().collect::<Vec<_>>().join(" ");
        let normalized_lo = lower_raw.split_whitespace().collect::<Vec<_>>().join(" ");
        if !normalized_up.contains(&enable_pat) && !normalized_up.contains(&enable_pub) {
            violations.push(format!("{table}: missing ENABLE ROW LEVEL SECURITY"));
        }
        if !normalized_up.contains(&force_pat) && !normalized_up.contains(&force_pub) {
            violations.push(format!("{table}: missing FORCE ROW LEVEL SECURITY"));
        }
        let has_policy = normalized_lo.contains(&format!("on {t_lo} "))
            || normalized_lo.contains(&format!("on public.{t_lo} "));
        let has_nullif = normalized_lo
            .contains("nullif(current_setting('app.workspace_id', true), '')")
            || normalized_lo.contains("nullif(current_setting('app.workspace_id',true),'')");
        if !has_policy || !has_nullif {
            violations.push(format!(
                "{table}: missing CREATE POLICY using nullif(current_setting('app.workspace_id', true), '')"
            ));
        }
    }
    violations
}

/// `crates/pelway-db/migrations/deferred/*.sql` に番号付きファイル名を置かないこと。
#[test]
fn deferred_migrations_must_be_unnumbered() {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("migrations/deferred");
    if !dir.is_dir() {
        return;
    }
    let mut bad = Vec::new();
    for entry in std::fs::read_dir(&dir).expect("migrations/deferred/ を読めること") {
        let entry = entry.expect("ディレクトリエントリを読めること");
        let path = entry.path();
        if path.is_dir() || path.extension().and_then(|e| e.to_str()) != Some("sql") {
            continue;
        }
        let name = path
            .file_name()
            .and_then(|n| n.to_str())
            .expect("ファイル名が UTF-8 であること");
        if is_numbered_migration_name(name) {
            bad.push(name.to_string());
        }
    }
    assert!(
        bad.is_empty(),
        "migrations/deferred/ のファイル名には連番を付けない（例: drop-legacy-note.sql）: {bad:?}"
    );
}

#[test]
fn deferred_numbering_detector_catches_numbered_and_allows_descriptive_names() {
    assert!(is_numbered_migration_name("0006_drop_legacy_note.sql"));
    assert!(is_numbered_migration_name("0005-drop-legacy-note.sql"));
    assert!(!is_numbered_migration_name("drop-messages-legacy-note.sql"));
    assert!(!is_numbered_migration_name("drop_audit_retention.sql"));
}

/// `workspace_id` 列を持つ全テナント表に ENABLE/FORCE RLS と nullif ポリシーがあること。
#[test]
fn tenant_tables_enable_and_force_rls_with_nullif_policy() {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("migrations");
    let mut sql_paths: Vec<_> = std::fs::read_dir(&dir)
        .expect("migrations/ を読めること")
        .map(|e| e.expect("ディレクトリエントリを読めること").path())
        .filter(|p| !p.is_dir() && p.extension().and_then(|e| e.to_str()) == Some("sql"))
        .collect();
    sql_paths.sort();
    let combined = sql_paths
        .iter()
        .map(|p| std::fs::read_to_string(p).expect("SQL ファイルを読めること"))
        .collect::<Vec<_>>()
        .join("\n");
    let violations = find_tenant_rls_violations(&combined);
    assert!(
        violations.is_empty(),
        "テナント表の RLS 規約違反: {violations:?}"
    );
}

#[test]
fn tenant_rls_detector_catches_missing_force_or_policy_and_allows_compliant_sql() {
    let bad_sql = "CREATE TABLE items (workspace_id TEXT NOT NULL, id TEXT NOT NULL);\nALTER TABLE items ENABLE ROW LEVEL SECURITY;";
    let v = find_tenant_rls_violations(bad_sql);
    assert!(v.iter().any(|s| s.contains("FORCE ROW LEVEL SECURITY")));
    assert!(v.iter().any(|s| s.contains("CREATE POLICY")));

    let good_sql = "CREATE TABLE items (workspace_id TEXT NOT NULL, id TEXT NOT NULL);\nALTER TABLE items ENABLE ROW LEVEL SECURITY;\nALTER TABLE items FORCE ROW LEVEL SECURITY;\nCREATE POLICY tenant_isolation ON items FOR ALL TO pelway_app USING (workspace_id = nullif(current_setting('app.workspace_id', true), '')) WITH CHECK (workspace_id = nullif(current_setting('app.workspace_id', true), ''));";
    assert!(find_tenant_rls_violations(good_sql).is_empty());

    let admin_sql = "CREATE TABLE admin_audit_events (workspace_id TEXT NOT NULL CHECK (workspace_id = 'admin'));";
    assert!(find_tenant_rls_violations(admin_sql).is_empty());
}
