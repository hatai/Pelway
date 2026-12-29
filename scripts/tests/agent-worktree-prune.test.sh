#!/usr/bin/env bash
# scripts/agent-worktree-prune のテスト。一時ディレクトリに origin・本体・worktree を作り、偽の gh で PR の状態を、
# 偽の t3 でスレッドの状態を返す。偽の mbx は呼ばれたことを記録する。
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/agent-worktree-prune"
ROOT="$(cd -P "$(mktemp -d)" && pwd)"
sleeper="" server=""
trap '[[ -n "$sleeper" ]] && kill "$sleeper" 2>/dev/null; [[ -n "$server" ]] && kill "$server" 2>/dev/null; rm -rf "$ROOT"' EXIT
failures=()

BIN="$ROOT/bin"
mkdir -p "$BIN"
# 偽の gh: `gh pr list --state all ...` に FAKE_PRS（JSON）を返す。GH_ENV_OUT があれば、見えた GIT_* の名前をそこに書く
cat >"$BIN/gh" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2" == "pr list" ]] || exit 9
[[ -z "${GH_ENV_OUT:-}" ]] || compgen -e GIT_ | sort >"$GH_ENV_OUT"
printf '%s\n' "${FAKE_PRS:-[]}"
EOF
chmod +x "$BIN/gh"
# 偽の t3: FAKE_THREADS（threadId・settled・worktreePath を持つ JSON 配列）から
# `t3 thread list --json` と `t3 thread show <id> --json` に答える。FAKE_T3_FAIL=1 なら失敗する。
cat >"$BIN/t3" <<'EOF'
#!/usr/bin/env bash
[[ "${FAKE_T3_FAIL:-}" == 1 ]] && exit 1
t="${FAKE_THREADS:-[]}"
case "$1 $2" in
  "thread list") jq '[.[] | {threadId, settled}]' <<<"$t" ;;
  "thread show") jq --arg id "$3" '{thread: (.[] | select(.threadId == $id))}' <<<"$t" ;;
  *) exit 9 ;;
esac
EOF
chmod +x "$BIN/t3"
# 偽の mbx: 呼ばれたら $ROOT/mbx-called に引数を書く
cat >"$BIN/mbx" <<EOF
#!/usr/bin/env bash
echo "\$*" >"$ROOT/mbx-called"
EOF
chmod +x "$BIN/mbx"
# 偽の find: FIND_LATE_PROC_DIR が指定されているとき、そのパスへの 2 回目の呼び出しで、
# そのディレクトリをカレントにする sleeper を起動してから本物の find を実行する
# （削除直前の更新時刻の走査の間にプロセスが始まる場面を確実に再現する）。
# それ以外では本物の find にそのまま渡す
cat >"$BIN/find" <<EOF
#!/usr/bin/env bash
dir="\${FIND_LATE_PROC_DIR:-}"
if [[ -n "\$dir" && "\$1" == "\$dir" ]]; then
  n=\$(( \$(cat "$ROOT/find-count" 2>/dev/null || echo 0) + 1 ))
  echo "\$n" >"$ROOT/find-count"
  if ((n == 2)); then
    (cd "\$dir" && exec sleep 300) </dev/null >/dev/null 2>&1 &
    pid=\$!
    echo "\$pid" >"$ROOT/find-late-pid"
    for _ in \$(seq 300); do
      [[ "\$(readlink "/proc/\$pid/cwd" 2>/dev/null)" == "\$dir" ]] && break
      sleep 0.1
    done
  fi
fi
exec /usr/bin/find "\$@"
EOF
chmod +x "$BIN/find"

g() { git -c user.name=t -c user.email=t@example.com "$@"; }

# 毎回まっさらな origin・本体・worktree を作る
setup() {
  rm -rf "$ROOT/origin.git" "$ROOT/main" "$ROOT/wt" "$ROOT/other" "$ROOT/mbx-called" "$ROOT/answer"
  git init -q --bare -b main "$ROOT/origin.git"
  g clone -q "$ROOT/origin.git" "$ROOT/main" 2>/dev/null
  g -C "$ROOT/main" commit -q --allow-empty -m init
  g -C "$ROOT/main" push -q origin main
  mkdir -p "$ROOT/wt"
}

