#!/usr/bin/env bash
# conductor-watch のキュー処理が agent-gh-resign の検証食い違いを watch.log の
# イベント行にすることを確かめる。キュー処理の Python 断片を本物の script から取り出して実行する。
set -uo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/conductor-watch.sh"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()
Q="$ROOT/queue"
mkdir -p "$Q"
awk '/python3 -I - "\$Q" <<'"'"'PY'"'"'/{f=1;next} f&&/^PY$/{exit} f{print}' "$REPO_ROOT" >"$ROOT/queue.py"
[[ -s "$ROOT/queue.py" ]] || failures+=("extract: queue processor is empty")

cat >"$Q/resign-alert-test.json" <<'JSON'
{"kind":"resign-alert","repo":"hatai/Pelway","branch":"agent/test","reason":"head-mismatch","expected":"abcdef1234567890","actual":"unreadable"}
JSON
python3 -I - "$Q" <"$ROOT/queue.py" >"$ROOT/out" 2>"$ROOT/err"
rc=$?
[[ "$rc" == 0 ]] || failures+=("valid: exit $rc, want 0 ($(cat "$ROOT/err"))")
grep -qx 'RESIGN alert hatai/Pelway agent/test reason=head-mismatch expected=abcdef1234567890 actual=unreadable' "$ROOT/out" ||
  failures+=("valid: missing RESIGN alert line: $(cat "$ROOT/out")")
[[ ! -e "$Q/resign-alert-test.json" ]] || failures+=("valid: request file remains")
[[ -e "$Q/resign-alert-test.done" ]] || failures+=("valid: no .done record")

cat >"$Q/bad.json" <<'JSON'
{"kind":"resign-alert","repo":"hatai/Pelway","branch":"bad branch;rm","reason":"head-mismatch","expected":"abcdef1234567890","actual":"unreadable"}
JSON
: >"$ROOT/out"
python3 -I - "$Q" <"$ROOT/queue.py" >"$ROOT/out" 2>"$ROOT/err"
rc=$?
[[ "$rc" == 0 ]] || failures+=("bad: exit $rc, want 0")
! grep -q '^RESIGN alert' "$ROOT/out" || failures+=("bad: invalid alert was emitted")
grep -q 'QUEUE bad.json error' "$ROOT/out" || failures+=("bad: no error record line: $(cat "$ROOT/out")")
[[ -e "$Q/bad.error" ]] || failures+=("bad: no .error record")

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
