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

/// ここまでの移行は、ロック待ちの上限と行の書き換えの規則より前に出荷した（#1566）。
const LAST_EXEMPT_VERSION: u32 = 6;

/// ロック待ちの上限に書ける最大の値（ミリ秒）。理由は MIGRATIONS.md の「ロック待ちの上限」。
const MAX_LOCK_TIMEOUT_MS: u64 = 5_000;

/// 行の書き換えとロック待ちの検査で使う字句。語は大文字にそろえる。
#[derive(Clone, Debug, PartialEq)]
enum Tok {
    Word(String),
    /// `'...'` と `$tag$...$tag$` の中身。
    Text(String),
    /// `"..."` の中身。予約語にはならない。
    Quoted(String),
    Sym(char),
}

impl Tok {
    fn is(&self, word: &str) -> bool {
        matches!(self, Tok::Word(w) if w == word)
    }
}

/// `start` から閉じの `quote` までを読み、中身と次の位置を返す。
fn read_quoted(c: &[char], start: usize, quote: char, backslash: bool) -> (String, usize) {
    let (mut text, mut i) = (String::new(), start);
    while i < c.len() {
        if c[i] == quote && c.get(i + 1) != Some(&quote) {
            break;
        }
        if c[i] == quote || (backslash && c[i] == '\\') {
            i += 1;
        }
        text.extend(c.get(i));
        i += 1;
    }
    (text, i + 1)
}

/// `$` で始まる位置がドル引用の開始なら、タグの長さ（両端の `$` を含む）を返す。
fn dollar_tag_len(c: &[char]) -> Option<usize> {
    let name = c[1..]
        .iter()
        .take_while(|x| x.is_alphanumeric() || **x == '_')
        .count();
    let starts_with_digit = c.get(1).is_some_and(|x| x.is_ascii_digit());
    (c.get(name + 1) == Some(&'$') && !starts_with_digit).then_some(name + 2)
}

fn lex(sql: &str) -> Vec<Tok> {
    let c: Vec<char> = sql.chars().collect();
    let (mut out, mut i) = (Vec::new(), 0);
    while i < c.len() {
        let next = c.get(i + 1).copied();
        if c[i].is_whitespace() {
            i += 1;
        } else if c[i] == '-' && next == Some('-') {
            while i < c.len() && c[i] != '\n' {
                i += 1;
            }
        } else if c[i] == '/' && next == Some('*') {
            // PostgreSQL のブロックコメントは入れ子にできる。
            let mut depth = 1;
            i += 2;
            while i < c.len() && depth > 0 {
                match (c[i], c.get(i + 1)) {
                    ('/', Some('*')) => (depth, i) = (depth + 1, i + 2),
                    ('*', Some('/')) => (depth, i) = (depth - 1, i + 2),
                    _ => i += 1,
                }
            }
        } else if c[i] == '\'' {
            // `E'...'` だけがバックスラッシュを特別に扱う。
            let escapes = i > 0
                && matches!(c[i - 1], 'e' | 'E')
                && matches!(out.last(), Some(Tok::Word(w)) if w == "E");
            let (text, end) = read_quoted(&c, i + 1, '\'', escapes);
            out.push(Tok::Text(text));
            i = end;
        } else if c[i] == '"' {
            let (name, end) = read_quoted(&c, i + 1, '"', false);
            out.push(Tok::Quoted(name));
            i = end;
        } else if let Some(len) = (c[i] == '$').then(|| dollar_tag_len(&c[i..])).flatten() {
            let tag = &c[i..i + len];
            let body = i + len;
            let end = (body..c.len())
                .find(|&j| c[j..].starts_with(tag))
                .unwrap_or(c.len());
            out.push(Tok::Text(c[body..end].iter().collect()));
            i = end + len;
        } else if c[i].is_alphanumeric() || c[i] == '_' {
            let start = i;
            while i < c.len() && (c[i].is_alphanumeric() || matches!(c[i], '_' | '$')) {
                i += 1;
            }
            let word: String = c[start..i].iter().collect();
            out.push(Tok::Word(word.to_ascii_uppercase()));
        } else {
            out.push(Tok::Sym(c[i]));
            i += 1;
        }
    }
    out
}

