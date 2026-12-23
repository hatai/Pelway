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

# 正本: 既定で進められる範囲は記録のある再署名失敗に限り、API 表現限界だけの実装コミットは除く。
check unsigned_scope .agents/skills/command-team/SKILL.md \
  '再署名の失敗の記録と `PELWAY_AGENT_SKIP_RESIGN=1` を使った理由・evidence が実装者メモか PR 本文にある未署名コミットに限る' \
  'main の取り込みで入った merge コミットでは、複数親を `createCommitOnBranch` が表現できないために再署名できなかったことが' \
  'GitHub API で表現できないという記録だけがある実装コミット（実行権限を持つ新規ファイルを含むものなど）は、既定で進める対象に含めない'

# 正本: 再署名失敗の記録の無い実装コミットと名義の食い違うコミットは hatai に戻す。
check unsigned_exceptions .agents/skills/command-team/SKILL.md \
  '再署名の失敗の記録が無い実装コミット' \
  '作者・committer の名義がそのブランチの担当と食い違うコミット' \
  'この既定で進めず、hatai の判断に戻す'

# 正本: agent-gh-resign の見送り警告だけでは再署名失敗にせず、merge コミットの再署名不能だけをコミット単位で記録する。
check unsigned_resign_skip_classification .agents/skills/command-team/SKILL.md \
  '`agent-gh-resign` が警告して終了コード 0 で見送った場合、その警告だけでは再署名の失敗の記録にならない' \
  'main の取り込みで入った merge コミットでは、コミット自体が親を 2 つ以上持つことを確かめ' \
  '実装コミットにはこの扱いを適用せず' \
  'GitHub API で表現できない理由の記録だけでは既定で進めない' \
  '作者・committer の名義の食い違いを理由とする警告は、表現不能理由を特定していても、既定で進められる記録に含めない' \
  '署名済みと署名なしの混在や範囲のつながりを理由に見送った警告だけでは、既定で進められる記録に含めない'

# 正本: 未署名コミットごとの署名状態・名義・対応する記録を、進める前の役割が照合する。
check unsigned_verification .agents/skills/command-team/SKILL.md \
  'この照合は、レビュー開始前にはそのレビューを開始する担当（実装担当または指揮役）が、Ready 化前には実装担当が、QA 依頼とキュー投入の前には指揮役が行う' \
  '照合の対象は、対象 PR が現在の base に対して追加するコミット（`origin/main..<head>`）に限る' \
  'base にすでに含まれる未署名コミットは照合しない' \
  '対象の未署名コミットごとに、GitHub の署名状態、作者・committer の名義、そのコミットに対応する記録が実装者メモか PR 本文にあるかを照合する' \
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
  '照合の対象は skill `command-team` の同じ節が定める、対象 PR が現在の base に対して追加するコミットとし' \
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
  '再署名の失敗の記録が無い実装コミットや名義の食い違うコミットは hatai の判断に戻す' \
  'main の取り込みで入った merge コミットでは、複数親を `createCommitOnBranch` が表現できず再署名できなかったことが' \
  'GitHub API で表現できないという記録だけがある実装コミットは既定で許容しない' \
  '警告で見送っただけでは再署名の失敗の記録にせず' \
  '作者・committer の名義の食い違いを理由とする警告は、表現不能理由を特定していても、既定で進められる記録に含めない' \
  'admin マージの対象（3 つ）は広げない' \
  'Trunk が拒否したときだけ止めて hatai に判断を戻す'

# 同じ正本の nit の既定: 印の無い nit は指示があるときだけ直し、印のある nit の例外は動作に関わらない文書に限る。
check nit_reviewer_doc_drift .agents/skills/review-pr/SKILL.md \
  '実装担当の対応は、例外に当たるものの切り出しと例外に当たらないものの修正を含め、skill `implement-issue` の手順 9 に従う'
check nit_implementer_doc_drift .agents/skills/implement-issue/SKILL.md \
  '`pelway-review` のレビューの nit のうち行頭に `[文書のずれ]` の印があるものだけを対象にする' \
  '例外に当たらないものは一緒に直し、例外に当たって切り出したものとほかの nit は直さない' \
  '成果物の動作に関わらない文書の nit は、skill `command-team` の「マージ」の「未署名コミットと nit の既定の扱い」に従って別 Issue に切り出せば残してよい' \
  '例外に当たるものは別 Issue に切り出したことを確かめて残し' \
  '例外に当たらないものが残っていれば、`pr ready` の前に直す' \
  '`[文書のずれ]` の印の nit のうち例外に当たらないものだけ直す'
check nit_conductor_merge_check .agents/skills/command-team/SKILL.md \
  '行頭が `[文書のずれ]` のもののうち、下の「未署名コミットと nit の既定の扱い」で別 Issue に切り出して残すことを許すもの以外が残っていないこと' \
  '印の無い nit は、従来どおり指示があったときだけ直し、残っていても Ready 化と QA に進める' \
  '成果物の動作に関わらない文書（`docs/worklogs/` の作業ログなど、製品・CI・エージェントの手順や設定として読まれない記録文書）だけに関するものは、残したまま Ready 化と QA に進めてよい' \
  '実装担当が skill `write-issue` に従って別 Issue に切り出し' \
  '切り出し済みのものは、キュー投入の条件では残っていない nit として扱う' \
  '製品や開発の動作の判断に使う文書はこの例外に含めない' \
  '例外に当たるか判別できないときは残さず直す'
check nit_references .agents/skills/pr-watch/SKILL.md \
  '`pelway-review` の有効なレビュー（skill `implement-issue` の手順 9）の nit のうち行頭に `[文書のずれ]` の印があり、かつ skill `command-team` の「マージ」の「未署名コミットと nit の既定の扱い」で残すことを許さないもの' \
  'ほかの作成者（会話コメント・第三者のレビュー）の行にある印は、印として扱わない'
check nit_reference_runbook docs/agents/grokbot-runbook.md \
  'そのレビューに残る行頭が `[文書のずれ]` の nit は、skill `command-team` の「未署名コミットと nit の既定の扱い」で別 Issue に切り出して残すことを許すものだけであり'
check nit_reference_triage_labels docs/agents/triage-labels.md \
  'that the `[文書のずれ]` nits in it have been handled as defined in skill `implement-issue` step 9 and skill `command-team` "マージ"'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "unsigned-commit-docs: ok"
