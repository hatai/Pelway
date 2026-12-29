#!/usr/bin/env bash
# スレッドを立てる前の確認（Issue #1778）の正本が runbook にあり、実装スレッドと
# 指揮役スレッドを立てる各手順がそこを参照していることを確かめる存在の確認（wording pin）。
# 手順の意味は評価しない（AGENTS.md「LLM judges」）。意味は PR 本文の引用とレビューで確かめる。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RUNBOOK=docs/agents/grokbot-runbook.md
ASSIGN=.agents/skills/command-team/references/assign.md
REF='スレッドを立てる前の確認'
failures=()

# section <file> <見出しの行> — その見出しから、次の見出しの手前までを出す
section() {
  awk -v s="$2" '
    $0 == s { insec = 1; print; next }
    insec && /^#+ / { exit }
    insec { print }
  ' "$ROOT/$1"
}

# check <file> <見出しの行> <文言...>
check() {
  local file="$1" heading="$2" text p
  shift 2
  text="$(section "$file" "$heading")"
  for p in "$@"; do
    grep -qF -- "$p" <<<"$text" || failures+=("$file「$heading」: $p")
  done
}

check "$RUNBOOK" "### $REF" '通過' '拒否' '到達' '未確認' '.permissions.push' 't3 usage limits' '起動前の確認:'
check "$RUNBOOK" '### 割り当て・停止・再開' "$REF"
check "$RUNBOOK" '### 実装を始める' "$REF"
check "$RUNBOOK" '### 既存の PR ブランチを引き継ぐ' "$REF"
check "$RUNBOOK" '### 利用上限で止まった指揮役の立て直し' "$REF"
check docs/agents/conductor-context.md '## 恒久交代' "$REF"
check docs/agents/command-team-details.md '### 開始のチェック' "$REF"
check .agents/skills/command-team/SKILL.md '## 決まり（毎回守る）' "$REF"
check .agents/skills/command-team/SKILL.md '### 実装のモデルと effort' "$REF"
check "$ASSIGN" '## 実装のモデルと effort' "$REF"
check "$ASSIGN" '### GLM の実装・調査スレッドが止まったとき' "$REF"

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "prelaunch-check-docs: ok"
