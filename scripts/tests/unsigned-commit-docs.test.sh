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

# 正本: 既定で進められる範囲は、記録のある再署名失敗と GitHub API で表現できないコミットに限る。
check unsigned_scope .agents/skills/command-team/SKILL.md \
  '再署名の失敗の記録と `PELWAY_AGENT_SKIP_RESIGN=1` を使った理由・evidence が実装者メモか PR 本文にある未署名コミット' \
  'GitHub API で表現できず署名なしのまま残ったことが実装者メモか PR 本文に記録されているコミット' \
  'main の取り込みで入った merge コミットや、実行権限を持つ新規ファイルを含むコミットなど'

# 正本: 記録の無い実装コミットと名義の食い違うコミットは hatai に戻す。
check unsigned_exceptions .agents/skills/command-team/SKILL.md \
  '上のどちらの記録も無い実装コミット' \
  '作者・committer の名義がそのブランチの担当と食い違うコミット' \
  'この既定で進めず、hatai の判断に戻す'

# 正本: agent-gh-resign の見送り警告だけでは再署名失敗にせず、表現不能理由を特定する警告だけを API 表現限界の根拠にする。
check unsigned_resign_skip_classification .agents/skills/command-team/SKILL.md \
  '`agent-gh-resign` が警告して終了コード 0 で見送った場合、その警告だけでは再署名の失敗の記録にならない' \
  'コミットごとの表現不能理由（マージまたは親なし、workflow 変更、mode/type、空コミットなど）を特定する警告' \
  '作者・committer の名義の食い違いを理由とする警告は、表現不能理由を特定していても、既定で進められる記録に含めない' \
  '署名済みと署名なしの混在や範囲のつながりを理由に見送った警告は、そのコミット自体の表現不能理由を特定しない限り、既定で進められる記録に含めない'

# 正本: 未署名コミットごとの署名状態・名義・対応する記録を、進める前の役割が照合する。
check unsigned_verification .agents/skills/command-team/SKILL.md \
  'この照合は、レビュー開始前にはそのレビューを開始する担当（実装担当または指揮役）が、Ready 化前には実装担当が、QA 依頼とキュー投入の前には指揮役が行う' \
  '現在の head に含まれる未署名コミットごとに、GitHub の署名状態、作者・committer の名義、そのコミットに対応する記録が実装者メモか PR 本文にあるかを照合する' \
  '対象外または確認不能なら、この既定で進めず、hatai の判断に戻す'

# 正本: admin マージの対象、マージの条件、実行者を変えない。
check unsigned_merge_boundaries .agents/skills/command-team/SKILL.md \
  'admin マージの対象（下の 3 つ）を広げない' \
  'マージの条件（現在の head への有効な Approve、必須チェックの通過、同じ SHA の `pelway-qa` の合格）' \
  'キュー投入・admin マージの実行者は変えない' \
  '指揮役・実装担当・開発リードは、未署名コミットを理由に自分でマージしない' \
  '未署名コミットがあるだけではキュー投入の経路を変えない' \
  'チームの admin マージの対象に未署名コミットを追加するものではない' \
  'Trunk が未署名コミットを理由に拒否したことが分かったときは、指揮役はその PR を止め、`needs-human` を付けて hatai に報告する' \
  '拒否だけを理由に admin マージの対象に加えない'

# 参照側は正本を指し、独自の範囲を広げない。
check unsigned_reference_implement .agents/skills/implement-issue/SKILL.md \
  '未署名コミットの既定の扱いは skill `command-team` の「マージ」が正本' \
  'レビューを委託する前に、skill `command-team` の「マージ」の「未署名コミットと nit の既定の扱い」の照合を行う' \
  'Draft の解除の直前に、skill `command-team` の「マージ」の「未署名コミットと nit の既定の扱い」の照合を行う' \
  'コミットの SHA、GitHub の署名状態、作者・committer、見つからなかった記録'
check unsigned_reference_spec docs/superpowers/specs/agent-team.md \
  'Draft を解除する直前には、skill `implement-issue` の手順 9 に従って未署名コミットの照合を行う' \
  '対象外または確認不能なら Draft を解除せず hatai に戻す'
check unsigned_reference_runbook docs/agents/grokbot-runbook.md \
  '未署名コミットの既定の扱いは skill `command-team` の「マージ」が正本' \
  'レビュースレッドを立てる前に、対象 PR の未署名コミットについて skill `command-team` の「マージ」の「未署名コミットと nit の既定の扱い」の照合を行い、対象外または確認不能なら委託記録もスレッドも残さず hatai に戻す' \
  'QA 待ちの判定の前に、skill `command-team` の「マージ」の「未署名コミットと nit の既定の扱い」の照合を行い、対象外または確認不能なら QA に回さず hatai に戻す'

# 運用の決定にも同じ境界を残す。
check unsigned_decision docs/agents/decisions.md \
  'これらのどちらの記録も無い実装コミットや名義の食い違うコミットは hatai の判断に戻す' \
  '警告で見送っただけでは再署名の失敗の記録にせず' \
  'コミットごとの表現不能理由を特定する警告だけを API 表現限界の記録の根拠にする' \
  '作者・committer の名義の食い違いを理由とする警告は、表現不能理由を特定していても、既定で進められる記録に含めない' \
  'admin マージの対象（3 つ）は広げない' \
  'Trunk が拒否したときだけ止めて hatai に判断を戻す'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "unsigned-commit-docs: ok"
