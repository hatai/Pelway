#!/usr/bin/env bash
# scripts/script-test.sh（script-test タスクの収集と実行）のテスト。
# 一時ディレクトリの合成ツリーで、収集対象（scripts/tests・スキル同梱・demo-check の自己テスト）、
# 収集対象外の除外、実行と失敗の集計、置いただけでの新規テストの収集、--shard による分割を確かめる。
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/script-test.sh"
failures=()
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT

TREE="$ROOT/tree"
mkdir -p "$TREE/scripts/tests" "$TREE/scripts/demo-check" "$TREE/.agents/skills/foo"

# fake_test <ルートからの相対パス> <終了コード> <stdout へ出すマーカー>: 合成のテストを 1 つ足す。
fake_test() {
  local path="$TREE/$1" rc="$2" marker="$3"
  mkdir -p "$(dirname "$path")"
  printf '#!/usr/bin/env bash\necho %q\nexit %s\n' "$marker" "$rc" >"$path"
}

# run_case <name> <want-rc> <script args...>: 終了コードだけを確かめる。
run_case() {
  local name="$1" want_rc="$2"
  shift 2
  bash "$SCRIPT" "$@" >/dev/null 2>&1
  local rc=$?
  if [[ "$rc" != "$want_rc" ]]; then
    failures+=("$name: exit $rc, want $want_rc")
  fi
}

# 出力にマーカー（1 行）が含まれるか。
has_line() { grep -Fxq "$2" <<<"$1"; }

fake_test scripts/tests/aaa.test.sh 0 aaa-ok
fake_test scripts/tests/zzz.test.sh 0 zzz-ok
fake_test .agents/skills/foo/helper.test.sh 0 skill-ok
fake_test scripts/demo-check/selftest.sh 0 selftest-ok
# 収集対象外: .test.sh の付かないスクリプト、ヘルパー本体、スキル直下より深いテスト。
printf '#!/usr/bin/env bash\ntrue\n' >"$TREE/scripts/tests/helper.sh"
printf '#!/usr/bin/env bash\ntrue\n' >"$TREE/.agents/skills/foo/helper"
fake_test .agents/skills/foo/nested/inner.test.sh 0 nested-ok

# --list: 対象を過不足なく、バイト順（LC_ALL=C。'.'(0x2E) は 's'(0x73) より前）で 1 行 1 パスで出す。
expected_list=".agents/skills/foo/helper.test.sh
scripts/demo-check/selftest.sh
scripts/tests/aaa.test.sh
scripts/tests/zzz.test.sh"
out="$(bash "$SCRIPT" --list "$TREE" 2>/dev/null)"
if [[ "$out" != "$expected_list" ]]; then
  failures+=("list_exact: got '$(printf '%s' "$out" | tr '\n' '|')', want '$(printf '%s' "$expected_list" | tr '\n' '|')'")
fi

# 実行: 全テストが走り、全部通れば 0。
out="$(bash "$SCRIPT" "$TREE" 2>/dev/null)"; rc=$?
if [[ "$rc" != 0 ]]; then
  failures+=("run_all_pass: exit $rc, want 0")
fi
for marker in aaa-ok zzz-ok skill-ok selftest-ok; do
  has_line "$out" "$marker" || failures+=("run_all_pass: marker $marker missing")
done
has_line "$out" "nested-ok" && failures+=("run_all_pass: nested test must not run")
if ! grep -q 'script-test: 4 tests ok' <<<"$out"; then
  failures+=("run_all_pass: summary line missing")
fi

# 実行: 失敗があっても残りを走らせ、失敗を 1 つにまとめて報告して 1 で終わる。
fake_test scripts/tests/mmm.test.sh 1 ''
out="$(bash "$SCRIPT" "$TREE" 2>&1)"; rc=$?
if [[ "$rc" != 1 ]]; then
  failures+=("run_with_failure: exit $rc, want 1")
fi
for marker in aaa-ok skill-ok selftest-ok; do
  has_line "$out" "$marker" || failures+=("run_with_failure: marker $marker missing (残りのテストが走っていない)")