struct Stmt {
    toks: Vec<Tok>,
    in_do: bool,
}

/// `;` で文に分ける。適用時に動く `DO` の本体も、中の文に分けて後ろに並べる。
/// 関数の本体は定義だけで動かないため、中を見ない。
fn statements(sql: &str) -> Vec<Stmt> {
    let split = |sql: &str, in_do: bool| -> Vec<Stmt> {
        lex(sql)
            .split(|t| *t == Tok::Sym(';'))
            .filter(|s| !s.is_empty())
            .map(|s| Stmt {
                toks: s.to_vec(),
                in_do,
            })
            .collect()
    };
    let mut out = Vec::new();
    for stmt in split(sql, false) {
        let bodies: Vec<Stmt> = stmt
            .toks
            .iter()
            .filter(|_| stmt.toks[0].is("DO"))
            .filter_map(|t| match t {
                Tok::Text(body) => Some(split(body, true)),
                _ => None,
            })
            .flatten()
            .collect();
        out.push(stmt);
        out.extend(bodies);
    }
    out
}

/// `toks` のうち、始まりと同じ括弧の深さにある語だけを、囲む括弧が閉じるまで返す。
fn same_depth(toks: &[Tok]) -> Vec<&Tok> {
    let (mut depth, mut out) = (0i32, Vec::new());
    for t in toks {
        match t {
            Tok::Sym('(') => depth += 1,
            Tok::Sym(')') if depth == 0 => break,
            Tok::Sym(')') => depth -= 1,
            _ if depth == 0 => out.push(t),
            _ => {}
        }
    }
    out
}

fn find_row_write_violations(sql: &str) -> Vec<&'static str> {
    let stmts = statements(sql);
    let do_has_loop = stmts
        .iter()
        .any(|s| s.in_do && s.toks.iter().any(|t| t.is("LOOP")));
    let mut violations = Vec::new();
    for Stmt { toks, in_do } in &stmts {
        for (i, tok) in toks.iter().enumerate() {
            let Tok::Word(word) = tok else { continue };
            let rest = &toks[i + 1..];
            let next_is = |w: &str| rest.first().is_some_and(|t| t.is(w));
            let prev_in = |ws: &[&str]| i > 0 && ws.iter().any(|w| toks[i - 1].is(w));
            match word.as_str() {
                // `ON UPDATE SET NULL`・`FOR [NO KEY] UPDATE` は行の書き換えではない。
                // `DO UPDATE` は次の腕で数える。
                "UPDATE"
                    if !prev_in(&["ON", "FOR", "KEY", "DO"])
                        && rest.iter().any(|t| t.is("SET")) =>
                {
                    violations.push("UPDATE ... SET");
                }
                "DO" if next_is("UPDATE") => violations.push("ON CONFLICT DO UPDATE"),
                "DELETE" if next_is("FROM") => violations.push("DELETE FROM"),
                "MERGE" if next_is("INTO") => violations.push("MERGE"),
                "INSERT" if next_is("INTO") => {
                    let level = same_depth(rest);
                    let query_words = ["SELECT", "TABLE", "UNION", "EXCEPT", "INTERSECT"];
                    let from_query = level.iter().any(|t| query_words.iter().any(|w| t.is(w)))
                        || !level.iter().any(|t| t.is("VALUES"));
                    if from_query {
                        violations.push("INSERT ... SELECT");
                    } else if *in_do && do_has_loop {
                        violations.push("LOOP の中の INSERT");
                    }
                }
                "TABLE"
                    if prev_in(&["CREATE", "TEMP", "TEMPORARY", "UNLOGGED"])
                        && same_depth(rest).iter().any(|t| t.is("AS")) =>
                {
                    violations.push("CREATE TABLE ... AS");
                }
                // `CREATE TABLE ... AS` と同じ働き。DO の中では変数への代入になる。
                "SELECT" if !in_do && same_depth(rest).iter().any(|t| t.is("INTO")) => {
                    violations.push("SELECT ... INTO");
                }
                _ => {}
            }
        }
    }
    violations
}

