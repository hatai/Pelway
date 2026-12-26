#!/usr/bin/env bash
# scripts/conductor-watch.sh のボード読み取りスナップショット（Issue #814）のテスト。
# モック gh がボードの GraphQL の応答を返し、見張りが人間名義の gh でボードを読んで
# スナップショット JSON を書き出すこと、取得に失敗した巡回では前の書き出しが
# 残ること（消えない・空にならない）、間隔の管理はプロセス内の記憶だけで行い
# 前の書き出しの内容では取り直しを止めないこと（置き場の取り違えへの多層防御）、
# 複数ページをつなぐこと、件数の足りない応答と容量の上限を超える書き出しは公開しないことを確かめる。
# 本物のボードには触れない。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
WPID=""
trap '[[ -n "${WPID:-}" ]] && kill "$WPID" 2>/dev/null; rm -rf "$ROOT"' EXIT
failures=()

MOCK="$ROOT/mock"
QUEUE="$ROOT/queue"
SNAP="$ROOT/snapshot.json"
mkdir -p "$ROOT/repo/scripts" "$ROOT/bin" "$MOCK" "$ROOT/state" "$QUEUE"

cp "$REPO/scripts/conductor-watch.sh" "$ROOT/repo/scripts/"
cp "$REPO/scripts/patrol-state-update" "$ROOT/repo/scripts/"
cat > "$ROOT/bin/t3" <<'MOCK2'
#!/usr/bin/env bash
[[ "$1 $2" == "thread list" ]] && { echo '[]'; exit 0; }
exit 9
MOCK2
chmod +x "$ROOT/bin/t3"

# python3 が mise の shim だと、モック経由の再入を shim の fallback 再帰判定が止める。
# conductor-watch-ensure.test.sh と同じく、mise が選択した実体か OS 同梱の python3 を選ぶ。
real_python3() {
  local p real
  p="$(type -P python3 2>/dev/null)" || return 1
  real="$(readlink -f "$p" 2>/dev/null)" || return 1
  case "${real##*/}" in
    mise | mise.exe)
      if command -v mise >/dev/null 2>&1; then
        p="$(mise which python3 2>/dev/null)" && { readlink -f "$p" 2>/dev/null; return 0; }
      fi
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
REALPY="$(real_python3)" || { echo "conductor-watch-board-snapshot.test: python3 の実体を解決できません" >&2; exit 1; }
cat > "$ROOT/bin/python3" <<MOCKP
#!/usr/bin/env bash
# UTF8HACK=1 のとき -X utf8=0 を差し込み、UTF-8 モードを強制できない
# ホスト（非 UTF-8 ロケール）を模す
if [[ -n "\${UTF8HACK:-}" ]]; then exec "$REALPY" -X utf8=0 "\$@"; fi
exec "$REALPY" "\$@"
MOCKP
chmod +x "$ROOT/bin/python3"