done
grep -Fxq 'FAIL scripts/tests/mmm.test.sh' <<<"$out" || failures+=("run_with_failure: 失敗テストのパスが報告に無い")
if ! grep -q 'script-test: 1/5 failed' <<<"$out"; then
  failures+=("run_with_failure: summary line missing")
fi

# テストを置くだけで収集に乗る（mise.toml の編集を要さないことの収集側の保証）。
fake_test scripts/tests/new.test.sh 0 new-ok
out="$(bash "$SCRIPT" --list "$TREE" 2>/dev/null)"
has_line "$out" "scripts/tests/new.test.sh" || failures+=("new_test_collected: scripts/tests/new.test.sh not listed")
out="$(bash "$SCRIPT" "$TREE" 2>/dev/null)"
has_line "$out" "new-ok" || failures+=("new_test_collected: new-ok marker missing")

# --shard <m>/<n>: --list と同じ順序で並べた一覧の 0 始点の行番号を n で割った余りが m - 1 のファイルだけを選ぶ
# （CI は 3 ジョブに分けて並列に走らせる。Issue #1160）。n = 1、2、3、5 のそれぞれで、全シャードの
# --list --shard の出力が選択規則どおりで、和が --list と等しく、シャード間で重ならないことを確かめる。
mapfile -t all_lines < <(bash "$SCRIPT" --list "$TREE" 2>/dev/null)
((${#all_lines[@]} > 1)) || failures+=("shard_list: --list が 2 行以上を返さない（前提の崩れ）")
for n in 1 2 3 5; do
  union="$ROOT/union-$n"
  : >"$union"
  for ((m = 1; m <= n; m++)); do
    expected=""
    for ((i = 0; i < ${#all_lines[@]}; i++)); do
      ((i % n == m - 1)) && expected+="${all_lines[i]}"$'\n'
    done
    out="$(bash "$SCRIPT" --list --shard "$m/$n" "$TREE" 2>/dev/null)"; rc=$?
    [[ "$rc" == 0 ]] || failures+=("shard_list: --shard $m/$n: exit $rc, want 0")
    [[ "$out" == "${expected%$'\n'}" ]] || failures+=("shard_list: --shard $m/$n: got '$(printf '%s' "$out" | tr '\n' '|')', want '$(printf '%s' "$expected" | tr '\n' '|')'")
    [[ -z "$out" ]] || printf '%s\n' "$out" >>"$union"
  done
  diff <(LC_ALL=C sort "$union") <(printf '%s\n' "${all_lines[@]}" | LC_ALL=C sort) >/dev/null || failures+=("shard_union: n=$n: シャードの和が --list と等しくないか、シャード間で重なっている")
done

# --shard 付きの実行は選ばれたファイルだけを走らせ、失敗の集計も選ばれたファイルだけで数える。
# この時点の並び（0 始点）: 0 .agents/skills/foo/helper.test.sh、1 scripts/demo-check/selftest.sh、
# 2 scripts/tests/aaa.test.sh、3 scripts/tests/mmm.test.sh（失敗する）、4 scripts/tests/new.test.sh、
# 5 scripts/tests/zzz.test.sh。
out="$(bash "$SCRIPT" --shard 1/2 "$TREE" 2>&1)"; rc=$?
[[ "$rc" == 0 ]] || failures+=("shard_run: --shard 1/2: exit $rc, want 0")
for marker in skill-ok aaa-ok new-ok; do
  has_line "$out" "$marker" || failures+=("shard_run: marker $marker missing")
done
for marker in selftest-ok zzz-ok; do
  has_line "$out" "$marker" && failures+=("shard_run: marker $marker must not run")
done
grep -q 'script-test: 3 tests ok' <<<"$out" || failures+=("shard_run: summary line missing")
out="$(bash "$SCRIPT" --shard 4/4 "$TREE" 2>&1)"; rc=$?
[[ "$rc" == 1 ]] || failures+=("shard_run_failure: --shard 4/4: exit $rc, want 1")
has_line "$out" "aaa-ok" && failures+=("shard_run_failure: 選ばれていないテストが走った")
grep -Fxq 'FAIL scripts/tests/mmm.test.sh' <<<"$out" || failures+=("shard_run_failure: 失敗テストのパスが報告に無い")
grep -q 'script-test: 1/1 failed' <<<"$out" || failures+=("shard_run_failure: summary line missing")
# 選ぶファイルが無いシャードは 0 件で成功する。
out="$(bash "$SCRIPT" --shard 7/7 "$TREE" 2>&1)"; rc=$?
[[ "$rc" == 0 ]] || failures+=("shard_run_empty: exit $rc, want 0")
grep -q 'script-test: 0 tests ok' <<<"$out" || failures+=("shard_run_empty: summary line missing")

# --shard の引数が形式違い・範囲外のときは、テストを 1 つも実行せず 2 で終わる。
shard_bad() {
  local name="$1" out rc
  shift
  out="$(bash "$SCRIPT" "$@" "$TREE" 2>&1)"; rc=$?
  [[ "$rc" == 2 ]] || failures+=("shard_bad_$name: exit $rc, want 2")
  grep -qE '(aaa|zzz|skill|selftest|new)-ok' <<<"$out" && failures+=("shard_bad_$name: テストが実行された")
}
shard_bad no_value --shard
shard_bad no_slash --shard 1
shard_bad m_zero --shard 0/3
shard_bad m_gt_n --shard 4/3
shard_bad n_zero --shard 1/0
shard_bad non_numeric --shard a/b
shard_bad negative --shard -1/3
shard_bad list_no_slash --list --shard 3
shard_bad list_m_gt_n --list --shard 2/1

# テストが 1 つも無いルートは収集不能として 2。
EMPTY="$ROOT/empty"
mkdir -p "$EMPTY"
run_case no_tests_found 2 --list "$EMPTY"

# check_help <name> <arg>: 使い方（usage: で始まる行）を標準出力に出し、終了コード 0 で終わる。
check_help() {
  local name="$1" arg="$2"
  local out rc
  out="$(bash "$SCRIPT" "$arg" 2>/dev/null)"
  rc=$?
  if [[ "$rc" != 0 ]]; then
    failures+=("$name: exit $rc, want 0")
    return
  fi
  if ! grep -q '^usage:' <<<"$out"; then
    failures+=("$name: stdout does not contain a 'usage:' line")
  fi
}

check_help help_long --help
check_help help_short -h

# --jobs / -j / PELWAY_SCRIPT_TEST_JOBS: 並列実行（成功・失敗集計）。
for flag in '--jobs 2' '-j 2' 'env'; do
  if [[ "$flag" == env ]]; then
    out="$(PELWAY_SCRIPT_TEST_JOBS=2 bash "$SCRIPT" "$TREE" 2>&1)"; rc=$?
  else
    # shellcheck disable=SC2086
    out="$(bash "$SCRIPT" $flag "$TREE" 2>&1)"; rc=$?
  fi
  [[ "$rc" == 1 ]] || failures+=("jobs_${flag// /_}_failure: exit $rc, want 1")
  for marker in aaa-ok zzz-ok skill-ok selftest-ok new-ok; do
    has_line "$out" "$marker" || failures+=("jobs_${flag// /_}_failure: marker $marker missing")
  done
  grep -q 'script-test: 1/6 failed' <<<"$out" || failures+=("jobs_${flag// /_}_failure: summary missing")
  # 並列ではログの時刻から所要時間を読めないので、遅いテストの一覧を出す（最大 5 件）。
  [[ "$(grep -A5 -F 'script-test: slowest' <<<"$out" | grep -cE '^  [0-9]+s [^ ]+\.sh$')" == 5 ]] || failures+=("jobs_${flag// /_}_failure: slowest list missing")
done

# --only と --only-from（ファイル・stdin）: --list と実行の両方で指定分だけを扱う。
out="$(bash "$SCRIPT" --list --only scripts/tests/zzz.test.sh --only scripts/tests/aaa.test.sh "$TREE" 2>/dev/null)"; rc=$?
[[ "$rc" == 0 && "$out" == $'scripts/tests/aaa.test.sh\nscripts/tests/zzz.test.sh' ]] || failures+=("only_list: rc=$rc out=$out")
printf 'scripts/tests/aaa.test.sh\n\nscripts/tests/new.test.sh\n' >"$ROOT/only.txt"
out="$(bash "$SCRIPT" --jobs 2 --only-from "$ROOT/only.txt" "$TREE" 2>&1)"; rc=$?
[[ "$rc" == 0 ]] || failures+=("only_from_file: exit $rc out=$out")
has_line "$out" "aaa-ok" && has_line "$out" "new-ok" && ! has_line "$out" "zzz-ok" || failures+=("only_from_file: wrong tests ran")
grep -q 'script-test: 2 tests ok' <<<"$out" || failures+=("only_from_file: summary missing")
out="$(printf 'scripts/tests/aaa.test.sh\n' | bash "$SCRIPT" --only-from - "$TREE" 2>&1)"; rc=$?
[[ "$rc" == 0 ]] && has_line "$out" "aaa-ok" && grep -q 'script-test: 1 tests ok' <<<"$out" || failures+=("only_from_stdin: rc=$rc out=$out")

# 不正な --jobs / PELWAY_SCRIPT_TEST_JOBS / 収集対象外の --only は 2 で終わり、テストを実行しない。
for bad in '--jobs 0' '--jobs abc' '--only scripts/tests/missing.test.sh'; do
  # shellcheck disable=SC2086
  out="$(bash "$SCRIPT" $bad "$TREE" 2>&1)"; rc=$?
  [[ "$rc" == 2 ]] || failures+=("bad_${bad// /_}: exit $rc, want 2")
  grep -qE '(aaa|zzz|skill|selftest|new)-ok' <<<"$out" && failures+=("bad_${bad// /_}: test ran")
done
out="$(PELWAY_SCRIPT_TEST_JOBS=0 bash "$SCRIPT" "$TREE" 2>&1)"; rc=$?
[[ "$rc" == 2 ]] || failures+=("bad_env_jobs: exit $rc, want 2")
grep -qE '(aaa|zzz|skill|selftest|new)-ok' <<<"$out" && failures+=("bad_env_jobs: test ran")

# root で呼ばれたら、テストは直列でも並列でも uid 1000 に見える名前空間の中で走る。名前空間を作れなければ
# 警告を出して root のまま走る。CI は root ではないため、名前空間の中の root から呼ぶ。
if unshare --user --map-root-user unshare --user --map-user=1000 --map-group=1000 true 2>/dev/null; then
  UID_TREE="$ROOT/uid-tree"
  mkdir -p "$UID_TREE/scripts/tests" "$UID_TREE/scripts/demo-check" "$ROOT/no-unshare"
  for t in scripts/tests/a.test.sh scripts/tests/b.test.sh scripts/demo-check/selftest.sh; do
    printf '#!/usr/bin/env bash\necho "uid=$(id -u)"\n' >"$UID_TREE/$t"
  done
  for n in 1 2; do
    out="$(unshare --user --map-root-user bash "$SCRIPT" --jobs "$n" "$UID_TREE" 2>&1)" || failures+=("root_jobs_$n: failed: $out")
    [[ "$(grep -c '^uid=1000$' <<<"$out")" == 3 ]] || failures+=("root_jobs_$n: tests did not run as uid 1000: $out")
  done
  printf '#!/bin/sh\nexit 1\n' >"$ROOT/no-unshare/unshare"
  chmod +x "$ROOT/no-unshare/unshare"
  out="$(unshare --user --map-root-user env PATH="$ROOT/no-unshare:$PATH" bash "$SCRIPT" "$UID_TREE" 2>&1)" || failures+=("root_fallback: failed: $out")
  [[ "$(grep -c '^uid=0$' <<<"$out")" == 3 && "$out" == *"root のまま実行します"* ]] || failures+=("root_fallback: $out")
else
  echo "skip root cases: nested user namespaces unavailable"
fi

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
