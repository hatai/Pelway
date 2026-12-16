#!/usr/bin/env bash
# agent-gh の適用範囲と tier ごとの参加経路（Issue #1233）の文言を固定するテスト。
# 位置づけ: 文言が文書に存在することだけを確かめる決定的な検査（wording pin、存在の確認）であり、
# 手順の意味や整合性は評価しない（AGENTS.md「LLM judges」。意味の確認は PR 本文での引用と
# skill review-pr のレビューで行う）。文言を変えるときはこのテストと同じ PR で直す。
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

# hard rule と正本は、agent-gh を必須にする範囲を AI 開発チームの役割に限定し、
# 人間の共同開発者と外部 sandbox の正規経路を閉じない。
check agents_hard_rule AGENTS.md \
  'Agents acting in AI dev team roles' \
  'fleet role identities' \
  'human collaborators use their own GitHub accounts' \
  'External sandboxes or external agents may use their platform' \
  'their PRs are reviewed and QA-checked by the fleet bots only after the authorization conditions' \
  'Silent fallback to a personal token remains forbidden'
check agent_team_constraint docs/superpowers/specs/agent-team.md \
  'AI 開発チームの役割として動くエージェント' \
  '人間の共同開発者は自分の GitHub アカウントで開発する' \
  '外部サンドボックス／外部エージェントはプラットフォーム自身の GitHub 連携で入ってよい' \
  '個人トークンへの黙ったフォールバック禁止'

# invariants は agent-gh の行を範囲付きにし、#522 の原則を独立した不変条件として残す。
check invariants_scope docs/agents/invariants.md \
  'AI 開発チームの役割として動くエージェントの GitHub への操作は `scripts/agent-gh <dev\|review\|qa>` を通し' \
  'エージェントが人間の名義で無自覚に操作しない' \
  '環境の身分を明示して使う経路とは区別する' \
  'agent-gh.test.sh:dev_mints_token`・`review_mints_token`・`dev_git_identity`・`qa_comment_posts'

# dev-environment は 3 tier の参加方法と、#1231/#1232 との未同期の扱いを示す。
check dev_environment_tiers docs/dev-environment.md \
  '## GitHub へのアクセスの tier' \
  '| fleet（専用フリート） | fnox 設定と age 鍵で GitHub App のインストールトークンを作る' \
  '| sandbox（外部サンドボックス） | プラットフォーム自身の GitHub 連携、またはロールごとの注入トークンを使う' \
  '注入トークンを `scripts/agent-gh` で使う経路では、これらに `scripts/agent-gh` の許可リストと push の門が加わる' \
  '| collaborator（人間の共同開発者） | 自分の GitHub アカウントで `gh` を使う' \
  '`isCrossRepository` が `false` と明示されていること' \
  'main の承認済みの版の `agent-team.toml` の `[external_participants]`' \
  '`headRefName` が `agent/` で始まらないこと' \
  '`automerge` の前に hatai の承認を求めるかは hatai が決める' \
  '注入トークンの項目名と preflight の項目名は Issue #1231・#1232 のマージ後に追随する'

check external_participants_list agent-team.toml \
  '[external_participants]' \
  'collaborators = []' \
  'platform_identities = []' \
  'main の承認済みの版を読む'

# fleet 外の作成者の PR の運用は、実装担当の引き継ぎではなく指揮役経由のレビュー・QA とする。
check external_pr_flow .agents/skills/command-team/SKILL.md \
  '認可条件を通った fleet 外の作成者（人間の共同開発者・外部 sandbox のエージェント）の PR は、指揮役がレビュースレッドに回す' \
  '条件を外れた fleet 外の PR はレビューにも QA にも回さず人間に確かめる' \
  'fleet 外の作成者の PR では、`automerge` の前に hatai の承認を要するかの hatai の決定を確認できること' \
  'レビューと QA は fleet の bot 名義（`pelway-review`・`pelway-qa`）が担う'
check dev_environment_external_pr docs/dev-environment.md \
  '条件を満たした fleet 外の作成者の PR は、指揮役が立てるレビュースレッドで扱う'
check notify_payloads_scope docs/agents/notify-payloads.md \
  'fleet 外の作成者の PR・外部投入）の報告だけ' \
  '作成者が `app/pelway-dev` であることを確かめる' \
  'fleet 外の作成者の PR のレビュー報告だけは、作成者が fleet 外のままでもよい'
check issue_tracker_scope docs/agents/issue-tracker.md \
  'Agents acting in AI dev team roles must execute those operations through `scripts/agent-gh` under the matching fleet role' \
  'Human collaborators use their own GitHub accounts, and external sandboxes use their platform'
check external_pr_details docs/agents/command-team-details.md \
  '## fleet 外の作成者の PR' \
  '`isCrossRepository` が `false` と明示されている' \
  '`[external_participants]` の `collaborators` か `platform_identities`' \
  '`headRefName` が `agent/` で始まらない' \
  '`agent/` で始まるブランチの fleet 外 PR は名義の食い違いとして扱い' \
  'レビューにも QA にも回さず、runbook の 7 のエスカレーションにする' \
  '`automerge` の前に hatai の承認を求めるかは hatai が決める' \
  '指揮役と実装担当はブランチを引き継がず' \
  'レビュー委託記録は fleet の運用記録として `pelway-dev` 名義で PR に残す'
check runbook_external_pr_finish docs/agents/grokbot-runbook.md \
  '指揮役自身の PR または fleet 外の作成者の PR なら「マージ」へ'

# 各 skill は、素の gh を使わない決まりが fleet の役割に対するもので、
# 人間や外部 sandbox の明示的な名義の利用を禁止する意味ではないと読める。
check implement_scope .agents/skills/implement-issue/SKILL.md \
  'この skill に従う実装担当（AI 開発チームの役割として動くエージェント）' \
  '個人トークンへの黙ったフォールバックを防ぐためのもので' \
  '人間の共同開発者が自分の名義で行う操作を制限しない'
check write_pr_scope .agents/skills/write-pull-request/SKILL.md \
  'AI 開発チームの役割として動くエージェントは' \
  '人間の共同開発者と外部 sandbox のエージェントは、自分たちの明示した GitHub 名義の経路を使う'
check investigate_scope .agents/skills/investigate-bug/SKILL.md \
  'この skill に従う調査担当（AI 開発チームの役割として動くエージェント）'
check security_review_scope .agents/skills/security-review/SKILL.md \
  'AI 開発チームの役割として動くエージェントの GitHub 操作' \
  '人間の共同開発者と外部 sandbox のエージェントが自分たちの明示した名義で使う経路は対象外'
check pr_watch_scope .agents/skills/pr-watch/SKILL.md \
  'この skill を AI 開発チームの役割として使うとき' \
  '黙ったフォールバックを許す意味ではない'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "agent-gh-scope-docs: ok"
