#!/usr/bin/env bash
# scripts/conductor-watch-ensure.sh のテスト。
# 構造検査（存在・実行権・構文・見張り本体が ensure を指すか）は常に行う。手順書とスキルの側の検査は、
# 文書だけの変更で下の動作検査（約 1 分）を走らせないよう conductor-watch-ensure-docs.test.sh に分けてある。
# 起動・冪等・kill 後の再起動・セッション切り離しの動作は、ユーザー+PID+マウント
# 名前空間の中で行う。名前空間内の /proc には名前空間内のプロセスだけが見えるため、
# 実環境で動いている conductor-watch.sh と混ざらない（pgrep の数え間違いが起きない）。
# systemd の経路はモックの systemctl（start が unit の ExecStart を読んで setsid で起きる）
# で試す。本物の Restart= による自動復旧は環境依存のため、このテストの対象外。
# 動作検査は unshare で名前空間が作れない環境では飛ばす。
# Issue #808: ensure はコマンドラインに scripts/conductor-watch.sh を持つプロセスをすべて「見張り」
# に数えていたため、shellcheck の検査（スクリプトのパスを引数に並べる）や、conductor-watch の
# 試験が一時ディレクトリに置いた写しの見張りまで kill していた。名前空間の中で、ensure がそれらを
# 選ばないこと（見張りを置き換えるのと同じ 1 回の実行で確かめる）、相対パス（`./scripts/…`）で
# 起動した見張りや空白を含む checkout の見張りを見失わないこと、逆に、実運用の conductor-watch
# の試験（自分の見張りを止める片付けを持つもの）を管理対象の見張りと並行して通しても、
# その見張りが残ることを確かめる。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ENSURE="$REPO/scripts/conductor-watch-ensure.sh"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
eq() { [[ "$1" == "$2" ]]; }
has() { grep -q "$2" "$1"; }

# --- 構造（常に確かめる） ---

check "ensure script exists"        test -f "$ENSURE"
check "ensure script is executable" test -x "$ENSURE"
check "ensure script syntax"        bash -n "$ENSURE"
check "watch header points to ensure" \
  has "$REPO/scripts/conductor-watch.sh" "conductor-watch-ensure.sh"

# --- 動作（名前空間の中。ensure が無い、または unshare が使えないときは飛ばす） ---

if [[ ! -f "$ENSURE" ]]; then
  echo "skip behavior: $ENSURE is missing"
elif ! unshare -U -r -m -p -f --mount-proc true 2>/dev/null; then
  echo "skip behavior: unshare (user+pid+mount namespace) unavailable"
else
  mkdir -p "$ROOT/repo/scripts" "$ROOT/bin" "$ROOT/sysbin" "$ROOT/sysbin-next" "$ROOT/systemd-bin" \
           "$ROOT/state" "$ROOT/config" "$ROOT/home" "$ROOT/mock" "$ROOT/queue"
  cp "$REPO/scripts/conductor-watch.sh" "$ENSURE" "$ROOT/repo/scripts/"
  cp "$REPO/scripts/patrol-state-update" "$ROOT/repo/scripts/"
  # 実運用の見張りを止める 2 つの試験（slots: 単体 PID の kill。stall: プロセスグループの kill）を
  # 名前空間の中で実際に通すため、試験ごとの偽リポジトリに置く。各試験は REPO/scripts から
  # 自分で写すため、写す側の scripts には試験が読むスクリプトを本物のまま置く。
  mkdir -p "$ROOT/trepo-slots/scripts/tests" "$ROOT/trepo-stall/scripts/tests"
  cp "$REPO/scripts/"{conductor-watch.sh,agent-team-config,patrol-state-update} "$ROOT/trepo-slots/scripts/"
  cp "$REPO/scripts/"{conductor-watch.sh,patrol-state-update} "$ROOT/trepo-stall/scripts/"
  cp "$REPO/scripts/tests/conductor-watch-slots.test.sh" "$ROOT/trepo-slots/scripts/tests/"
  cp "$REPO/scripts/tests/conductor-watch-stall.test.sh" "$ROOT/trepo-stall/scripts/tests/"

  # 見張りが呼ぶ外部コマンドのモック。巡回の成否は問わない（動作検査はプロセスの
  # 生死だけを見る）ため、どちらも空の一覧を返すだけにする。
  cat > "$ROOT/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo '[]'
