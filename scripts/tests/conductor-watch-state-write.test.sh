#!/usr/bin/env bash
# scripts/conductor-watch.sh の state.json の保存（Issue #1681）のテスト。
# python3 のファイルサイズの上限（ulimit -f）で書き込みを途中で失敗させ、直前の巡回の状態が残ることを確かめる。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()

MOCK="$ROOT/mock"
export MOCK  # モックの df・python3 が応答ファイルを見つけるために子へ引き継ぐ
STATE_DIR="$ROOT/state/pelway/conductor-watch"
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
printf '#!/usr/bin/env bash\nprintf "Avail\\n%%s\\n" "$(cat "$MOCK/avail")"\n' > "$ROOT/bin/df"
# $MOCK/limit-kib があるときだけ、書けるファイルの大きさを制限して本物の python3 を動かす
# （見張り全体に掛けると、bash がヒアドキュメントを置く一時ファイルまで失敗する）
cat > "$ROOT/bin/python3" <<EOS
#!/usr/bin/env bash
if [[ -e "\$MOCK/limit-kib" ]]; then ulimit -f "\$(cat "\$MOCK/limit-kib")"; fi
exec "$(command -v python3)" "\$@"
EOS
# 1 回目の sleep で見張りを止める（1 起動 = 1 巡回）
printf '#!/usr/bin/env bash\nkill -TERM "$PPID"\n' > "$ROOT/bin/sleep"
chmod +x "$ROOT/bin/"*

# patrol <時刻> — 1 回だけ巡回し、出力を out.log に置く
patrol() {
  echo "$1" > "$MOCK/now"
  env -u PELWAY_WATCH_DISK_LOW_GB HOME="$ROOT/home" PELWAY_WATCH_NOW="$MOCK/now" \
    XDG_STATE_HOME="$ROOT/state" PATH="$ROOT/bin:$PATH" T3_BIN="$ROOT/bin/t3" \
    PELWAY_BOARD_QUEUE_DIR="$ROOT/queue" PELWAY_BOARD_SNAPSHOT="" \
    bash "$ROOT/repo/scripts/conductor-watch.sh" >"$ROOT/out.log" 2>&1
}
disk_lines() { grep '^DISK' "$ROOT/out.log"; }
patrolled_at() { python3 -I -c 'import json,sys; print(int(json.load(open(sys.argv[1]))["patrol_at"]))' "$STATE_DIR/state.json"; }
temp_files() { find "$STATE_DIR" -name '*state*tmp*'; }
at() { date -d "@$1" '+%Y-%m-%dT%H:%M:%S'; }

eq() { # eq <名前> <実際> <期待>
  if [[ "$2" == "$3" ]]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  got:  %s\n  want: %s\n' "$1" "$2" "$3"; failures+=("$1"); fi
}

# 試験 1: 書き込みの途中の失敗。前回の一覧を引き継ぐ項目（prs）で state.json を
# 上限（4 KiB）より大きくしておき、途中まで書いて失敗させる。
echo $((99 * GIB)) > "$MOCK/avail"
patrol "$T0"
eq "1: low line at the drop" "$(disk_lines)" "DISK low since=$(at "$T0") avail_gb=99"
python3 -I - "$STATE_DIR/state.json" <<'PY'
import json, sys
v = json.load(open(sys.argv[1])); v["prs"] = {str(n): "x" * 40 for n in range(1000)}
json.dump(v, open(sys.argv[1], "w"))
PY
cp "$STATE_DIR/state.json" "$ROOT/before.json"
echo 4 > "$MOCK/limit-kib"
patrol $((T0 + 30))
rm "$MOCK/limit-kib"
eq "1: the write failed partway" "$(grep -q "^OSError: .*File too large" "$ROOT/out.log" && echo yes)" "yes"
eq "1: the previous state is kept" "$(cmp "$ROOT/before.json" "$STATE_DIR/state.json" 2>&1)" ""
eq "1: no temporary file is left" "$(temp_files)" ""
patrol $((T0 + 60))
eq "1: the next patrol does not repeat the low line" "$(disk_lines)" ""
eq "1: the next patrol saves its state" "$(patrolled_at)" "$((T0 + 60))"

# 試験 2: 再起動などで残った書きかけの一時ファイルは、次の巡回の保存で無くなる。
printf '{"threads": {' > "$STATE_DIR/state.json.tmp"
patrol $((T0 + 90))
eq "2: a leftover temporary file does not block the save" "$(patrolled_at)" "$((T0 + 90))"
eq "2: a leftover temporary file is gone" "$(temp_files)" ""

# 試験 3: state.json を直接開いて書く箇所が残っていない（文言の存在の確認）。
eq "3: no direct write to state.json" "$(grep -cE 'open\(sp, *"w' "$REPO/scripts/conductor-watch.sh")" "0"

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