# 本体の main に取り込まれた worktree（merge コミットで取り込む）
add_merged() {
  g -C "$ROOT/main" worktree add -q -b "$1" "$ROOT/wt/$1" main
  g -C "$ROOT/wt/$1" commit -q --allow-empty -m "work $1"
  g -C "$ROOT/main" merge -q --no-ff -m "merge $1" "$1"
  g -C "$ROOT/main" push -q origin main
}

# main に取り込まれていない worktree
add_unmerged() {
  g -C "$ROOT/main" worktree add -q -b "$1" "$ROOT/wt/$1" main
  g -C "$ROOT/wt/$1" commit -q --allow-empty -m "work $1"
}

# worktree の作業ツリーと git dir の HEAD・index を 7 時間前にする（6 時間以内に更新された worktree は残すため）
age() {
  find "$ROOT/wt" "$ROOT/other" "$ROOT/main/.git/worktrees" -exec touch -h -d '7 hours ago' {} + 2>/dev/null
}

run() {
  (cd "$ROOT/main" && PATH="$BIN:$PATH" T3_BIN="$BIN/t3" XDG_STATE_HOME="$ROOT/state" PELWAY_T3_WORKTREES="$ROOT/wt" bash "$SCRIPT" "$@")
}

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}

gone() { [[ ! -e "$ROOT/wt/$1" ]]; }
kept() { [[ -d "$ROOT/wt/$1" ]]; }
branch_gone() { ! git -C "$ROOT/main" rev-parse -q --verify "refs/heads/$1" >/dev/null; }
branch_kept() { git -C "$ROOT/main" rev-parse -q --verify "refs/heads/$1" >/dev/null; }

# 1. main に取り込まれたものは worktree もブランチも消す
setup
add_merged a-merged
age
run --yes >/dev/null 2>&1
check "merged worktree removed" gone a-merged
check "merged branch deleted" branch_gone a-merged

# 2. 取り込まれていず PR も無いものは残す
setup
add_unmerged b-open
age
run --yes >/dev/null 2>&1
check "unmerged worktree kept" kept b-open

# 3. 変更が残っているものは、取り込み済みでも残す
setup
add_merged c-dirty
echo x >"$ROOT/wt/c-dirty/new.txt"
age
run --yes >/dev/null 2>&1
check "dirty worktree kept" kept c-dirty

# 4. 旧プラグインのファイルだけなら変更と数えない
setup
add_merged d-plugin
mkdir -p "$ROOT/wt/d-plugin/.opencode/plugins"
echo x >"$ROOT/wt/d-plugin/.opencode/plugins/pelway-agent-notify.ts"
age
run --yes >/dev/null 2>&1
check "old plugin file is not a change" gone d-plugin

# 5. squash などで取り込まれ、PR がマージ済みなら消す
setup
add_unmerged e-squashed
age
FAKE_PRS='[{"headRefName":"e-squashed","state":"MERGED"}]' run --yes >/dev/null 2>&1
check "merged PR worktree removed" gone e-squashed
check "merged PR branch deleted" branch_gone e-squashed

# 6. PR が閉じただけなら worktree は消すがブランチは残す
setup
add_unmerged f-closed
age
FAKE_PRS='[{"headRefName":"f-closed","state":"CLOSED"}]' run --yes >/dev/null 2>&1
check "closed PR worktree removed" gone f-closed
check "closed PR branch kept" branch_kept f-closed

# 7. 同じブランチで開いている PR があれば残す
setup
add_unmerged g-reopened
age
FAKE_PRS='[{"headRefName":"g-reopened","state":"CLOSED"},{"headRefName":"g-reopened","state":"OPEN"}]' run --yes >/dev/null 2>&1
check "open PR worktree kept" kept g-reopened

# 8. 確認に n と答えたら何も消さない
setup
add_merged h-ask
age
echo n | run >/dev/null 2>&1
check "answer n removes nothing" kept h-ask

# 9. T3 の worktree の置き場所の外にあるものは触らない
setup
mkdir -p "$ROOT/other"
g -C "$ROOT/main" worktree add -q -b i-outside "$ROOT/other/i-outside" main
age
run --yes >/dev/null 2>&1
check "worktree outside root untouched" test -d "$ROOT/other/i-outside"

