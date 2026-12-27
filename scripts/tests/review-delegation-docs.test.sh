#!/usr/bin/env bash
# レビューと委託の手順（Issue #594）の構造・識別子の存在確認（wording pin）。
# 長い文章の丸ごと引用は避け、節見出し・marker・設定キー・エラー定型など壊れにくいアンカーだけを確かめる。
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

# review-pr の、ほかの文書や集計が読む見出しと印
check review_pr_core .agents/skills/review-pr/SKILL.md \
  '### 2. 検査する' \
  '### 3. 指摘を 3 つに分ける' \
  '## 確かめたこと' \
  '<!-- ai-review round=<1 か 2> fix=<件数> issue=<件数> skip=<件数> -->' \
  '.author_association == "COLLABORATOR"' \
  '`out-of-scope:`'

check pr_watch_reviewer_row .agents/skills/pr-watch/SKILL.md \
  '`review-pr` の `references/checks.md`'


check implementer_delegate .agents/skills/implement-issue/references/review.md \
  '.agents/skills/review-pr/SKILL.md' \
  '`delegate_task`'
check implementer_results .agents/skills/implement-issue/references/results.md \
  '`<!-- ai-review`' \
  '/trunk merge' \
  '`out-of-scope:`'

check command_team_delegate .agents/skills/command-team/SKILL.md \
  '### レビュー担当と effort' \
  'skill `review-pr`'

check runbook_delegate docs/agents/grokbot-runbook.md \
  '通常の実装担当の PR のレビューは、実装担当が自分で頼む' \
  '頼み方の正本は skill `implement-issue` の `references/review.md`' \
  '2 回目のレビューは、同じスレッドに `t3_thread_send` で頼み' \
  '`missing` にある担当には頼まない'

check spec_delegate docs/superpowers/specs/agent-team.md \
  'レビューは PR の作成者が委託する（入口B の報告の PR だけは指揮役が委託する）' \
  '指摘とその分類を PR のコメントで残す' \
  '自分で直して PR のブランチに push し、直した箇所をレビューのコメントに書く'

# details の基準アンカー

check implement_details docs/agents/implement-issue-details.md \
  '`<!-- ai-review`' \
  '`waiting-review`'

check agents_human_account AGENTS.md \
  'comment_on_issue' \
  'human'\''s account' \
  'has explicitly chosen the wording or the option'

# 自動レビューはレビュー担当に数えないこと（Issue #1554）。
check agents_reviewer_count AGENTS.md \
  'do not count as a reviewer'

check projects_reviewer .agents/skills/claude-code-projects/SKILL.md \
  'skill `code-review` と `security-review`' \
  'git fetch origin main' \
  '使う手順は main の版に固定する' \
  'main から作った worktree でサブエージェントを立てる' \
  '`<!-- ai-review`'

# 文書だけの PR でレビューを省けるという、前にあった文言が戻っていないこと（Issue #1547）。
# 決まった文言の有無だけを確かめる。言い換えは見つけられず、意味はレビュー担当が読んで判断する
review_skip='may skip the AI review|skipped docs-only|レビューを省ける|レビューを省いて|文書だけの PR は省ける|文書だけの PR を除'
if found="$(grep -rnE -- "$review_skip" "$ROOT/AGENTS.md" "$ROOT/docs/agents" "$ROOT/docs/superpowers" "$ROOT/.agents/skills")"; then
  failures+=("review_not_skippable: レビューを省ける文言がある: $found")
elif (($? != 1)); then
  failures+=("review_not_skippable: 検索に失敗した")
fi

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "review-delegation-docs: ok"
