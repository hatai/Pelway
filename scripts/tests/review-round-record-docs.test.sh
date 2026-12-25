#!/usr/bin/env bash
# round 4 到達の記録と、QA 依頼・マージ方法の順序（Issue #725 round 5）
# の文言を固定するテスト。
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

# ラウンドの番号は履歴から続ける。
check round_summary_record_coordinate_summary .agents/skills/coordinate-review/references/summary.md \
  'ラウンドサマリーの `<R>` は、PR の未編集のラウンドサマリー履歴に残る最大 `<R>` から続ける' \
  'REST の `user.login` が `pelway-dev[bot]` で `user.type` が `Bot`、`created_at` と `updated_at` が同じ（未編集の）もので、1 行目が `### review round <R>` のものだけに限る' \
  '新しいラウンドでは最大 `<R>` + 1 を使い、同じラウンドのままやり直すときは同じ `<R>` を使う' \
  '`<R>` を推測せず、委託元の役割スキルが定める停止条件に従って止まる'

# 指揮役のスキルは、レビューの回数を書き写さず AGENTS.md を指す（Issue #1487）。
check round_ref_command_team .agents/skills/command-team/SKILL.md \
  '### レビューのラウンド' \
  '「Review passes」と「After the second pass」が正本'
check round_count_ref_coordinate_summary .agents/skills/coordinate-review/references/summary.md \
  '新しいラウンドかどうかは skill `command-team` の「レビューのラウンド」の数え方で決める' \
  '仕様見直しでラウンドを数え直したとき（skill `command-team` の「レビューのラウンド」）も、サマリーの `<R>` は履歴から続ける' \
  '履歴から round の記録を確かめられないとき（条件と履歴の連続の定義は skill `command-team` の「レビューのラウンド」）は'
# 指摘の分類の基準とレビューの回数の正本（Issue #1422）。
check agents_review_rules AGENTS.md \
  'Fix in this PR: (a) an acceptance criterion is not met' \
  'Separate Issue: none of the above' \
  'No action: no such path can be written down' \
  'a PR gets at most two' \
  'there is no third pass' \
  'the reviewer fixes the document and pushes the fix to the PR branch' \
  'Reviewers push documentation text only'

# 変更の段階の見出し（ほかの文書とスクリプトが参照する）。
check review_tiers .agents/skills/command-team/SKILL.md '### 変更の段階'

check merge_only_recheck docs/agents/qa-checklist.md '## main の取り込みのあとの QA'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "review-round-record-docs: ok"
