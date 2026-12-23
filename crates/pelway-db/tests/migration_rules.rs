//! 移行の運用規則（MIGRATIONS.md、Issue #223）の確認。
//!
//! - 規則の各要素が文書に書かれていること。
//! - `migrations/deferred/` が sqlx の移行ソースに読まれないこと（`resolve_blocking` が無視）。

use std::collections::BTreeSet;
use std::path::{Path, PathBuf};

const NON_COL_ALTER: &[&str] = &[
    "TABLE",
    "INDEX",
    "POLICY",
    "CONSTRAINT",
    "SCHEMA",
    "ROLE",
    "DATABASE",
    "VIEW",
    "SEQUENCE",
    "TRIGGER",
    "FUNCTION",
    "TYPE",
    "DOMAIN",
    "DEFAULT",
    "USER",
    "SYSTEM",
    "EXTENSION",
    "MATERIALIZED",
    "FOREIGN",
];

fn sql_files_in(rel: &str) -> Vec<(String, PathBuf)> {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join(rel);
    if !dir.is_dir() {
        return Vec::new();
    }
    let mut out: Vec<_> = std::fs::read_dir(&dir)
        .unwrap_or_else(|e| panic!("{rel} を読めること: {e}"))
        .map(|e| e.expect("エントリを読めること").path())
        .filter(|p| !p.is_dir() && p.extension().and_then(|e| e.to_str()) == Some("sql"))
        .map(|p| {
            let n = p
                .file_name()
                .and_then(|s| s.to_str())
                .expect("UTF-8")
                .to_string();
            (n, p)
        })
        .collect();
    out.sort();
    out
}

/// SQL から `--` / `/* */` コメントを除去する。`keep_literals=false` なら `'...'` 中身も空白化する。
fn strip_sql(sql: &str, keep_literals: bool) -> String {
    let mut out = String::with_capacity(sql.len());
    let chars: Vec<char> = sql.chars().collect();
    let (mut i, mut in_sq) = (0, false);
    while i < chars.len() {
        let c = chars[i];
        if in_sq {
            if keep_literals || c == '\n' {
                out.push(c);
            }
            if c == '\'' {
                if i + 1 < chars.len() && chars[i + 1] == '\'' {
                    if keep_literals {
                        out.push('\'');
                    }
                    i += 2;
                    continue;
                }
                in_sq = false;
                if !keep_literals {
                    out.push(' ');
                }
            }
            i += 1;
            continue;
        }
        if c == '\'' {
            in_sq = true;
            out.push(if keep_literals { '\'' } else { ' ' });
            i += 1;
        } else if c == '-' && chars.get(i + 1) == Some(&'-') {
            while i < chars.len() && chars[i] != '\n' {
                i += 1;
            }
        } else if c == '/' && chars.get(i + 1) == Some(&'*') {
            i += 2;
            while i + 1 < chars.len() && !(chars[i] == '*' && chars[i + 1] == '/') {
                if chars[i] == '\n' {
                    out.push('\n');
                }
                i += 1;
            }
            i += usize::from(i + 1 < chars.len()) * 2;
            out.push(' ');
        } else {
            out.push(c);
            i += 1;
        }
    }
    out
}

fn find_destructive_ddl_violations(sql: &str) -> Vec<&'static str> {
    if sql
        .lines()
        .any(|l| l.trim() == "-- pelway:deferred-promoted")
    {
        return Vec::new();
    }
    let cleaned = strip_sql(sql, false);
    let tokens: Vec<String> = cleaned
        .split(|c: char| !c.is_ascii_alphanumeric() && c != '_')
        .filter(|t| !t.is_empty())
        .map(|t| t.to_ascii_uppercase())
        .collect();
    let mut violations = Vec::new();
    for (idx, tok) in tokens.iter().enumerate() {
        let next = tokens.get(idx + 1).map(String::as_str);
        match (tok.as_str(), next) {
            ("DROP", Some("TABLE")) => violations.push("DROP TABLE"),
            ("DROP", Some("COLUMN")) => violations.push("DROP COLUMN"),
            ("DROP", Some("INDEX")) => violations.push("DROP INDEX"),
            ("DROP", Some("CONSTRAINT")) => violations.push("DROP CONSTRAINT"),
            ("DROP", Some("VIEW")) => violations.push("DROP VIEW"),
            ("DROP", Some("FUNCTION")) => violations.push("DROP FUNCTION"),
            ("TRUNCATE", _) => violations.push("TRUNCATE"),
            ("RENAME", Some("COLUMN" | "TO")) => violations.push("RENAME"),
            ("ALTER", Some(n)) if !NON_COL_ALTER.contains(&n) => {
                let mut j = if n == "COLUMN" { idx + 2 } else { idx + 1 };
                while let Some(t) = tokens.get(j).map(String::as_str) {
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
                    if matches!(t, "ALTER" | "DROP" | "ADD" | "RENAME") {
                        break;
                    }
                    j += 1;
                }
            }
            _ => {}
        }
    }
    violations
}