/// 読めるのは、単位なし（ミリ秒）・`ms`・`s` の整数だけ。ほかの書き方は `None`。
fn lock_timeout_ms(value: &Tok) -> Option<u64> {
    let (Tok::Word(v) | Tok::Text(v)) = value else {
        return None;
    };
    let v = v.trim();
    let digits = v.bytes().take_while(u8::is_ascii_digit).count();
    let n: u64 = v[..digits].parse().ok()?;
    match v[digits..].trim() {
        "" | "ms" => Some(n),
        "s" => n.checked_mul(1_000),
        _ => None,
    }
}

fn find_lock_timeout_violations(sql: &str) -> Vec<&'static str> {
    let mut violations = Vec::new();
    // sqlx はファイルの先頭がこの印のとき、トランザクションを張らずに実行する。
    if sql.starts_with("-- no-transaction") {
        violations.push("-- no-transaction では SET LOCAL が効かない");
    }
    let stmts = statements(sql);
    let value = match stmts.first().map(|s| s.toks.as_slice()) {
        Some([set, local, name, eq, value])
            if set.is("SET")
                && local.is("LOCAL")
                && name.is("LOCK_TIMEOUT")
                && (*eq == Tok::Sym('=') || eq.is("TO")) =>
        {
            value
        }
        _ => {
            violations.push("最初の文が SET LOCAL lock_timeout ではない");
            return violations;
        }
    };
    if !lock_timeout_ms(value).is_some_and(|ms| (1..=MAX_LOCK_TIMEOUT_MS).contains(&ms)) {
        violations.push("lock_timeout の値が 1ms から 5s までの整数ではない");
    }
    for Stmt { toks, in_do } in &stmts[1..] {
        let ends_tx = ["COMMIT", "END", "ROLLBACK", "ABORT"]
            .iter()
            .any(|w| toks[0].is(w));
        let resets_all = toks[0].is("RESET") && toks.get(1).is_some_and(|t| t.is("ALL"));
        // `set_config('lock_timeout', ...)` と `"lock_timeout"` も数える。
        let names_setting = toks.iter().any(|t| match t {
            Tok::Word(s) | Tok::Text(s) | Tok::Quoted(s) => s.eq_ignore_ascii_case("lock_timeout"),
            Tok::Sym(_) => false,
        });
        if names_setting || resets_all || (!in_do && ends_tx) {
            violations.push("途中で lock_timeout の効き目を変えている");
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
        .filter(|s| s.starts_with("create policy ") || s.starts_with("alter policy "))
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
        // 出荷済みの移行は書き換えないので、後の移行の ALTER POLICY が置き換えた形を見る。
        let last = policies.iter().rfind(|s| {
            s.contains(&format!(" on {table} ")) || s.contains(&format!(" on public.{table} "))
        });
        // USING の 2 つ目の比較は、行の無い表でも会社の未設定をエラーにするために要る（0009）。
        let policy_ok = last.is_some_and(|s| {
            s.contains(
                "using (workspace_id = current_workspace_id() \
                 and workspace_id = current_setting('app.workspace_id', true))",
            ) && s.contains("with check (workspace_id = current_workspace_id())")
        });
        if !policy_ok {
            violations.push(format!(
                "{table}: missing CREATE POLICY in the form of 0009_rls_require_workspace.sql"
            ));
        }
    }
    violations
}

