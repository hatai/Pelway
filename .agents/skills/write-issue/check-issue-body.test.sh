#!/usr/bin/env bash
# check-issue-body の単体テスト（mktemp -d で閉じて実行）。
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER="$DIR/check-issue-body"
failures=()

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

write_valid() {
  cat >"$1" <<'EOF'
### 目的
AI Bot の応答検査ゲートを検証する。

### 背景・前提
ADR 0015 を前提とする。

### 受け入れ条件
- 検査ゲートが失敗時に拒否する（確かめ方: `cargo test -p pelway-contract --locked`）

### 対象外
UI 表示の改修は対象外。

### 関連情報
- `docs/adr/0015-inspection-gate-fail-closed.md`

### 未決事項
なし

### 規模の見積もり
追加約 80 行

### 採用する方式
なし
EOF
}

expect_rc() {
  local name="$1" want_rc="$2" file="$3" want_text="${4:-}" out rc
  out="$(bash "$HELPER" "$file" 2>&1)"; rc=$?
  if [[ "$rc" != "$want_rc" ]]; then
    failures+=("$name: rc=$rc want=$want_rc out=[$out]")
  elif [[ -n "$want_text" ]] && ! grep -qF -- "$want_text" <<<"$out"; then
    failures+=("$name: missing [$want_text] in [$out]")
  fi
}

# 1. 正常系
write_valid "$tmp/valid.md"
expect_rc "valid" 0 "$tmp/valid.md" "ok"

# 2. 見出し欠落
grep -v '^### 採用する方式$' "$tmp/valid.md" >"$tmp/missing_h.md"
expect_rc "missing_heading" 1 "$tmp/missing_h.md" "missing_heading: ### 採用する方式"

# 3. 空セクション（### 未決事項 のみ空にし、### 採用する方式 は残ることを確認）
awk '
  $0 == "### 未決事項" { print; skip=1; next }
  skip && /^### / { skip=0 }
  !skip { print }
' "$tmp/valid.md" >"$tmp/empty_sec.md"
out="$(bash "$HELPER" "$tmp/empty_sec.md" 2>&1)"; rc=$?
if [[ "$rc" != "1" ]] || ! grep -qF "empty_section: ### 未決事項" <<<"$out" || grep -qF "empty_section: ### 採用する方式" <<<"$out"; then
  failures+=("empty_section: rc=$rc out=[$out]")
fi

# 4. 受け入れ条件に検証方法が無い
sed 's/（確かめ方: `cargo test -p pelway-contract --locked`）//' "$tmp/valid.md" >"$tmp/no_verify.md"
expect_rc "no_verify" 1 "$tmp/no_verify.md" "acceptance_missing_verification"

# 4b. 受け入れ条件の 2 行目の箇条書きだけ検証手掛かりが欠けている
awk '{ print; if ($0 ~ /^- 検査ゲートが/) print "- 別の条件に手掛かりが無い" }' "$tmp/valid.md" >"$tmp/partial_verify.md"
expect_rc "partial_verify" 1 "$tmp/partial_verify.md" "acceptance_missing_verification"

# 5. GLOSSARY 禁止表記
sed 's/AI Bot/AI社員/' "$tmp/valid.md" >"$tmp/bad_term.md"
expect_rc "glossary_forbidden" 1 "$tmp/bad_term.md" "glossary_forbidden"

# 6. stdin 入力も動作すること
out="$(bash "$HELPER" <"$tmp/valid.md" 2>&1)"; rc=$?
if [[ "$rc" != 0 || "$out" != "ok" ]]; then
  failures+=("stdin_valid: rc=$rc out=[$out]")
fi

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "check-issue-body: ok"