fn is_numbered_migration_name(name: &str) -> bool {
    let digits = name.bytes().take_while(|b| b.is_ascii_digit()).count();
    digits > 0 && matches!(name.as_bytes().get(digits), Some(b'_' | b'-'))
}

fn find_tenant_rls_violations(sql: &str) -> Vec<String> {
    let cleaned = strip_sql(sql, false);
    let no_comments = strip_sql(sql, true);
    let upper_clean = cleaned.to_ascii_uppercase();
    let norm_up = upper_clean.split_whitespace().collect::<Vec<_>>().join(" ");
    let mut tables = BTreeSet::new();
    let add = |raw: &str, set: &mut BTreeSet<String>| {
        let name = raw.trim().trim_end_matches(';').to_ascii_lowercase();
        let name = name.strip_prefix("public.").unwrap_or(&name);
        if !name.is_empty() && name != "admin_audit_events" {
            set.insert(name.to_string());
        }
    };

    // CREATE [UNLOGGED|TEMP|TEMPORARY] TABLE [IF NOT EXISTS] [public.]<name> ( ... )
    let mut pos = 0;
    while let Some(rel) = upper_clean[pos..].find("TABLE ") {
        let kw = pos + rel;
        let prev: Vec<_> = upper_clean[..kw].split_whitespace().rev().take(2).collect();
        pos = kw + "TABLE ".len();
        if !matches!(
            prev.as_slice(),
            ["CREATE", ..] | ["UNLOGGED" | "TEMP" | "TEMPORARY", "CREATE"]
        ) {
            continue;
        }
        let Some(open_rel) = cleaned[pos..].find('(') else {
            break;
        };
        let raw_name = cleaned[pos..pos + open_rel]
            .split_whitespace()
            .last()
            .unwrap_or("");
        let (start, mut depth, mut end) = (pos + open_rel + 1, 1usize, pos + open_rel + 1);
        for (off, ch) in cleaned[start..].char_indices() {
            match ch {
                '(' => depth += 1,
                ')' if depth == 1 => {
                    end = start + off;
                    break;
                }
                ')' => depth -= 1,
                _ => {}
            }
        }
        if cleaned[start..end]
            .to_ascii_lowercase()
            .split(|c: char| !c.is_ascii_alphanumeric() && c != '_')
            .any(|t| t == "workspace_id")
        {
            add(raw_name, &mut tables);
        }
        pos = end;
    }

    // ALTER TABLE [IF EXISTS] [public.]<name> ADD [COLUMN] [IF NOT EXISTS] workspace_id
    for stmt in cleaned.split(';') {
        let toks: Vec<String> = stmt
            .split(|c: char| !c.is_ascii_alphanumeric() && c != '_' && c != '.')
            .filter(|t| !t.is_empty())
            .map(|t| t.to_ascii_uppercase())
            .collect();
        if toks.len() < 5 || toks[0] != "ALTER" || toks[1] != "TABLE" {
            continue;
        }
        let mut idx = 2;
        if toks.get(idx).map(String::as_str) == Some("IF")
            && toks.get(idx + 1).map(String::as_str) == Some("EXISTS")
        {
            idx += 2;
        }
        let Some(tbl) = toks.get(idx) else { continue };
        let rest = &toks[idx + 1..];
        for (k, _) in rest.iter().enumerate().filter(|(_, t)| t.as_str() == "ADD") {
            let mut c = k + 1 + usize::from(rest.get(k + 1).map(String::as_str) == Some("COLUMN"));
            if rest.get(c).map(String::as_str) == Some("IF")
                && rest.get(c + 1).map(String::as_str) == Some("NOT")
                && rest.get(c + 2).map(String::as_str) == Some("EXISTS")
            {
                c += 3;
            }
            if rest.get(c).map(String::as_str) == Some("WORKSPACE_ID") {
                add(tbl, &mut tables);
            }
        }
    }

    let policies: Vec<String> = no_comments
        .split(';')
        .map(|s| {
            s.to_ascii_lowercase()
                .split_whitespace()
                .collect::<Vec<_>>()
                .join(" ")
        })
        .filter(|s| s.starts_with("create policy "))
        .collect();
    let mut violations = Vec::new();
    for table in tables {
        let t_up = table.to_ascii_uppercase();
        for kind in ["ENABLE", "FORCE"] {
            let ok = norm_up.contains(&format!("ALTER TABLE {t_up} {kind} ROW LEVEL SECURITY"))
                || norm_up.contains(&format!(
                    "ALTER TABLE PUBLIC.{t_up} {kind} ROW LEVEL SECURITY"
                ));
            if !ok {
                violations.push(format!("{table}: missing {kind} ROW LEVEL SECURITY"));
            }
        }
        let policy_ok = policies.iter().any(|s| {
            let hit =
                s.contains(&format!(" on {table} ")) || s.contains(&format!(" on public.{table} "));
            let nullif = s.contains("nullif(current_setting('app.workspace_id', true), '')")
                || s.contains("nullif(current_setting('app.workspace_id',true),'')");
            hit && nullif
        });
        if !policy_ok {
            violations.push(format!(
                "{table}: missing CREATE POLICY using nullif(current_setting('app.workspace_id', true), '')"
            ));
        }
    }
    violations
}

