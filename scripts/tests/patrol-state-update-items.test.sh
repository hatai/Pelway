#!/usr/bin/env bash
# scripts/patrol-state-update --items のテスト（Issue #1477）。
# 指揮役が持つ記録 patrol-items.json の書き込みが、patrol-state.json の持ち主と照合されること、
# 増え続ける鍵と subjects の写しを足せないこと、読めない記録を空として上書きしないことを確かめる。
# shellcheck disable=SC2016  # check に渡す式は、実行時に展開する
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
UPD="$REPO/scripts/patrol-state-update"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()
DIR="$ROOT/pelway"; STATE="$DIR/patrol-state.json"; ITEMS="$DIR/patrol-items.json"
mkdir -p "$DIR"

reset() {
  rm -rf "$DIR"; mkdir -p "$DIR"
  printf '%s' '{"conductor_thread_id":"mcp:cur","inbox_offset":40,"subjects":{"7":{"waiting_on":"review"}}}' > "$STATE"
  printf '%s' '{"items":{"7":{"main_pr":70,"waiting_on":"human","round6":"old"}},"_operational":{"patrol_1_2":{"a":1},"policy":"x"},"updated_at":"t0"}' > "$ITEMS"
  cp "$ITEMS" "$ROOT/items.orig"; cp "$STATE" "$ROOT/state.orig"
}
upd() { # upd <expected-rc> <patch> [args...]
  local want="$1" patch="$2" got; shift 2
  printf '%s' "$patch" | timeout 30 python3 -I "$UPD" --state "$STATE" --items "$@" >"$ROOT/out" 2>"$ROOT/err"
  got=$?; [[ "$got" == "$want" ]]
}
cur() { upd "$@" --writer-thread mcp:cur; }
# q <file> <python 式。d が中身>
q() { timeout 30 python3 -I -c 'import json,sys
d = json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2"; }
same_items() { cmp -s "$ITEMS" "$ROOT/items.orig"; }
same_state() { cmp -s "$STATE" "$ROOT/state.orig"; }
said() { grep -qF -- "$1" "$ROOT/err"; }
refused() { # refused <patch> <stderr に出る鍵> — 拒否され、記録は変わらず、試みが残る
  reset; cur 3 "$1" && same_items && said "$2" && q "$STATE" 'd["anomalies"][-1]["kind"] == "items-key-refused"'
}
check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}

# --- 適用 ---
reset
check "owner write is applied" cur 0 '{"items":{"7":{"main_pr":71},"8":{"main_pr":80}},"updated_at":"t1"}'
check "patch is merged into the existing record" q "$ITEMS" 'd["items"]["7"]["main_pr"] == 71 and d["items"]["7"]["round6"] == "old" and d["items"]["8"] == {"main_pr": 80} and d["updated_at"] == "t1"'
check "patrol-state.json is untouched by an applied items write" same_state
check "the record is private" eval '[[ "$(stat -c %a "$ITEMS")" == 600 ]]'

# --- 持ち主の照合 ---
reset
check "another thread is refused" upd 3 '{"items":{"7":{"main_pr":1}}}' --writer-thread mcp:old
check "refused write keeps the items" same_items
check "refused write is recorded for the current conductor" q "$STATE" 'd["anomalies"][-1]["kind"] == "conductor-mismatch" and d["anomalies"][-1]["writer"] == "mcp:old" and d["inbox_offset"] == 40'
for bad in '{"inbox_offset":1}' '{"conductor_thread_id":"mcp:cur","needs_conductor_claim":true}' 'broken'; do
  reset; printf '%s' "$bad" > "$STATE"; cp "$STATE" "$ROOT/state.orig"
  check "unverifiable owner is refused without touching either record: ${bad:0:24}" eval 'cur 3 "{\"items\":{}}" && same_items && same_state'
done
reset
check "a writer without a thread is an argument error" upd 2 '{"items":{}}' --writer conductor-watch
check "claim flag is an argument error" cur 2 '{"items":{}}' --claim-conductor

# --- 増え続ける鍵と subjects の写しを足せない ---
check "new top-level key is refused" refused '{"note":"x"}' 'note'
check "growing an existing extra top-level key is refused" refused '{"_operational":{"another":1}}' '_operational'
check "changing an existing extra top-level key is refused" refused '{"_operational":{"policy":"y"}}' '_operational'
check "numbered field in an item is refused" refused '{"items":{"7":{"round7":"x"}}}' 'items.7.round7'
check "non Issue number is refused" refused '{"items":{"pr70":{"main_pr":1}}}' 'items.pr70'
check "non object item is refused" refused '{"items":{"7":"done"}}' 'items.7'
check "items cannot be dropped" refused '{"items":null}' 'items'
for k in waiting_on waiting_since next_owner next_check_at; do
  check "$k belongs to subjects" refused "{\"items\":{\"7\":{\"$k\":\"x\"}}}" "items.7.$k"
done

# --- 既にある鍵は残せて、消せる ---
reset
check "existing keys can be removed" cur 0 '{"_operational":{"patrol_1_2":null},"items":{"7":{"waiting_on":null,"round6":null}}}'
check "only the named keys are gone" q "$ITEMS" 'd["_operational"] == {"policy": "x"} and d["items"]["7"] == {"main_pr": 70}'
check "an extra top-level key can be removed whole" cur 0 '{"_operational":null}'
check "it is gone" q "$ITEMS" 'set(d) == {"items", "updated_at"}'
reset
check "an Issue record can be removed" cur 0 '{"items":{"7":null}}'

# --- 無い・読めない・大きすぎる記録 ---
reset; rm "$ITEMS"
check "missing record is not created by an ordinary write" eval 'cur 1 "{\"items\":{}}" && [[ ! -e "$ITEMS" ]] && same_state'
check "rebuild creates a missing record" cur 0 '{"items":{"7":{"main_pr":70}}}' --rebuild-items
check "rebuilt record" q "$ITEMS" 'd == {"items": {"7": {"main_pr": 70}}}'
check "rebuild is refused while the record is readable" cur 2 '{"items":{}}' --rebuild-items
reset; printf 'broken' > "$ITEMS"; cp "$ITEMS" "$ROOT/items.orig"
check "unreadable record is kept by an ordinary write" eval 'cur 1 "{\"items\":{}}" && same_items'
check "rebuild replaces an unreadable record" cur 0 '{"items":{"9":{}}}' --rebuild-items
check "rebuild keeps a copy of the unreadable record" eval 'cmp -s "$DIR"/patrol-items.json.unreadable-* "$ROOT/items.orig"'
reset; printf 'secret' > "$ROOT/outside"; ln -sf "$ROOT/outside" "$ITEMS"
check "symlinked record is not followed" cur 1 '{"items":{}}'
check "rebuild replaces the symlink itself" eval 'cur 0 "{\"items\":{}}" --rebuild-items && [[ ! -L "$ITEMS" && "$(cat "$ROOT/outside")" == secret ]]'
reset
python3 -I -c 'print("{\"items\":{\"7\":{\"note\":\"" + "x" * (4 * 1024 * 1024) + "\"}}}", end="")' > "$ROOT/big"
big() { timeout 30 python3 -I "$UPD" --state "$STATE" --items --writer-thread mcp:cur < "$ROOT/big" 2>"$ROOT/err"; [[ $? == 4 ]]; }
check "result over the limit is not written" eval 'big && same_items && same_state'

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"; exit 1
fi
printf '\nall passed\n'