EOF
  cat > "$ROOT/bin/t3" <<'EOF'
#!/usr/bin/env bash
echo '[]'
EOF
  chmod +x "$ROOT/bin/gh" "$ROOT/bin/t3"

  # systemctl を除いた最小 PATH。ここに無いコマンドは名前空間内で「無い」扱いになる。
  resolve_tool() {
    local tool="$1" p real
    p="$(type -P "$tool" 2>/dev/null)" || return 1
    real="$(readlink -f "$p" 2>/dev/null)" || return 1
    case "${real##*/}" in
      mise | mise.exe)
        if command -v mise >/dev/null 2>&1; then
          p="$(mise which "$tool" 2>/dev/null)" && readlink -f "$p" 2>/dev/null && return 0
        fi
        [[ "$tool" != python3 ]] && return 1
        for p in /usr/bin/python3 /usr/local/bin/python3 /bin/python3; do
          [[ -x "$p" ]] || continue
          readlink -f "$p" 2>/dev/null && return 0
        done
        return 1
        ;;
      *)
        printf '%s\n' "$real"
        ;;
    esac
  }
  for t in bash sh env setsid pgrep ps mkdir cp chmod dirname python3 cat grep sed tr cut wc sleep flock kill ls head tail awk date git mktemp rm ln touch chown sha256sum rmdir mkfifo cmp find mv readlink; do
    p="$(resolve_tool "$t")" && ln -s "$p" "$ROOT/sysbin/$t"
  done
  # Claude Code は rm の前に、PATH の次の rm を呼ぶ包みを置く。sysbin だけだと次の rm が無く、
  # 包みが「command not found」で失敗する。包みは外さず、次の rm を sysbin の後ろに置く。
  p="$(type -aP rm | sed -n 2p)"
  [[ -z "$p" ]] || ln -s "$(readlink -f "$p")" "$ROOT/sysbin-next/rm"

  # モックの systemctl。start は unit ファイルの ExecStart を読んで setsid で起動し、
  # MainPID を記録する（本物の unit ファイルが ensure に書かせた内容で動くことを
  # 確かめられる）。show -p MainPID --value・is-active・起動済みの start は本物に倣う。
  cat > "$ROOT/systemd-bin/systemctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MOCK/systemctl.log"