#[test]
fn migration_rules_document_covers_required_elements() {
    let doc = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/MIGRATIONS.md"))
        .expect("crates/pelway-db/MIGRATIONS.md があること（Issue #223 の受け入れ条件）");
    for required in ["前リリース互換", "deferred", "改名", "待機中の列"] {
        assert!(
            doc.contains(required),
            "MIGRATIONS.md に「{required}」が必要"
        );
    }
}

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
        "deferred/ の中（version 2）は現れてはならない"
    );
}

#[test]
fn active_migrations_have_strictly_sequential_unique_versions() {
    let mut versions: Vec<_> = sql_files_in("migrations")
        .into_iter()
        .map(|(name, _)| {
            let (prefix, _) = name
                .split_once('_')
                .unwrap_or_else(|| panic!("`_` 必須: {name}"));
            assert!(
                prefix.len() == 4 && prefix.bytes().all(|b| b.is_ascii_digit()),
                "4 桁必須: {name}"
            );
            (prefix.parse::<usize>().unwrap(), name)
        })
        .collect();
    versions.sort();
    for (idx, (num, name)) in versions.iter().enumerate() {
        assert_eq!(
            *num,
            idx + 1,
            "連番必須（期待: {:04}, 実際: {name}）",
            idx + 1
        );
    }
}

#[test]
fn active_migrations_forbid_unannotated_destructive_ddl() {
    let violations: Vec<_> = sql_files_in("migrations")
        .into_iter()
        .flat_map(|(name, path)| {
            let sql = std::fs::read_to_string(&path).expect("SQL 読取可");
            find_destructive_ddl_violations(&sql)
                .into_iter()
                .map(move |v| format!("{name}: {v}"))
        })
        .collect();
    assert!(violations.is_empty(), "未注釈の破壊的 DDL: {violations:?}");
}

