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

if ! grep -q '^## レビュー委託の形式$' "$ROOT/.agents/skills/coordinate-review/SKILL.md"; then
  failures+=('coordinate_delegation_heading: coordinate-review に「## レビュー委託の形式」の見出しが無い')
fi

check coordinate_canonical .agents/skills/coordinate-review/SKILL.md \
  '## レビュー委託の形式'
check coordinate_canonical_delegate .agents/skills/coordinate-review/references/delegate.md \
  '`delegate_task` で、ラウンドごとに新規に委託する' \
  '"providerInstanceId": "codex_review"' \
  '一致していることを委託・起動のたびに確かめ' \
  '委託タスクが参照する手順書（skill の `SKILL.md`、`docs/agents/qa-checklist.md` など）が委託先の worktree に無いときは'
check coordinate_canonical_guard .agents/skills/coordinate-review/references/guard.md \
  'Guard: head=<対象 head の SHA>'
check coordinate_canonical_runs .agents/skills/coordinate-review/references/runs.md \
  '[review-request] head: <SHA> to: <担当>' \
  '必要な実行: ある head のレビューに要る実行の集合は' \
  '実行の報告: 実行の `approve` か `request-changes` の報告は' \
  '受け手の役割スキルが定める経路で、その実行を一意に特定できるものだけを数える' \
  '1 つの報告に複数の実行の ID があるときは、ID ごとに分けて照合する' \
  '実装スレッドの `state: done` の `review:` の行と直接の `verdict:` の報告を結果の確定に使う照合は skill `command-team` の「マージ」' \
  '実行の投稿: 委託記録 `<ID>` の実行の投稿とは' \
  '主担当の継続の試行が有効な期間の抜き取り対象の通常 PR では' \
  '再委託時の重なりで抜き取りをやめた対象 SHA では' \
  '投稿済みの抜き取りレビューがある head では、後から重なっても必要な実行から外さない' \
  '末尾行: `pelway-review[bot]` は全担当に共通の名義なので'
check coordinate_canonical_rebuttal .agents/skills/coordinate-review/references/rebuttal.md \
  '[rebuttal] review: <レビューの URL>' \
  '`## 撤回した指摘` は、その PR で撤回した指摘の全件を書く台帳で'
check coordinate_canonical_reviewer_line .agents/skills/coordinate-review/references/reviewer-line.md \
  '<!-- reviewer-version: instructions=<sha> action=<ver> model=<id> taxonomy=<ver> -->'
check coordinate_canonical_summary .agents/skills/coordinate-review/references/summary.md \
  '### review round <R>'

# 止まる条件は SKILL.md の表に残す。
check coordinate_stop_conditions .agents/skills/coordinate-review/SKILL.md \
  '## 止まる条件' \
  '| 委託記録を残せない、またはその ID を読めない | 委託しない |' \
  '推測で補わず、取得できなかったパスとエラーを返答に書いて止まる' \
  '`<R>` を推測せず、役割スキルに従って止まる'

# review-pr と implement-issue は coordinate-review の委託記録・反論・ラウンドサマリーを使わない（Issue #1426）。
for path in "$ROOT"/.agents/skills/{review-pr,implement-issue}/{SKILL.md,references/*.md}; do
  check_absent role_skills_without_coordinate_review "${path#"$ROOT"/}" 'coordinate-review'
done
check command_reference .agents/skills/command-team/SKILL.md \
  '立て直さず、人間に知らせる'
check command_reference_approve .agents/skills/command-team/references/approve.md \
  '開始時の設定チェックに失敗したレビュー'
check command_reference_merge .agents/skills/command-team/references/merge.md \
  '「実行の報告」の照合を通るものだけを数え'
check command_reference_review .agents/skills/command-team/references/review.md \
  'レビューを `delegate_task` で委託するとき（実装担当の手順 8、指揮役が実装担当の代わりに委託するとき。' \
  '呼び出し形式、レビュー専用インスタンスの照合、開始時の設定チェック、委託・遅延実行タスクの陳腐化ガード、委託先の worktree に手順書が無いときの取得、委託記録と `run=` の対応付けを skill `coordinate-review` に従って行う'
check sampling_redelegation_overlap docs/agents/command-team-details.md \
  '再委託時に新たに重なったときも再委託せず、`sampling: skipped reason=no-independent-reviewer head=<再委託をやめた対象 SHA>` を記録する'

# 止まる条件は役割スキルに残す。取り方や書式は coordinate-review の参照でよいが、停止の条件と結果は役割側に書く。
check command_stop_conditions .agents/skills/command-team/SKILL.md \
  '| 手順書をどちらの版でも取得できない | 推測で補わず、取得できなかったパスとエラーを返答に書いて止まる |' \
  'レビュー専用インスタンスの実値が一致しない | 委託・起動しない |'
check command_stop_conditions_review .agents/skills/command-team/references/review.md \
  '手順書をどちらの版でも取得できなければ、推測で補わず、取得できなかったパスとエラーを返答に書いて止まる' \
  'レビュー専用インスタンスの実値が一致しなければ、委託・起動しない'

check_absent command_delegation_json .agents/skills/command-team/SKILL.md \
  '"providerInstanceId": "codex_review"'
check_absent command_delegation_json_review .agents/skills/command-team/references/review.md \
  '"providerInstanceId": "codex_review"'
check_absent command_delegation_json_threads .agents/skills/command-team/references/threads.md \
  '"providerInstanceId": "codex_review"'


# 役割スキルの政策は、SKILL.md にも references/ にも置かない。
for path in "$ROOT"/.agents/skills/coordinate-review/SKILL.md "$ROOT"/.agents/skills/coordinate-review/references/*.md; do
  file="${path#"$ROOT"/}"
  check_absent coordinate_reviewer_selection_policy "$file" \
    'PR 番号の偶奇'
  check_absent coordinate_sampling_condition "$file" \
    'PR 番号を 4 で割った余りが 0'
  check_absent coordinate_effort_policy "$file" \
    '追加行が 200 以下'
  check_absent coordinate_merge_gate "$file" \
    '`automerge`'
  check_absent coordinate_security_policy "$file" \
    'security-review を行う条件'
  check_absent coordinate_implement_stop_condition "$file" \
    'PR は Draft のままにし'
  check_absent coordinate_implement_stop_reference "$file" \
    'skill `implement-issue` の「止まる条件」'
done

if ((${#failures[@]})); then
  printf 'FAIL\n' >&2
  printf '%s\n' "${failures[@]}" >&2
  exit 1
fi
printf 'ok\n'
