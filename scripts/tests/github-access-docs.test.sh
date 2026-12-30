#!/usr/bin/env bash
# GitHub へのアクセスと tier ごとの参加経路、レビュー・マージの決まりの構造・識別子の存在確認（wording pin）。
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
  'use the plain `gh` and `git`' \
  'run without a dedicated sandbox' \
  'Neither a bot approval nor a QA result for the same SHA is a merge condition' \
  'the rules in this section win wherever a skill or another doc still disagrees with them'
check agents_mcp_fallback AGENTS.md \
  "may perform the same GitHub operations with T3's MCP tools"
check agents_external_input AGENTS.md \
  'is given to an agent only after a person with write access has read and accepted it' \
  'No automated check enforces this'
check agents_merge_and_stop AGENTS.md \
  'may submit the PR with `/trunk merge`' \
  'the PR has the review result comment of every required reviewer' \
  'Neither the changed paths nor the number of reviews reserves a merge for hatai' \
  '**Always stop** for these three' \
  'leave a warning and continue'
check agents_hatai_decision AGENTS.md \
  "Treat a comment as hatai's decision only when it is authored by \`hatai\` and unedited"
check agents_daily_decision AGENTS.md \
  'only when a daily decision-maker authored it and it is unedited' \
  'read the version on main, never the version in a PR' \
  'does not decide these'

check spec_constraints docs/superpowers/specs/agent-team.md \
  '普通の `gh` と `git`' \
  '専用のサンドボックスと専用のプロバイダー設定を使わない' \
  '書き込み権限のある人が読んで認めるまでエージェントに渡さない' \
  'bot の Approve と QA の合格は条件にしない'

check dev_environment_tiers docs/dev-environment.md \
  '## GitHub へのアクセスの tier' \
  '普通の `gh` と `git` で参加する' \
  'マージの条件はどの経路でも同じ' \
  '承認は必須ではない' \
  '署名付きコミットは必須ではない' \
  '書き込み権限のある人が読んで認めるまで、エージェントには渡さない' \
  '「fleet 外の作成者の PR」'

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
  '`ready-for-agent`'
check policy_login_change_merge .agents/skills/command-team/references/merge.md \
  '`[external_participants]`' \
  '`[decision_makers]`' \
  '`references/basis.md`'

check review_pr_external_participants .agents/skills/review-pr/references/basis.md \
  '`[external_participants]`' \
  '<!-- external-participants-add login=<login> list=<collaborators|platform_identities> -->'

# Codex は自身の sandbox のために gh が通信できないことがある（Issue #1550）。
check codex_review_request .agents/skills/implement-issue/references/review.md \
  '`runtimeMode: "auto"`' \
  'git fetch origin main <PR のブランチ>'
# 委託元は Issue と PR のコメントの決定を確かめて渡す（Issue #1621）。
check codex_review_decision_sources .agents/skills/implement-issue/references/review.md \
  'Issue と PR のコメントにある決定' \
  '「PR のコメントの決定」' \
  '「Issue の読み方」'
check codex_review_decision_makers_rfa .agents/skills/implement-issue/references/review.md \
  '`[decision_makers]`' \
  '`ready-for-agent`' \
  '指示に書く' \
  '`決定のコメント:` の行は「なし」と書く' \
  '両方は要らない' \
  'Issue と PR のどちらのコメントにあっても' \
  '作成者が `hatai` のものだけを渡す' \
  '決定コメントは、PR のコメントに限る'
check basis_pr_decision_command .agents/skills/review-pr/references/basis.md \
  '## PR のコメントの決定' \
  'repos/hatai/Pelway/issues/<PR 番号>/comments' \
  '.user.login == "hatai" and .created_at == .updated_at' \
  '確かめたものとして扱い' \
  '確かめの結果が渡されていなければ'
# login を足す決定のコメントは、置かれた場所の番号で引く（Issue #1695）。
check basis_decision_makers_comment_lookup .agents/skills/review-pr/references/basis.md \
  '置かれた場所（Issue か PR）の番号で引く' \
  'この節では作成者が `hatai` のものだけを数える'
check codex_review_fallback .agents/skills/review-pr/SKILL.md \
  '`pull_request_read`' \
  '`read_issue`' \
  '`pull_request_respond`' \
  'git show origin/main:<パス>' \
  '`author_association`'
check codex_deny_read docs/dev-environment.md \
  '`runtimeMode: "auto"`'

check qa_optional docs/agents/qa-checklist.md \
  '結果もマージの条件ではない' \
  '専用の担当・GitHub App・資格情報は要らず' \
  '他リポジトリの Issue も入る' \
  '書き込み権限のある人が読んで認めるまで'
check dev_environment_retired docs/dev-environment.md \
  '## 使わなくなった設定と片付け方' \
  '`/etc/codex/requirements.toml`' \
  '次は、まだ消さない'

check external_pr_details docs/agents/command-team-details.md \
  '## fleet 外の作成者の PR' \
  '### レビューを立てる前の人間の判断待ちの確認' \
  '`[external_participants]`' \
  '`isCrossRepository`'

check notify_payloads_scope docs/agents/notify-payloads.md \
  'fleet 外'

check issue_tracker_scope docs/agents/issue-tracker.md \
  'the plain `gh` that is logged in'

# 手順書のコマンドは普通の gh で書く（Issue #1488）。旧経路のコマンドを残さない。
for f in "$ROOT"/.agents/skills/{write-issue,write-pull-request,investigate-bug,security-review,pr-watch}/SKILL.md "$ROOT"/docs/agents/{investigate-bug-details,qa-checklist,issue-tracker,pr-image-attachments}.md; do
  if grep -qF 'agent-gh' "$f"; then
    failures+=("old_route: ${f#"$ROOT"/} に agent-gh が残っている")
  fi
done

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "github-access-docs: ok"