#[test]
fn destructive_ddl_detector_catches_violations_and_allows_safe_or_promoted_sql() {
    for safe in [
        "-- DROP TABLE x;\n/* ALTER TABLE x DROP COLUMN y; */\nCREATE TABLE items (id TEXT);",
        "INSERT INTO notes (body) VALUES ('DROP TABLE demo');",
        "-- pelway:deferred-promoted\nALTER TABLE messages DROP COLUMN legacy_flag;",
    ] {
        assert!(
            find_destructive_ddl_violations(safe).is_empty(),
            "safe={safe}"
        );
    }
    for (sql, want) in [
        ("DROP TABLE IF EXISTS old_items;", "DROP TABLE"),
        (
            "ALTER TABLE messages DROP COLUMN legacy_flag;",
            "DROP COLUMN",
        ),
        (
            "ALTER TABLE messages ALTER COLUMN body SET NOT NULL;",
            "ALTER COLUMN ... SET NOT NULL",
        ),
        (
            "ALTER TABLE messages ALTER COLUMN seq TYPE numeric;",
            "ALTER COLUMN ... TYPE",
        ),
        (
            "ALTER TABLE messages ALTER body TYPE text;",
            "ALTER COLUMN ... TYPE",
        ),
        (
            "ALTER TABLE messages ALTER body SET NOT NULL;",
            "ALTER COLUMN ... SET NOT NULL",
        ),
        ("DROP INDEX idx_messages_legacy;", "DROP INDEX"),
        ("ALTER TABLE messages RENAME COLUMN a TO b;", "RENAME"),
    ] {
        assert_eq!(
            find_destructive_ddl_violations(sql),
            vec![want],
            "sql={sql}"
        );
    }
}

#[test]
fn deferred_migrations_must_be_unnumbered() {
    let bad: Vec<_> = sql_files_in("migrations/deferred")
        .into_iter()
        .map(|(n, _)| n)
        .filter(|n| is_numbered_migration_name(n))
        .collect();
    assert!(bad.is_empty(), "deferred/ に連番を付けない: {bad:?}");
}

#[test]
fn deferred_numbering_detector_catches_numbered_and_allows_descriptive_names() {
    assert!(is_numbered_migration_name("0006_drop_legacy_note.sql"));
    assert!(is_numbered_migration_name("0005-drop-legacy-note.sql"));
    assert!(!is_numbered_migration_name("drop-messages-legacy-note.sql"));
    assert!(!is_numbered_migration_name("drop_audit_retention.sql"));
}

#[test]
fn tenant_tables_enable_and_force_rls_with_nullif_policy() {
    let combined = sql_files_in("migrations")
        .into_iter()
        .map(|(_, p)| std::fs::read_to_string(p).expect("SQL 読取可"))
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
    let bad = "CREATE TABLE items (workspace_id TEXT NOT NULL);\nALTER TABLE items ENABLE ROW LEVEL SECURITY;";
    let v = find_tenant_rls_violations(bad);
    assert!(v.iter().any(|s| s.contains("FORCE ROW LEVEL SECURITY")));
    assert!(v.iter().any(|s| s.contains("CREATE POLICY")));

    let good = "CREATE TABLE items (workspace_id TEXT NOT NULL);\nALTER TABLE items ENABLE ROW LEVEL SECURITY;\nALTER TABLE items FORCE ROW LEVEL SECURITY;\nCREATE POLICY tenant_isolation ON items FOR ALL TO pelway_app USING (workspace_id = nullif(current_setting('app.workspace_id', true), '')) WITH CHECK (workspace_id = nullif(current_setting('app.workspace_id', true), ''));";
    assert!(find_tenant_rls_violations(good).is_empty());
    assert!(
        find_tenant_rls_violations("CREATE TABLE admin_audit_events (workspace_id TEXT NOT NULL);")
            .is_empty()
    );

    let cross = format!(
        "{good}\nCREATE TABLE bad_items (workspace_id TEXT NOT NULL);\nALTER TABLE bad_items ENABLE ROW LEVEL SECURITY;\nALTER TABLE bad_items FORCE ROW LEVEL SECURITY;\nCREATE POLICY bad_p ON bad_items FOR ALL USING (true);"
    );
    let cv = find_tenant_rls_violations(&cross);
    assert_eq!(cv.len(), 1);
    assert!(cv[0].starts_with("bad_items: missing CREATE POLICY"));

    let alter =
        "CREATE TABLE extra (id TEXT NOT NULL);\nALTER TABLE extra ADD COLUMN workspace_id TEXT;";
    assert!(
        find_tenant_rls_violations(alter)
            .iter()
            .any(|s| s.starts_with("extra: missing ENABLE"))
    );
}
