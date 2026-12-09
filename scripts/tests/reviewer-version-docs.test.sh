#!/usr/bin/env bash
# reviewer-version の記録と仮説対応表の必須文言を固定する wording pin。
# 文言の存在だけを確かめ、意味の判定はレビューに委ねる。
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
check reviewer_version_review_pr .agents/skills/review-pr/SKILL.md \
  '<!-- reviewer-version: instructions=<sha> action=<ver> model=<id> taxonomy=<ver> -->' \
  '`Reviewer:` の直前に reviewer-version の 1 行を必ず書く' \
  'instructions には指示の解決に使った main のコミット SHA' \
  '現在の委託実行では action=none' \
  'taxonomy には、指示の解決に使った main の版の docs/agents/review-finding-classes.md にある「分類表の版」'
check reviewer_version_round_summary .agents/skills/implement-issue/SKILL.md \
  'reviewer-version: instructions=<sha> action=<ver> model=<id> taxonomy=<ver>' \
  '処理したレビューの reviewer-version 行から写す'
check taxonomy_version docs/agents/review-finding-classes.md \
  '分類表の版: 1' \
  '分類表を変えるときは版を 1 つ進める'
check hypothesis_register docs/agents/review-round-analysis.md \
  '| 5 | 主担当の継続は、交代 round の新規 must-fix を減らす |' \
  '| 12 | レビュワーの自己改善ループは、誤検知と重大な見落としを減らす |' \
  '判定' \
  '根拠'
if ((${#failures[@]})); then
  printf 'FAIL: %s
' "${failures[@]}" >&2
  exit 1
fi
echo 'reviewer-version-docs: ok'
