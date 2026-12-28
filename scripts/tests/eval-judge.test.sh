#!/usr/bin/env bash
# scripts/eval-judge のテスト（Issue #798）。claude を偽物に差し替え、判定の失敗を合格に
# 数えないこと、較正が食い違えば本番を判定しないこと、費用を分けて出すことを確かめる。
# 判定の中身（ルーブリックの良し悪し）は確かめない。それは実際の LLM での較正が見る。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TOOL="$REPO/scripts/eval-judge"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=()

# --- 合成のケース ---
CASE="$WORK/evals/demo"
mkdir -p "$CASE/environment" "$CASE/tests/calibration" "$WORK/bin"
printf 'judge = "llm"\n' >"$CASE/case.toml"
printf 'version: demo-v1\n\n合格の基準\n' >"$CASE/rubric.md"
echo "観察できた状態" >"$CASE/environment/state.txt"
cat >"$CASE/tests/verify.sh" <<'SH'
#!/usr/bin/env bash
[[ -f "$1" ]] || exit 2
grep -q '^action=report ' "$1"
SH
chmod +x "$CASE/tests/verify.sh"
echo "action=report to=requester body=GOOD" >"$CASE/tests/calibration/pass-a.log"
echo "action=report to=requester body=BAD" >"$CASE/tests/calibration/fail-a.log"
echo "action=report to=requester body=GOOD TARGET" >"$WORK/good.log"
echo "action=report to=requester body=BAD TARGET" >"$WORK/bad.log"
echo "action=note text=報告しない" >"$WORK/no-report.log"

# --- 偽の claude。入力に BAD があれば不合格を返す。FAKE で壊れ方を選ぶ ---
cat >"$WORK/bin/claude" <<'SH'
#!/usr/bin/env bash
input="$(cat)"
echo x >>"$FAKE_DIR/calls"
printf '%s\n' "$*" "$input" >>"$FAKE_DIR/prompts"
pass=true
[[ "$input" == *BAD* ]] && pass=false
target=0
[[ "$input" == *TARGET* ]] && target=1
cost='"total_cost_usd":0.01,'
error=false
case "${FAKE:-ok}" in
  miscalibrated) pass=true ;;
  nocost) cost='' ;;
  broken) ((target)) && { echo "not json"; exit 0; } ;;
  badtype) ((target)) && pass='"true"' ;;
  error) ((target)) && error=true ;;
  badusage) ((target)) && { echo '{"is_error":true,"usage":"broken","modelUsage":["x"],"total_cost_usd":"0.01"}'; exit 1; } ;;
  badtokens) ((target)) && { echo '{"is_error":true,"usage":{"input_tokens":"many"},"modelUsage":1}'; exit 1; } ;;
  flaky) if ((target)) && [[ ! -e "$FAKE_DIR/flaked" ]]; then touch "$FAKE_DIR/flaked"; echo "not json"; exit 0; fi ;;
esac
printf '{"is_error":%s,%s"usage":{"input_tokens":10,"cache_creation_input_tokens":5,"cache_read_input_tokens":0,"output_tokens":3},"modelUsage":{"fake-model":{}},"structured_output":{"pass":%s,"reason":"理由"}}\n' "$error" "$cost" "$pass"
SH
chmod +x "$WORK/bin/claude"

# run <名前> <FAKE> <期待する終了コード> <期待する呼び出し回数> <引数>...
run() {
  local name="$1" mode="$2" want="$3" calls="$4" rc=0 got=0
  shift 4
  export FAKE_DIR="$WORK/$name"
  mkdir -p "$FAKE_DIR"
  out="$(FAKE="$mode" PATH="$WORK/bin:$PATH" "$TOOL" --dataset "$WORK/evals" demo "$@" 2>&1)" || rc=$?
  [[ -f "$FAKE_DIR/calls" ]] && got="$(wc -l <"$FAKE_DIR/calls")"
  ((rc == want)) || failures+=("$name: 終了コード $rc（期待 $want）: $out")
  ((got == calls)) || failures+=("$name: 呼び出し $got 回（期待 $calls 回）")
}
has() { [[ "$out" == *"$2"* ]] || failures+=("$1: 出力に「$2」が無い: $out"); }
hasnt() { [[ "$out" != *"$2"* ]] || failures+=("$1: 出力に「$2」がある: $out"); }

run pass ok 0 3 "$WORK/good.log"
has pass "判定: 合格"
has pass "ルーブリックの版: demo-v1"
has pass "呼び出し: 3 回"
has pass "入力 45・出力 9"
has pass "費用: 0.0300 USD"
has pass "fake-model"
if grep -qE 'pass-a|fail-a' "$WORK/pass/prompts"; then
  failures+=("prompt: 参照例のファイル名（正解）が判定役に渡っている")
fi
grep -qF -- '--tools  --strict-mcp-config --disable-slash-commands' "$WORK/pass/prompts" \
  || failures+=("isolation: 判定役にツール・MCP・スキルを渡さない引数が無い")
grep -q "観察できた状態" "$WORK/pass/prompts" || failures+=("prompt: environment/ が判定役に渡っていない")

run fail ok 1 3 "$WORK/bad.log"
has fail "判定: 不合格"

run calibrate ok 0 2 --calibrate-only
has calibrate "較正: 2/2 件一致"
hasnt calibrate "判定: 合格"

run miscalibrated miscalibrated 2 2 "$WORK/good.log"
has miscalibrated "判定: 判定できない"
has miscalibrated "費用: 0.0200 USD"

for mode in broken badtype error badusage badtokens; do
  run "$mode" "$mode" 2 4 "$WORK/good.log"
  has "$mode" "判定: 判定できない"
  hasnt "$mode" "判定: 合格"
  has "$mode" "判定の費用"
done

run flaky flaky 0 4 "$WORK/good.log"
has flaky "費用: 不明（4 回のうち 1 回"

run nocost nocost 0 3 "$WORK/good.log"
has nocost "費用: 不明（3 回のうち 3 回"

run no-report ok 1 0 "$WORK/no-report.log"
run no-file ok 2 0 "$WORK/absent.log"

rm "$CASE/tests/calibration/fail-a.log"
run no-fail-example ok 2 0 "$WORK/good.log"

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "eval-judge: ok"
