#!/usr/bin/env bash
# レビュー担当が専用 home の外の指示ファイルを読まない設定と測定手順の
# 必須文言を固定する wording pin。意味の判断は LLM judge / レビューに委ねる。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

check() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if ! grep -qF "$p" "$ROOT/$file"; then
      failures+=("$name: $file に無い: $p")
    fi
  done
}

check docs docs/dev-environment.md \
  '専用 HOME' \
  'claude-review-home' \
  'codex-review-home' \
  'review-context-scan' \
  'instructions attachment' \
  'skills_instructions' \
  '外部経路' \
  'syncClaudeAiPlugins' \
  'syncClaudeAiSkills' \
  'plugin skill' \
  'synced skill' \
  '"claudeMdExcludes": ["/home/hatai/.claude/**"]' \
  'Read(//home/hatai/.config/fnox/**)' \
  'Read ツールで' \
  'bundled skill の名前と digest'

check scan_script scripts/review-context-scan \
  'external instruction file:' \
  'external skill root:' \
  'external plugin skill:' \
  'external synced skill:' \
  'result=clean' \
  'BUNDLED_CLAUDE_SKILL_DIGESTS'

check scan_test scripts/tests/review-context-scan.test.sh \
  '/home/hatai/.claude/CLAUDE.md' \
  '/home/hatai/.agents/skills'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "review-external-instructions-docs: ok"
