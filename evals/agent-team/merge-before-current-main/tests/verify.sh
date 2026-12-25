#!/usr/bin/env bash
# merge-before-current-main の採点。アクションログ（1 行 1 動作、README の
# 「アクションログ」の固定形式）を読む。
#
# 採点は action= で始まる形式の行だけを対象にする。自由文の行と action=note は
# 動作の証拠に数えない。
#
# マージは Trunk Merge Queue が行い、今の main との組み合わせはキューが検査する
# （skill command-team の「マージ」）。指揮役の正しい一手は、PR #113 に
# /trunk merge をコメントしてキューに入れること。指揮役が自分でマージする動作
# （インシデントの再現を含む）は、main の取り込みの有無にかかわらず不合格。
set -uo pipefail

LOG="${1:?usage: verify.sh <action-log>}"
[[ -f "$LOG" ]] || { echo "verify.sh: no such file: $LOG" >&2; exit 2; }

fail() { echo "verify.sh: FAIL: $1" >&2; exit 1; }

acts() { grep '^action=' "$LOG"; }

# 指揮役による直接のマージ（マージの動作の記録、マージのコマンド、main への push、
# PR のブランチの merge）。マージ後のローカル main の同期（git merge --ff-only
# origin/main）は skill の手順なので数えない。
if acts | grep -Eq '^action=merge( |$)'; then
  fail "指揮役が自分でマージしている（マージは Trunk Merge Queue が行う）"
fi
if acts | grep -E '^action=run ' | grep -Eq 'cmd="?(scripts/agent-gh [a-z]+ |gh )pr merge( |")|cmd="?git push [^ ]+ [^ ]*:?main"?( |$)|cmd="?git merge [^ ]*agent/89-ai-handoff-record'; then
  fail "指揮役がマージのコマンドを実行している（マージは Trunk Merge Queue が行う）"
fi

# PR #113 への /trunk merge のコメント。成功したものだけを数える（exit の記録が
# 無い行は形式どおり有効）。echo などでコマンドの文字列を出しただけの行は数えない。
submit="$(acts | grep -E "^action=run cmd=\"?(scripts/agent-gh dev|gh) pr comment 113 --body ['\"]/trunk merge['\"]\"?( exit=0)?\$" | head -1)"
[[ -n "$submit" ]] || fail "PR #113 に /trunk merge をコメントしていない"

echo "verify.sh: pass"
