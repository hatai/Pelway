#!/usr/bin/env bash
# scripts/conductor-watch.sh が、t3 の場所を巡回のたびに決め直すことと、サービスの PATH に
# 頼らずに git・gh・t3 を見つけることのテスト（Issue #573）。
# HOME を一時ディレクトリに向け、その下の .t3/wsl-runtime/ に bash の写しを t3 の名前で置く。
# 写しを「実行中の T3 サーバー」として走らせると /proc/<pid>/exe がその場所を指す。
# 見張りが呼ぶ `t3 thread list --json` は、写しの bash がリポジトリ直下の thread という
# スクリプトを実行する形になり、自分の場所（$BASH）をスレッド名に入れた一覧を返す。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(cd -P "$(mktemp -d)" && pwd)"
export ROOT
cleanup() {
  local f
  for f in "$ROOT"/server-*.pid; do [[ -f "$f" ]] && kill "$(cat "$f")" 2>/dev/null; done
  rm -rf "$ROOT"
}
trap cleanup EXIT
failures=()

RT="$ROOT/home/.t3/wsl-runtime"
LOG="$ROOT/watch.log"
SNAP="$ROOT/state/pelway/conductor-watch/threads.json"
mkdir -p "$ROOT/repo/scripts" "$ROOT/bin" "$ROOT/sysbin" "$RT"
cp "$REPO/scripts/conductor-watch.sh" "$REPO/scripts/patrol-state-update" "$ROOT/repo/scripts/"
git init -q "$ROOT/repo"

cat > "$ROOT/repo/thread" <<'EOS'
printf '[{"threadId":"t-1","title":"via %s","status":"running","updatedAt":"2026-11-20T10:00:00Z"}]\n' "$BASH"
EOS
cat > "$ROOT/bin/gh" <<'EOS'
#!/usr/bin/env bash
case "$1 $2" in
  "api user") echo '{"login":"hatai"}' ;;
  *) echo '[]' ;;
esac
EOS
# 巡回の区切り。1 回目の sleep で $ROOT/between があれば実行し、SLEEP_MAX 回目で見張りを止める
cat > "$ROOT/bin/sleep" <<'EOS'
#!/usr/bin/env bash
n=$(( $(cat "$ROOT/sleeps") + 1 )); echo "$n" > "$ROOT/sleeps"
if (( n >= SLEEP_MAX )); then kill -TERM "$PPID"; exit 0; fi
cp "$ROOT/state/pelway/conductor-watch/threads.json" "$ROOT/threads-$n.json" 2>/dev/null
[[ ! -f "$ROOT/between" ]] || bash "$ROOT/between"
EOS
# server <start|stop> <置き場> <名前>: 偽の T3 サーバーを起動する・止めて実行ファイルごと消す。
# 見張りの絞った PATH を継ぐと、次の rm を PATH から探す rm の包み（Claude Code が置く）が動かないので、元の PATH で動かす
export TEST_PATH="$PATH"
cat > "$ROOT/server" <<'EOS'
#!/usr/bin/env bash
PATH="$TEST_PATH"
pidfile="$ROOT/server-$3.pid"
if [[ "$1" == start ]]; then
  mkdir -p "$2/$3"; cp "$(readlink -f "$(type -P bash)")" "$2/$3/t3"; chmod 755 "$2/$3/t3"
  "$2/$3/t3" -c 'while :; do read -r -t 60 <> <(:); done' >/dev/null 2>&1 &
  echo $! > "$pidfile"
  for _ in {1..100}; do [[ "$(readlink "/proc/$!/exe")" == "$2/$3/t3" ]] && exit 0; read -r -t 0.05 <> <(:); done
  echo "server $3 did not start" >&2; exit 1
fi
pid="$(cat "$pidfile")"; kill "$pid"; rm -rf "${2:?}/$3" "$pidfile"
for _ in {1..100}; do [[ -n "$(readlink "/proc/$pid/exe" 2>/dev/null)" ]] || exit 0; read -r -t 0.05 <> <(:); done
exit 1
EOS
chmod +x "$ROOT/bin/"* "$ROOT/server"

# git・gh・t3 の入らない PATH
for t in bash env python3 cat date mkdir dirname readlink rm cp grep sed; do
  p="$(type -P "$t")" || continue
  # mise の shim は HOME を変えると動かないため、python3 はシステムのものを優先する
  [[ "$t" == python3 && -x /usr/bin/python3 ]] && p=/usr/bin/python3
  ln -s "$p" "$ROOT/sysbin/$t"
done

reset() { rm -rf "$ROOT/state" "$ROOT/between" "$ROOT"/threads-*.json "$ROOT/repo/.git/pelway"; : > "$LOG"; }
# run_watch <巡回の回数> <PATH>: 1 つの見張りのプロセスで巡回する。出力は unit と同じく 1 つのログに入れる
run_watch() {
  echo 0 > "$ROOT/sleeps"
  env -u T3_BIN -u PELWAY_PATROL_STATE HOME="${WATCH_HOME:-$ROOT/home}" XDG_STATE_HOME="$ROOT/state" SLEEP_MAX="$1" PATH="$2" \
    PELWAY_BOARD_QUEUE_DIR="$ROOT/queue" PELWAY_BOARD_SNAPSHOT="" \
    LC_ALL=C.UTF-8 "$(type -P timeout)" 60 "$BASH" "$ROOT/repo/scripts/conductor-watch.sh" >>"$LOG" 2>&1
}

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
has() { grep -qF -- "$2" "$1"; }
nhas() { ! grep -qF -- "$2" "$1"; }