# 10. --dry-run は一覧を出すだけ
setup
add_merged j-dry
age
out="$(run --dry-run 2>&1)"
check "dry-run removes nothing" kept j-dry
check "dry-run lists candidate" grep -qx "  $ROOT/wt/j-dry" <<<"$out"

# 11. settle されていないスレッドの worktree は、取り込み済みでも残す（作りたてで main と同じものを含む）
setup
g -C "$ROOT/main" worktree add -q -b k-busy "$ROOT/wt/k-busy" main
age
FAKE_THREADS='[{"threadId":"t1","settled":false,"worktreePath":"'"$ROOT/wt/k-busy"'"}]' run --auto >/dev/null 2>&1
check "unsettled thread worktree kept" kept k-busy
check "unsettled thread branch kept" branch_kept k-busy
age
FAKE_THREADS='[{"threadId":"t1","settled":false,"worktreePath":"'"$ROOT/wt/k-busy"'"}]' run --yes >/dev/null 2>&1
check "unsettled thread worktree kept with --yes" kept k-busy

# 12. settle 済みのスレッドの worktree は消す
setup
add_merged l-settled
age
FAKE_THREADS='[{"threadId":"t1","settled":true,"worktreePath":"'"$ROOT/wt/l-settled"'"}]' run --auto >/dev/null 2>&1
check "settled thread worktree removed" gone l-settled

# 13. T3 に問い合わせられなければ何も消さず、失敗で終わる
setup
add_merged m-t3down
age
FAKE_T3_FAIL=1 run --auto >/dev/null 2>&1; rc=$?
check "t3 failure removes nothing" kept m-t3down
check "t3 failure exits non-zero" test "$rc" -ne 0
check "t3 failure skips mbx gc" test ! -e "$ROOT/mbx-called"

# 14. --auto は未追跡のファイルだけなら消し、後片付けで mbx gc を呼ぶ
setup
add_merged n-untracked
mkdir -p "$ROOT/wt/n-untracked/.pelway-review"
echo x >"$ROOT/wt/n-untracked/.pelway-review/notes.md"
age
run --auto >/dev/null 2>&1
check "auto removes untracked-only worktree" gone n-untracked
check "auto runs mbx gc" grep -qx gc "$ROOT/mbx-called"

# 15. --auto でも追跡ファイルに変更があれば残す
setup
add_merged o-modified
echo x >"$ROOT/wt/o-modified/tracked.txt"
g -C "$ROOT/wt/o-modified" add tracked.txt
age
run --auto >/dev/null 2>&1
check "auto keeps worktree with tracked changes" kept o-modified

# 16. --yes は未追跡のファイルが残っていれば残し、mbx gc を呼ばない
setup
add_merged p-yes-untracked
echo x >"$ROOT/wt/p-yes-untracked/new.txt"
age
run --yes >/dev/null 2>&1
check "yes keeps untracked worktree" kept p-yes-untracked
check "yes skips mbx gc" test ! -e "$ROOT/mbx-called"

# 17. --auto は linked worktree から走らせると何もしない（pitchfork は各 worktree の cron も動かすため）
setup
add_merged q-from-wt
g -C "$ROOT/main" worktree add -q -b q-runner "$ROOT/other/q-runner" main
age
(cd "$ROOT/other/q-runner" && PATH="$BIN:$PATH" T3_BIN="$BIN/t3" XDG_STATE_HOME="$ROOT/state" PELWAY_T3_WORKTREES="$ROOT/wt" bash "$SCRIPT" --auto >/dev/null 2>&1)
check "auto from linked worktree removes nothing" kept q-from-wt
check "auto from linked worktree skips mbx gc" test ! -e "$ROOT/mbx-called"

# 18. --auto は別の --auto が実行中なら何もしない
setup
add_merged r-locked
mkdir -p "$ROOT/state/pelway"
exec 8>"$ROOT/state/pelway/agent-worktree-prune.lock"; flock 8
age
run --auto >/dev/null 2>&1
exec 8>&-
check "auto under lock removes nothing" kept r-locked

