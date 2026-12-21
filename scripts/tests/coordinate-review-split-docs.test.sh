#!/usr/bin/env bash
# skill coordinate-review への委託・証跡プロトコルの切り出しを固定するテスト（Issue #1242）。
# 位置づけ: 文言とファイル配置が存在する・しないことだけを確かめる決定的な検査（wording pin、存在の確認）であり、
# 手順の意味や役割ごとの判断が正しいことは評価しない（AGENTS.md「LLM judges」）。文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

check() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if [[ ! -f "$ROOT/$file" ]] || ! grep -qF -- "$p" "$ROOT/$file"; then
      failures+=("$name: $file に無い: $p")
    fi
  done
}

check_absent() {
  local name="$1" file="$2" pattern="$3"
  if [[ -f "$ROOT/$file" ]] && grep -qF -- "$pattern" "$ROOT/$file"; then
    failures+=("$name: $file に残っている: $pattern")
  fi
}

if [[ ! -f "$ROOT/.agents/skills/coordinate-review/SKILL.md" ]]; then
  failures+=('skill_exists: .agents/skills/coordinate-review/SKILL.md が無い')
fi

if [[ ! -L "$ROOT/.claude/skills/coordinate-review" ]]; then
  failures+=('claude_symlink: .claude/skills/coordinate-review が symlink でない')
elif [[ "$(readlink "$ROOT/.claude/skills/coordinate-review")" != '../../.agents/skills/coordinate-review' ]]; then
  failures+=('claude_symlink: リンク先が ../../.agents/skills/coordinate-review でない')
fi

check gitattributes .gitattributes \
  '.agents/skills/coordinate-review/** -linguist-generated'

check coordinate_canonical .agents/skills/coordinate-review/SKILL.md \
  '`delegate_task` で、ラウンドごとに新規に委託する' \
  '"providerInstanceId": "codex_review"' \
  '一致していることを委託・起動のたびに確かめ' \
  'Guard: head=<対象 head の SHA>' \
  '[review-request] head: <SHA> to: <担当>' \
  '必要な実行: ある head のレビューに要る実行の集合は' \
  '実行の投稿: 委託記録 `<ID>` の実行の投稿とは' \
  '主担当の継続の試行が有効な期間の抜き取り対象の通常 PR では' \
  '再委託時の重なりで抜き取りをやめた対象 SHA では' \
  '投稿済みの抜き取りレビューがある head では、後から重なっても必要な実行から外さない' \
  '末尾行: `pelway-review[bot]` は全担当に共通の名義なので' \
  '[rebuttal] review: <レビューの URL>' \
  '`## 撤回した指摘` は、その PR で撤回した指摘の全件を書く台帳で' \
  '<!-- reviewer-version: instructions=<sha> action=<ver> model=<id> taxonomy=<ver> -->' \
  '委託タスクが参照する手順書（skill の `SKILL.md`、`docs/agents/qa-checklist.md` など）が委託先の worktree に無いときは' \
  '### review round <R>'

check implement_reference .agents/skills/implement-issue/SKILL.md \
  'skill `coordinate-review` の「レビュー委託の形式」' \
  'skill `coordinate-review` の「委託記録と実行の対応付け」' \
  'skill `coordinate-review` の「反論と撤回の共通形式」' \
  'skill `coordinate-review` の「ラウンドサマリー」' \
  'skill `coordinate-review` の「レビュー委託の形式」のとおり委託を止める' \
  'skill `coordinate-review` の「レビュー委託の形式」に定める読み方'
check command_reference .agents/skills/command-team/SKILL.md \
  'skill `coordinate-review`' \
  'その対象 SHA の省略理由は `no-independent-reviewer` とし、ラウンドサマリーに `sampling: skipped reason=no-independent-reviewer head=<再委託をやめた対象 SHA>` と記録する' \
  'fail-closed のツール一覧チェックに失敗したレビュー' \
  '立て直さず、人間に知らせる'
check review_reference .agents/skills/review-pr/SKILL.md \
  'skill `coordinate-review` の「反論と撤回の共通形式」' \
  'skill `coordinate-review` の「撤回の台帳」' \
  'skill `coordinate-review` の「Reviewer 行と reviewer-version」'

check_absent implement_delegation_json .agents/skills/implement-issue/SKILL.md \
  '"providerInstanceId": "codex_review"'
check_absent command_delegation_json .agents/skills/command-team/SKILL.md \
  '"providerInstanceId": "codex_review"'
check_absent review_rebuttal_protocol .agents/skills/review-pr/SKILL.md \
  '対象になるのは、その指摘を出したレビューより後に投稿されたもの'

check_absent coordinate_reviewer_selection_policy .agents/skills/coordinate-review/SKILL.md \
  'PR 番号の偶奇'
check_absent coordinate_effort_policy .agents/skills/coordinate-review/SKILL.md \
  '追加行が 200 以下'
check_absent coordinate_merge_gate .agents/skills/coordinate-review/SKILL.md \
  '`automerge`'
check_absent coordinate_security_policy .agents/skills/coordinate-review/SKILL.md \
  'security-review を行う条件'
check_absent coordinate_implement_stop_condition .agents/skills/coordinate-review/SKILL.md \
  'PR は Draft のままにし'
check_absent coordinate_implement_stop_reference .agents/skills/coordinate-review/SKILL.md \
  'skill `implement-issue` の「止まる条件」'

if ((${#failures[@]})); then
  printf 'FAIL\n' >&2
  printf '%s\n' "${failures[@]}" >&2
  exit 1
fi
printf 'ok\n'