#[test]
fn migration_rules_document_covers_required_elements() {
    let doc = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/MIGRATIONS.md"))
        .expect("crates/pelway-db/MIGRATIONS.md があること（Issue #223 の受け入れ条件）");
    for required in [
        "前リリース互換",
        "deferred",
        "改名",
        "待機中の列",
        "## ロック待ちの上限",
        "## 行の書き換え",
    ] {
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

/// 規則より後の移行だけに検査を当て、`ファイル名: 違反` を集める。
fn violations_after_exempt(check: fn(&str) -> Vec<&'static str>) -> Vec<String> {
    sql_files_in("migrations")
        .into_iter()
        .filter(|(name, _)| {
            let version = name.split('_').next().and_then(|v| v.parse::<u32>().ok());
            version.is_none_or(|v| v > LAST_EXEMPT_VERSION)
        })
        .flat_map(|(name, path)| {
            let sql = std::fs::read_to_string(&path).expect("SQL 読取可");
            check(&sql).into_iter().map(move |v| format!("{name}: {v}"))
        })
        .collect()
}

#[test]
fn active_migrations_bound_lock_wait() {
    let violations = violations_after_exempt(find_lock_timeout_violations);
    assert!(
        violations.is_empty(),
        "ロック待ちの上限の違反: {violations:?}"
    );
}

#[test]
fn active_migrations_do_not_rewrite_rows() {
    let violations = violations_after_exempt(find_row_write_violations);
    assert!(violations.is_empty(), "行の書き換え: {violations:?}");
}

#[test]
fn lock_timeout_detector_requires_effective_first_statement() {
    for ok in [
        include_str!("fixtures/migrations_with_lock_timeout/9001_add_probe.sql"),
        "-- 説明\n/* SELECT 1; /* 入れ子 */ */\nset local lock_timeout to '5000 ms';\nCREATE TABLE a (id int);",
        "SET LOCAL lock_timeout = 5000; INSERT INTO notes VALUES ('SET lock_timeout = 0');",
        "SET LOCAL lock_timeout = '5s'; DO $$ BEGIN PERFORM 1; END $$;",
    ] {
        assert_eq!(find_lock_timeout_violations(ok), [""; 0], "sql={ok}");
    }
    for bad in [
        "",
        "CREATE TABLE a (id int);",
        "-- SET LOCAL lock_timeout = '5s';\nCREATE TABLE a (id int);",
        "CREATE TABLE a (id int); SET LOCAL lock_timeout = '5s';",
        "SET lock_timeout = '5s';",
        "SET LOCAL statement_timeout = '5s';",
        "SET LOCAL lock_timeout = 0;",
        "SET LOCAL lock_timeout = '0s';",
        "SET LOCAL lock_timeout = '1us';",
        "SET LOCAL lock_timeout = '6s';",
        "SET LOCAL lock_timeout = '1min';",
        "SET LOCAL lock_timeout = DEFAULT;",
        "-- no-transaction\nSET LOCAL lock_timeout = '5s';",
        "SET LOCAL lock_timeout = '5s'; SET LOCAL lock_timeout = 0;",
        "SET LOCAL lock_timeout = '5s'; DO $$ BEGIN SET LOCAL lock_timeout = 0; END $$;",
        "SET LOCAL lock_timeout = '5s'; SET LOCAL \"lock_timeout\" = 0;",
        "SET LOCAL lock_timeout = '5s'; SELECT set_config('lock_timeout', '0', true);",
        "SET LOCAL lock_timeout = '5s'; RESET ALL;",
        "SET LOCAL lock_timeout = '5s'; COMMIT; ALTER TABLE a ADD COLUMN b int;",
    ] {
        assert_eq!(find_lock_timeout_violations(bad).len(), 1, "sql={bad}");
    }
}

#[test]
fn row_write_detector_catches_rewrites_and_allows_seed_rows_and_ddl() {
    for ok in [
        "INSERT INTO roles (id, label) VALUES ('a', 'UPDATE t SET x'), ('b', 'it''s; DELETE FROM t');",
        "INSERT INTO roles VALUES ('a') ON CONFLICT DO NOTHING;",
        "INSERT INTO roles DEFAULT VALUES;",
        "GRANT SELECT, INSERT, UPDATE, DELETE ON a TO b; REVOKE UPDATE, DELETE ON a FROM b;",
        "CREATE POLICY p ON a FOR UPDATE TO b USING (true);",
        "CREATE TABLE a (b int REFERENCES c ON DELETE CASCADE ON UPDATE SET NULL, d int GENERATED ALWAYS AS (b + 1) STORED);",
        "CREATE TRIGGER t BEFORE INSERT OR UPDATE OR DELETE ON a FOR EACH ROW EXECUTE FUNCTION f();",
        "-- UPDATE a SET b = 1;\n/* x /* y */ DELETE FROM a; */ SELECT 1;",
        "COMMENT ON TABLE a IS $c$UPDATE a SET b = 1$c$; COMMENT ON TABLE a IS E'it\\'s; DELETE FROM a';",
        "ALTER TABLE a ADD COLUMN \"delete\" int;",
        // 関数は定義だけで、適用時には動かない。
        "CREATE FUNCTION f() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN UPDATE a SET b = 1; END $$;",
        "DO $$ DECLARE n int; BEGIN SELECT 1 INTO n; PERFORM 1 FROM a FOR NO KEY UPDATE; END $$;",
    ] {
        assert_eq!(find_row_write_violations(ok), [""; 0], "sql={ok}");
    }
    for (sql, want) in [
        ("UPDATE a SET b = 1;", "UPDATE ... SET"),
        ("update only public.\"a\" as x set b = 1", "UPDATE ... SET"),
        ("DELETE /* x */ FROM a;", "DELETE FROM"),
        ("INSERT INTO a SELECT * FROM b;", "INSERT ... SELECT"),
        ("INSERT INTO a (x) (SELECT x FROM b);", "INSERT ... SELECT"),
        ("INSERT INTO a TABLE b;", "INSERT ... SELECT"),
        (
            "INSERT INTO a VALUES (1) UNION ALL SELECT x FROM b;",
            "INSERT ... SELECT",
        ),
        (
            "WITH n AS (INSERT INTO a SELECT 1 RETURNING x) SELECT * FROM n;",
            "INSERT ... SELECT",
        ),
        (
            "WITH d AS (DELETE FROM a RETURNING x) SELECT * FROM d;",
            "DELETE FROM",
        ),
        (
            "MERGE INTO a USING b ON a.x = b.x WHEN MATCHED THEN DO NOTHING;",
            "MERGE",
        ),
        (
            "CREATE UNLOGGED TABLE a (x) AS SELECT x FROM b;",
            "CREATE TABLE ... AS",
        ),
        (
            "CREATE TABLE IF NOT EXISTS a AS SELECT x FROM b;",
            "CREATE TABLE ... AS",
        ),
        (
            "INSERT INTO a VALUES (1) UNION ALL (SELECT x FROM b);",
            "INSERT ... SELECT",
        ),
        ("SELECT x INTO a FROM b;", "SELECT ... INTO"),
        (
            "INSERT INTO a VALUES (1) ON CONFLICT (x) DO UPDATE SET x = 2;",
            "ON CONFLICT DO UPDATE",
        ),
        (
            "DO $x$ BEGIN IF true THEN UPDATE a SET b = 1; END IF; END $x$;",
            "UPDATE ... SET",
        ),
        (
            "DO LANGUAGE plpgsql 'BEGIN DELETE FROM a WHERE b = ''x''; END';",
            "DELETE FROM",
        ),
        (
            "DO $$ BEGIN FOR r IN SELECT x FROM b LOOP INSERT INTO a VALUES (r.x); END LOOP; END $$;",
            "LOOP の中の INSERT",
        ),
    ] {
        assert_eq!(find_row_write_violations(sql), [want], "sql={sql}");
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
fn tenant_tables_enable_and_force_rls_with_workspace_policy() {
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

    let good = "CREATE TABLE items (workspace_id TEXT NOT NULL);\nALTER TABLE items ENABLE ROW LEVEL SECURITY;\nALTER TABLE items FORCE ROW LEVEL SECURITY;\nCREATE POLICY tenant_isolation ON items FOR ALL TO pelway_app USING (workspace_id = current_workspace_id() AND workspace_id = current_setting('app.workspace_id', true)) WITH CHECK (workspace_id = current_workspace_id());";
    assert!(find_tenant_rls_violations(good).is_empty());
    assert!(
        find_tenant_rls_violations("CREATE TABLE admin_audit_events (workspace_id TEXT NOT NULL);")
            .is_empty()
    );

    // 会社が未設定だと空の結果になりうる書き方（#495）は、片方に残っていても断る。
    let quiet = "workspace_id = nullif(current_setting('app.workspace_id', true), '')";
    let check = "workspace_id = current_workspace_id()";
    let using = format!("{check} AND workspace_id = current_setting('app.workspace_id', true)");
    for (using, check, violations) in [
        (quiet, quiet, 1),
        (using.as_str(), quiet, 1),
        (quiet, check, 1),
        (check, check, 1),
        (using.as_str(), check, 0),
    ] {
        let altered = format!(
            "{good}\nALTER POLICY tenant_isolation ON items USING ({using}) WITH CHECK ({check});"
        );
        let found = find_tenant_rls_violations(&altered);
        assert_eq!(found.len(), violations, "{using} / {check}: {found:?}");
    }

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
