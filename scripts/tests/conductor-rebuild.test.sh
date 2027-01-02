#!/usr/bin/env bash
# scripts/conductor-rebuild のテスト。偽の t3（T3_BIN）が受けた呼び出しを記録し、
# --to で渡した新しい指揮役の権限の確かめ → 旧指揮役の停止 → 引き継ぎの指示 → 宛先の登録、
# の順と引数・本文を確かめる。本文は決まった文と完全一致で比べる。
# 新しい指揮役はスクリプトでは立てない（--to は必須。t3 thread start には権限のフラグが無い）。
# --to なし・--provider/--model/--effort 付きは、偽の t3 を一度も呼ばずに止まることを確かめる。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(cd -P "$(mktemp -d)" && pwd)"
server=""
trap '[[ -n "$server" ]] && kill "$server" 2>/dev/null; rm -rf "$ROOT"' EXIT
failures=()
LOG="$ROOT/t3-calls"
FILE="$ROOT/home/.config/pelway-agent-notify/conductor-thread-id"
OLD="mcp:launch:old-conductor"
NEW="mcp:launch:new-conductor"
NEW_WT_PATH="$ROOT/new-conductor-wt"
# テスト用の本体リポジトリを作る（CI には追跡しない agent-team.toml が無いため、
# REPO ではなく一時リポジトリに共有ポリシー・マシン設定・スクリプトを揃える）
TEST_REPO="$ROOT/test-repo"
mkdir -p "$TEST_REPO/scripts"
cp "$REPO/scripts/conductor-rebuild" "$REPO/scripts/worktree-setup" "$REPO/scripts/worktree-setup-copy" "$TEST_REPO/scripts/"
cp "$REPO/agent-team.policy.toml" "$TEST_REPO/agent-team.policy.toml"
git -C "$TEST_REPO" init -q
git -C "$TEST_REPO" config user.name test
git -C "$TEST_REPO" config user.email test@example.invalid
git -C "$TEST_REPO" add -A
git -C "$TEST_REPO" commit -qm init
cp "$REPO/agent-team.toml.example" "$TEST_REPO/agent-team.toml"
git -C "$TEST_REPO" worktree add -q --detach "$NEW_WT_PATH" HEAD

# 期待する本文（スクリプトの決まった文と完全一致で比べる）
STOP_WANT="恒久交代を始める（docs/agents/conductor-context.md の「恒久交代」）。案件を進める操作（スレッドの起動・指示、マージ、ラベル、コメント、ステータス変更）を止め、引き継ぎの記録を指揮役の作業ログと patrol-state.json に書き出して、このターンを終える。以後は操作しない。scheduled task や起こしで起きても、巡回も patrol-state.json の書き込みもせずにターンを終える。"
START_WANT="あなたは新しい指揮役。skill command-team と docs/agents/conductor-context.md の「恒久交代」に従い、旧指揮役（スレッド $OLD）から引き継ぐ。引き継ぎ確認（GitHub の実状態、patrol-state、巡回記録、実行中スレッドの照合）を済ませて操作権限を受け取ったら、旧指揮役のスレッドを t3_thread_organize で settle し、巡回の scheduled task を作り直し、patrol-state.json の conductor_thread_id を書き込み手順の --claim-conductor で自分のスレッド ID にする（runbook の「指揮役の定期巡回（スケジュール起床）」）。確認が完了しない場合は権限を受け取らず、hatai に知らせる。"

