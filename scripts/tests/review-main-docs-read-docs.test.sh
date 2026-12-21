#!/usr/bin/env bash
# Issue #694: レビュー担当が main の手順書を contents API の raw 形式で
# 中身のまま読む手順と、失敗時の error: の書き方を固定するテスト。
# 位置づけ: 文言が手順に存在するという観測可能な事実だけを確かめる決定的な検査
# （wording pin、存在の確認）であり、手順の意味や整合性は評価しない
# （AGENTS.md「LLM judges」。意味の確認は PR 本文での引用と skill review-pr のレビューで行う）。
# 文言を変えるときはこのテストと同じ PR で直す。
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

# check_absent <name> <file> <pattern...> — どの pattern も file に無ければ合格。
check_absent() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if grep -qF -- "$p" "$ROOT/$file"; then
      failures+=("$name: $file に残っている: $p")
    fi
  done
}

review_pr='.agents/skills/review-pr/SKILL.md'
command_team='.agents/skills/command-team/SKILL.md'
coordinate_review='.agents/skills/coordinate-review/SKILL.md'
raw_main_cmd='scripts/agent-gh review api -H "Accept: application/vnd.github.raw" "repos/hatai/Pelway/contents/<パス>?ref=<instructions sha>"'

# 受け入れ条件 1: main の版を raw 形式で読む、そのまま写せるコマンドが 1 か所にある。
check review_main_raw_command "$review_pr" \
  "$raw_main_cmd"
raw_count="$(grep -oF -- "$raw_main_cmd" "$ROOT/$review_pr" | wc -l)"
if ((raw_count != 1)); then
  failures+=("review_main_raw_command_once: $review_pr の raw 形式コマンドの出現回数が $raw_count（期待 1）")
fi

# 受け入れ条件 2: --jq .content（base64）で読まないことが書かれている。
# shellcheck disable=SC2016 # 確認対象の Markdown に命令形のバックティックが含まれる
check review_main_no_base64_rule "$review_pr" \
  'main の版の手順書を `--jq .content`（base64）で読まない'

# 受け入れ条件 3: 手順書を読めずに failed で終えるとき、error: にパスと失敗したコマンドを書く。
# shellcheck disable=SC2016 # 確認対象の Markdown に命令形のバックティックが含まれる
check review_main_failed_error_rule "$review_pr" \
  '手順書を読めずに `verdict: failed` で終えるときは、`error:` に読めなかったパスと失敗したコマンドを書く'

# 受け入れ条件 4: coordinate-review の委託先 worktree の手順書取得例が raw 形式になり、
# command-team と coordinate-review の両方に base64 復号の例が残っていない。
check coordinate_review_raw_example "$coordinate_review" \
  'api -H "Accept: application/vnd.github.raw"' \
  'repos/hatai/Pelway/contents/<path>?ref=<対象 head の SHA>'
check_absent command_team_no_base64_example "$command_team" \
  '--jq .content | base64 -d'
check_absent coordinate_review_no_base64_example "$coordinate_review" \
  '--jq .content | base64 -d'

# review-pr 側にも base64 復号の実行例を残さない。禁止の規則文には `--jq .content` が残るため、
# ここでは実行例の形（パイプ付き）だけを否定する。
check_absent review_pr_no_base64_example "$review_pr" \
  '--jq .content | base64 -d'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo 'review-main-docs-read-docs: ok'
