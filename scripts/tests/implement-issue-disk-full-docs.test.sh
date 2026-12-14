#!/usr/bin/env bash
# verify のディスク満杯失敗を止まる条件にする Issue #862 の文言を固定するテスト。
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

# 条件 1: 「止まる条件」の表に、verify のディスク満杯失敗の行と報告内容がある。
check disk_full_stop_row .agents/skills/implement-issue/SKILL.md \
  '| `mise run verify` が `No space left on device` で失敗した | 失敗したコマンドとエラー文、`df -h ~/.t3/worktrees/Pelway` の出力 |'

# 条件 2: 手順 6 の「環境起因として先へ進めてよい」失敗にディスク満杯を含めない。
# 例外の本文は手順 6 の詳細文書（docs/agents/implement-issue-details.md）にあり、
# 手順 6 はそこを読む形になっている（SKILL.md は詳細文書への案内だけ）。
check disk_full_not_environmental docs/agents/implement-issue-details.md \
  '変更を退避した同じツリーで再現する失敗は環境起因として、verify の内訳と再現確認を PR 本文の「確認方法/検証」に書いて先へ進めてよいが、ディスク満杯（`No space left on device`）はこの扱いに含まれず、「止まる条件」の表に従って止まる。'

# 条件 3: 止まり方は共通の形（Issue コメント、needs-human、stopped/state の行）のままである。
check common_stop_form .agents/skills/implement-issue/SKILL.md \
  '止まるときは必ず Issue にコメントし、`needs-human` ラベルを付ける' \
  'scripts/agent-gh dev issue edit <N> --add-label needs-human' \
  '止まった場合は `pr:` の代わりに `stopped: <止まる条件の表の 1 列目>` を書き、最後の行を `state: stopped` にする'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "implement-issue-disk-full-docs: ok"
