#!/usr/bin/env bash
# 指標 3 で round を確定できないレビューの置き方を全列挙する手順の文言を固定する。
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

check metric3_unknown_review_enumeration docs/agents/command-team-details.md \
  'round 番号を確定できないレビューの置き方は、round 再構成の証跡と時系列に矛盾するものを除いて全列挙する' \
  '前後の round への合算' \
  'round 番号の空きに入る独立した round' \
  'round 2 より前なら round 1 として除外' \
  '置き方ごとに新規・継続の判定と平均差をやり直す'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "owner-continuity-metric3-docs: ok"
