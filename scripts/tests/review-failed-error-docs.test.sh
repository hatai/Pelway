#!/usr/bin/env bash
# Issue #724 (b): skill review-pr の verdict: failed の報告で、error: 行に
# 失敗したコマンドとエラー（または満たせなかった手順の完了基準）を必ず書かせる
# 必須文言を固定するテスト。
# 位置づけ: このスクリプトは「文言が手順に存在する」という観測可能な事実だけを
# 確かめる決定的な検査（wording pin）であり、報告の形として意味が通るかの評価はしない
# （AGENTS.md「LLM judges」: 意味の確認は PR 本文での引用と skill review-pr のレビューで行う）。
# 文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

# check <name> <file> <pattern...> — すべての pattern が file にあれば合格。
check() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if ! grep -qF "$p" "$ROOT/$file"; then
      failures+=("$name: $file に無い: $p")
    fi
  done
}

# コマンドが失敗したときと、失敗していないときの error: の形。
check error_line .agents/skills/review-pr/SKILL.md \
  'error: <コマンド> → <エラーの要点>' \
  'error: 手順 <番号>: <満たせなかった完了の基準>'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "review-failed-error-docs: ok"
