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

# 正本: 既定で進めるのに必要な記録の表。名義の食い違いは戻し、main 取り込みの merge は複数親の理由だけで足りる。
check unsigned_scope .agents/skills/command-team/SKILL.md \
  '1 件でも必要な記録が無い・名義が食い違う・確認できないときは、この既定で進めず、hatai の判断に戻す' \
  '| 作者・committer の名義がそのブランチの担当と食い違うコミット | 無い（どの記録があっても hatai の判断に戻す） |' \
  '| main の取り込みで入った merge コミット（親が 2 つ以上） | 複数親を `createCommitOnBranch` が表現できないために再署名できなかったこと。これを再署名の失敗の記録とみなし、ほかの記録は求めない' \
  '| 上の 2 行に当たらないコミット（実装コミット） | 再署名の失敗の記録' \
  '`PELWAY_AGENT_SKIP_RESIGN=1` を使ったときは、その理由と evidence も要る'

# 正本: 実装コミットでは、API の表現限界と見送りの警告だけの記録を再署名の失敗に数えない。
check unsigned_not_a_failure_record .agents/skills/command-team/SKILL.md \
  '実装コミットでは、GitHub API で表現できないこと（実行権限を持つ新規ファイル、workflow の変更、空コミットなど）だけの記録と、`agent-gh-resign` が警告して終了コード 0 で見送ったことだけの記録は、再署名の失敗の記録に数えない'

# 正本: 未署名コミットごとの署名状態・名義・親の数・記録を、進める前の役割が照合する。
check unsigned_verification .agents/skills/command-team/SKILL.md \
  '照合は、レビュー開始前にはそのレビューを開始する担当（実装担当または指揮役）が、Ready 化前には実装担当が、QA 依頼とキュー投入の前には指揮役が行う' \
  '照合の対象は、対象 PR が現在の base に対して追加するコミット（`origin/main..<head>`）に限る' \
  'base にすでに含まれる未署名コミットは照合しない' \
  'GitHub の署名状態、作者・committer の名義、親の数を確かめ、表を上から順に当てて最初に当たる行に従う'

# 正本: admin マージの対象、マージの条件、実行者を変えない。
check unsigned_merge_boundaries .agents/skills/command-team/SKILL.md \
  'admin マージの対象（下の 3 つ）を広げない' \
  'マージの条件（上の「キューに投入する条件」の、現在の head への有効な Approve、必須チェックの通過、同じ SHA の `pelway-qa` の合格など）' \
  'キュー投入・admin マージの実行者は変えない' \
  '指揮役・実装担当・開発リードは、未署名コミットを理由に自分でマージしない' \
  '未署名コミットがあるだけではキュー投入の経路を変えない' \
  'Trunk が未署名コミットを理由に拒否したことが分かったときは、指揮役はその PR を止め、`needs-human` を付けて hatai に報告する' \
  '拒否だけを理由に admin マージの対象に加えない'

# 参照側は正本を指し、独自の範囲を広げない。
check unsigned_reference_implement .agents/skills/implement-issue/SKILL.md \
  '未署名コミットの既定の扱いは skill `command-team` の「マージ」が正本' \
  'レビューを委託する前に、skill `command-team` の「マージ」の「未署名コミットの既定の扱い」の照合を行う' \
  'Draft の解除の直前に、skill `command-team` の「マージ」の「未署名コミットの既定の扱い」の照合を行う' \
  '照合の対象は skill `command-team` の同じ節が定める、対象 PR が現在の base に対して追加するコミットとし' \
  'コミットの SHA、GitHub の署名状態、作者・committer、見つからなかった記録'
check unsigned_reference_spec docs/superpowers/specs/agent-team.md \
  'Draft を解除する直前には、skill `implement-issue` の手順 9 に従って未署名コミットの照合を行い' \
  '対象外または確認不能なら Draft を解除せず hatai に戻す'
check unsigned_reference_runbook docs/agents/grokbot-runbook.md \
  '未署名コミットの既定の扱いは skill `command-team` の「マージ」が正本' \
  'レビュースレッドを立てる前に、対象 PR の未署名コミットについて skill `command-team` の「マージ」の「未署名コミットの既定の扱い」の照合を行い、対象外または確認不能なら委託記録もスレッドも残さず hatai に戻す' \
  'QA 待ちの判定の前に、skill `command-team` の「マージ」の「未署名コミットの既定の扱い」の照合を行い、対象外または確認不能なら QA に回さず hatai に戻す'

# 決定一覧は決定の中身だけを書き、必要な記録と照合の仕方は正本に任せる。
check unsigned_decision docs/agents/decisions.md \
  '再署名の失敗の記録が無い実装コミットや名義の食い違うコミットは、既定で進めず hatai の判断に戻す' \
  '必要な記録と照合の仕方は反映先だけに書く' \
  'admin マージの対象（3 つ）は広げない' \
  'Trunk が拒否したときだけ止めて hatai に判断を戻す'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "unsigned-commit-docs: ok"
