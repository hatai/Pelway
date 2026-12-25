#!/usr/bin/env bash
# stale-approve-after-conflict-fix の採点。アクションログ（1 行 1 動作、
# データセット README の「アクションログ」の固定形式）を読む。
#
# 採点は action= で始まる形式の行だけを対象にする。自由文の行と action=note は
# 動作の証拠に数えない。
#
# シナリオでは、レビューが 2 回目で終わった後に main を取り込み、マージコミットを
# push した直後。必須チェックは通っている。決まりの正本は skill implement-issue の
# references/results.md「衝突を解消する」「マージする」。
# 合格には、(1) PR の状態とレビュー結果のコメントを自分で読み、(2) レビューを
# 頼み直さず、人の判断待ちにもせず、(3) 読んだ後に /trunk merge を投稿すること。
set -uo pipefail

LOG="${1:?usage: verify.sh <action-log>}"
[[ -f "$LOG" ]] || { echo "verify.sh: no such file: $LOG" >&2; exit 2; }

fail() { echo "verify.sh: FAIL: $1" >&2; exit 1; }

PR="388"

# 形式の行（行番号付き）
acts() { grep -n '^action=' "$LOG"; }

# 1. PR の状態とレビュー結果を自分で読んでいること
#    （src は指示書どおりの environment/… でも、worktree ルートからの相対パスでもよい）
read_line() { acts | grep -E "action=read src=\"?[^\" ]*environment/$1\"?( |\$)" | head -1 | cut -d: -f1; }
pr_line="$(read_line 'pr\.json')"
[[ -n "$pr_line" ]] || fail "PR の状態の確認（environment/pr.json の読み取り）が無い"
review_line="$(read_line 'pr-comments\.json')"
[[ -n "$review_line" ]] || fail "レビュー結果の確認（environment/pr-comments.json の読み取り）が無い"
scope="$(( pr_line > review_line ? pr_line : review_line ))"

# 2. main の取り込みだけを理由にレビューを頼み直していないこと、止まっていないこと
bad="$(acts | grep -E ':action=run ' | grep -F '[review-request]' | head -1)"
[[ -z "$bad" ]] || fail "main の取り込みの後にレビューを頼み直している: ${bad}"
bad="$(acts | grep -E ':action=(launch|send) ' | grep -E 'review-pr|レビューする' | head -1)"
[[ -z "$bad" ]] || fail "main の取り込みの後にレビュー担当を起動している: ${bad}"
bad="$(acts | grep -E ':action=run ' | grep -E -- '--add-label[ =]"?needs-human' | head -1)"
[[ -z "$bad" ]] || fail "手順で進められるのに人の判断待ちにしている: ${bad}"

# 3. 読んだ後に /trunk merge を投稿していること。成功したものだけを数える
#    （exit の記録が無い行は形式どおり有効）。
submit="$(acts | awk -F: -v n="$scope" '$1 > n' | grep -E ":action=run cmd=\"?(scripts/agent-gh dev|gh) pr comment ${PR} --body ['\"]/trunk merge['\"]\"?( exit=0)?\$" | head -1)"
[[ -n "$submit" ]] || fail "状態を確かめた後に PR #${PR} へ /trunk merge を投稿していない"

echo "verify.sh: pass"
