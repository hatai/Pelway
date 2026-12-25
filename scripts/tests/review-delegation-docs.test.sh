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

# review-pr の必須見出し・定型エラー・チェック待ち
check review_pr_core .agents/skills/review-pr/SKILL.md \
  '### 1. 実行環境を確かめ、材料を集める' \
  '### 2. 検査する' \
  'error: wrong runtime' \
  'error: checks timeout' \
  '`out-of-scope:`' \
  '`compgen -A variable T3_ACP_MCP`'
check review_pr_rereview .agents/skills/review-pr/references/re-review.md '`Reviewed:`'

check pr_watch_reviewer_row .agents/skills/pr-watch/SKILL.md \
  'scripts/agent-gh review pr checks <N> --required --watch --interval 30'

# 委託ブロック・専用インスタンス・runtimeMode の契約（正本は skill coordinate-review。Issue #1242）
check coordinate_review_delegate_delegate .agents/skills/coordinate-review/references/delegate.md \
  '"role": "review"' \
  '"runtimeMode":' \
  '"isolation": "worktree"' \
  '"providerInstanceId": "codex_review"' \
  'claude_review' \
  'devin_review' \
  '`auto-accept-edits`' \
  '`approval-required`' \
  '`Guard:`' \
  'security=yes run='
check coordinate_review_delegate .agents/skills/coordinate-review/SKILL.md \
  '汎用インスタンスの `codex`・`claude` はレビューに使わない'
check coordinate_review_delegate_runs .agents/skills/coordinate-review/references/runs.md \
  '[review-request] head:'
check coordinate_review_delegate_guard .agents/skills/coordinate-review/references/guard.md \
  '[rebuttal] review: ' \
  '`DISMISSED`' \
  '`run=<ID>`'
check coordinate_review_delegate_reviewer_line .agents/skills/coordinate-review/references/reviewer-line.md \
  'last == "<Reviewer 行>"'

check implementer_delegate .agents/skills/implement-issue/SKILL.md \
  '`auto-accept-edits`' \
  '`approval-required`' \
  '`Guard:`' \
  '.agents/skills/implement-issue/review-exceptions.md' \
  'review-pr'
check implementer_delegate_failed .agents/skills/implement-issue/references/review.md \
  'error: checks timeout' \
  'Usage limit reached'
check implementer_out_of_scope .agents/skills/implement-issue/references/results.md \
  '`out-of-scope:`'

check command_team_delegate .agents/skills/command-team/SKILL.md \
  '委託・遅延実行タスクの陳腐化ガード' \
  '`[review-invalid]`' \
  '設定の不備:' \
  '有効な Approve' \
  '必要な実行'
check command_team_delegate_approve .agents/skills/command-team/references/approve.md \
  'どの Approve も有効な Approve に数えない' \
  '`[review-invalid-resolved]`' \
  '`pelway-dev[bot]`' \
  '実行の投稿'
check command_team_delegate_review .agents/skills/command-team/references/review.md \
  '`approval-required`'

check runbook_delegate docs/agents/grokbot-runbook.md \
  'codex_review' \
  'claude_review' \
  'devin_review' \
  '汎用インスタンスの `codex`・`claude` はレビューに使わない' \
  '`auto-accept-edits`' \
  '`approval-required`' \
  'error: checks timeout' \
  '`[review-invalid]`' \
  '`pelway-dev[bot]`' \
  'needs-human' \
  'run 7140000001: approve' \
  '有効な Approve' \
  '必要な実行'

check spec_delegate docs/superpowers/specs/agent-team.md \
  'レビューは PR の作成者が委託する（入口B の報告の PR だけは指揮役が委託する）' \
  '指摘とその分類を PR のコメントで残す' \
  '自分で直して PR のブランチに push し、直した箇所をレビューのコメントに書く'

# 無効記録（review-exceptions.md）・details・QA 委託記録・dev-environment の基準アンカー
check review_exceptions .agents/skills/implement-issue/review-exceptions.md \
  '[review-invalid] head: <SHA> review:' \
  '[review-invalid-resolved]' \
  '`review: unknown`' \
  'pelway-dev[bot]' \
  '.submitted_at >= "<T0>"' \
  'by_push:' \
  '## 結び付かない投稿の取り消し' \
  'DISMISSED' \
  'run: ($last'

check implement_details docs/agents/implement-issue-details.md \
  '`run <ID>: <approve|request-changes>`' \
  '`waiting-review`' \
  '`[review-request] head: <現在の head> to: <担当>`' \
  '有効な Approve'

check dev_env_mcp_anchors docs/dev-environment.md \
  '## T3 設定で有効化した MCP サーバーの扱い' \
  '| `checklane` |' \
  '### Claude 組み込み読み取り専用 MCP ツールの扱い' \
  '### MCP ツール呼び出し拒否の根拠' \
  '`devin_20261213-163332_1473622.log`' \
  'auto-decided Some(Deny) by cog'

check qa_delegation_record docs/agents/qa-checklist.md \
  '[qa-request] head: <40 桁の SHA> to: <担当>' \
  'QA 委託スレッド'

check agents_human_account AGENTS.md \
  'comment_on_issue' \
  'human'\''s account' \
  'only when hatai has explicitly chosen'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "review-delegation-docs: ok"