[[ "${1:-}" == "--user" ]] && shift
verb="${1:-}"; shift || true
alive() { [[ -s "$MOCK/mainpid" ]] && kill -0 "$(cat "$MOCK/mainpid")" 2>/dev/null; }
case "$verb" in
  show)
    if alive; then cat "$MOCK/mainpid"; else echo 0; fi ;;
  is-active)
    alive ;;
  start|restart)
    if alive; then
      [[ "$verb" == restart ]] || exit 0
      old="$(cat "$MOCK/mainpid")"; kill "$old"
      for _ in {1..25}; do kill -0 "$old" 2>/dev/null || break; sleep 0.2; done
    fi
    unit="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/$1"
    exe="$(sed -n 's/^ExecStart=//p' "$unit" | head -1)"
    [[ -n "$exe" ]] || exit 9
    mkdir -p "${XDG_STATE_HOME:-$HOME/.local/state}/pelway/conductor-watch"
    # drop-in の PATH で gh がどこに見つかるかを記録する。見張り自体は、本物の gh を呼ばないよう試験の PATH で動かす
    unit_path="$(sed -n 's/^Environment="\{0,1\}PATH=\([^"]*\).*/\1/p' "$unit.d/path.conf" | tail -1)"
    (PATH="${unit_path//%h/$HOME}"; type -P gh) > "$MOCK/unit-gh"
    setsid "$exe" 9>&- </dev/null >>"${XDG_STATE_HOME:-$HOME/.local/state}/pelway/conductor-watch/watch.log" 2>&1 &
    echo $! > "$MOCK/mainpid" ;;
esac
exit 0
EOF
  chmod +x "$ROOT/systemd-bin/systemctl"

  # 名前空間の中で動く検査本体。$1 = fallback（systemctl 無し）| systemd（モックあり）。
  cat > "$ROOT/ns-run.sh" <<'EOF'
#!/usr/bin/env bash
set -u
MODE="$1"
export MISE_AUTO_INSTALL=false MISE_EXEC_AUTO_INSTALL=false MISE_NOT_FOUND_AUTO_INSTALL=false
export HOME="$ROOT/home" XDG_STATE_HOME="$ROOT/state" XDG_CONFIG_HOME="$ROOT/config" MOCK="$ROOT/mock"
unset PELWAY_WATCH_DEVELOPER PELWAY_WATCH_DISK_LOW_GB
# fake repo は git 管理でないため、patrol-state の置き場は
# 環境変数で明示する（他の conductor-watch テストと同じやり方）。
export PELWAY_PATROL_STATE="$ROOT/state/pelway/patrol-state.json"
# ボード読み取りスナップショットの書き出しを止める（人間名義の gh を呼ばせない。
# このテストは起動の形だけを確かめる）
export PELWAY_BOARD_SNAPSHOT=""
# 見張りは既定で実運用のボード更新キュー（/tmp/pelway-board-queue）を開く。キューはマウント
# 名前空間で分かれないため、名前空間内のすべての起動が試験用のキューを使うように固定する
# （gh が PATH に無いため、実運用の未処理の依頼を読んだ見張りはそれを失敗扱いで消す）。
export PELWAY_BOARD_QUEUE_DIR="$ROOT/queue"
if [[ "$MODE" == systemd ]]; then
  export PATH="$ROOT/bin:$ROOT/systemd-bin:$ROOT/sysbin:$ROOT/sysbin-next"
else
  export PATH="$ROOT/bin:$ROOT/sysbin:$ROOT/sysbin-next"
fi
ENS="$ROOT/repo/scripts/conductor-watch-ensure.sh"
LOGD="$ROOT/state/pelway/conductor-watch"
UNIT="$ROOT/config/systemd/user/pelway-conductor-watch.service"
DROPIN="$UNIT.d/path.conf"

count() { pgrep -fc "${1:-conductor-watch\.sh}"; }   # 見張りは巡回の中で自分と同じコマンドラインの subshell を瞬間的に作るため、数は一瞬多く数えられる
pids()  { pgrep -f 'conductor-watch\.sh' | head -1; }
wait0() { local i; for i in 1 2 3 4 5 6 7 8 9 10; do [[ "$(count)" == 0 ]] && return 0; sleep 0.2; done; return 1; }
waitn() { local want="$1" pat="${2:-conductor-watch\.sh}" i; for i in {1..15}; do [[ "$(count "$pat")" == "$want" ]] && return 0; sleep 0.2; done; [[ "$(count "$pat")" == "$want" ]]; }
t() { local n="$1"; shift; if "$@"; then echo "ok   $n"; else echo "FAIL $n"; fi }
eq() { [[ "$1" == "$2" ]]; }
neq() { [[ "$1" != "$2" ]]; }
has() { grep -q "$2" "$1"; }
nhas() { ! grep -q "$2" "$1"; }
# 見張りではないのに scripts/conductor-watch.sh をコマンドラインに持つ 2 つの形（Issue #808）。
# ensure がどちらも選ばないことを、unit 外・切り離し前の見張りを置き換えるのと同じ 1 回の実行で確かめる。
# count / pids は広いパターンのままなので、decoy は数える処理のあとに立てて、数える前に片付ける。
argpid=""; copypid=""
start_decoys() {  # 1) shellcheck の検査と同じ形（スクリプトのパスを引数に並べるだけ） 2) リポジトリの外の写しの見張り（conductor-watch の試験と同じ形）
  local d="$ROOT/elsewhere/tmp.a1B2c3/repo/scripts"
  bash -c 'exec -a "shellcheck --severity=warning scripts/conductor-watch.sh scripts/agent-team-config" sleep 300' >/dev/null 2>&1 &
  argpid=$!
  mkdir -p "$d"
  printf '#!/usr/bin/env bash\nwhile :; do sleep 30; done\n' >"$d/conductor-watch.sh"
  bash "$d/conductor-watch.sh" >/dev/null 2>&1 &
  copypid=$!
}
t_decoys() {  # <mode>: どちらも生きていること
  t "$1: argument-only process kept"   eq "$(kill -0 "$argpid" 2>/dev/null; echo $?)" "0"
  t "$1: out-of-repo watch copy kept"  eq "$(kill -0 "$copypid" 2>/dev/null; echo $?)" "0"
}
stop_decoys() { kill "$argpid" "$copypid" 2>/dev/null; wait "$argpid" "$copypid" 2>/dev/null; argpid=""; copypid=""; }
wait_gone() {  # <pid>: 終わるのを上限付きで待つ（生き残った場合に wait で止まらないようにする）
  local i; for i in {1..25}; do kill -0 "$1" 2>/dev/null || return 0; sleep 0.2; done; return 1
}
t_test_kills() {  # <mode>: conductor-watch の実際の試験（slots: 単体 PID の kill。stall: プロセスグループの kill — stall の試験の 18 番で、時間切れの巡回への実際の停止処理 kill -KILL -- -PGID を通す）を、ensure の管理対象の見張り（p1）と並行して通す。試験が通ること、試験が立てた見張りが残らないこと、p1 が残ることを確かめる
  # 試験側の偽リポジトリは git init されるため、patrol-state の置き場は試験に既定の判定を任せる
  env -u PELWAY_PATROL_STATE bash "$ROOT/trepo-slots/scripts/tests/conductor-watch-slots.test.sh" >"$MOCK/slots.out" 2>&1
  t "$1: slots test passes beside managed watch"  eq "$?" "0"
  env -u PELWAY_PATROL_STATE bash "$ROOT/trepo-stall/scripts/tests/conductor-watch-stall.test.sh" >"$MOCK/stall.out" 2>&1
  t "$1: stall test passes beside managed watch"  eq "$?" "0"
  t "$1: test watchers all stopped"               waitn 1
  t "$1: ensure-managed watch kept beside the tests' kills"  eq "$(kill -0 "$p1" 2>/dev/null; echo $?)" "0"
}

if [[ "$MODE" == systemd ]]; then
  bash "$ENS" >"$MOCK/out.log" 2>&1
  t "systemd: ensure exits 0"            eq "$?" "0"
  t "systemd: unit file written"         test -f "$UNIT"
  t "systemd: unit has Restart=always"   has "$UNIT" "^Restart=always"
  t "systemd: unit ExecStart is watch"   has "$UNIT" "^ExecStart=$ROOT/repo/scripts/conductor-watch.sh\$"
  t "systemd: systemctl start called"    has "$MOCK/systemctl.log" "start pelway-conductor-watch.service"
  t "systemd: unset-environment called when PELWAY_WATCH_DEVELOPER unset" has "$MOCK/systemctl.log" "^--user unset-environment PELWAY_WATCH_DEVELOPER$"
  t "systemd: import-environment omits PELWAY_WATCH_DEVELOPER when unset" nhas "$MOCK/systemctl.log" "import-environment .*PELWAY_WATCH_DEVELOPER"
  t "systemd: watch is running"          waitn 1
  p1="$(pids)"
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "systemd: second ensure keeps 1"     waitn 1
  t "systemd: second ensure keeps the pid" eq "$(pids)" "$p1"
  t_test_kills systemd
  t "systemd: count back to 1 after test kills"  waitn 1
  # unit 外で動く見張りは、kill しても復旧しない形のため unit に置き換える
  setsid -f bash "$ROOT/repo/scripts/conductor-watch.sh" >/dev/null 2>&1
  waitn 2
  foreign="$(pgrep -f 'conductor-watch\.sh' | grep -vx "$p1" | head -1)"
  t "systemd: foreign watch present"     waitn 2
  start_decoys
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "systemd: foreign watch killed"      eq "$(kill -0 "$foreign" 2>/dev/null; echo $?)" "1"
  t "systemd: unit watch kept"           eq "$(kill -0 "$p1" 2>/dev/null; echo $?)" "0"
  t_decoys systemd
  stop_decoys
  t "systemd: count back to 1"           waitn 1
  kill "$p1" 2>/dev/null; wait0
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "systemd: ensure restarts watch"     waitn 1
  p2="$(pids)"
  t "systemd: restarted pid differs"     neq "$p2" "$p1"
  kill "$p2" 2>/dev/null; wait0
  : > "$MOCK/systemctl.log"
  PELWAY_WATCH_DEVELOPER=dev bash "$ENS" >>"$MOCK/out.log" 2>&1
  waitn 1
  t "systemd: import-environment includes PELWAY_WATCH_DEVELOPER when set" has "$MOCK/systemctl.log" "^--user import-environment .*PELWAY_WATCH_DEVELOPER"
  t "systemd: unset-environment skipped when PELWAY_WATCH_DEVELOPER set"   nhas "$MOCK/systemctl.log" "unset-environment PELWAY_WATCH_DEVELOPER"
  p3="$(pids)"
  kill "$p3" 2>/dev/null; wait0
  : > "$MOCK/systemctl.log"
  env -u PELWAY_WATCH_DEVELOPER bash "$ENS" >>"$MOCK/out.log" 2>&1
  waitn 1
  t "systemd: unset-environment clears PELWAY_WATCH_DEVELOPER on unset restart" has "$MOCK/systemctl.log" "^--user unset-environment PELWAY_WATCH_DEVELOPER$"
  t "systemd: import-environment omits PELWAY_WATCH_DEVELOPER on unset restart" nhas "$MOCK/systemctl.log" "import-environment .*PELWAY_WATCH_DEVELOPER"
  t "systemd: unset-environment clears PELWAY_WATCH_DISK_LOW_GB when unset" has "$MOCK/systemctl.log" "^--user unset-environment PELWAY_WATCH_DISK_LOW_GB$"
  p4="$(pids)"
  kill "$p4" 2>/dev/null; wait0
  : > "$MOCK/systemctl.log"
  PELWAY_WATCH_DISK_LOW_GB=50 bash "$ENS" >>"$MOCK/out.log" 2>&1
  waitn 1
  t "systemd: import-environment includes PELWAY_WATCH_DISK_LOW_GB when set" has "$MOCK/systemctl.log" "^--user import-environment .*PELWAY_WATCH_DISK_LOW_GB"
  t "systemd: unset-environment skipped when PELWAY_WATCH_DISK_LOW_GB set" nhas "$MOCK/systemctl.log" "unset-environment PELWAY_WATCH_DISK_LOW_GB"
  # unit の PATH の drop-in（Issue #892）。無ければ作り、shims の無い PATH だけを直し、正しければ触らない
  shims='%h/.local/share/mise/shims'
  t "path: drop-in created with mise shims"  has "$DROPIN" "^Environment=\"PATH=\(.*:\)\?$shims[:\"]"
  t "path: gh outside the standard places is still found" eq "$(cat "$MOCK/unit-gh")" "$ROOT/bin/gh"
  touch -d '2020-01-01' "$DROPIN"; before="$(date -r "$DROPIN" +%s) $(sha256sum "$DROPIN")"
  p5="$(pids)"
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "path: correct drop-in is not rewritten" eq "$(date -r "$DROPIN" +%s) $(sha256sum "$DROPIN")" "$before"
  t "path: correct drop-in keeps the watch"  eq "$(pids)" "$p5"
  printf '[Service]\nEnvironment=KEEP=1\nEnvironment=MANPATH=/m\nEnvironment=PATH=/opt/x:/usr/bin\n' > "$DROPIN"
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "path: shims added, other lines kept"    eq "$(cat "$DROPIN")" "$(printf '[Service]\nEnvironment=KEEP=1\nEnvironment=MANPATH=/m\nEnvironment=PATH=/opt/x:/usr/bin:%s' "$shims")"
  waitn 1
  t "path: fixed drop-in restarts the watch" neq "$(pids)" "$p5"
  p6="$(pids)"
  printf '[Service]\nEnvironment="A=1" "PATH=/usr/bin:%s"\n\n\n' "$HOME/.local/share/mise/shims" > "$DROPIN"; before="$(cat "$DROPIN")"
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "path: absolute shims path is accepted"  eq "$(cat "$DROPIN")" "$before"
  t "path: accepted drop-in keeps the watch" eq "$(pids)" "$p6"
  # 似た名前の場所や、同じ行の別の変数にある shims は、PATH に入っているとみなさない
  printf '[Service]\nEnvironment="PATH=/usr/bin:%s-old" "X=%s"\n' "$shims" "$shims" > "$DROPIN"
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "path: only a PATH element counts"       has "$DROPIN" "^Environment=\"PATH=/usr/bin:$shims-old:$shims\" \"X=$shims\"\$"
  waitn 1; p7="$(pids)"
  # 置き換えに失敗したら、元のファイルと動いている見張りを残し、終了コードで知らせる
  printf '[Service]\nEnvironment=PATH=/usr/bin\n' > "$DROPIN"; before="$(cat "$DROPIN")"
  mkdir -p "$ROOT/failbin"; printf '#!/usr/bin/env bash\nexit 1\n' > "$ROOT/failbin/mv"; chmod +x "$ROOT/failbin/mv"
  PATH="$ROOT/failbin:$PATH" bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "path: failed write exits 1"             eq "$?" "1"
  t "path: failed write keeps the file"      eq "$(cat "$DROPIN")" "$before"
  t "path: failed write keeps the watch"     eq "$(pids)" "$p7"
  t "path: failed write leaves no temp file" eq "$(ls -A "$UNIT.d")" "path.conf"
  printf '[Service]\nNice=5\n' > "$DROPIN"
  chmod 600 "$DROPIN"
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "path: rewrite keeps the file mode"      eq "$(find "$DROPIN" -perm 600)" "$DROPIN"
  t "path: drop-in without PATH gets one"    has "$DROPIN" "^Environment=\"PATH=.*$shims"
  t "path: drop-in without PATH keeps lines" has "$DROPIN" "^Nice=5\$"
else
  t "fallback: no systemctl on PATH"     eq "$(command -v systemctl || echo none)" "none"
  bash "$ENS" >"$MOCK/out.log" 2>&1
  t "fallback: ensure exits 0"           eq "$?" "0"
  t "fallback: watch is running"         waitn 1
  p1="$(pids)"
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "fallback: second ensure keeps 1"    waitn 1
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "fallback: third ensure keeps 1"     waitn 1
  t_test_kills fallback
  t "fallback: count back to 1 after test kills"  waitn 1
  # セッションを切り離していない見張り（nohup & 相当）は切り離した形に置き換える。
  # `./scripts/…` の相対パスで起動した形で確かめる（見張りは起動してすぐリポジトリのルートへ cd する。
  # ensure は見張りのスクリプトを、その cd のあとの cwd から求める）。
  (cd "$ROOT/repo" && exec bash ./scripts/conductor-watch.sh) >/dev/null 2>&1 &
  fragile=$!
  waitn 2
  t "fallback: fragile watch present"    waitn 2
  start_decoys
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  wait_gone "$fragile" && wait "$fragile" 2>/dev/null   # 置き換わらなかった場合に試験が止まらないようにする
  t "fallback: fragile watch replaced"   eq "$(kill -0 "$fragile" 2>/dev/null; echo $?)" "1"
  t "fallback: leader watch kept"        eq "$(kill -0 "$p1" 2>/dev/null; echo $?)" "0"
  t_decoys fallback
  stop_decoys
  t "fallback: count back to 1"          waitn 1
  # 切り離して起きた見張りが 2 つあるときは後からのものを落として 1 つにする
  setsid -f bash "$ROOT/repo/scripts/conductor-watch.sh" >/dev/null 2>&1
  waitn 2
  t "fallback: extra leader present"     waitn 2
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "fallback: extra leader killed"      waitn 1
  t "fallback: original leader kept"     eq "$(kill -0 "$p1" 2>/dev/null; echo $?)" "0"
  kill "$p1" 2>/dev/null; wait0
  bash "$ENS" >>"$MOCK/out.log" 2>&1
  t "fallback: ensure restarts watch"    waitn 1
  p2="$(pids)"
  t "fallback: restarted pid differs"    neq "$p2" "$p1"
  t "fallback: watch has own session"    eq "$(ps -o sid= -p "$p2" | tr -d ' ')" "$p2"
  t "fallback: log file exists"          test -f "$LOGD/watch.log"
  # 空白を含む checkout: 連続して実行しても、ensure は自分が起動した見張りを見失わず 1 本のまま
  # （Issue #808。引数は /proc の NUL 区切りで読み、パスは物理パスで比べる）
  S="$ROOT/with space/repo/scripts"; mkdir -p "$S"
  cp "$ROOT/repo/scripts/"{conductor-watch.sh,patrol-state-update} "$S/"; cp "$ENS" "$S/conductor-watch-ensure.sh"
  bash "$S/conductor-watch-ensure.sh" >"$MOCK/space1.log" 2>&1
  t "fallback: spaces in path: first ensure exits 0"    eq "$?" "0"
  bash "$S/conductor-watch-ensure.sh" >"$MOCK/space2.log" 2>&1
  t "fallback: spaces in path: second ensure exits 0"   eq "$?" "0"
  t "fallback: spaces in path: one watch"               waitn 1 'with space/repo/.*conductor-watch\.sh'
  t "fallback: spaces in path: second run adopts it"    has "$MOCK/space2.log" "すでに動いています"
  sp="$(pgrep -f 'with space/repo/.*conductor-watch\.sh' | head -1)"; kill "$sp" 2>/dev/null
  for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$sp" 2>/dev/null || break; sleep 0.2; done
fi
EOF

  export ROOT
  for mode in fallback systemd; do
    out="$(unshare -U -r -m -p -f --mount-proc bash "$ROOT/ns-run.sh" "$mode" 2>&1)"
    printf '%s\n' "$out" | sed "s/^/[$mode] /"
    if grep -q '^FAIL' <<<"$out" || [[ -z "$out" ]]; then
      failures+=("behavior-$mode")
      [[ -z "$out" ]] && echo "[$mode] no output from namespace run"
    fi
  done
fi

if ((${#failures[@]})); then
  printf '\n%d failure(s): %s\n' "${#failures[@]}" "${failures[*]}"
  exit 1
fi
printf '\nall checks passed\n'