# 19. 生きているプロセスのカレントディレクトリが中にある worktree は、取り込み済みでも残し、止めた後は消す
setup
add_merged s-proc
mkdir -p "$ROOT/wt/s-proc/sub"
(cd "$ROOT/wt/s-proc/sub" && exec sleep 300) &
sleeper=$!
for _ in $(seq 300); do [[ "$(readlink "/proc/$sleeper/cwd" 2>/dev/null)" == "$ROOT/wt/s-proc/sub" ]] && break; sleep 0.1; done
age
out="$(run --auto 2>&1)"
check "worktree with live process kept" kept s-proc
check "live process reason listed" grep -q "s-proc (プロセスが動いている: pid $sleeper sleep)" <<<"$out"
out="$(run --dry-run 2>&1)"
check "dry-run lists live process reason" grep -q "s-proc (プロセスが動いている: pid $sleeper sleep)" <<<"$out"
kill "$sleeper"; wait "$sleeper" 2>/dev/null; sleeper=""
age
run --auto >/dev/null 2>&1
check "worktree removed after process stops" gone s-proc

# 20. 6 時間以内に更新された worktree は、スレッドが無くても残し、古くなれば消す
setup
add_merged t-recent
echo x >"$ROOT/wt/t-recent/.pelway-review-notes"
out="$(run --auto 2>&1)"
check "recently updated worktree kept" kept t-recent
check "recent update reason listed" grep -q "t-recent (6 時間以内に更新された)" <<<"$out"
out="$(run --dry-run 2>&1)"
check "dry-run lists recent update reason" grep -q "t-recent (6 時間以内に更新された)" <<<"$out"
age
run --auto >/dev/null 2>&1
check "worktree older than 6 hours removed" gone t-recent

# 21. 作業ツリーが古くても、git dir の HEAD か index が 6 時間以内なら残す
setup
add_merged u-index
age
touch "$ROOT/main/.git/worktrees/u-index/index"
run --auto >/dev/null 2>&1
check "worktree with recent index kept" kept u-index
setup
add_merged v-head
age
touch "$ROOT/main/.git/worktrees/v-head/HEAD"
run --auto >/dev/null 2>&1
check "worktree with recent HEAD kept" kept v-head

# 22. 作業ツリーの中の深い場所のファイルだけが 6 時間以内でも残す
setup
add_merged w-tree
mkdir -p "$ROOT/wt/w-tree/sub/deep"
echo x >"$ROOT/wt/w-tree/sub/deep/f"
age
touch "$ROOT/wt/w-tree/sub/deep/f"
run --auto >/dev/null 2>&1
check "worktree with recent file deep in tree kept" kept w-tree

# 23. 一覧を作った後、消す前にプロセスが始まった worktree はブランチごと残す（確認の質問の間に起動する）
setup
add_merged x-late
age
mkfifo "$ROOT/answer"
run <"$ROOT/answer" >"$ROOT/late.out" 2>&1 &
runner=$!
exec 7>"$ROOT/answer"
for _ in $(seq 600); do grep -q '残す worktree' "$ROOT/late.out" && break; sleep 0.1; done
(cd "$ROOT/wt/x-late" && exec sleep 300) &
sleeper=$!
for _ in $(seq 300); do [[ "$(readlink "/proc/$sleeper/cwd" 2>/dev/null)" == "$ROOT/wt/x-late" ]] && break; sleep 0.1; done
echo y >&7
exec 7>&-
wait "$runner"
check "worktree with process started after listing kept" kept x-late
check "branch of worktree with late process kept" branch_kept x-late
check "late process reason reported" grep -q "x-late (プロセスが動いている: pid $sleeper sleep)" "$ROOT/late.out"
kill "$sleeper"; wait "$sleeper" 2>/dev/null; sleeper=""

