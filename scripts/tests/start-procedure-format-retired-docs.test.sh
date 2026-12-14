#!/usr/bin/env bash
# 開始手順の様式の試行終了状態を固定するテスト（Issue #994）。
# 位置づけ: 文言が文書に存在する・しないことだけを確かめる決定的な検査（wording pin、存在の確認）であり、
# 終了記録として意味が十分かどうかは評価しない（AGENTS.md「LLM judges」。意味の確認はレビューで行う）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FMT=docs/agents/start-procedure-format.md
INV=.agents/skills/investigate-bug/SKILL.md
failures=()

check() {
  local name="$1" file="$2"
  shift 2
  if [[ ! -f "$ROOT/$file" ]]; then
    failures+=("$name: $file が無い")
    return
  fi
  local p
  for p in "$@"; do
    if ! grep -qF -- "$p" "$ROOT/$file"; then
      failures+=("$name: $file に無い: $p")
    fi
  done
}

check_absent() {
  local name="$1" file="$2" pattern="$3"
  if [[ ! -f "$ROOT/$file" ]]; then
    failures+=("$name: $file が無い")
    return
  fi
  if grep -qF -- "$pattern" "$ROOT/$file"; then
    failures+=("$name: $file に残っている: $pattern")
  fi
}

# 様式文書は現役の手順ではなく、試行終了・吸収済みの記録である。
check retired_state "$FMT" \
  '# 開始手順の様式（試行終了・吸収済み）' \
  'この文書は現役の手順ではない' \
  '新しいスレッドはこの文書を手順として使わず' \
  '価値が確認できた部分は skill `investigate-bug` 本体に吸収済みである' \
  '様式という独立した層は畳む'
check_absent still_trial "$FMT" 'この様式は試行中である'
check_absent still_assigned "$FMT" '使うのは、試行の割り当て'

# 吸収した部分と、吸収しなかった部分の理由が終了記録に残る。
check absorbed_record "$FMT" \
  '## 吸収した部分' \
  '開始時に `docs/agents/principles.md` と対象 skill の止まる条件を確認する' \
  '完了・通過・原因の確定を報告するときは、実行した確認とその結果を報告に残し、確認していないことは確認していないと書く'
check not_absorbed_record "$FMT" \
  '## 吸収しなかった部分と理由' \
  '骨格読み' \
  'skill ツールが部分読み込みに対応せず' \
  'ステップを todo に逐語コピーして進める' \
  'OpenCode に todo の道具が無く'

# 試行の割り当てと測定は、終了した記録として Issue の記録列へ辿れる。
check trial_measurement_record "$FMT" \
  '## 試行の割り当てと測定（終了した記録）' \
  'Issue #942' \
  'Issue #486' \
  'Issue #570' \
  'Issue #710' \
  '止まる条件の踏み外しは全試行で 0 件' \
  'Issue #486 の測定の範囲では、トークン消費の内訳で'

# investigate-bug 本体への吸収は investigate-bug-split-docs.test.sh が確かめる。
# このテストでは、試行参照が investigate-bug に残らないことだけを確かめる。
check_absent investigate_trial_reference "$INV" '試行中: 開始手順の様式'
check_absent investigate_format_reference "$INV" 'docs/agents/start-procedure-format.md'

# 終了した様式への運用参照を、ほかの正本と詳細文書に残さない。
for file in \
  .agents/skills/implement-issue/SKILL.md \
  docs/agents/implement-issue-details.md \
  .agents/skills/command-team/SKILL.md \
  docs/agents/principles.md; do
  check_absent "stale_reference_${file//\//_}" "$file" 'docs/agents/start-procedure-format.md'
done
check_absent principles_temporary_rule docs/agents/principles.md 'poteto-mode の開始手順の様式'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}"
  exit 1
fi
echo "PASS: start-procedure-format-retired-docs"
