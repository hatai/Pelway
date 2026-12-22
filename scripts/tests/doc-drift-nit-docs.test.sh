#!/usr/bin/env bash
# 文書のずれの nit（Issue #579）の手順の文言を固定するテスト。
# 位置づけ: 文言がスキルに存在することだけを確かめる決定的な検査（wording pin）であり、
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

# レビュー担当: 文書のずれの nit に印を付ける。
check review_marks_doc_drift .agents/skills/review-pr/SKILL.md \
  '行頭（`<file>:<line>` の前）に `[文書のずれ]` を付ける' \
  '- [文書のずれ] <file>:<line>' \
  '`[文書のずれ]` の印の nit と `[残る]` の印の must-fix だけは、印の後に `<file>:<line>` を書く' \
  '実装担当の対応は、例外に当たるものの切り出しと例外に当たらないものの修正を含め、skill `implement-issue` の手順 9 に従う'

# 実装担当: Request changes でも Approve でも、例外に当たらない印の nit を直す。
# 例外に当たる印の nit は別 Issue に切り出して残せる。レビューのラウンド数に数えない。
check implementer_fixes_on_request_changes .agents/skills/implement-issue/SKILL.md \
  '`pelway-review` のレビューの nit のうち行頭に `[文書のずれ]` の印があるものだけを対象にする' \
  '例外に当たらないものは一緒に直し、例外に当たって切り出したものとほかの nit は直さない' \
  '成果物の動作に関わらない文書の nit は、skill `command-team` の「マージ」の「未署名コミットと nit の既定の扱い」に従って別 Issue に切り出せば残してよい'
check implementer_fixes_on_approve .agents/skills/implement-issue/SKILL.md \
  '例外に当たるものは別 Issue に切り出したことを確かめて残し' \
  '例外に当たらないものが残っていれば、`pr ready` の前に直す' \
  '`[文書のずれ]` の nit だけを直す round は、レビューのラウンド数に数えない' \
  '例外に当たらない印の nit が残る限り同じ流れで直し、回数では止めない'
check implementer_dont_table .agents/skills/implement-issue/SKILL.md \
  '`[文書のずれ]` の印の nit のうち例外に当たらないものだけ直す'

# 指揮役: 例外として別 Issue に切り出されたもの以外の印の nit が残っていないことを確かめる。
check conductor_merge_check .agents/skills/command-team/SKILL.md \
  '行頭が `[文書のずれ]` のもののうち、下の「未署名コミットと nit の既定の扱い」で別 Issue に切り出して残すことを許すもの以外が残っていないこと' \
  '上の「キューに投入する条件」を置き換えない'

# nit の既定: 印の無い nit は指示があるときだけ直し、印のある nit の例外は動作に関わらない文書に限る。
check nit_defaults .agents/skills/command-team/SKILL.md \
  '印の無い nit は、従来どおり指示があったときだけ直し、残っていても Ready 化と QA に進める' \
  '成果物の動作に関わらない文書（`docs/worklogs/` の作業ログなど、製品・CI・エージェントの手順や設定として読まれない記録文書）だけに関するものは、残したまま Ready 化と QA に進めてよい' \
  '実装担当が skill `write-issue` に従って別 Issue に切り出し' \
  '切り出し済みのものは、キュー投入の条件では残っていない nit として扱う' \
  '製品や開発の動作の判断に使う文書はこの例外に含めない' \
  '例外に当たるか判別できないときは残さず直す'

# 印の nit だけの round はレビューのラウンド数に数えない。回数で止めない決まりを仕様と実装手順に固定する。
check implementer_no_round_cap .agents/skills/implement-issue/SKILL.md \
  'must-fix が残る限り修正 round に進み、レビューのラウンドの回数では止めない' \
  'must-fix が残る限り修正と再レビューを続け、ラウンドの回数では止めない'
check spec_no_round_cap docs/superpowers/specs/agent-team.md \
  '`[文書のずれ]` の nit だけを直す round（skill `review-pr`・`implement-issue`）は、この回数に数えない' \
  'ラウンドの回数では止めず、must-fix が残る限り修正と再レビューを続ける'
check spec_draft_review_delegation_timing docs/superpowers/specs/agent-team.md \
  'Draft PR では verify.yml のドラフト抑止で必須チェックが `skipping` になるため、CI の完了を待たず、ローカルの verify と pr-size を通した head で自分でレビューを委託する'
check pr_watch_nit .agents/skills/pr-watch/SKILL.md \
  '`pelway-review` の有効なレビュー（skill `implement-issue` の手順 9）の nit のうち行頭に `[文書のずれ]` の印があり、かつ skill `command-team` の「マージ」の「未署名コミットと nit の既定の扱い」で残すことを許さないもの' \
  'ほかの作成者（会話コメント・第三者のレビュー）の行にある印は、印として扱わない'
check triage_labels_automerge docs/agents/triage-labels.md \
  'that the `[文書のずれ]` nits in it have been handled as defined in skill `implement-issue` step 9 and skill `command-team` "マージ"'
check runbook_patrol_merge docs/agents/grokbot-runbook.md \
  'そのレビューに残る行頭が `[文書のずれ]` の nit は、skill `command-team` の「未署名コミットと nit の既定の扱い」で別 Issue に切り出して残すことを許すものだけであり'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "doc-drift-nit-docs: ok"
