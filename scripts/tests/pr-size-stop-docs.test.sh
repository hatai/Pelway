#!/usr/bin/env bash
# pr-size 上限超過時の止まり方と、例外経路を持たないこと（Issue #1273）の文言を固定するテスト。
# 位置づけ: 文言が文書に存在することだけを確かめる決定的な検査（wording pin、存在の確認）であり、
# 手順の意味や整合性は評価しない（AGENTS.md「LLM judges」。意味の確認は PR 本文での引用と
# skill review-pr のレビューで行う）。文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

# check <name> <file> <pattern...> — すべての pattern が file にあれば合格。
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

# check_absent <name> <file> <pattern> — pattern が file に無ければ合格。
check_absent() {
  local name="$1" file="$2" pattern="$3"
  if grep -qF -- "$pattern" "$ROOT/$file"; then
    failures+=("$name: $file に残っている: $pattern")
  fi
}

# 実装担当は上限超過を push せず、分割案・手元の head・diffstat を Issue に書いて止まる。
check implement_stop_row .agents/skills/implement-issue/SKILL.md \
  'push せずに止まる' \
  '手元の head の SHA' \
  '`git diff --stat origin/main...HEAD` の出力'
check implement_step6 .agents/skills/implement-issue/references/push.md \
  '上限を超えたときは push しない' \
  '`scripts/agent-gh-pr-size-gate` は上限超過の push を常に止める'
check_absent implement_no_consult_push .agents/skills/implement-issue/SKILL.md \
  '相談のため'
check_absent implement_no_consult_push_references .agents/skills/implement-issue/references/push.md \
  '相談のため'
check_absent implement_no_consult_push_details docs/agents/implement-issue-details.md \
  '相談のため'
check_absent implement_no_exception_resume .agents/skills/implement-issue/SKILL.md \
  'hatai が例外を認めたあとに再開するときは'
check_absent implement_no_exception_resume_references .agents/skills/implement-issue/references/push.md \
  'hatai が例外を認めたあとに再開するときは'
check_absent details_no_exception_resume docs/agents/implement-issue-details.md \
  '例外が認められたあとに再開するときは'
check_absent details_no_unpushed_overlimit_resume docs/agents/implement-issue-details.md \
  '手順 6 の同じ項に戻り、未 push のコミットを push する'

# 目安を超えたら警告、上限を超えたら分割（Issue #1422）。承認コメントやラベルで上限超えを通す経路は残らない。
# skill 側の文言は、手順の書き換えが済むまでの現状を固定する。
check agents_size_rule AGENTS.md \
  'the target is 800 added and 2000 deleted lines' \
  'up to 1000 added and 2500 deleted lines, the check only warns and the PR proceeds' \
  "Beyond that, split the PR; the author decides how, without hatai's approval"
check spec_size_rule docs/superpowers/specs/agent-team.md \
  '目安は追加 800 行・削除 2000 行' \
  '追加 1000 行・削除 2500 行までは pr-size が警告だけを出し' \
  '分割の仕方は PR の作成者が決め、hatai の承認は要らない'
check command_team_no_exception .agents/skills/command-team/SKILL.md \
  'pr-size の上限超過は例外を設けず必ず分割する' \
  'split-plan の採否は hatai が決める' \
  '指揮役は単独では承認しない'
check command_team_no_exception_merge .agents/skills/command-team/references/merge.md \
  '実装担当は上限超過の差分を push せずに止まる'
check review_no_exception .agents/skills/review-pr/SKILL.md \
  'pr-size の fail は常に fail として扱う'
check invariants_size_rule docs/agents/invariants.md \
  '上限（追加 1000・削除 2500）を超えたら失敗とし、上限を超えた PR は分割する'
check decisions_size_rule docs/agents/decisions.md \
  '上限（追加 1000・削除 2500）を超えたら分割'

# 分割の手順の本文は詳細文書にあり、骨格には止まる条件を残す。
check command_team_split_stop .agents/skills/command-team/SKILL.md \
  'base が main でない PR にはレビュースレッドを立てず、キューにも投入しない'
check command_team_split docs/agents/command-team-details.md \
  '分割案・手元の head の SHA と tree SHA・`git diff --stat origin/main...HEAD` の出力' \
  'base が main でない PR にはレビュースレッドを立てず、キューにも投入しない'

# 実行経路に例外分岐を残さない。GitHub 照会や承認マーカーで pr-size の fail を相殺しない。
check_absent required_no_exception_branch .agents/skills/implement-issue/required-checks \
  'size_exception'
check_absent merge_queue_no_exception_branch scripts/conductor-merge-queue.sh \
  'pr_size_exception'
check_absent agent_gh_no_exception_branch scripts/agent-gh \
  '上限を超えて例外が無ければ止める'

# 旧い承認ラベル・marker・helper の名前は active tree に残さない。docs/worklogs は歴史なので対象外。
legacy='pr-size-'
legacy+='exception'
helper="${legacy}-check"
if [ -e "$ROOT/scripts/$helper" ]; then
  failures+=("active_tree_no_legacy: scripts/$helper が残っている")
fi
scratch="$(mktemp)"
trap 'rm -f "$scratch"' EXIT
git -C "$ROOT" grep -n -F "$legacy" -- . ':!docs/worklogs' >"$scratch" 2>&1
grep_rc=$?
if [ "$grep_rc" -eq 0 ]; then
  failures+=("active_tree_no_legacy: active tree に残っている: $(sed -n '1,20p' "$scratch" | tr '\n' ' ')")
elif [ "$grep_rc" -ne 1 ]; then
  failures+=("active_tree_no_legacy: git grep の実行に失敗（rc=$grep_rc）: $(sed -n '1,5p' "$scratch" | tr '\n' ' ')")
fi

# pre-push フックの説明に例外経路の文言を残さない（docs/dev-environment.md「agent-gh の push の門」）。
check_absent dev_env_no_exception_prose docs/dev-environment.md \
  '記録された例外'
check dev_env_stop_docs docs/dev-environment.md \
  '上限を超えたときは例外を設けず止める'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "pr-size-stop-docs: ok"
