#!/usr/bin/env bash
# scripts/conductor-watch.sh の、一覧に出ない許可待ちの検知（Issue #681）のテスト。
# モックの t3 が thread list と thread show に合成の JSON を返し、watch.log に出る
# THREAD approval-hidden の行を確かめる。実際の T3 と GitHub には触らない。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
WPID=""
trap '[[ -n "${WPID:-}" ]] && kill "$WPID" 2>/dev/null; rm -rf "$ROOT"' EXIT
failures=()

MOCK="$ROOT/mock"
mkdir -p "$ROOT/repo/scripts" "$ROOT/bin" "$MOCK/show" "$ROOT/state"
cp "$REPO/scripts/conductor-watch.sh" "$REPO/scripts/patrol-state-update" "$ROOT/repo/scripts/"
git init -q "$ROOT/repo"

cat > "$ROOT/bin/gh" <<'EOS'
#!/usr/bin/env bash
[[ "$1 $2" == "issue list" || "$1 $2" == "pr list" ]] && { echo '[]'; exit 0; }
[[ "$1 $2" == "api /repos/hatai/Pelway/issues/events?per_page=100" ]] && { echo '[]'; exit 0; }
exit 9
EOS
# thread show <id> --json は $MOCK/show/<id> をそのまま返す。ファイルが無ければ失敗する。
cat > "$ROOT/bin/t3" <<'EOS'
#!/usr/bin/env bash
[[ "$1 $2" == "thread list" ]] && { cat "$MOCK/threads.json"; exit 0; }
[[ "$1 $2 ${4:-}" == "thread show --json" ]] && { cat "$MOCK/show/$3" 2>/dev/null; exit; }
echo "t3 $*" >> "$MOCK/other-calls"; exit 9
EOS
cat > "$ROOT/bin/sleep" <<'EOS'
#!/usr/bin/env bash
n=$(( $(cat "$MOCK/sleeps" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$MOCK/sleeps"
if (( n >= SLEEP_MAX )); then kill -TERM "$PPID"; exit 0; fi
exec /bin/sleep 0.03
EOS
chmod +x "$ROOT/bin/"*

# threads <status> — スレッド t-a の 1 件だけの一覧
threads() {
  printf '[{"threadId":"t-a","title":"[実装] #1 許可待ちの題名","status":"%s","settled":false,"parentThreadId":null,"createdBy":"agent"}]\n' \
    "$1" > "$MOCK/threads.json"
}
# show <thread に足す項目> — thread show の応答。出力に出てはいけない中身も含める
show() {
  printf '{"thread":{"threadId":"t-a","worktreePath":"/w/SECRET-PATH"%s},"messages":[{"role":"assistant","text":"SECRET-COMMAND"}],"error":null}\n' \
    "${1:+,$1}" > "$MOCK/show/t-a"
}
reset() {
  rm -rf "$ROOT/state/pelway" "$MOCK/show" "$MOCK/other-calls"
  mkdir -p "$MOCK/show"; : > "$ROOT/out.log"
}
run_cycles() {
  echo 0 > "$MOCK/sleeps"
  MOCK="$MOCK" SLEEP_MAX="$1" XDG_STATE_HOME="$ROOT/state" PATH="$ROOT/bin:$PATH" \
    T3_BIN="$ROOT/bin/t3" PELWAY_BOARD_QUEUE_DIR="$ROOT/queue" PELWAY_BOARD_SNAPSHOT="" \
    timeout 20 bash "$ROOT/repo/scripts/conductor-watch.sh" >>"$ROOT/out.log" 2>&1 &
  WPID=$!
  wait "$WPID" 2>/dev/null; WPID=""
}
check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
eq() { [[ "$1" == "$2" ]]; }
has() { grep -qE -- "$1" "$ROOT/out.log"; }
hasnt() { ! has "$1"; }
hidden() { grep -c "^THREAD approval-hidden " "$ROOT/out.log"; }
# 巡回が例外で止まらず、保存まで進んだこと
healthy() { hasnt 'Traceback' && [[ -s "$ROOT/state/pelway/conductor-watch/state.json" ]]; }

HIDDEN='"pendingRequestCount":1'
LISTED='"pendingRequestCount":1,"pendingQuestionRequestIds":["q-1"]'

# 試験 1: 数 1・一覧空で、数と ID と題名だけの 1 行が出る。準備中の状態でも出る。
for st in running starting preparing; do
  reset; threads "$st"; show "$HIDDEN"; run_cycles 1
  check "1: $st thread with a hidden approval is reported" \
    has '^THREAD approval-hidden t-a \[実装\] #1 許可待ちの題名 count=1 since=[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}$'
  check "1: $st request content is not logged" hasnt 'SECRET'
done
check "1: no other t3 calls" eq "$(cat "$MOCK/other-calls" 2>/dev/null)" ""

# 試験 2: 同じ状態の 2 回目は、見張りの再起動や数の増減があっても出ない。0 に戻った後はもう一度出る。
reset; threads running; show "$HIDDEN"; run_cycles 2; run_cycles 1
check "2: the same state is reported once" eq "$(hidden)" "1"
show '"pendingRequestCount":2'; run_cycles 1
check "2: a changed non-zero count is not reported again" eq "$(hidden)" "1"
show '"pendingRequestCount":0'; run_cycles 1
show "$HIDDEN"; run_cycles 1
check "2: a new wait after zero is reported again" eq "$(hidden)" "2"

# 試験 3: 一覧にも出ている待ち（質問）と、動いていないスレッドでは出ない。
reset; threads running; show "$LISTED"; run_cycles 1
check "3: a listed request is not reported" eq "$(hidden)" "0"
check "3: the patrol completes" healthy
reset; threads completed; show "$HIDDEN"; run_cycles 1
check "3: a thread that is not active is not reported" eq "$(hidden)" "0"

# 試験 4: 数の項目が無い・読めないときは出さずに続ける。
for f in '' '"pendingRequestCount":null' '"pendingRequestCount":"1"' '"pendingRequestCount":true' \
  '"pendingRequestCount":1,"pendingQuestionRequestIds":"q-1"'; do
  reset; threads running; show "$f"; run_cycles 1
  check "4: unreadable fields are not reported (${f:-missing})" eq "$(hidden)" "0"
  check "4: the patrol completes (${f:-missing})" healthy
done

# 試験 5: thread show の失敗と項目の欠落は、0 に戻ったと扱わない（回復後に再び出さない）。
reset; threads running; show "$HIDDEN"; run_cycles 1
rm "$MOCK/show/t-a"; run_cycles 1
check "5: the patrol completes when show fails" healthy
show ''; run_cycles 1
show "$HIDDEN"; run_cycles 1
check "5: recovery from unreadable detail is not reported again" eq "$(hidden)" "1"

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