# 偽の t3。呼び出しを 1 行ずつ記録し、標準入力の本文は宛先ごとのファイルに残す。
# thread start は受け付けない（スクリプトは新しい指揮役を立てない。呼ぶと exit 9 で失敗し、記録に残る）。
# 旧指揮役の runtimeMode は $OLD_MODE（無ければ auto）、新しい指揮役は $NEW_MODE（無ければ full-access）。
# NEW_NOMODE=1 のとき、新しい指揮役の thread show は runtimeMode を返さない。
# NEW_WT_AFTER=<n> で新しい指揮役の worktreePath を n 回目の thread show から返す（立てた直後の準備中の演出）。
# NEW_SHOW_DELAY=<秒> で新しい指揮役の thread show の応答を遅らせる（期限までに終わらない読み取りの演出）。
# NEW_SHOW_DELAY_FROM=<n> で遅らせるのを n 回目以降の呼び出しに限る（既定 1＝全部）。
# NEW_TERM_IGNORE=1 で新しい指揮役の読み取りが TERM を無視する（打ち切りが KILL まで要る演出）。
# NEW_CORRUPT=1 で新しい指揮役の thread show が終了コード 0 かつ JSON でない出力（"database is locked" を含む）を返す。
# T3_LOCK_TIMES=<n>（全部の呼び出し）・NEW_LOCK_TIMES=<n>（新しい指揮役の呼び出しだけ）で
# 先頭 n 回の thread show を "database is locked"（標準エラー・終了コード 1）にする。
# T3_SHOW_DELAY=<秒> で全部の thread show の応答を遅らせる（遅い計算機の演出）。
# T3_SHOW_DELAY に加えて、$(dirname "$LOG")/show-delay があればその値（秒）を毎回読んで待つ
# （試験の途中で読み取りが遅くなる演出。CONDUCTOR_TEST_MID_SHOW_DELAY が書く）。
# T3_FAKE_CLOCK_STEP_US=<マイクロ秒> と PELWAY_REBUILD_NOW_US_FILE=<パス> があるときは、
# 新しい指揮役の thread show 1 回ごとに、そのファイルの試験用の単調時計を進める。
# T3_SHOW_FAIL=<n> で先頭 n 回の thread show を lock 以外の失敗にする。
cat > "$ROOT/t3" <<'T3'
#!/usr/bin/env bash
echo "$*" >> "$LOG"
case "$1 $2" in
  "thread show")
    n=$(( $(cat "$LOG.show-count" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$LOG.show-count"
    kn=0; if [[ "$3" == *new* ]]; then
      kn=$(( $(cat "$LOG.show-new" 2>/dev/null || echo 0) + 1 )); echo "$kn" > "$LOG.show-new"
    fi
    [[ "$3" == *new* && -n "${NEW_TERM_IGNORE:-}" ]] && trap '' TERM
    # 試験用の単調時計を 1 周分ずつ進める。実時間の速さで読み取り回数が変わらないようにする。
    # 遅れで打ち切られる読み取りでも実時間は進むため、応答より前に進める
    if [[ "$3" == *new* && -n "${T3_FAKE_CLOCK_STEP_US:-}" && -n "${PELWAY_REBUILD_NOW_US_FILE:-}" ]]; then
      now_file="$PELWAY_REBUILD_NOW_US_FILE"
      now_offset="$(cat "$now_file" 2>/dev/null || echo 0)"
      printf '%s\n' "$(( now_offset + T3_FAKE_CLOCK_STEP_US ))" > "$now_file.tmp"
      mv "$now_file.tmp" "$now_file"
    fi
    [[ "$3" == *new* && -n "${NEW_SHOW_DELAY:-}" && "$kn" -ge "${NEW_SHOW_DELAY_FROM:-1}" ]] && sleep "$NEW_SHOW_DELAY"
    # T3_SHOW_DELAY=<秒> ですべての thread show の応答を遅らせる（計算機が混んでいて 1 回の読み取りが遅い演出）
    extra="$(cat "$(dirname "$LOG")/show-delay" 2>/dev/null || true)"
    [[ -n "${T3_SHOW_DELAY:-}" || -n "$extra" ]] && sleep "$(awk -v a="${T3_SHOW_DELAY:-0}" -v b="${extra:-0}" 'BEGIN{print a + b}')"
    if [[ "$3" == *new* && -n "${NEW_CORRUPT:-}" ]]; then
      echo 'not-json database is locked'; exit 0
    fi
    if { [[ -n "${T3_LOCK_TIMES:-}" ]] && [[ "$n" -le "$T3_LOCK_TIMES" ]]; } \
      || { [[ -n "${NEW_LOCK_TIMES:-}" ]] && [[ "$kn" -gt 0 && "$kn" -le "$NEW_LOCK_TIMES" ]]; }; then
      echo "error: database is locked" >&2; exit 1
    fi
    if [[ -n "${T3_SHOW_FAIL:-}" && "$n" -le "$T3_SHOW_FAIL" ]]; then
      echo "error: t3 server unreachable" >&2; exit 1
    fi
    mode="${OLD_MODE:-auto}"
    [[ "$3" == *new* ]] && mode="${NEW_MODE:-full-access}"
    wt=""; if [[ "$3" == *new* ]]; then
      wt="${NEW_WT-/home/u/.t3/worktrees/Pelway/conductor}"
      [[ -n "${NEW_WT_AFTER:-}" && "$kn" -lt "$NEW_WT_AFTER" ]] && wt=""
    fi
    mode_field=',"runtimeMode":"'"$mode"'"'
    [[ "$3" == *new* && -n "${NEW_NOMODE:-}" ]] && mode_field=""
    echo '{"thread":{"threadId":"'"$3"'","providerInstanceId":"'"${OLD_PROVIDER:-acpRegistry_devin}"'","model":"'"${OLD_MODEL:-swe-2-high}"'"'"$mode_field"',"worktreePath":"'"$wt"'"}}' ;;
  "thread send")
    if [[ "$3" == --wait ]]; then id="$4"; else id="$3"; fi
    cat > "$LOG.send-stdin.${id##*:}"; [[ -e "$LOG.send-fail" ]] && exit 1; echo "ok" ;;
  *) exit 9 ;;
esac
T3
chmod +x "$ROOT/t3"

# 偽の見張り役（インストールした pelway-agent-watch の代わり）。--register <id> で登録ファイルに書く
mkdir -p "$ROOT/home/.local/bin"
cat > "$ROOT/home/.local/bin/pelway-agent-watch" <<'W'
#!/usr/bin/env bash
[[ "$1" == --register ]] || exit 9
mkdir -p "$HOME/.config/pelway-agent-notify"
printf '%s\n' "$2" > "$HOME/.config/pelway-agent-notify/conductor-thread-id"
W
chmod +x "$ROOT/home/.local/bin/pelway-agent-watch"

# run <状態ファイル名|""> <引数...>。新しい指揮役の権限は環境変数 NEW_MODE で変える
run() {
  rm -f "$LOG" "$LOG".*; [[ -n "${1:-}" ]] && touch "$LOG.$1"
  shift || true
  HOME="$ROOT/home" T3_BIN="$ROOT/t3" LOG="$LOG" PELWAY_REBUILD_ALLOW_WORKTREE=1 \
    NEW_WT="${NEW_WT-$NEW_WT_PATH}" \
    bash "$TEST_REPO/scripts/conductor-rebuild" "$@" >"$ROOT/out" 2>"$ROOT/err"
}
check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
line() { sed -n "${1}p" "$LOG"; }
same() { [[ "$(cat "$1" 2>/dev/null)" == "$2" ]]; }
no_line() { ! grep -q -- "$1" "$LOG" 2>/dev/null; }
count() { local n; n="$(grep -c -- "$1" "$LOG" 2>/dev/null)"; echo "${n:-0}"; }
all_err() { local f="$1"; shift; local p; for p in "$@"; do grep -qF -- "$p" "$f" || return 1; done; }

# --to 付き: 権限の確かめ → 旧指揮役の停止 → 引き継ぎ → 宛先の登録（新しい指揮役は立てない）
mkdir -p "$(dirname "$FILE")"
printf 'mcp:launch:kept\n' > "$FILE"
run "" --from "$OLD" --to "$NEW"; rc=$?
check "succeeds" [ "$rc" -eq 0 ]
check "1st call reads the old conductor" [ "$(line 1)" = "thread show $OLD --json" ]
check "2nd call reads the new conductor" [ "$(line 2)" = "thread show $NEW --json" ]
check "no thread start" no_line "thread start"
check "3rd call stops the old conductor with --wait" [ "$(line 3)" = "thread send --wait $OLD -" ]
check "stop message is exactly the fixed text" same "$LOG.send-stdin.old-conductor" "$STOP_WANT"
check "4th call sends the handover to the new conductor" [ "$(line 4)" = "thread send $NEW -" ]
check "handover message is exactly the fixed text" same "$LOG.send-stdin.new-conductor" "$START_WANT"
check "registers the new conductor" [ "$(cat "$FILE")" = "$NEW" ]
check "logs the new conductor's runtimeMode and worktree" \
  grep -qF "conductor-rebuild: new conductor $NEW runtimeMode=full-access worktree=$NEW_WT_PATH" "$ROOT/err"
# worktree に既にある agent-team.policy.toml は上書きしない（worktree-setup が skip する）
check "existing agent-team.policy.toml untouched" same "$NEW_WT_PATH/agent-team.policy.toml" "$(git -C "$TEST_REPO" show HEAD:agent-team.policy.toml)"
# agent-team.policy.toml があっても worktree-setup を通す（agent-team.toml の持ち越しのため）
check "setup ran to carry agent-team.toml" grep -q "worktree-setup:" "$ROOT/err"
check "agent-team.toml carried to new worktree" cmp -s "$TEST_REPO/agent-team.toml" "$NEW_WT_PATH/agent-team.toml"

# worktree に agent-team.policy.toml が無いときは本体の checkout から写してから進む
FRESH_WT="$ROOT/fresh-wt"
if git -C "$TEST_REPO" worktree add -q --detach "$FRESH_WT" HEAD 2>/dev/null; then
  rm -f "$FRESH_WT/agent-team.policy.toml" "$FRESH_WT/agent-team.toml"
  printf 'mcp:launch:kept\n' > "$FILE"
  NEW_WT="$FRESH_WT" run "" --from "$OLD" --to "$NEW"; rc=$?
  check "missing policy in worktree: succeeds" [ "$rc" -eq 0 ]
  check "missing policy in worktree: copies policy from main checkout" \
    bash -c "[ -f '$FRESH_WT/agent-team.policy.toml' ] && cmp -s '$TEST_REPO/agent-team.policy.toml' '$FRESH_WT/agent-team.policy.toml'"
  check "missing policy in worktree: copies config from main checkout" \
    bash -c "[ -f '$FRESH_WT/agent-team.toml' ] && cmp -s '$TEST_REPO/agent-team.toml' '$FRESH_WT/agent-team.toml'"
  check "missing policy in worktree: logs the copy" \
    grep -q "agent-team.policy.toml" "$ROOT/err"
  check "missing policy in worktree: still stops the old conductor" \
    [ "$(count "thread send --wait $OLD -")" -eq 1 ]
  check "missing policy in worktree: registers the new conductor" [ "$(cat "$FILE")" = "$NEW" ]
  git -C "$TEST_REPO" worktree remove --force "$FRESH_WT"
else
  check "missing policy in worktree: fixture worktree created" false
fi

# 本体に agent-team.toml が無いときは旧指揮役を止める前に止まる
NO_CFG_WT="$ROOT/no-cfg-wt"
mv "$TEST_REPO/agent-team.toml" "$TEST_REPO/agent-team.toml.bak"
if git -C "$TEST_REPO" worktree add -q --detach "$NO_CFG_WT" HEAD 2>/dev/null; then
  printf 'mcp:launch:kept\n' > "$FILE"
  NEW_WT="$NO_CFG_WT" run "" --from "$OLD" --to "$NEW"; rc=$?
  check "missing main agent-team.toml: exits non-zero" [ "$rc" -ne 0 ]
  check "missing main agent-team.toml: nothing sent to either conductor" no_line "thread send"
  check "missing main agent-team.toml: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
  check "missing main agent-team.toml: mentions agent-team:init" grep -qF "agent-team:init" "$ROOT/err"
  git -C "$TEST_REPO" worktree remove --force "$NO_CFG_WT"
else
  check "missing main agent-team.toml: fixture worktree created" false
fi
mv "$TEST_REPO/agent-team.toml.bak" "$TEST_REPO/agent-team.toml"

# worktree のパスが存在しない（写せない）ときは、旧指揮役を止める前に止まる
printf 'mcp:launch:kept\n' > "$FILE"
NEW_WT="$ROOT/no-such-wt" run "" --from "$OLD" --to "$NEW"; rc=$?
check "unwritable worktree: exits non-zero" [ "$rc" -ne 0 ]
check "unwritable worktree: nothing sent to either conductor" no_line "thread send"
check "unwritable worktree: no thread start" no_line "thread start"
check "unwritable worktree: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
check "unwritable worktree: stderr names agent-team.policy.toml" grep -qF "agent-team.policy.toml" "$ROOT/err"

# 共有ポリシーが既にある worktree への agent-team.toml の配置に失敗するときも、
# 旧指揮役に停止を送る前に止まり、登録を保つ。
FIX_MAIN="$ROOT/fix-main"; FIX_WT="$ROOT/fix-wt"
if git init -q "$FIX_MAIN"   && git -C "$FIX_MAIN" config user.name test   && git -C "$FIX_MAIN" config user.email test@example.invalid   && mkdir -p "$FIX_MAIN/scripts"   && cp "$REPO/scripts/conductor-rebuild" "$REPO/scripts/worktree-setup"        "$REPO/scripts/worktree-setup-copy" "$FIX_MAIN/scripts/"   && printf '[agents.opencode]\nroles = ["implement"]\n' > "$FIX_MAIN/agent-team.policy.toml"   && git -C "$FIX_MAIN" add -A && git -C "$FIX_MAIN" commit -qm init   && git -C "$FIX_MAIN" worktree add -q --detach "$FIX_WT"   && printf '# test config\n' > "$FIX_MAIN/agent-team.toml"; then
  chmod a-w "$FIX_WT"
  printf 'mcp:launch:kept\n' > "$FILE"
  rm -f "$LOG" "$LOG".*
  HOME="$ROOT/home" T3_BIN="$ROOT/t3" LOG="$LOG" PELWAY_REBUILD_ALLOW_WORKTREE=1     NEW_WT="$FIX_WT"     bash "$FIX_MAIN/scripts/conductor-rebuild" --from "$OLD" --to "$NEW"       >"$ROOT/out" 2>"$ROOT/err"; rc=$?
  chmod u+w "$FIX_WT"
  check "config write failure: exits non-zero" [ "$rc" -ne 0 ]
  check "config write failure: nothing sent to either conductor" no_line "thread send"
  check "config write failure: no thread start" no_line "thread start"
  check "config write failure: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
  check "config write failure: stderr names agent-team.toml" grep -qF "agent-team.toml" "$ROOT/err"
  git -C "$FIX_MAIN" worktree remove --force "$FIX_WT"
else
  check "config write failure: fixture repo created" false
fi

# --to なし: 何も作らず、t3_thread_launch で立てて --to で実行し直す手順を出して止まる
printf 'mcp:launch:kept\n' > "$FILE"
run "" --from "$OLD"; rc=$?
check "no --to: exits non-zero" [ "$rc" -ne 0 ]
check "no --to: makes no t3 calls" [ ! -s "$LOG" ]
check "no --to: shows how to launch and rerun" \
  all_err "$ROOT/err" "t3_thread_launch" '"runtimeMode": "full-access"' "worktree" "baseRef" "main" "--to" "'<新指揮役のスレッド ID>'"
check "no --to: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]

# --provider・--model・--effort は受け付けない（立てる処理が無く、使い道が無いため）
for arg in "--provider codex --model gpt-6.2-sol" "--provider codex" "--model gpt-6.2-sol" "--effort high"; do
  run "" --from "$OLD" --to "$NEW" $arg; rc=$?
  check "rejects: $arg" [ "$rc" -ne 0 ]
  check "rejects $arg: shows usage" grep -qF "conductor-rebuild --from" "$ROOT/err"
  check "rejects $arg: makes no t3 calls" [ ! -s "$LOG" ]
done

# 旧指揮役の権限は問わない（auto の指揮役から移れるようにするため）。full-access どうしでも交代できる
printf 'mcp:launch:kept\n' > "$FILE"
OLD_MODE=full-access run "" --from "$OLD" --to "$NEW"; rc=$?
check "old conductor in full-access: succeeds" [ "$rc" -eq 0 ]
check "old conductor in full-access: stops the old conductor" [ "$(count "thread send --wait $OLD -")" -eq 1 ]
check "old conductor in full-access: registers the new conductor" [ "$(cat "$FILE")" = "$NEW" ]

# 新しい指揮役が full-access でなければ、旧指揮役に何も送らず、登録も変えずに止まる
# （旧指揮役と同じ auto でも止まる）
for mode in auto auto-accept-edits; do
  printf 'mcp:launch:kept\n' > "$FILE"
  NEW_MODE="$mode" run "" --from "$OLD" --to "$NEW"; rc=$?
  check "mode $mode: exits 3" [ "$rc" -eq 3 ]
  check "mode $mode: nothing sent to the old conductor" no_line "thread send --wait $OLD"
  check "mode $mode: no handover sent" no_line "thread send $NEW"
  check "mode $mode: no thread start" no_line "thread start"
  check "mode $mode: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
  check "mode $mode: tells how to continue" all_err "$ROOT/err" "t3_thread_launch" "runtimeMode 'full-access'" "--to"
done

# 新しい指揮役の runtimeMode が読めない（show が値を返さない）ときも、何も送らず exit 3 で止まる
printf 'mcp:launch:kept\n' > "$FILE"
NEW_NOMODE=1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "unreadable mode: exits 3" [ "$rc" -eq 3 ]
check "unreadable mode: nothing sent to the old conductor" no_line "thread send --wait $OLD"
check "unreadable mode: no handover sent" no_line "thread send $NEW"
check "unreadable mode: no thread start" no_line "thread start"
check "unreadable mode: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
check "unreadable mode: tells how to continue" all_err "$ROOT/err" "t3_thread_launch" "runtimeMode 'full-access'" "--to"
check "unreadable mode: logs the read values" \
  grep -qF "conductor-rebuild: new conductor $NEW runtimeMode=- worktree=$NEW_WT_PATH" "$ROOT/err"

# --to が --from と同じなら止まる
run "" --from "$OLD" --to "$OLD"; rc=$?
check "--to equal to --from is rejected" [ "$rc" -ne 0 ]
check "--to equal to --from makes no t3 calls" [ ! -s "$LOG" ]

# 読み取り 1 回の費用（秒）。偽の t3 の呼び出しと、scripts/conductor-rebuild が読み取りの前後に
# 起動する python3 1 回分を測る。計算機が混んでいて読み取りが遅いときは、以下の待ちの上限を
# 読み取り 2 回以上が収まる広さ（6 倍）まで引き上げる。下限 0.6 なので遅くない環境では変わらず、
# 上限 2 秒は打ち切りの試験（12 秒の遅れ・KILL_BOUND 以内に戻る）と分ける幅
# 読み取り 1 回の費用（秒）を測り、待ちの上限（WT_WAIT）と打ち切りの試験の「戻るまでの秒数」の
# 上限（KILL_BOUND）を出す。WT_WAIT を使う検査のたびに呼び、試験の途中で計算機が混み始めても
# その検査の読み取りの費用に合わせる。偽の t3 の呼び出しと、scripts/conductor-rebuild が読み取りの
# 前後に起動する python3 1 回分を測る。計算機が混んでいて読み取りが遅いときは、待ちの上限を
# 読み取り 2 回以上が収まる広さ（6 倍）まで引き上げる。下限 0.6 なので遅くない環境では変わらず、
# 上限 2 秒は打ち切りの試験（12 秒の遅れ・KILL_BOUND 以内に戻る）と分ける幅。
# KILL_BOUND は、偽の t3 が打ち切られずに応答すると 12 秒後に（遅延ノブの分さらに遅く）返る
# のに対し、期限での打ち切り（待ちの上限 + KILL の猶予 1 秒）で戻ることを確かめる値。
# 戻りは負荷で揺れるため、遅い読み取りと広げた上限と遅延ノブの分だけ上限も広げ、応答より
# 十分短い値にする
measure_cost() {
  local cost_start=$EPOCHREALTIME
  LOG="$ROOT/t3-cost" "$ROOT/t3" thread show "$NEW" --json >/dev/null; /usr/bin/python3 -I -c pass
  read_cost="$(awk -v s="$cost_start" -v e="$EPOCHREALTIME" 'BEGIN{printf "%.3f", e - s}')"
  WT_WAIT="$(awk -v c="$read_cost" 'BEGIN{w = 6 * c; if (w < 0.6) w = 0.6; if (w > 2) w = 2; printf "%.3f", w}')"
  KILL_BOUND="$(awk -v w="$WT_WAIT" -v d="${T3_SHOW_DELAY:-0}" -v x="${mid_delay:-0}" 'BEGIN{printf "%d", 6 + 2 * (w - 0.6) + 2 * (d + x)}')"
  echo "read cost ${read_cost}s, wait limit ${WT_WAIT}s, kill bound ${KILL_BOUND}s"
}
measure_cost

# worktree のパスが上限まで空のままのときは、旧指揮役にも新指揮役にも何も送らず、
# 宛先の登録も変えずに止まる（試験では上限・間隔を小さく上書きする）
# 最初の WT_WAIT の検査の後から、最後の WT_WAIT の検査（comma-decimal locale）まで、読み取りを
# CONDUCTOR_TEST_MID_SHOW_DELAY 秒遅くする（試験の途中で計算機が混み始める演出）
printf 'mcp:launch:kept\n' > "$FILE"
measure_cost
# 1 回の読み取りで待機上限 2 秒の半分（1 秒）だけ仮想時計が進む条件では、
# 1 回目のあとにもう 1 回だけ読み、3 回目は期限に達して始めない。実時間ではなく
# 仮想時計で決まるため、計算機が混んでいても読み取り回数は 2 回で変わらない。
# 残り時間をそのまま実時間の打ち切りに使うため、1 秒は混んだ計算機でも読み取りが
# 終わる幅を残す値にする
printf '0\n' > "$ROOT/now-us"
NEW_WT="" T3_FAKE_CLOCK_STEP_US=1000000 PELWAY_REBUILD_NOW_US_FILE="$ROOT/now-us" \
  PELWAY_REBUILD_WT_WAIT=2 PELWAY_REBUILD_WT_INTERVAL=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
[[ -n "${CONDUCTOR_TEST_MID_SHOW_DELAY:-}" ]] && mid_delay="$CONDUCTOR_TEST_MID_SHOW_DELAY" && echo "$mid_delay" > "$ROOT/show-delay"
check "no worktree until the limit: exits non-zero" [ "$rc" -ne 0 ]
check "no worktree until the limit: rereads the new conductor" [ "$(count "thread show $NEW --json")" -eq 2 ]
check "no worktree until the limit: nothing sent to either conductor" no_line "thread send"
check "no worktree until the limit: no thread start" no_line "thread start"
check "no worktree until the limit: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
check "no worktree until the limit: stderr has the waited seconds" \
  grep -qE "still has no worktree after waiting [0-9]+s" "$ROOT/err"
check "no worktree until the limit: stderr gives the undecided cause and the T3 window check" \
  all_err "$ROOT/err" "準備中" "worktree なしで立てられ" "T3"
# 最後に読んだ値を出す。期限の境目で読み取りが打ち切られたときは権限は読めず - と出る。
# 読み取りの所要時間は環境差があるため境目のどちら側になるかは決まらず、ここでは両方を
# 受ける。権限の値そのものは決定的な条件で厳密に確かめる（読み取りが期限前に終わると
# full-access と出る「interval past the limit」、必ず打ち切られると - と出る
# 「first read at zero limit」）
check "no worktree until the limit: logs the last-read values" \
  grep -qE "conductor-rebuild: new conductor $NEW runtimeMode=(full-access|-) worktree=-" "$ROOT/err"
check "no worktree until the limit: tells how to continue" \
  all_err "$ROOT/err" "t3_thread_launch" "runtimeMode 'full-access'" "--to"

# worktree のパスが読み直しの途中で入ったときは、権限の確かめ以降に進む
printf 'mcp:launch:kept\n' > "$FILE"
git -C "$TEST_REPO" worktree add -q --detach "$ROOT/late-wt" HEAD
NEW_WT="$ROOT/late-wt" NEW_WT_AFTER=3 \
  PELWAY_REBUILD_WT_WAIT=30 PELWAY_REBUILD_WT_INTERVAL=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "worktree arrives while waiting: succeeds" [ "$rc" -eq 0 ]
check "worktree arrives while waiting: reread the new conductor 3 times" \
  [ "$(count "thread show $NEW --json")" -eq 3 ]
check "worktree arrives while waiting: stops the old conductor once" \
  [ "$(count "thread send --wait $OLD -")" -eq 1 ]
check "worktree arrives while waiting: sends the handover" \
  [ "$(count "thread send $NEW -")" -eq 1 ]
check "worktree arrives while waiting: registers the new conductor" [ "$(cat "$FILE")" = "$NEW" ]
check "worktree arrives while waiting: logs the last-read worktree" \
  grep -qF "conductor-rebuild: new conductor $NEW runtimeMode=full-access worktree=$ROOT/late-wt" "$ROOT/err"

# 読み直しの間隔が残り時間を超えるときは、期限を過ぎる読み取りを始めずに止まる
printf 'mcp:launch:kept\n' > "$FILE"
measure_cost
# 間隔は上限より長くする（残り時間が必ず間隔より短くなり、読み取り 1 回で止まるかどうかが
# 読み取りの速さに依らない）
NEW_WT="/home/u/.t3/worktrees/Pelway/too-late" NEW_WT_AFTER=2 \
  PELWAY_REBUILD_WT_WAIT="$WT_WAIT" PELWAY_REBUILD_WT_INTERVAL="$(awk -v w="$WT_WAIT" 'BEGIN{print w + 1}')" run "" --from "$OLD" --to "$NEW"; rc=$?
check "interval past the limit: exits non-zero" [ "$rc" -ne 0 ]
# 最後の読み取りが期限より前に終わる条件（読み取り 1 回・即応答）では、権限は読み取れた
# 値のまま出る（打ち切られていないため - にならない）
check "interval past the limit: logs the last-read values" \
  grep -qF "conductor-rebuild: new conductor $NEW runtimeMode=full-access worktree=-" "$ROOT/err"
check "interval past the limit: does not read past the deadline" \
  [ "$(count "thread show $NEW --json")" -eq 1 ]
check "interval past the limit: nothing sent to either conductor" no_line "thread send"
check "interval past the limit: no thread start" no_line "thread start"
check "interval past the limit: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
check "interval past the limit: stderr reports the timeout" \
  grep -qE "still has no worktree after waiting [0-9]+s" "$ROOT/err"

# 期限までに終わらない読み取りは残り時間で打ち切られ、時間切れを報告して戻る
# （偽の t3 が応答を 12 秒遅らせる。待ちの上限で打ち切られ、KILL_BOUND 以内に戻ることを確かめる。
# 負荷で起動が遅れても打ち切り経路と打ち切られない経路（12 秒超）を分けられる幅を取る）
printf 'mcp:launch:kept\n' > "$FILE"
measure_cost
start=$SECONDS
NEW_WT="/home/u/.t3/worktrees/Pelway/hung" NEW_WT_AFTER=1 NEW_SHOW_DELAY=12 \
  PELWAY_REBUILD_WT_WAIT="$WT_WAIT" PELWAY_REBUILD_WT_INTERVAL=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "read killed at the limit: exits non-zero" [ "$rc" -ne 0 ]
check "read killed at the limit: returns at the deadline" [ "$(( SECONDS - start ))" -lt "$KILL_BOUND" ]
check "read killed at the limit: reads once" \
  [ "$(count "thread show $NEW --json")" -eq 1 ]
check "read killed at the limit: nothing sent to either conductor" no_line "thread send"
check "read killed at the limit: no thread start" no_line "thread start"
check "read killed at the limit: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
check "read killed at the limit: stderr reports the timeout" \
  grep -qE "still has no worktree after waiting [0-9]+s" "$ROOT/err"

# やり直しの読み取りも残り時間で打ち切る（1 回目は lock で即失敗し、やり直しの 2 回目が
# 12 秒遅延で期限にかかる）
printf 'mcp:launch:kept\n' > "$FILE"
measure_cost
start=$SECONDS
# 1 回目の lock とやり直しの 1 回で仮想時計を 1 秒ずつ進め、やり直しの回数を実時間から切り離す
printf '0\n' > "$ROOT/now-us"
NEW_LOCK_TIMES=1 NEW_SHOW_DELAY=12 NEW_SHOW_DELAY_FROM=2 PELWAY_REBUILD_SHOW_RETRY_SLEEP=0.1 \
  T3_FAKE_CLOCK_STEP_US=1000000 PELWAY_REBUILD_NOW_US_FILE="$ROOT/now-us" \
  PELWAY_REBUILD_WT_WAIT=2 PELWAY_REBUILD_WT_INTERVAL=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "retry read killed at the limit: exits non-zero" [ "$rc" -ne 0 ]
check "retry read killed at the limit: returns at the deadline" [ "$(( SECONDS - start ))" -lt "$KILL_BOUND" ]
check "retry read killed at the limit: retried once" \
  [ "$(count "thread show $NEW --json")" -eq 2 ]
check "retry read killed at the limit: nothing sent to either conductor" no_line "thread send"
check "retry read killed at the limit: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
check "retry read killed at the limit: stderr reports the timeout" \
  grep -qE "still has no worktree after waiting [0-9]+s" "$ROOT/err"

# 待機上限 0 でも 1 回目の読み取りは行うが、正の下限で打ち切られる（timeout の期間 0 は
# 打ち切り無効のため、残り 0 のままは渡さない。偽の t3 が応答を 12 秒遅らせる）
printf 'mcp:launch:kept\n' > "$FILE"
start=$SECONDS
NEW_SHOW_DELAY=12 PELWAY_REBUILD_SHOW_FIRST_TIMEOUT=1 \
  PELWAY_REBUILD_WT_WAIT=0 PELWAY_REBUILD_WT_INTERVAL=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "first read at zero limit: exits non-zero" [ "$rc" -ne 0 ]
check "first read at zero limit: returns at the floor" [ "$(( SECONDS - start ))" -lt "$KILL_BOUND" ]
check "first read at zero limit: reads once" \
  [ "$(count "thread show $NEW --json")" -eq 1 ]
check "first read at zero limit: nothing sent to either conductor" no_line "thread send"
check "first read at zero limit: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
# 読み取りが打ち切られた条件（遅延 12 秒・下限 1 秒で必ず打ち切られる）では、権限は
# 読めていないため - と出る
check "first read at zero limit: logs the killed-read values" \
  grep -qF "conductor-rebuild: new conductor $NEW runtimeMode=- worktree=-" "$ROOT/err"
check "first read at zero limit: stderr reports the timeout" \
  grep -qE "still has no worktree after waiting [0-9]+s" "$ROOT/err"

# 期限の直前に始まった読み直しも残り時間で打ち切る（1 回目は即応答し、2 回目が 12 秒遅延で
# 期限にかかる）
printf 'mcp:launch:kept\n' > "$FILE"
measure_cost
start=$SECONDS
# 2 回の読み取りで仮想時計を 1 秒ずつ進め、2 回目が始まるかどうかを実時間から切り離す
printf '0\n' > "$ROOT/now-us"
NEW_WT="" NEW_SHOW_DELAY=12 NEW_SHOW_DELAY_FROM=2 \
  T3_FAKE_CLOCK_STEP_US=1000000 PELWAY_REBUILD_NOW_US_FILE="$ROOT/now-us" \
  PELWAY_REBUILD_WT_WAIT=2 PELWAY_REBUILD_WT_INTERVAL=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "reread killed near the limit: exits non-zero" [ "$rc" -ne 0 ]
check "reread killed near the limit: returns at the deadline" [ "$(( SECONDS - start ))" -lt "$KILL_BOUND" ]
check "reread killed near the limit: two reads" \
  [ "$(count "thread show $NEW --json")" -eq 2 ]
check "reread killed near the limit: nothing sent to either conductor" no_line "thread send"
check "reread killed near the limit: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
check "reread killed near the limit: stderr reports the timeout" \
  grep -qE "still has no worktree after waiting [0-9]+s" "$ROOT/err"

# 1 回目の読み取りの上限に 0（timeout では打ち切り無効の意味になる値）を指定したときは、
# 読み取りの前に拒否する
printf 'mcp:launch:kept\n' > "$FILE"
PELWAY_REBUILD_SHOW_FIRST_TIMEOUT=0 run "" --from "$OLD" --to "$NEW"; rc=$?
check "zero first timeout: exits non-zero" [ "$rc" -ne 0 ]
check "zero first timeout: makes no t3 calls" no_line "thread show"
check "zero first timeout: nothing sent to either conductor" no_line "thread send"
check "zero first timeout: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]

# 1 回目の読み取りの上限に timeout の期間接尾辞（d=日・m=分）や非数を指定したときも、
# 読み取りの前に拒否する（awk の数値変換は先頭だけで成功するため 1d は 1 と読めてしまう）。
# 400 桁の数字列は double で inf（awk の v+0 > 0 を通り、timeout の最大値の期間になる）、
# 61 は実用上限の 60 秒を超えるため、どちらも拒否する
big="$(printf '9%.0s' $(seq 400))"
for bad in 1d 5m abc "$big" 61; do
  label="$bad"; [[ "$bad" == "$big" ]] && label="<400-digit>"
  printf 'mcp:launch:kept\n' > "$FILE"
  PELWAY_REBUILD_SHOW_FIRST_TIMEOUT="$bad" run "" --from "$OLD" --to "$NEW"; rc=$?
  check "first timeout $label: exits non-zero" [ "$rc" -ne 0 ]
  check "first timeout $label: makes no t3 calls" no_line "thread show"
  check "first timeout $label: nothing sent to either conductor" no_line "thread send"
  check "first timeout $label: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
done

# 打ち切りの TERM に応答しない読み取りも、猶予のあとの強制終了で期限に戻る
# （偽の t3 が TERM を無視して 12 秒遅らせる。期限の TERM のあと猶予 1 秒で KILL で落ちる）
printf 'mcp:launch:kept\n' > "$FILE"
measure_cost
start=$SECONDS
NEW_WT="" NEW_SHOW_DELAY=12 NEW_TERM_IGNORE=1 \
  PELWAY_REBUILD_WT_WAIT="$WT_WAIT" PELWAY_REBUILD_WT_INTERVAL=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "term-ignoring read killed: exits non-zero" [ "$rc" -ne 0 ]
check "term-ignoring read killed: returns after the grace" [ "$(( SECONDS - start ))" -lt "$KILL_BOUND" ]
check "term-ignoring read killed: reads once" \
  [ "$(count "thread show $NEW --json")" -eq 1 ]
check "term-ignoring read killed: nothing sent to either conductor" no_line "thread send"
check "term-ignoring read killed: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
check "term-ignoring read killed: stderr reports the timeout" \
  grep -qE "still has no worktree after waiting [0-9]+s" "$ROOT/err"

# 単調時計が符号付き 32 ビットを超えたホスト（稼働約 36 分以上。mawk の %d はそこで
# 頭打ちする）でも、期限内に返った worktree を受理して進む
printf 'mcp:launch:kept\n' > "$FILE"
PELWAY_REBUILD_NOW_US_OFFSET=3000000000 run "" --from "$OLD" --to "$NEW"; rc=$?
check "clock past int32: succeeds" [ "$rc" -eq 0 ]
check "clock past int32: stops the old conductor once" [ "$(count "thread send --wait $OLD -")" -eq 1 ]
check "clock past int32: registers the new conductor" [ "$(cat "$FILE")" = "$NEW" ]

# 読み取りの中の lock のやり直しも残り時間に収める。やり直しの待ちを残りで切り詰め、
# 期限を超える読み直しは始めない（やり直しの待ちは上限より長くする）
printf 'mcp:launch:kept\n' > "$FILE"
measure_cost
NEW_LOCK_TIMES=1 PELWAY_REBUILD_SHOW_RETRY_SLEEP="$(awk -v w="$WT_WAIT" 'BEGIN{print w + 1}')" \
  PELWAY_REBUILD_WT_WAIT="$WT_WAIT" PELWAY_REBUILD_WT_INTERVAL=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "lock retry past the limit: exits non-zero" [ "$rc" -ne 0 ]
check "lock retry past the limit: does not retry past the deadline" \
  [ "$(count "thread show $NEW --json")" -eq 1 ]
check "lock retry past the limit: nothing sent to either conductor" no_line "thread send"
check "lock retry past the limit: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
check "lock retry past the limit: stderr reports the timeout" \
  grep -qE "still has no worktree after waiting [0-9]+s" "$ROOT/err"

# 小数点がコンマのロケールでも期限を検出する（期限の時計はロケールに依存しない）
loc="$(locale -a 2>/dev/null | grep -iEx 'fr_FR|de_DE|nl_NL|it_IT|fi_FI|da_DK|sv_SE|pl_PL|pt_BR|tr_TR|es_ES|ru_RU' | head -1)"
if [[ -n "$loc" ]]; then
  printf 'mcp:launch:kept\n' > "$FILE"
  measure_cost
  LC_ALL="$loc" NEW_WT="" PELWAY_REBUILD_WT_WAIT="$WT_WAIT" PELWAY_REBUILD_WT_INTERVAL=0.1 \
    run "" --from "$OLD" --to "$NEW"; rc=$?
  check "comma-decimal locale ($loc): exits non-zero" [ "$rc" -ne 0 ]
  check "comma-decimal locale ($loc): nothing sent to either conductor" no_line "thread send"
  check "comma-decimal locale ($loc): registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
  check "comma-decimal locale ($loc): stderr reports the timeout" \
    grep -qE "still has no worktree after waiting [0-9]+s" "$ROOT/err"
else
  echo "skip comma-decimal locale check: no comma-decimal locale installed"
fi
rm -f "$ROOT/show-delay"; mid_delay=0

# thread show が "database is locked" を返し続けるときは、やり直しの上限（初回 + 3 回）のあと
# 旧指揮役に何も送らずに止まる
printf 'mcp:launch:kept\n' > "$FILE"
T3_LOCK_TIMES=99 PELWAY_REBUILD_SHOW_RETRY_SLEEP=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "lock keeps failing: exits non-zero" [ "$rc" -ne 0 ]
check "lock keeps failing: retried 3 times (4 reads)" [ "$(count "thread show $OLD --json")" -eq 4 ]
check "lock keeps failing: nothing sent to either conductor" no_line "thread send"
check "lock keeps failing: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]

# "database is locked" のあと成功すれば、やり直して進む
printf 'mcp:launch:kept\n' > "$FILE"
T3_LOCK_TIMES=1 PELWAY_REBUILD_SHOW_RETRY_SLEEP=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "lock then ok: succeeds" [ "$rc" -eq 0 ]
check "lock then ok: reread the old conductor" [ "$(count "thread show $OLD --json")" -eq 2 ]
check "lock then ok: stops the old conductor once" [ "$(count "thread send --wait $OLD -")" -eq 1 ]

# 新しい指揮役の読み取りでも "database is locked" はやり直す
printf 'mcp:launch:kept\n' > "$FILE"
NEW_LOCK_TIMES=1 PELWAY_REBUILD_SHOW_RETRY_SLEEP=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "lock on the new conductor then ok: succeeds" [ "$rc" -eq 0 ]
check "lock on the new conductor then ok: reread the new conductor" \
  [ "$(count "thread show $NEW --json")" -eq 2 ]

# "database is locked" 以外の thread show の失敗では、やり直さずに止まる
printf 'mcp:launch:kept\n' > "$FILE"
T3_SHOW_FAIL=1 PELWAY_REBUILD_SHOW_RETRY_SLEEP=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "non-lock show failure: exits non-zero" [ "$rc" -ne 0 ]
check "non-lock show failure: reads once" [ "$(count "thread show")" -eq 1 ]
check "non-lock show failure: nothing sent to either conductor" no_line "thread send"
check "non-lock show failure: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]

# t3 コマンドは成功したが出力が JSON として読めない（"database is locked" の文字を含んでも）
# 場合は、t3 コマンド自体の失敗ではないため、やり直さずに止まる
printf 'mcp:launch:kept\n' > "$FILE"
NEW_CORRUPT=1 PELWAY_REBUILD_SHOW_RETRY_SLEEP=0.1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "corrupt output: exits non-zero" [ "$rc" -ne 0 ]
check "corrupt output: does not retry the new conductor" \
  [ "$(count "thread show $NEW --json")" -eq 1 ]
check "corrupt output: nothing sent to either conductor" no_line "thread send"
check "corrupt output: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]

# 起動環境に同名の変数 aborted があるときも、権限の確かめを飛ばさない（aborted はスクリプト内で
# 初期化する。飛ばすと権限の合わないスレッドに引き継ぎの指示が届く）
printf 'mcp:launch:kept\n' > "$FILE"
aborted=1 NEW_MODE=auto run "" --from "$OLD" --to "$NEW"; rc=$?
check "ambient aborted: still rejects a non-full-access mode" [ "$rc" -eq 3 ]
check "ambient aborted: nothing sent to the old conductor" no_line "thread send --wait $OLD"
check "ambient aborted: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
aborted=1 run "" --from "$OLD" --to "$NEW"; rc=$?
check "ambient aborted: normal run still succeeds" [ "$rc" -eq 0 ]

# worktree が無く、かつ権限も合わないときは、権限の失敗（exit 3）で止まる
printf 'mcp:launch:kept\n' > "$FILE"
NEW_MODE=auto NEW_WT="" PELWAY_REBUILD_WT_WAIT=0 PELWAY_REBUILD_WT_INTERVAL=0.1 \
  run "" --from "$OLD" --to "$NEW"; rc=$?
check "no worktree + bad mode: exits 3" [ "$rc" -eq 3 ]
check "no worktree + bad mode: nothing sent to the old conductor" no_line "thread send --wait $OLD"
check "no worktree + bad mode: no handover sent" no_line "thread send $NEW"
check "no worktree + bad mode: no thread start" no_line "thread start"
check "no worktree + bad mode: registration unchanged" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
check "no worktree + bad mode: logs both read values" \
  grep -qF "conductor-rebuild: new conductor $NEW runtimeMode=auto worktree=-" "$ROOT/err"

# 失敗したら登録を変えずに止まる。thread send はやり直さない（二重送信を防ぐため）。
printf 'mcp:launch:kept\n' > "$FILE"
run send-fail --from "$OLD" --to "$NEW"; rc=$?
check "stop failure exits non-zero" [ "$rc" -ne 0 ]
check "stop failure keeps the registration" [ "$(cat "$FILE")" = "mcp:launch:kept" ]
check "stop failure: no thread start" no_line "thread start"
check "stop failure: thread send is tried once" [ "$(count "thread send")" -eq 1 ]
check "stop failure: the one send was the stop to the old conductor" \
  [ "$(count "thread send --wait $OLD -")" -eq 1 ]

# スレッド ID の検査
run "" --from "--help" --to "$NEW"; rc=$?
check "rejects an id starting with -" [ "$rc" -ne 0 ]
check "id starting with - makes no t3 calls" [ ! -s "$LOG" ]
run "" --from 'a;rm' --to "$NEW"; rc=$?
check "rejects odd characters" [ "$rc" -ne 0 ]
check "rejected ids make no t3 calls" [ ! -s "$LOG" ]
run "" --from "$OLD" --to "--bad"; rc=$?
check "rejects a bad --to id" [ "$rc" -ne 0 ]
check "bad --to id makes no t3 calls" [ ! -s "$LOG" ]

# mise のタスクから同じスクリプトを呼べる（引数は -- の後ろがそのまま渡る）
task_runs() { /usr/bin/python3 -I -c 'import sys, tomllib
t = tomllib.load(open(sys.argv[1], "rb"))["tasks"][sys.argv[2]]
sys.exit(0 if t.get("run") == sys.argv[3] else 1)' "$REPO/mise.toml" "$1" "$2"; }
check "mise task conductor-rebuild runs the script" task_runs conductor-rebuild "bash scripts/conductor-rebuild"
no_task() { /usr/bin/python3 -I -c 'import sys, tomllib
sys.exit(1 if sys.argv[2] in tomllib.load(open(sys.argv[1], "rb"))["tasks"] else 0)' "$REPO/mise.toml" "$1"; }
check "no mise task for the removed conductor-register" no_task conductor-register

# 見張り役が入っていなければ、何も送らずに止まる
mv "$ROOT/home/.local/bin/pelway-agent-watch" "$ROOT/watch.bak"
run "" --from "$OLD" --to "$NEW"; rc=$?
check "missing pelway-agent-watch exits non-zero" [ "$rc" -ne 0 ]
check "missing pelway-agent-watch makes no t3 calls" [ ! -s "$LOG" ]
mv "$ROOT/watch.bak" "$ROOT/home/.local/bin/pelway-agent-watch"

# T3_BIN を渡さないときの t3 の選び方。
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
# run_unset <HOME> <PATH の先頭>: T3_BIN なしで実行する。サーバーの t3（bash の写し）が選ばれると、
# カレントの thread をスクリプトとして実行し、自分の場所を t3-used に残す
run_unset() {
  rm -f "$LOG" "$LOG".* "$ROOT/t3-used"
  (cd "$ROOT/cwd" && env -u T3_BIN HOME="$1" PATH="$2:$PATH" LOG="$LOG" PELWAY_REBUILD_ALLOW_WORKTREE=1 NEW_WT="$NEW_WT_PATH" \
    bash "$TEST_REPO/scripts/conductor-rebuild" --from "$OLD" --to "$NEW") >"$ROOT/out" 2>"$ROOT/err"
}
mkdir -p "$ROOT/cwd" "$ROOT/failbin" "$ROOT/okbin" "$ROOT/empty-home/.local/bin"
printf 'echo "$BASH" >>"%s"\nexec "%s" thread "$@"\n' "$ROOT/t3-used" "$ROOT/t3" > "$ROOT/cwd/thread"
printf '#!/usr/bin/env bash\nexit 1\n' > "$ROOT/failbin/t3"; chmod +x "$ROOT/failbin/t3"
cp "$ROOT/t3" "$ROOT/okbin/t3"
cp "$ROOT/home/.local/bin/pelway-agent-watch" "$ROOT/empty-home/.local/bin/"
ln -s "$ROOT/home" "$ROOT/home-link"

# HOME がシンボリックリンクでも、実行中のサーバーの t3 を使う（PATH の t3 は必ず失敗する）
start_server "$ROOT/home/.t3/wsl-runtime/a/t3"
run_unset "$ROOT/home-link" "$ROOT/failbin"; rc=$?
stop_server
check "symlinked HOME: succeeds" [ "$rc" -eq 0 ]
check "symlinked HOME: running server's t3 used" grep -qxF "$ROOT/home/.t3/wsl-runtime/a/t3" "$ROOT/t3-used"

# $HOME/.t3/wsl-runtime/ が無いとき、ほかの場所の t3 は使わず、PATH の t3 を使う
start_server "$ROOT/fake/.t3/wsl-runtime/x/t3"
run_unset "$ROOT/empty-home" "$ROOT/okbin"; rc=$?
stop_server
check "no runtime dir: t3 on PATH used" [ "$rc" -eq 0 ]
check "no runtime dir: look-alike not executed" [ ! -e "$ROOT/t3-used" ]

# worktree からの起動は止まる（PELWAY_REBUILD_ALLOW_WORKTREE を付けない）。
# 試すのはコミット済みの版（git worktree add は HEAD を取り出す）
wt="$ROOT/wt"
if git -C "$REPO" worktree add -q --detach "$wt" HEAD 2>/dev/null; then
  rm -f "$LOG"
  HOME="$ROOT/home" T3_BIN="$ROOT/t3" LOG="$LOG" bash "$wt/scripts/conductor-rebuild" --from "$OLD" --to "$NEW" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
  git -C "$REPO" worktree remove --force "$wt"
  check "refuses to run from a worktree" [ "$rc" -eq 1 ]
  check "worktree refusal says why" grep -q "not from a worktree" "$ROOT/err"
  check "worktree refusal makes no t3 calls" [ ! -s "$LOG" ]
else
  echo "skip worktree refusal check: git worktree add failed here"
fi

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