# 24. 一覧を作った後、消す前に無視対象のファイルだけが更新された worktree はブランチごと残す（確認の質問の間に更新する）
setup
add_merged y-touched
echo '*.log' >>"$ROOT/main/.git/info/exclude"
echo x >"$ROOT/wt/y-touched/build.log"
age
rm -f "$ROOT/answer"; mkfifo "$ROOT/answer"
run <"$ROOT/answer" >"$ROOT/touched.out" 2>&1 &
runner=$!
exec 7>"$ROOT/answer"
for _ in $(seq 600); do grep -q '残す worktree' "$ROOT/touched.out" && break; sleep 0.1; done
check "ignored-only worktree listed for removal" grep -qx "  $ROOT/wt/y-touched" "$ROOT/touched.out"
touch "$ROOT/wt/y-touched/build.log"
echo y >&7
exec 7>&-
wait "$runner"
check "worktree updated after listing kept" kept y-touched
check "branch of worktree updated after listing kept" branch_kept y-touched
check "late update reason reported" grep -q "y-touched (6 時間以内に更新された)" "$ROOT/touched.out"

# 25. 追跡ファイルのある取り込み済みの worktree は、一覧を作るときの git status で index が書き換わらず、消える
setup
g -C "$ROOT/main" worktree add -q -b z-tracked "$ROOT/wt/z-tracked" main
echo x >"$ROOT/wt/z-tracked/tracked.txt"
g -C "$ROOT/wt/z-tracked" add tracked.txt
g -C "$ROOT/wt/z-tracked" commit -q -m "work z-tracked"
g -C "$ROOT/main" merge -q --no-ff -m "merge z-tracked" z-tracked
g -C "$ROOT/main" push -q origin main
age
run --auto >/dev/null 2>&1
check "merged worktree with tracked files removed" gone z-tracked

# 26. 消す直前の更新時刻の走査（find）の間に始まったプロセスも、消す直前の再確認で見つけてブランチごと残す
setup
add_merged za-scan
age
rm -f "$ROOT/find-count" "$ROOT/find-late-pid"
out="$(FIND_LATE_PROC_DIR="$ROOT/wt/za-scan" run --auto 2>&1)"
sleeper="$(cat "$ROOT/find-late-pid")"
check "worktree with process started during rescan kept" kept za-scan
check "branch of worktree with process started during rescan kept" branch_kept za-scan
check "process during rescan reported" grep -q "za-scan (プロセスが動いている: pid $sleeper sleep)" <<<"$out"
kill "$sleeper"; wait "$sleeper" 2>/dev/null; sleeper=""