cat > "$ROOT/bin/sleep" <<'MOCK3'
#!/usr/bin/env bash
n=$(( $(cat "$MOCK/sleeps" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$MOCK/sleeps"
if [[ -n "${SLEEP_MAX:-}" ]] && (( n >= SLEEP_MAX )); then
  kill -TERM "$PPID"; exit 0
fi
exec /bin/sleep 0.03
MOCK3
chmod +x "$ROOT/bin/sleep"

cat > "$ROOT/bin/gh" <<'MOCK4'
#!/usr/bin/env bash
# モック gh: ボードの読み取り（projectV2 の問い合わせ）を board-read として記録し、固定応答を返す。
# MOCK_READ_FAIL があるとき読み取りは失敗する。MOCK_BOARD は返す応答の名前（既定 pages）。
# 巡回の一覧の取得は常に空で、記録しない（この試験が見る呼び出しとは無関係）。
if [[ "$1 $2" == "issue list" || "$1 $2" == "pr list" ]]; then echo '[]'; exit 0; fi
if [[ "$1 $2" == "api graphql" && "$*" == *projectV2* ]]; then
  echo "board-read $*" | tr '\n' ' ' >> "$MOCK/gh-calls.log"; echo >> "$MOCK/gh-calls.log"
  if [[ -n "${MOCK_READ_FAIL:-}" ]]; then echo "boom" >&2; exit 1; fi
  cat "$MOCK/${MOCK_BOARD:-pages}.json"; exit 0
fi
[[ "$1" == "api" ]] && exit 9
echo "unexpected gh call: $*" | tee -a "$MOCK/gh-calls.log" >&2
exit 9
MOCK4
chmod +x "$ROOT/bin/gh"

# gh api graphql --paginate --slurp の応答（ページの配列）を作る
"$REALPY" -I - "$MOCK" <<'MOCK5'
import json, sys
def card(id, number=None, type="Issue", status="Todo", labels=(), assignees=(), **extra):
    c = {"__typename": type, "repository": {"nameWithOwner": "hatai/Pelway"},
         "labels": {"nodes": [{"name": n} for n in labels]},
         "assignees": {"nodes": [{"login": n} for n in assignees]}, **extra}
    if number is not None:
        c["number"] = number
    return {"id": id, "fieldValueByName": {"name": status} if status else None, "content": c}
def write(name, total, *pages):
    out = [{"data": {"user": {"projectV2": {"items": {"totalCount": total, "nodes": p,
            "pageInfo": {"hasNextPage": p is not pages[-1], "endCursor": "c"}}}}}} for p in pages]
    with open(f"{sys.argv[1]}/{name}.json", "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False)
a = card("PVTI_a", 810, labels=["ready-for-agent"], title="CANARY814_SECRET_TITLE", body="CANARY814_SECRET_BODY")
b = card("PVTI_b", 811, labels=["ready-for-agent", "P0"], assignees=["hatai"])
c = card("PVTI_c", 812, type="PullRequest", status="In review")
draft = {"id": "PVTI_d", "fieldValueByName": None, "content": {"__typename": "DraftIssue", "assignees": {"nodes": []}}}
write("pages", 3, [a, b], [c])
write("truncated", 5, [a, b, c])
write("draft", 2, [a, draft])
write("nonascii", 1, [card("PVTI_a", 810, labels=["準備完了"])])
write("bad-item", 1, [card("PVTI_x")])
MOCK5

start_watch() {
  local interval="${INTERVAL:-0}" mock_fail="${RFAIL:-}"
  echo 0 > "$MOCK/sleeps"
  local snapvar=(PELWAY_BOARD_SNAPSHOT="$SNAP")
  # 指定しない起動では呼び出し元からの引き継ぎも外す（env -u は先頭に置く）
  local unsetvar=()
  [[ -n "${NOSNAPVAR:-}" ]] && snapvar=() && unsetvar=(-u PELWAY_BOARD_SNAPSHOT)
  local locenv=()
  [[ -n "${LOCALE_ASCII:-}" ]] && locenv=(LC_ALL=C PYTHONUTF8=0)
  env "${unsetvar[@]}" "${locenv[@]}" \
  MOCK="$MOCK" SLEEP_MAX="$1" MOCK_READ_FAIL="$mock_fail" MOCK_BOARD="${BOARD:-}" UTF8HACK="${UTF8HACK:-}" \
  PELWAY_BOARD_QUEUE_DIR="$QUEUE" XDG_STATE_HOME="$ROOT/state" PATH="$ROOT/bin:$PATH" \
  PELWAY_PATROL_STATE="$ROOT/state/pelway/patrol-state.json" \
  "${snapvar[@]}" PELWAY_BOARD_SNAPSHOT_INTERVAL="$interval" \
  PELWAY_BOARD_SNAPSHOT_MAX_BYTES="${MAXBYTES:-}" \
    bash "$ROOT/repo/scripts/conductor-watch.sh" >>"$ROOT/out.log" 2>&1 &
  WPID=$!
  wait "$WPID" 2>/dev/null; WPID=""
}

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}

has() { grep -qF "$2" "$1"; }
nhas() { ! grep -qF "$2" "$1"; }

jqv() { python3 -c 'import json,sys; print(eval(sys.argv[1], {"d": json.load(open(sys.argv[2]))}))' "$1" "$2" 2>/dev/null; }

# 1. 巡回でボードの全ページが読まれ、スナップショットが書き出される
: > "$MOCK/gh-calls.log"
INTERVAL=0 start_watch 2
check "snapshot file written" test -f "$SNAP"
check "snapshot is regular file" test -f "$SNAP" -a ! -L "$SNAP"
check "snapshot version is 1" test "$(jqv 'd["version"]' "$SNAP")" = "1"
check "snapshot has fetched_at" test "$(jqv 'isinstance(d["fetched_at"], (int, float))' "$SNAP")" = "True"
check "snapshot order preserved (810,811,812)" test "$(jqv '[i["number"] for i in d["items"]]' "$SNAP")" = "[810, 811, 812]"
check "snapshot status readable" test "$(jqv 'd["items"][0]["status"]' "$SNAP")" = "Todo"
check "snapshot labels readable" test "$(jqv 'd["items"][1]["labels"]' "$SNAP")" = "['ready-for-agent', 'P0']"
check "snapshot assignees readable" test "$(jqv 'd["items"][1]["assignees"]' "$SNAP")" = "['hatai']"
check "snapshot type readable" test "$(jqv 'd["items"][2]["type"]' "$SNAP")" = "PullRequest"
check "snapshot has no body/title" test "$(jqv '"title" not in d["items"][0] and "body" not in d["items"][0]' "$SNAP")" = "True"
check "snapshot does not leak canary" bash -c '! grep -q CANARY814_SECRET "$1"' _ "$SNAP"
check "watch log does not leak canary" bash -c '! grep -q CANARY814_SECRET "$1"' _ "$ROOT/out.log"

# 2. reader（scripts/board-snapshot-read）がその書き出しを正常と読める
PELWAY_BOARD_SNAPSHOT="$SNAP" python3 "$REPO/scripts/board-snapshot-read" > "$ROOT/read.json"
check "reader accepts written snapshot" test "$(jqv 'd["ok"]' "$ROOT/read.json")" = "True"

# 3. ボードの読み取りが失敗する巡回では前の書き出しが残る（消えない・空にならない）
before="$(cat "$SNAP")"
INTERVAL=0 RFAIL=1 start_watch 2
check "failed cycle keeps old snapshot" test "$(cat "$SNAP")" = "$before"
check "failed cycle logged" has "$ROOT/out.log" "BOARD snapshot"

# 4. 間隔の制御: 同じ見張りのプロセスの中では、間隔（INTERVAL 秒）より前に
#    取ったばかりなら取り直さない（1 回の起動で読み取りは 1 回だけ）
: > "$MOCK/gh-calls.log"
INTERVAL=86400 start_watch 4
n_calls=$(grep -c "^board-read" "$MOCK/gh-calls.log" || true)
check "within interval only one fetch per process" test "$n_calls" -eq 1

# 4b. 既定の間隔は、reader が古いとみなす既定の上限より短い。1 回の取得が失敗しても
#     上限を超えないよう、間隔の 2 倍が上限に収まることを確かめる
interval="$(sed -n 's/.*PELWAY_BOARD_SNAPSHOT_INTERVAL:-\([0-9]*\)}.*/\1/p' "$REPO/scripts/conductor-watch.sh")"
max_age="$(sed -n 's/.*"PELWAY_BOARD_SNAPSHOT_MAX_AGE", \([0-9]*\)).*/\1/p' "$REPO/scripts/board-snapshot-read")"
fresh_enough() { [[ "$interval" =~ ^[0-9]+$ && "$max_age" =~ ^[0-9]+$ ]] && ((interval * 2 <= max_age)); }
check "default interval ($interval) keeps the snapshot under the stale limit ($max_age)" fresh_enough

# 5. 偽の新しい書き出し（置き場を取り違えた構成で置かれうる）があっても取り直す。
#    鮮度の判定に前の書き出しの内容を使わない（使うと、偽の fetched_at で
#    取り直しが止まり、偽のカードが本物に戻らない）
now_epoch=$(date +%s)
python3 -c 'import json,sys; json.dump({"version": 1, "fetched_at": float(sys.argv[2]), "items": [{"id": "FAKE", "type": "Issue", "number": 999, "status": "Todo", "labels": ["ready-for-agent"], "assignees": []}]}, open(sys.argv[1], "w"))' "$SNAP" "$now_epoch"
: > "$MOCK/gh-calls.log"
INTERVAL=86400 start_watch 1
check "forged fresh snapshot does not suppress refetch" has "$MOCK/gh-calls.log" "board-read"
check "forged snapshot replaced with real data" test "$(jqv '[i["number"] for i in d["items"]]' "$SNAP")" = "[810, 811, 812]"

# 6. 書き出し先に FIFO が置かれていても見張りは止まらず、通常ファイルに置き換わる
#    （置き場の取り違えや事故で名前付きパイプがあっても、巡回がそこで待ち続けない）
rm -f "$SNAP"
mkfifo "$SNAP"
INTERVAL=0 start_watch 2
check "fifo does not stop watch" test -f "$SNAP" -a ! -p "$SNAP"
check "fifo replaced with valid snapshot" test "$(jqv 'd["version"]' "$SNAP")" = "1"

# 7. 件数が totalCount に足りない応答は公開せず、前の書き出しが残る
before="$(cat "$SNAP")"
: > "$ROOT/out.log"
BOARD=truncated INTERVAL=0 start_watch 2
check "truncated snapshot not published" test "$(cat "$SNAP")" = "$before"
check "truncation logged" has "$ROOT/out.log" "snapshot-failed reason=truncated"

# 7b. 下書きのカード（番号も Status も無い）は、Status を null にして公開する
BOARD=draft INTERVAL=0 start_watch 2
check "draft card published without status" test "$(jqv '[(i["type"], i["status"]) for i in d["items"]]' "$SNAP")" = "[('Issue', 'Todo'), ('DraftIssue', None)]"

# 8. 形の違うカード（番号の無い Issue）を含む応答は公開せず、前の書き出しが残る
before="$(cat "$SNAP")"
: > "$ROOT/out.log"
BOARD=bad-item INTERVAL=0 start_watch 2
check "bad item not published" test "$(cat "$SNAP")" = "$before"
check "bad item logged" has "$ROOT/out.log" "snapshot-failed reason=bad-item"

# 9. 書き出しが上限（reader と同じ 4 MiB。試験では PELWAY_BOARD_SNAPSHOT_MAX_BYTES で
#    小さくする）を超えるときは公開せず、前の書き出しを残して理由を記録する。
#    上限を超えた書き出しで前回分を置き換えると、reader はそれを必ず broken と
#    読むため、有効な前回分が失われる（容量の契約は writer と reader で同じ）
before="$(cat "$SNAP")"
: > "$ROOT/out.log"
INTERVAL=0 MAXBYTES=10 start_watch 2
check "oversized snapshot not published" test "$(cat "$SNAP")" = "$before"
check "oversized logged with reason too-large" has "$ROOT/out.log" "snapshot-failed reason=too-large"
# 上限を戻せば次の巡回で公開できる（止まり続けない）
INTERVAL=0 start_watch 2
check "publish resumes after limit restored" test "$(jqv '[i["number"] for i in d["items"]]' "$SNAP")" = "[810, 811, 812]"

# 10. 既定の置き場は見張りの状態ディレクトリ（$XDG_STATE_HOME/pelway/conductor-watch/）。
#     PELWAY_BOARD_SNAPSHOT を指定しない起動で状態ディレクトリに書き出す
rm -f "$SNAP"
STATESNAP="$ROOT/state/pelway/conductor-watch/board-snapshot.json"
rm -f "$STATESNAP"
NOSNAPVAR=1 INTERVAL=0 start_watch 2
check "default path writes to state dir" test -f "$STATESNAP"
check "default path snapshot readable" test "$(jqv '[i["number"] for i in d["items"]]' "$STATESNAP")" = "[810, 811, 812]"

# 11. 非 ASCII の内容を UTF-8 でない環境でも正しく書き出す。
#     UTF8HACK で UTF-8 モードを強制できないホスト（非 UTF-8 ロケール）を模す。
#     容量は UTF-8 のバイト数で測るため、gh の出力の読み取りも書き出しも
#     UTF-8 と決めて行う。ロケールの既定の文字コードに任せると、検査を通った後に
#     読めないバイト列で前回分を置き換える・公開が止まる
rm -f "$SNAP"
BOARD=nonascii UTF8HACK=1 LOCALE_ASCII=1 INTERVAL=0 start_watch 2
check "non-ascii under C locale published" test -f "$SNAP"
check "non-ascii label round-trips" test "$(jqv 'd["items"][0]["labels"]' "$SNAP")" = "['準備完了']"
check "non-ascii write has no traceback" nhas "$ROOT/out.log" "Traceback"

printf '\n'
if ((${#failures[@]})); then
  printf 'failed: %s\n' "${failures[@]}" >&2
  exit 1
fi
printf 'all tests passed\n'
