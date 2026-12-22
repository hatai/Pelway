#!/usr/bin/env bash
# 未署名コミットの既定の扱い（Issue #1338）の文言を固定するテスト。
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

# 正本: 未署名コミットだけではレビュー・Ready 化・QA を止めない。
check unsigned_progress_default .agents/skills/command-team/SKILL.md \
  '未署名コミットがあっても、それだけではレビュー・Ready 化・QA へ進めることを止めず' \
  'そのことだけでは hatai に確認しない'

# 正本: 既定で進められる範囲は、記録のある再署名失敗と技術的限界の merge コミットに限る。
check unsigned_scope .agents/skills/command-team/SKILL.md \
  '再署名の失敗の記録と `PELWAY_AGENT_SKIP_RESIGN=1` を使った理由・evidence が実装者メモか PR 本文にある未署名コミット' \
  'GitHub API で表現できず署名なしのまま残ったことが実装者メモか PR 本文に記録されているコミット' \
  'main の取り込みで入った merge コミットや、実行権限を持つ新規ファイルを含むコミットなど'

# 正本: 記録の無い実装コミットと名義の食い違うコミットは hatai に戻す。
check unsigned_exceptions .agents/skills/command-team/SKILL.md \
  '再署名の失敗の記録が無い実装コミット' \
  '作者・committer の名義がそのブランチの担当と食い違うコミット' \
  'この既定で進めず、hatai の判断に戻す'

# 正本: admin マージの対象、マージの条件、実行者を変えない。
check unsigned_merge_boundaries .agents/skills/command-team/SKILL.md \
  'admin マージの対象（下の 3 つ）を広げない' \
  'マージの条件（現在の head への有効な Approve、必須チェックの通過、同じ SHA の `pelway-qa` の合格）' \
  'キュー投入・admin マージの実行者は変えない' \
  '指揮役・実装担当・開発リードは、未署名コミットを理由に自分でマージしない' \
  '既定で進められる未署名コミットがある PR はキューに投入せず hatai に回す' \
  'チームの admin マージの対象に未署名コミットを追加するものではない' \
  'Trunk が未署名コミットを理由に拒否したことが分かったときは、指揮役はその PR を止め、`needs-human` を付けて hatai に報告する'

# 参照側は正本を指し、独自の範囲を広げない。
check unsigned_reference_implement .agents/skills/implement-issue/SKILL.md \
  '未署名コミットの既定の扱いは skill `command-team` の「マージ」が正本'
check unsigned_reference_runbook docs/agents/grokbot-runbook.md \
  '未署名コミットの既定の扱いは skill `command-team` の「マージ」が正本'

# 運用の決定にも同じ境界を残す。
check unsigned_decision docs/agents/decisions.md \
  '再署名の失敗の記録が無い実装コミットや名義の食い違うコミットは hatai の判断に戻す' \
  'admin マージの対象（3 つ）は広げない'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "unsigned-commit-docs: ok"
