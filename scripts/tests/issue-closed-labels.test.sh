#!/usr/bin/env bash
# issue-closed-labels.yml の検査。倒すべき筋:
#   - closed 以外のイベントで走り、作業中の Issue からラベルが外れる
#   - 開き直された Issue からラベルが外れる
#   - 外すラベルが増減する、権限が issues: write より広がる
# run の中身は workflow から取り出し、gh を偽物に替えて実際に走らせる。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORKFLOW="$ROOT/.github/workflows/issue-closed-labels.yml"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=()

expect() { # <名前> <期待> <実際>
  [[ "$2" == "$3" ]] || failures+=("$1: 期待 '$2' / 実際 '$3'")
}
wf() { yq -o=json -I=0 "$1" "$WORKFLOW"; }

expect "トリガー" '{"issues":{"types":["closed"]}}' "$(wf '.on')"
expect "workflow の権限" '{}' "$(wf '.permissions')"
expect "job の数" '1' "$(wf '.jobs | length')"
expect "job の権限" '{"issues":"write"}' "$(wf '.jobs["remove-labels"].permissions')"
expect "step の数" '1' "$(wf '.jobs["remove-labels"].steps | length')"
expect "job の if" \
  "contains(github.event.issue.labels.*.name, 'ready-for-agent') || contains(github.event.issue.labels.*.name, 'agent:working')" \
  "$(yq '.jobs["remove-labels"].if' "$WORKFLOW")"

yq '.jobs["remove-labels"].steps[0].run' "$WORKFLOW" >"$work/run.sh"
mkdir "$work/bin"
cat >"$work/bin/gh" <<'GH'
#!/usr/bin/env bash
if [[ "$1 $2" == "issue view" ]]; then
  [[ -n "$MOCK_STATE" ]] || exit 1
  echo "$MOCK_STATE"
else
  echo "$*" >>"$MOCK_CALLS"
  exit "${MOCK_EDIT_EXIT:-0}"
fi
GH
chmod +x "$work/bin/gh"

run_step() { # <state> [edit の終了コード]。終了コードと編集の呼び出しを rc・calls に入れる
  : >"$work/calls"
  PATH="$work/bin:$PATH" MOCK_STATE="$1" MOCK_EDIT_EXIT="${2:-0}" MOCK_CALLS="$work/calls" \
    ISSUE_NUMBER=42 bash "$work/run.sh" >/dev/null 2>&1
  rc=$?
  calls="$(cat "$work/calls")"
}
edit='issue edit 42 --remove-label ready-for-agent --remove-label agent:working'

run_step CLOSED
expect "閉じた Issue: 終了コード" 0 "$rc"
expect "閉じた Issue: 外すラベル" "$edit" "$calls"
run_step OPEN
expect "開き直された Issue: 終了コード" 0 "$rc"
expect "開き直された Issue: 何も外さない" "" "$calls"
run_step ""
expect "状態を読めない: 失敗" 1 "$rc"
expect "状態を読めない: 何も外さない" "" "$calls"
run_step CLOSED 1
expect "外すのに失敗: 失敗" 1 "$rc"

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "issue-closed-labels: ok"
