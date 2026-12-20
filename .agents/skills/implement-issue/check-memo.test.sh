#!/usr/bin/env bash
# check-memo の単体テスト（mktemp -d で閉じて実行）。
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER="$DIR/check-memo"
failures=()

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat >"$tmp/valid.md" <<'EOF'
# Issue #999 の作業ログ

## 失敗の筋（実装前）
- 入力が空のとき失敗する。確かめ方: `cargo test`

## 失敗の筋（round 1 の最終）
- 入力が空のとき失敗する。確かめ方: `cargo test`

## 実装者メモ（round 1）

対象 head: abcdef1234567890

1. 詰まった箇所: `crates/pelway-db/tests/migration_rules.rs`: コメント除外の正規化で手間取った
2. 曖昧だった文: 「番号は移動時に付く」（`crates/pelway-db/MIGRATIONS.md`）
3. 仮定と解釈: `deferred/` は非連番のみ受け付けると解釈した
4. 足りなかった情報・検証手段: 既存テストに `deferred/` 名前の検査が無かった
5. 改善案: `crates/pelway-db/tests/migration_rules.rs` に非連番検査を追加する

使ったスキル: なし
EOF

expect_rc() {
  local name="$1" want_rc="$2" want_text="$3"
  shift 3
  local out rc
  out="$(bash "$HELPER" "$@" 2>&1)"; rc=$?
  if [[ "$rc" != "$want_rc" ]]; then
    failures+=("$name: rc=$rc want=$want_rc out=[$out]")
  elif [[ -n "$want_text" ]] && ! grep -qF -- "$want_text" <<<"$out"; then
    failures+=("$name: missing [$want_text] in [$out]")
  fi
}

expect_rc "valid_default" 0 "ok" "$tmp/valid.md"
expect_rc "valid_with_flags" 0 "ok" --round 1 --require-failure-modes "$tmp/valid.md"

sed 's/「番号は移動時に付く」/番号の扱い/' "$tmp/valid.md" >"$tmp/no_quote.md"
expect_rc "no_quote" 1 "missing_quote_in_item2" "$tmp/no_quote.md"

sed 's/`crates\/pelway-db\/tests\/migration_rules.rs`: コメント除外の正規化で手間取った/特になし/' "$tmp/valid.md" >"$tmp/filler.md"
expect_rc "filler_item1" 1 "empty_or_filler_item: 1. 詰まった箇所:" "$tmp/filler.md"

grep -v '^使ったスキル:' "$tmp/valid.md" >"$tmp/no_skills.md"
expect_rc "no_skills" 1 "missing_used_skills" "$tmp/no_skills.md"

grep -v '^## 失敗の筋' "$tmp/valid.md" >"$tmp/no_fm.md"
expect_rc "no_fm" 1 "missing_failure_modes_before" --require-failure-modes "$tmp/no_fm.md"

expect_rc "missing_round" 1 "missing_memo_heading" --round 9 "$tmp/valid.md"

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "check-memo: ok"
