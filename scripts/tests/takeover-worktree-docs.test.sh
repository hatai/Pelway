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

CT_REF=.agents/skills/command-team/references/handling.md
II_REF=.agents/skills/implement-issue/references
RB=docs/agents/grokbot-runbook.md

check runbook_takeover "$RB" \
  '### 既存の PR ブランチを引き継ぐ' \
  '"type": "worktree", "baseRef": "origin/<PRブランチ>", "branch": "<PRブランチ>-r<N>", "startFromOrigin": true' \
  '--worktree origin/<PRブランチ> --branch <PRブランチ>-r<N>' \
  'git branch --set-upstream-to=origin/<PRブランチ>' \
  'git push origin HEAD:<PRブランチ>' \
  '`existing_worktree`）は引き継ぎに使わない' \
  '`delegate_task`' \
  'ほかの作成者のコメントは読まない' \
  '止まったスレッドの `branch` は使わない' \
  'agent/<Issue 番号>-' \
  'git push origin HEAD:agent/investigate-<slug>' \
  'push 先は照合済みの `<PRブランチ>`' \
  '`implement_thread`'

# 送り先の照合・調査の報告 PR の送り先の本文範囲に限定して検査する（他節の参照だけでは通らない）
send_target_body="$(awk '/^送り先の照合:/{f=1} /^調査スレッド（ブランチが/{f=0} f' "$ROOT/$RB")"
for p in \
  '送り先の照合:' \
  'isCrossRepository' \
  '`t3 thread list`' \
  '`t3_thread_read`' \
  'headRefName' \
  '引き継ぎ済み' \
  '対象外' \
  '確認待ち' \
  '調査の報告 PR の送り先:' \
  'agent/investigate-' \
  'app/pelway-dev'; do
  if ! grep -qF -- "$p" <<<"$send_target_body"; then
    failures+=("runbook_send_target: $RB の送り先の照合本文に無い: $p")
  fi
done

check implement_issue_push_pointer "$II_REF/push.md" \
  '既存の PR ブランチを引き継ぐ' \
  'HEAD:<PRブランチ>' \
  '照合済みの元の PR ブランチ' \
  '`agent/investigate-<slug>`'

check command_team_push .agents/skills/command-team/references/assign.md \
  'git push origin HEAD:agent/<Issue番号>-<slug>' \
  'git push origin HEAD:agent/investigate-<slug>'

check command_team_pointer "$CT_REF" \
  '既存の PR ブランチを引き継ぐ'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "takeover-worktree-docs: ok"
