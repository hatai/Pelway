#!/usr/bin/env bash
# scripts/conductor-watch.sh のディスクの空き容量の検知（Issue #861）のテスト。
# モックの df が返す空き容量を巡回ごとに切り替え、DISK 行が変わり目にだけ出ることを確かめる。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()

MOCK="$ROOT/mock"
export MOCK  # モックの df・sleep が応答ファイルを見つけるために子へ引き継ぐ
T0=1764000000  # 巡回時刻の基準（PELWAY_WATCH_NOW に書き込む epoch 秒）
GIB=$((1024 * 1024 * 1024))
mkdir -p "$ROOT/repo/scripts" "$ROOT/bin" "$MOCK" "$ROOT/home"
cp "$REPO/scripts/conductor-watch.sh" "$REPO/scripts/patrol-state-update" "$ROOT/repo/scripts/"
git init -q "$ROOT/repo"

cat > "$ROOT/bin/gh" <<'EOS'
#!/usr/bin/env bash
case "$1 $2" in
  "issue list"|"pr list") echo '[]' ;;
  "api user") echo '{"login":"hatai"}' ;;
  "api /repos/hatai/Pelway/issues/events?per_page=100") echo '[]' ;;
  *) exit 9 ;;
esac
EOS
printf '#!/usr/bin/env bash\necho "[]"\n' > "$ROOT/bin/t3"
# モックの df: 引数を記録し、$MOCK/df-out を出して $MOCK/df-rc で終わる
cat > "$ROOT/bin/df" <<'EOS'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MOCK/df-args"
cat "$MOCK/df-out"
exit "$(cat "$MOCK/df-rc")"
EOS
# 1 回目の sleep で見張りを止める（1 起動 = 1 巡回）
printf '#!/usr/bin/env bash\nkill -TERM "$PPID"\n' > "$ROOT/bin/sleep"
chmod +x "$ROOT/bin/"*

# df_out <終了コード> <出力>
df_out() { echo "$1" > "$MOCK/df-rc"; printf '%s\n' "$2" > "$MOCK/df-out"; }
avail() { df_out 0 "$(printf 'Avail\n%s' "$1")"; }  # 空き容量（バイト）
gib() { avail $(($1 * GIB)); }
reset() { rm -rf "$ROOT/state" "$ROOT/repo/.git/pelway"; }

# patrol <時刻> [環境変数の指定...] — 見張りを起動し直して 1 回だけ巡回し、出力を out.log に置く
patrol() {
  echo "$1" > "$MOCK/now"; shift
  env -u PELWAY_WATCH_DISK_LOW_GB HOME="$ROOT/home" PELWAY_WATCH_NOW="$MOCK/now" \
    XDG_STATE_HOME="$ROOT/state" PATH="$ROOT/bin:$PATH" T3_BIN="$ROOT/bin/t3" \
    PELWAY_BOARD_QUEUE_DIR="$ROOT/queue" PELWAY_BOARD_SNAPSHOT="" "$@" \
    bash "$ROOT/repo/scripts/conductor-watch.sh" >"$ROOT/out.log" 2>&1
}
disk_lines() { grep '^DISK' "$ROOT/out.log"; }
# 巡回が最後まで進んだことの印（state.json の patrol_at）
patrolled_at() { python3 -I -c 'import json,sys; print(int(json.load(open(sys.argv[1]))["patrol_at"]))' "$ROOT/state/pelway/conductor-watch/state.json"; }
at() { date -d "@$1" '+%Y-%m-%dT%H:%M:%S'; }

eq() { # eq <名前> <実際> <期待>
  if [[ "$2" == "$3" ]]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  got:  %s\n  want: %s\n' "$1" "$2" "$3"; failures+=("$1"); fi
}

# 試験 1: 下回る → 下回ったまま → 取得の失敗 → 上回る → 上回ったまま → もう一度下回る。
reset
gib 200; patrol "$T0"
eq "1: no line while there is enough space" "$(disk_lines)" ""
eq "1: df looks at the filesystem of the worktrees" "$(tail -n 1 "$MOCK/df-args" | grep -o '[^ ]*$')" "$ROOT/home/.t3/worktrees/Pelway"
gib 99; patrol $((T0 + 30))
eq "1: low line at the drop" "$(disk_lines)" "DISK low since=$(at $((T0 + 30))) avail_gb=99"
gib 80; patrol $((T0 + 60))
eq "1: no line while it stays low" "$(disk_lines)" ""

