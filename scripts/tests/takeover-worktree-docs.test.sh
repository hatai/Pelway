#!/usr/bin/env bash
# 既存の PR ブランチの引き継ぎ手順（Issue #644）の構造・識別子の存在確認（wording pin）。
# 長い文章の丸ごと引用は避け、節見出し・コマンド形・marker・主要契約のアンカーだけを確かめる。
# 意味や整合性の評価は PR 本文の引用とレビューで行う（AGENTS.md「LLM judges」）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

check() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if ! grep -qF -- "$p" "$ROOT/$file"; then
      failures+=("$name: $file に無い: $p")
    fi
  done
}

CT=.agents/skills/command-team/SKILL.md
II=.agents/skills/implement-issue/SKILL.md
RB=docs/agents/grokbot-runbook.md

check runbook_takeover "$RB" \
  '### 既存の PR ブランチを引き継ぐ' \
  '"type": "worktree", "baseRef": "origin/<PRブランチ>", "branch": "<PRブランチ>-r<N>", "startFromOrigin": true' \
  '--worktree origin/<PRブランチ> --branch <PRブランチ>-r<N>' \
  'git branch --set-upstream-to=origin/<PRブランチ>' \
  'scripts/agent-gh dev git push origin HEAD:<PRブランチ>' \
  '`existing_worktree`' \
  '`delegate_task`' \
  'pelway-dev[bot]' \
  'agent/<Issue 番号>-' \
  '`implement_thread`'

check runbook_send_target "$RB" \
  '送り先の照合' \
  'isCrossRepository' \
  '`t3 thread list`' \
  '`t3_thread_read`' \
  'headRefName' \
  '引き継ぎ済み' \
  '対象外' \
  '確認待ち' \
  '調査の報告 PR の送り先' \
  'agent/investigate-' \
  'app/pelway-dev' \
  'Draft の報告 PR'

check details_takeover docs/agents/implement-issue-details.md \
  '既存の PR ブランチを引き継ぐ' \
  'scripts/agent-gh dev git push origin HEAD:<PRブランチ>'

check implement_issue_pointer "$II" \
  '既存の PR ブランチを引き継ぐ' \
  'HEAD:<PRブランチ>'

check command_team_pointer "$CT" \
  '既存の PR ブランチを引き継ぐ'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "takeover-worktree-docs: ok"
