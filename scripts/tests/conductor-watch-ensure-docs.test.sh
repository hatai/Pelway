#!/usr/bin/env bash
# 手順書とスキルの側の検査: 正本が scripts/conductor-watch-ensure.sh を指すことと、
# .agents/skills と .claude/skills の内容が一致すること。
# ensure の動作は conductor-watch-ensure.test.sh が確かめる（約 1 分かかるため、文書だけの変更では走らせない）。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
has() { grep -q "$2" "$1"; }

check "command-team points to ensure" \
  has "$REPO/.agents/skills/command-team/SKILL.md" "conductor-watch-ensure.sh"
check "runbook points to ensure" \
  has "$REPO/docs/agents/grokbot-runbook.md" "conductor-watch-ensure.sh"
check "skill trees identical" \
  diff -qr "$REPO/.agents/skills" "$REPO/.claude/skills"

if ((${#failures[@]})); then
  printf '\n%d failure(s): %s\n' "${#failures[@]}" "${failures[*]}"
  exit 1
fi
printf '\nall checks passed\n'