i=3
failed_fetch() { # failed_fetch <名前> — 用意した df の応答で、行が出ず巡回が続くこと
  patrol $((T0 + 30 * i))
  eq "1: no line when df fails ($1)" "$(disk_lines)" ""
  eq "1: the patrol completes when df fails ($1)" "$(patrolled_at)" "$((T0 + 30 * i))"
  i=$((i + 1))
}
df_out 1 "$(printf 'Avail\n%s' $((500 * GIB)))"; failed_fetch "exit code"
df_out 0 ""; failed_fetch "empty output"
df_out 0 "$(printf 'Avail\n-')"; failed_fetch "not a number"
gib 80; patrol $((T0 + 300))
eq "1: a failed fetch does not reset the low record" "$(disk_lines)" ""

gib 150; patrol $((T0 + 330))
eq "1: recovered line names the first low time" "$(disk_lines)" "DISK recovered since=$(at $((T0 + 30))) avail_gb=150"
patrol $((T0 + 360))
eq "1: no line while it stays recovered" "$(disk_lines)" ""
df_out 1 ""; patrol $((T0 + 390))
eq "1: no line when df fails while recovered" "$(disk_lines)" ""
gib 50; patrol $((T0 + 420))
eq "1: a second drop has a new since" "$(disk_lines)" "DISK low since=$(at $((T0 + 420))) avail_gb=50"

# 試験 2: しきい値ちょうどは逼迫に入る（runbook の「100GB 以下」）。1 バイトでも上なら入らず、
# avail_gb は df -h と同じく切り上げる。
reset
avail $((100 * GIB + 1)); patrol "$T0"
eq "2: just above the threshold is not low" "$(disk_lines)" ""
gib 100; patrol $((T0 + 30))
eq "2: exactly the threshold is low" "$(disk_lines)" "DISK low since=$(at $((T0 + 30))) avail_gb=100"
avail $((100 * GIB + 1)); patrol $((T0 + 60))
eq "2: just above the threshold recovers" "$(disk_lines)" "DISK recovered since=$(at $((T0 + 30))) avail_gb=101"

# 試験 3: しきい値を環境変数で差し替えられる。数値でなければ警告して既定値を使う。
reset
gib 40; patrol "$T0" PELWAY_WATCH_DISK_LOW_GB=30
eq "3: the threshold can be lowered" "$(disk_lines)" ""
patrol $((T0 + 30)) PELWAY_WATCH_DISK_LOW_GB=40
eq "3: the threshold can be raised" "$(disk_lines)" "DISK low since=$(at $((T0 + 30))) avail_gb=40"
reset
gib 99; patrol "$T0" PELWAY_WATCH_DISK_LOW_GB=abc
eq "3: a bad value falls back to the default" "$(disk_lines)" "DISK low since=$(at "$T0") avail_gb=99"
eq "3: a bad value is reported" "$(grep -c '^WATCHER bad-config PELWAY_WATCH_DISK_LOW_GB=abc default=100GB$' "$ROOT/out.log")" "1"
# 有限でない値も数値でない値と同じ扱い。逼迫の記録がある間に切り替わっても、回復の行を出さない
for v in nan inf -inf; do
  patrol $((T0 + 30)) PELWAY_WATCH_DISK_LOW_GB="$v"
  eq "3: $v does not recover a low disk" "$(disk_lines)" ""
  eq "3: $v is reported" "$(grep -c -- "^WATCHER bad-config PELWAY_WATCH_DISK_LOW_GB=$v default=100GB$" "$ROOT/out.log")" "1"
done
gib 150; patrol $((T0 + 60)) PELWAY_WATCH_DISK_LOW_GB=inf
eq "3: inf does not block the recovery" "$(disk_lines)" "DISK recovered since=$(at "$T0") avail_gb=150"

# 試験 4: しきい値の定数の横に、正本の場所のコメントがある（文言の存在の確認）。
eq "4: the constant names its source of truth" \
  "$(grep -B 3 '^DISK_LOW_GB = ' "$REPO/scripts/conductor-watch.sh" | grep '^#' | grep -c 'runbook の「9. 片付け」')" "1"

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
