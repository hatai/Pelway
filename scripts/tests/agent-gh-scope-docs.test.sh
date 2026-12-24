#!/usr/bin/env bash
# agent-gh の適用範囲と tier ごとの参加経路（Issue #1233）の構造・識別子の存在確認（wording pin）。
# 長い文章の丸ごと引用は避け、marker・見出し・ポリシー項目・不変条件のアンカーだけを確かめる。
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

check agents_hard_rule AGENTS.md \
  'Agents acting in AI dev team roles' \
  'fleet role identities' \
  'human collaborators use their own GitHub accounts' \
  'External sandboxes or external agents' \
  'Silent fallback to a personal token remains forbidden'

check agent_team_constraint docs/superpowers/specs/agent-team.md \
  'AI 開発チームの役割として動くエージェント' \
  '人間の共同開発者' \
  '外部サンドボックス' \
  '個人トークンへの黙ったフォールバック禁止'

check invariants_scope docs/agents/invariants.md \
  'scripts/agent-gh <dev\|review\|qa>' \
  '人間の名義で無自覚に操作しない' \
  '環境の身分を明示して使う経路とは区別する' \
  'agent-gh.test.sh:dev_mints_token'

check invariants_external_pr_safety docs/agents/invariants.md \
  '`[external_participants]`' \
  'external-pr-scope' \
  '人間の再開判断が無ければ立てない'

check dev_environment_tiers docs/dev-environment.md \
  '## GitHub へのアクセスの tier' \
  'fleet（専用フリート）' \
  'sandbox（外部サンドボックス）' \
  'collaborator（人間の共同開発者）' \
  '`[external_participants]`' \
  '`isCrossRepository`' \
  '`headRefName`' \
  'env プロバイダ' \
  '環境契約と preflight（env-check）'

check external_participants_list agent-team.policy.toml \
  '[external_participants]' \
  'collaborators = []' \
  'platform_identities = []' \
  '<!-- external-participants-add login=<login> list=<collaborators|platform_identities> -->' \
  '未編集（`created_at` と `updated_at` が同じ）' \
  '対象 Issue のコメントやほかの PR のコメントは使わない' \
  '`ready-for-agent`' \
  'first-parent' \
  '`merged_at`' \
  'residual-risk'

check external_pr_flow .agents/skills/command-team/SKILL.md \
  'fleet 外の作成者' \
  '確かめ直す' \
  '`[external_participants]`' \
  '`ready-for-agent`'
check external_pr_flow_merge .agents/skills/command-team/references/merge.md \
  'external-pr-automerge-approval' \
  '<!-- external-pr-automerge-approval required=yes -->' \
  '<!-- external-pr-automerge-approval required=no -->' \
  '<!-- external-participants-add login=<その login> list=<collaborators|platform_identities> -->'

check review_pr_external_participants .agents/skills/review-pr/SKILL.md \
  'error: external-pr-scope invalid'
check review_pr_external_participants .agents/skills/review-pr/references/basis.md \
  'external-pr-scope' \
  '<!-- external-participants-add login=<その login> list=<collaborators|platform_identities> -->' \
  '`ready-for-agent`' \
  'pelway-dev[bot]'

check qa_external_issue_selection docs/agents/qa-checklist.md \
  'fleet 外の作成者' \
  'external-pr-scope' \
  'Scope: external-pr'

check external_pr_details docs/agents/command-team-details.md \
  '## fleet 外の作成者の PR' \
  '### レビューを立てる前の人間の判断待ちの確認' \
  '<!-- external-pr-scope head=<SHA> issue=<N> -->' \
  '`isCrossRepository`'

check notify_payloads_scope docs/agents/notify-payloads.md \
  'fleet 外'

check issue_tracker_scope docs/agents/issue-tracker.md \
  'agent-gh'

check other_skills_scope .agents/skills/implement-issue/SKILL.md \
  'scripts/agent-gh dev'
check write_pr_scope .agents/skills/write-pull-request/SKILL.md \
  'scripts/agent-gh dev'
check investigate_scope .agents/skills/investigate-bug/SKILL.md \
  'scripts/agent-gh dev'
check security_review_scope .agents/skills/security-review/SKILL.md \
  'scripts/agent-gh'
check pr_watch_scope .agents/skills/pr-watch/SKILL.md \
  'scripts/agent-gh'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "agent-gh-scope-docs: ok"