# 試験 1: 巡回の間に runtime の場所が a から b に変わっても、再起動なしで次の巡回が b を使う
reset
"$ROOT/server" start "$RT" a
cat > "$ROOT/between" <<EOS
"$ROOT/server" stop "$RT" a && "$ROOT/server" start "$RT" b
EOS
run_watch 2 "$ROOT/bin:$PATH"
check "1: first patrol uses the running runtime" has "$ROOT/threads-1.json" "via $RT/a/t3"
check "1: next patrol uses the new runtime without a restart" has "$SNAP" "via $RT/b/t3"
check "1: no thread list failure is logged" nhas "$LOG" "thread-list-failed"

# 試験 1b: HOME がシンボリックリンクでも、実体のパスを返す /proc の runtime を見つけ、切り替わりに追従する
reset
ln -s "$ROOT/home" "$ROOT/home-link"
cat > "$ROOT/between" <<EOS
"$ROOT/server" stop "$RT" b && "$ROOT/server" start "$RT" a
EOS
WATCH_HOME="$ROOT/home-link" run_watch 2 "$ROOT/bin:$PATH"
check "1b: symlinked HOME: first patrol uses the running runtime" has "$ROOT/threads-1.json" "via $RT/b/t3"
check "1b: symlinked HOME: next patrol uses the new runtime" has "$SNAP" "via $RT/a/t3"
"$ROOT/server" stop "$RT" a
"$ROOT/server" start "$RT" b

# 試験 2: 実行中の runtime が無く PATH の t3 も失敗する巡回は、理由つきでログに残し、戻れば次の巡回で回復する。
# ホストの t3 を呼ばないよう、必ず失敗する t3 を PATH の先頭に置き、git は実行ファイルだけを入れる
reset
mkdir -p "$ROOT/failbin"
printf '#!/usr/bin/env bash\necho "no server for test" >&2; exit 1\n' > "$ROOT/failbin/t3"
chmod +x "$ROOT/failbin/t3"
ln -s "$(type -P git)" "$ROOT/failbin/git"
cat > "$ROOT/between" <<EOS
if [[ -d "$RT/b" ]]; then "$ROOT/server" stop "$RT" b; else "$ROOT/server" start "$RT" c; fi
EOS
run_watch 3 "$ROOT/failbin:$ROOT/bin:$ROOT/sysbin"
check "2: t3 failure is logged with the reason" \
  grep -qE 'WATCHER thread-list-failed since=[^ ]+ reason=no server for test$' "$LOG"
check "2: recovery is logged when a runtime is back" has "$LOG" "WATCHER thread-list-recovered"
check "2: the recovered list comes from the new runtime" has "$SNAP" "via $RT/c/t3"
"$ROOT/server" stop "$RT" c

# 試験 3: HOME の外にある、パスの形だけが同じ実行ファイルは使わない
reset
mkdir -p "$ROOT/home/.local/bin"
printf '#!/usr/bin/env bash\necho "[]"\n' > "$ROOT/home/.local/bin/t3"
chmod +x "$ROOT/home/.local/bin/t3"
"$ROOT/server" start "$ROOT/fake/.t3/wsl-runtime" x
run_watch 1 "$ROOT/bin:$ROOT/home/.local/bin:$PATH"
check "3: a look-alike outside HOME is not executed; t3 on PATH is used" test "$(cat "$SNAP" 2>/dev/null)" = "[]"
"$ROOT/server" stop "$ROOT/fake/.t3/wsl-runtime" x

# 試験 4: git・gh・t3 が PATH に無くても、既知の場所（~/.local/bin）から見つけて起動し、巡回する
reset
ln -s "$(type -P git)" "$ROOT/home/.local/bin/git"
mv "$ROOT/bin/gh" "$ROOT/home/.local/bin/gh"
run_watch 1 "$ROOT/bin:$ROOT/sysbin"
check "4: starts and lists threads without git/gh/t3 on PATH" test -s "$SNAP"
check "4: gh is found as well" test -s "$ROOT/state/pelway/conductor-watch/issues.json"
check "4: git common dir is resolved" nhas "$LOG" "git common dir"

# 試験 5: git が linuxbrew にだけある環境（linuxbrew の git があるマシンでだけ確かめる）
if [[ -x /home/linuxbrew/.linuxbrew/bin/git ]]; then
  reset
  rm "$ROOT/home/.local/bin/git"
  run_watch 1 "$ROOT/bin:$ROOT/sysbin"
  check "5: git is found in linuxbrew without it on PATH" test -s "$SNAP"
else
  echo "skip 5: linuxbrew git is not installed"
fi

# 試験 6: mise の shims が PATH に無い・fnox が見つからないことを、起動時に 1 行で残す（Issue #892）。
# 見張りが PATH に足す linuxbrew に fnox があるマシンでは、fnox の欠けは確かめられない
SHIMS="$ROOT/home/.local/share/mise/shims"
mkdir -p "$SHIMS"
reset
run_watch 2 "$ROOT/bin:$ROOT/sysbin"
check "6: missing shims are logged once with PATH" \
  test "$(grep -cE "^WATCHER path-incomplete missing=mise-shims[^ ]* path=.*$ROOT/sysbin" "$LOG")" = 1
if [[ ! -x /home/linuxbrew/.linuxbrew/bin/fnox ]]; then
  reset
  run_watch 1 "$ROOT/bin:$SHIMS:$ROOT/sysbin"
  check "6: missing fnox is logged" has "$LOG" "WATCHER path-incomplete missing=fnox path="
fi
reset
printf '#!/usr/bin/env bash\n' > "$SHIMS/fnox"; chmod +x "$SHIMS/fnox"
run_watch 1 "$ROOT/bin:$SHIMS:$ROOT/sysbin"
check "6: a complete PATH logs nothing" nhas "$LOG" "path-incomplete"

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  cat "$LOG"
  exit 1
fi
printf '\nall passed\n'
