#!/usr/bin/env bash
# 指揮役のコンテキスト圧縮の正本（docs/agents/conductor-context.md）の見出しと参照の存在確認（wording pin）。
# 説明の文は固定しない。意味の確認は PR 本文の引用とレビューで行う（AGENTS.md「LLM judges」）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

# check <name> <file> <pattern...> — すべての pattern が file にあれば合格。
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

CC=docs/agents/conductor-context.md

# 正本の節。ほかの文書（invariants.md・principles.md・runbook・command-team）が見出しで参照する。
check canonical_sections "$CC" \
  '## 経路と区切り' \
  '## トリガー（暫定の観測基準）' \
  '## 操作発行時の記録（常時ルール）' \
  '## 圧縮前の外部化チェック（チェックリスト）' \
  '## 復元検証' \
  '## 結果不明の操作の照合' \
  '## 圧縮の結果の区分' \
  '## 予期しない圧縮' \
  '## 恒久交代' \
  '## 導入条件' \
  '## 観測と見直し'

# invariants.md が挙げる 2 つの守り。
check invariant_unknown_result "$CC" \
  '依存する後続操作を止める' \
  '再実行しない'
check invariant_partial_restore "$CC" \
  '部分復旧'

# 正本への入口。
check pointer_command_team .agents/skills/command-team/SKILL.md \
  '## 7. コンテキスト管理' \
  'docs/agents/conductor-context.md'
check pointer_spec docs/superpowers/specs/agent-team.md \
  'skill `command-team` の「コンテキスト管理」'
check pointer_runbook docs/agents/grokbot-runbook.md \
  '復元検証待ち'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "conductor-compaction-docs: ok"