# 27〜29. T3_BIN を渡さないときの t3 の選び方。
# start_server <パス>: bash の写しを t3 の名前で置いて走らせ、偽の T3 サーバーにする
# （/proc/<pid>/exe がその実体のパスを指す）。pid は $server に入れる
start_server() {
  mkdir -p "$(dirname "$1")"; cp "$(readlink -f "$(type -P bash)")" "$1"; chmod 755 "$1"
  "$1" -c 'while :; do read -r -t 60 <> <(:); done' >/dev/null 2>&1 &
  server=$!
  for _ in {1..100}; do [[ "$(readlink "/proc/$server/exe")" == "$1" ]] && return 0; sleep 0.05; done
  echo "fake server did not start: $1" >&2; return 1
}
stop_server() { kill "$server"; wait "$server" 2>/dev/null; server=""; }
# run_unset <HOME>: T3_BIN なしで実行する。サーバーの t3（bash の写し）が選ばれると、カレントの thread を
# スクリプトとして実行し、自分の場所を t3-used に残す。選ばれなければ PATH の $BIN/t3 が答える
run_unset() {
  rm -f "$ROOT/t3-used"
  printf 'echo "$BASH" >>"%s"\nexec "%s" thread "$@"\n' "$ROOT/t3-used" "$BIN/t3" >"$ROOT/main/thread"
  (cd "$ROOT/main" && env -u T3_BIN HOME="$1" PATH="$BIN:$PATH" PELWAY_T3_WORKTREES="$ROOT/wt" bash "$SCRIPT" --yes) >/dev/null 2>&1
}
mkdir -p "$ROOT/home" "$ROOT/empty-home"
ln -s "$ROOT/home" "$ROOT/home-link"
# mise の shim は HOME を変えると動かないため、jq は実体を PATH の先頭に置く
jq_bin="$(type -P jq)"
[[ "$jq_bin" != */mise/shims/* ]] || jq_bin="$(mise which jq)"
ln -s "$jq_bin" "$BIN/jq"

# 27. HOME がシンボリックリンクでも、実行中のサーバーの t3 を使う
setup
add_merged zb-link
age
start_server "$ROOT/home/.t3/wsl-runtime/a/t3"
run_unset "$ROOT/home-link"
stop_server
check "symlinked HOME: running server's t3 used" grep -qxF "$ROOT/home/.t3/wsl-runtime/a/t3" "$ROOT/t3-used"
check "symlinked HOME: merged worktree removed" gone zb-link

# 28・29. $HOME/.t3/wsl-runtime/ の外にある、パスの形だけが同じ実行ファイルは使わず、PATH の t3 を使う
start_server "$ROOT/fake/.t3/wsl-runtime/x/t3"
setup
add_merged zc-fake
age
run_unset "$ROOT/home"
check "look-alike outside HOME not executed" [ ! -e "$ROOT/t3-used" ]
check "look-alike outside HOME: t3 on PATH used" gone zc-fake
setup
add_merged zd-none
age
run_unset "$ROOT/empty-home"
check "no runtime dir: look-alike not executed" [ ! -e "$ROOT/t3-used" ]
check "no runtime dir: t3 on PATH used" gone zd-none
stop_server

# 30. フックから継いだ GIT_DIR などが別のリポジトリを指していても、カレントのリポジトリの worktree だけを消す
setup
add_merged ze-victim
mv "$ROOT/main" "$ROOT/victim"; mv "$ROOT/origin.git" "$ROOT/victim.git"
g -C "$ROOT/victim" remote set-url origin "$ROOT/victim.git"
g -C "$ROOT/victim" worktree repair "$ROOT/wt/ze-victim" >/dev/null 2>&1
git init -q --bare -b main "$ROOT/origin.git"
g clone -q "$ROOT/origin.git" "$ROOT/main" 2>/dev/null
g -C "$ROOT/main" commit -q --allow-empty -m init
g -C "$ROOT/main" push -q origin main
add_merged zf-own
age
find "$ROOT/victim/.git" -exec touch -h -d '7 hours ago' {} +
GIT_DIR="$ROOT/victim/.git" GIT_WORK_TREE="$ROOT/victim" GIT_INDEX_FILE="$ROOT/victim/.git/index" run --yes >/dev/null 2>&1
check "GIT_DIR to another repo: its worktree kept" kept ze-victim
check "GIT_DIR to another repo: its branch kept" git -C "$ROOT/victim" show-ref -q --verify refs/heads/ze-victim
check "GIT_DIR to another repo: own merged worktree removed" gone zf-own

# 31. GIT_DIR・GIT_WORK_TREE が本体を指していても、linked worktree からの --auto は何もしない
setup
add_merged zg-from-wt
g -C "$ROOT/main" worktree add -q -b zg-runner "$ROOT/other/zg-runner" main
age
(cd "$ROOT/other/zg-runner" && GIT_DIR="$ROOT/main/.git" GIT_WORK_TREE="$ROOT/main" PATH="$BIN:$PATH" T3_BIN="$BIN/t3" XDG_STATE_HOME="$ROOT/state" PELWAY_T3_WORKTREES="$ROOT/wt" bash "$SCRIPT" --auto >/dev/null 2>&1)
check "auto from linked worktree with GIT_DIR to main removes nothing" kept zg-from-wt
check "auto from linked worktree with GIT_DIR to main skips mbx gc" test ! -e "$ROOT/mbx-called"

# 32. 継いだ GIT_* は、接続と認証のもののほかは外す
setup
GH_ENV_OUT="$ROOT/gh-env" GIT_NAMESPACE=x GIT_CEILING_DIRECTORIES=/ GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.bare GIT_CONFIG_VALUE_0=true \
  GIT_SSH_COMMAND=ssh GIT_ASKPASS=true GIT_TERMINAL_PROMPT=0 run --yes >/dev/null 2>&1
check "only connection and auth GIT_* inherited" test "$(paste -sd' ' "$ROOT/gh-env")" == "GIT_ASKPASS GIT_SSH_COMMAND GIT_TERMINAL_PROMPT"

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
