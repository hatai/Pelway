#!/usr/bin/env bash
# スレッドを立てる前の確認（Issue #1778）の正本が runbook にあり、実装スレッドと
# 指揮役スレッドを立てる各手順がそこを参照していることを確かめる存在の確認（wording pin）。
# 手順の意味は評価しない（AGENTS.md「LLM judges」）。意味は PR 本文の引用とレビューで確かめる。
# あわせて、runbook の opencode の判定コマンドを取り出し、合成の規則に当てて出力を確かめる。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RUNBOOK=docs/agents/grokbot-runbook.md
PUSH=.agents/skills/implement-issue/references/push.md
ASSIGN=.agents/skills/command-team/references/assign.md
REF='スレッドを立てる前の確認'
NEW_PUSH='git push -u origin HEAD:agent/<Issue番号>-<slug>'
TAKEOVER_PUSH='git push origin HEAD:<PRブランチ>'
failures=()

# section <file> <見出しの行> — その見出しから、次の見出しの手前までを出す
section() {
  awk -v s="$2" '
    $0 == s { insec = 1; print; next }
    insec && /^#+ / { exit }
    insec { print }
  ' "$ROOT/$1"
}

# check <file> <見出しの行> <文言...>
check() {
  local file="$1" heading="$2" text p
  shift 2
  text="$(section "$file" "$heading")"
  for p in "$@"; do
    grep -qF -- "$p" <<<"$text" || failures+=("$file「$heading」: $p")
  done
}

check "$RUNBOOK" "### $REF" '通過' '拒否' '到達' '未確認' '.permissions.push' 't3 usage limits' '起動前の確認:'
check "$RUNBOOK" '### 割り当て・停止・再開' "$REF"
check "$RUNBOOK" '### 実装を始める' "$REF"
check "$RUNBOOK" '### 既存の PR ブランチを引き継ぐ' "$REF"
check "$RUNBOOK" '### 利用上限で止まった指揮役の立て直し' "$REF"
check docs/agents/conductor-context.md '## 恒久交代' "$REF"
check docs/agents/command-team-details.md '### 開始のチェック' "$REF"
check .agents/skills/command-team/SKILL.md '## 決まり（毎回守る）' "$REF"
check .agents/skills/command-team/SKILL.md '### 実装のモデルと effort' "$REF"
check "$ASSIGN" '## 実装のモデルと effort' "$REF"
check "$ASSIGN" '### GLM の実装・調査スレッドが止まったとき' "$REF"

# 判定するコマンドと、手順書が使わせるコマンドが同じ文字列であること
check "$PUSH" '## 検査して push する' "$NEW_PUSH" "$TAKEOVER_PUSH"
check "$RUNBOOK" "### $REF" "新しい実装は \`$NEW_PUSH\`" "引き継ぎは \`$TAKEOVER_PUSH\`" \
  "-- $NEW_PUSH" "--arg cmd '$NEW_PUSH'"
check "$RUNBOOK" '### 既存の PR ブランチを引き継ぐ' "$TAKEOVER_PUSH"

# opencode の判定コマンド: runbook のコードブロックを、合成の規則を返す opencode の関数で実行する
opencode_block="$(section "$RUNBOOK" "### $REF" | awk '/^opencode debug agents/ { on = 1 } on && /^```/ { exit } on { print }')"
[[ -n "$opencode_block" ]] || failures+=("$RUNBOOK に opencode の判定コマンドが無い")

# verdict <push の形> <規則の JSON 配列> — runbook のコマンドで判定した effect を出す
verdict() {
  local block="${opencode_block/"$NEW_PUSH"/"$1"}" perms="$2"
  # shellcheck disable=SC2329 # eval する判定コマンドが呼ぶ
  opencode() { jq -nc --argjson p "$perms" '[{id: "build", permissions: $p}]'; }
  eval "$block" | jq -r 'if . == null then "null" else .effect end'
}

# expect <期待する effect> <push の形> <規則の JSON 配列>
expect() {
  local got
  got="$(verdict "$2" "$3" 2>&1)"
  [[ "$got" == "$1" ]] || failures+=("opencode の判定: $2 が $1 でなく $got")
}

# rules <明示した push の effect（空なら規則なし）>
rules() {
  jq -nc --arg e "$1" '
    def r($p; $e): {action: "shell", resource: $p, effect: $e};
    [r("git push *"; "deny")]
    + (if $e == "" then [] else [r("git push -u origin HEAD:agent/*"; $e), r("git push origin HEAD:agent/*"; $e)] end)
    + [r("git push *main*"; "deny"), r("git push *--force*"; "deny"), r("git push *--delete*"; "deny")]'
}

for form in 'git push -u origin HEAD:agent/1803-sample' 'git push origin HEAD:agent/1803-sample' \
  'git push origin HEAD:agent/investigate-sample'; do
  expect allow "$form" "$(rules allow)"
  expect deny "$form" "$(rules '')"
  expect ask "$form" "$(rules ask)"
done
for form in 'git push -u origin HEAD' 'git push' 'git push origin HEAD:main' \
  'git push --force origin HEAD:agent/1803-sample' 'git push origin --delete agent/1803-sample' \
  'git push -u origin HEAD:agent/1803-main-sample'; do
  expect deny "$form" "$(rules allow)"
done

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "prelaunch-check-docs: ok"
