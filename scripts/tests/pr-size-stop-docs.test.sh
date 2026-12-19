#!/usr/bin/env bash
# pr-size 上限超過時の止まり方（Issue #806）の文言を固定するテスト。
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
check implement_step6 .agents/skills/implement-issue/SKILL.md \
  '上限を超えたときは、例外が認められる前に push しない' \
  '`scripts/agent-gh-pr-size-gate` は例外の無い上限超過の push を止める'
check_absent implement_no_consult_push .agents/skills/implement-issue/SKILL.md \
  '相談のため'
check_absent implement_no_consult_push_details docs/agents/implement-issue-details.md \
  '相談のため'

# 例外が認められたあとは、push 先に対応する開いた PR で hatai の未編集の tree 承認コメントを確かめてから push し、メモと必須チェックを経て手順 8 へ戻る。
# 再開の手順の本文は skill implement-issue の詳細文書（手順 6 の詳細）にあり、骨格は読む条件とその節を指す。
check implement_exception_resume_pointer .agents/skills/implement-issue/SKILL.md \
  'hatai が例外を認めたあとに再開するときは' \
  '「例外が認められたあとに再開するとき」を読む'
check implement_exception_resume docs/agents/implement-issue-details.md \
  '例外が認められたあとに再開するときは' \
  'push 先のリポジトリとブランチを head とする開いた PR に、hatai が書いた未編集で本文先頭が `<!-- pr-size-exception tree=<push する head の tree SHA> -->` のコメントがあること' \
  '`pr-size-exception` ラベルは人向けの表示で、承認条件ではない' \
  '必須チェックを確かめて手順 8 から再開する'

# 既存の PR があり、上限超過で未 push のコミットを残して止まったあとに例外が認められたときは、
# チェックやレビュー結果で分岐する前に手順 6 へ戻る。
# 巡回から定型の指示を受けたときの再開の表は skill implement-issue の詳細文書にある。
check implement_exception_restart docs/agents/implement-issue-details.md \
  '手元の `git rev-parse HEAD` が Issue の pr-size の止まりのコメントに書かれた手元の head の SHA と一致し' \
  'その SHA が PR の head の後に積まれている' \
  '手順 6 の同じ項に戻り、未 push のコミットを push する' \
  'チェックやレビュー結果の行より先にこの行で分岐する'

# 指揮役側の分割と例外の節も、push せずに止まる実装担当の止まり方に合わせる。
check command_team_exception .agents/skills/command-team/SKILL.md \
  '実装担当は例外が認められる前の上限超過の差分を push せずに止まる' \
  'push 先のリポジトリとブランチを head とする開いた PR で' \
  'push 前の承認コメントと tree の照合は `docs/agents/implement-issue-details.md` の「例外が認められたあとに再開するとき」に従う' \
  '`scripts/agent-gh-pr-size-gate` は送信するコミットの tree と照合する' \
  'その PR に、hatai が、本文先頭が `<!-- pr-size-exception tree=<PR 上の現在の head の tree SHA> -->` の未編集のコメントで超過を認めた理由を書き' \
  'その tree が PR 上の現在の head の tree と一致するときだけ' \
  'PR がまだ無いときは例外を選ばず分割を推薦する' \
  'pr-size の超過を認めることと split-plan の採否は hatai が決める' \
  '指揮役はどちらも単独では承認しない'

# tree の照合先を、レビュー時（PR 上の現在の head）と push 前（送信するコミット）に分けて書く。
check agents_pr_size_tree_scope AGENTS.md \
  'At review time, its tree SHA must match the tree of the PR' \
  'Before pushing an over-limit commit to an existing PR' \
  '`scripts/agent-gh-pr-size-gate` checks the tree of the commit being pushed'
check command_team_marker_tree .agents/skills/command-team/SKILL.md \
  'git rev-parse <push する head SHA>^{tree}'
check triage_pr_size_tree_scope docs/agents/triage-labels.md \
  'at review time its tree SHA must match the tree of the PR head, and before a push the gate checks it against the commit being pushed'
check invariants_pr_size_tree_scope docs/agents/invariants.md \
  'レビュー時と必須チェックでは対象 PR の現在の head の tree' \
  'push 前のゲートでは送信するコミットの tree'
check decisions_pr_size_tree_scope docs/agents/decisions.md \
  '<!-- pr-size-exception tree=<push する head の tree SHA> -->'
# 分割の手順の本文は skill command-team から詳細文書へ移した（Issue #945）。骨格には止まる条件を残す。
check command_team_split_stop .agents/skills/command-team/SKILL.md \
  'Issue #1099 の移行中は、「分割を認めるとき」の注記が示すとおり skill 側を正本とする' \
  'Issue #1099 の移行中で旧語が残る' \
  'この skill の次の文言を正本として読む' \
  'base が main でない PR にはレビュースレッドを立てず、キューにも投入しない'
check command_team_split docs/agents/command-team-details.md \
  '分割案・手元の head の SHA と tree SHA・`git diff --stat origin/main...HEAD` の出力' \
  'base が main でない PR にはレビュースレッドを立てず、`automerge` も付けない'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "pr-size-stop-docs: ok"
