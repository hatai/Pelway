#!/usr/bin/env bash
# verify.yml と security-scan.yml のトリガー構成の検査（Issue #1035）。yq でジョブごと・キーごとに照合する
# （ファイル全体の grep では、条件が別のジョブに付け替えられても件数が同じで通ってしまうため）。
# verify.yml の lint / test と nightly.yml の test のビルドキャッシュ（jdx/mr-boxington-action）の配線も検査する
# （Issue #1155）。次の構成がそろわないと、ドラフト中の無駄な実行・main の検査欠け・PR での coverage 実行が残る:
#   1. pull_request の types に ready_for_review を含む 4 種
#   2. 検査ジョブがドラフトの PR では起動しない（ジョブごとの if）
#   3. concurrency が PR では ref・push では sha でグループ化される
#   4. coverage が main での push と手動実行だけに絞られている
#   5. script-test が 3 ジョブに分かれ（Issue #1160）、集約ジョブが 6 ジョブと pr-size の結果を伝える
#   6. jdx/mr-boxington-action は verify.yml の lint / test と nightly.yml の test にだけ置かれ、保存を PR に
#      広げる save-on-* が無く、Action のステップは trust の直後・fetch の直前にあること
# 1〜4 がそろわないと上記の状態が残り、5 がそろわないと script-test の失敗が必須チェックに伝わらないか
# script-test が 2 回走る。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VERIFY="$ROOT/.github/workflows/verify.yml"
SECSCAN="$ROOT/.github/workflows/security-scan.yml"
NIGHTLY="$ROOT/.github/workflows/nightly.yml"
failures=()
# shellcheck source=scripts/tests/actions-lock.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/actions-lock.sh"

# Action の版の正本は actions.lock。テストへ版を写さず、workflow ごとの lock エントリから導出する。
DYNAMIC_CI_ACTION="$(locked_action "$ROOT" .github/workflows/verify.yml trunk-io/dynamic-ci)"
MBX_ACTION="$(locked_action "$ROOT" .github/workflows/verify.yml jdx/mr-boxington-action)"
NIGHTLY_MBX_ACTION="$(locked_action "$ROOT" .github/workflows/nightly.yml jdx/mr-boxington-action)"
CHECKOUT_ACTION="$(locked_action "$ROOT" .github/workflows/verify.yml actions/checkout)"
MISE_ACTION="$(locked_action "$ROOT" .github/workflows/verify.yml jdx/mise-action)"
for spec in dynamic-ci:"$DYNAMIC_CI_ACTION" mbx:"$MBX_ACTION" nightly-mbx:"$NIGHTLY_MBX_ACTION" checkout:"$CHECKOUT_ACTION" mise:"$MISE_ACTION"; do
  [[ "${spec#*:}" =~ ^[^@[:space:]]+@[^[:space:]]+$ ]] || failures+=("actions.lock から ${spec%%:*} の uses を導出できない: ${spec#*:}")
done

want() {
  # want <name> <file> <yq-expression> <expected>
  local got
  got="$(yq -r "$3" "$2")"
  [[ "$got" == "$4" ]] || failures+=("$1: got $(printf '%q' "$got"), want $(printf '%q' "$4")")
}

want_step_if() {
  # want_step_if <name> <job> <step-name> <expected-if>
  local got
  got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .["if"]])[0] // "null"' "$VERIFY")"
  [[ "$got" == "$4" ]] || failures+=("$1: got $(printf '%q' "$got"), want $(printf '%q' "$4")")
}

want_step_run_not_contains() {
  # want_step_run_not_contains <name> <job> <step-name> <forbidden-substring>
  local got
  got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .run])[0] // ""' "$VERIFY")"
  [[ "$got" != *"$4"* ]] || failures+=("$1: run must not contain $(printf '%q' "$4")")
}

want_step_count() {
  # want_step_count <name> <job> <step-id> <expected-count>
  local got
  got="$(JOB="$2" STEP_ID="$3" yq -r '[.jobs[env(JOB)].steps[] | select(.id == env(STEP_ID))] | length' "$VERIFY")"
  [[ "$got" == "$4" ]] || failures+=("$1: got $(printf '%q' "$got"), want $(printf '%q' "$4")")
}

want_step_run_contains() {
  # want_step_run_contains <name> <job> <step-name> <expected-substring>
  local got
  got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .run])[0] // ""' "$VERIFY")"
  [[ "$got" == *"$4"* ]] || failures+=("$1: run does not contain $(printf '%q' "$4")")
}

DRAFT_IF="github.event_name != 'pull_request' || github.event.pull_request.draft == false"
LINT_DYNAMIC_IF="!cancelled() && needs.dynamic-ci.outputs.lint != 'false' && ($DRAFT_IF)"
TEST_DYNAMIC_IF="!cancelled() && needs.dynamic-ci.outputs.test != 'false' && ($DRAFT_IF)"
dynamic_if_for() {
  printf "!cancelled() && needs.dynamic-ci.outputs.%s != 'false' && (%s)" "$1" "$DRAFT_IF"
}
TYPES='[opened, synchronize, reopened, ready_for_review]'

# --- verify.yml: トリガーの types ---
want verify-types "$VERIFY" '.["on"].pull_request.types' "$TYPES"

# --- verify.yml: ジョブごとのドラフト抑止 ---
want verify-static-if "$VERIFY" '.jobs.static["if"]' "$DRAFT_IF"
want verify-ael-if "$VERIFY" '.jobs.ael["if"]' "$DRAFT_IF"
want verify-lint-if "$VERIFY" '.jobs.lint["if"]' "$LINT_DYNAMIC_IF"
want verify-test-if "$VERIFY" '.jobs.test["if"]' "$TEST_DYNAMIC_IF"
want verify-aggregate-if "$VERIFY" '.jobs.verify["if"]' \
  "always() && ($DRAFT_IF)"
want verify-prsize-if "$VERIFY" '.jobs["pr-size"]["if"]' \
  "github.event_name == 'pull_request' && github.event.pull_request.draft == false"

# --- verify.yml: Dynamic CI は lint / test / script-test-1〜3 をそれぞれ個別にゲートし、pull_request と trunk-merge ブランチで起動する ---
want verify-dynamic-if "$VERIFY" '.jobs["dynamic-ci"]["if"]' \
  "github.event_name == 'pull_request' || startsWith(github.ref, 'refs/heads/trunk-merge/')"
want verify-dynamic-permissions "$VERIFY" \
  '.jobs["dynamic-ci"].permissions | (.contents == "read" and .["pull-requests"] == "read" and ((keys | sort | join(",")) == "contents,pull-requests"))' 'true'
want verify-dynamic-outputs "$VERIFY" \
  '.jobs["dynamic-ci"].outputs | (.lint == "${{ steps.dynamic-ci.outputs.lint }}" and .test == "${{ steps.dynamic-ci.outputs.test }}" and .["script-test-1"] == "${{ steps.dynamic-ci.outputs.script-test-1 }}" and .["script-test-2"] == "${{ steps.dynamic-ci.outputs.script-test-2 }}" and .["script-test-3"] == "${{ steps.dynamic-ci.outputs.script-test-3 }}" and ((keys | sort | join(",")) == "lint,script-test-1,script-test-2,script-test-3,test"))' 'true'
want verify-dynamic-action "$VERIFY" \
  '.jobs["dynamic-ci"].steps[] | select(.id == "dynamic-ci") | .uses' "$DYNAMIC_CI_ACTION"
want verify-dynamic-job-keys "$VERIFY" \
  '.jobs["dynamic-ci"].steps[] | select(.id == "dynamic-ci") | .with["job-keys"]' 'lint,test,script-test-1,script-test-2,script-test-3'
want verify-lint-needs "$VERIFY" '.jobs.lint.needs' '[dynamic-ci]'
want verify-test-needs "$VERIFY" '.jobs.test.needs' '[dynamic-ci]'

# --- verify.yml: 集約ジョブが needs の結果を必ず伝える ---
want verify-check-results-present "$VERIFY" \
  '[.jobs.verify.steps[]? | select(.name == "Check results")] | length' '1'
want verify-check-results-no-if "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | has("if")' 'false'
# Check results の run は本文を複写せず、下の aggregate_* のケースで workflow から取り出して実際に実行する。
want verify-aggregate-needs "$VERIFY" '.jobs.verify.needs | sort' '[ael, lint, pr-size, script-test-1, script-test-2, script-test-3, static, test]'
want verify-check-results-env "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | .env | (.STATIC_RESULT == "${{ needs.static.result }}" and .AEL_RESULT == "${{ needs.ael.result }}" and .LINT_RESULT == "${{ needs.lint.result }}" and .TEST_RESULT == "${{ needs.test.result }}" and .SCRIPT_TEST_1_RESULT == "${{ needs['"'"'script-test-1'"'"'].result }}" and .SCRIPT_TEST_2_RESULT == "${{ needs['"'"'script-test-2'"'"'].result }}" and .SCRIPT_TEST_3_RESULT == "${{ needs['"'"'script-test-3'"'"'].result }}" and .PR_SIZE_RESULT == "${{ needs['"'"'pr-size'"'"'].result }}" and ((keys | sort | join(",")) == "AEL_RESULT,LINT_RESULT,PR_SIZE_RESULT,SCRIPT_TEST_1_RESULT,SCRIPT_TEST_2_RESULT,SCRIPT_TEST_3_RESULT,STATIC_RESULT,TEST_RESULT"))' 'true'
want verify-check-results-no-coe "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | has("continue-on-error")' 'false'
want verify-check-results-no-shell "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | has("shell")' 'false'
AGG_ENV_EXPR='.jobs.verify | (((.defaults.run.shell // null) == null) and (((.env // {}) | length) == 0) and (has("continue-on-error") | not))'
want verify-aggregate-no-defshell-env "$VERIFY" "$AGG_ENV_EXPR" 'true'
vb="$(mktemp -d)" && yq '.jobs.verify["continue-on-error"] = true' "$VERIFY" >"$vb/verify.yml" && [[ "$(yq -r "$AGG_ENV_EXPR" "$vb/verify.yml")" == "false" ]] || failures+=("verify job の continue-on-error: true を見逃す"); rm -rf "$vb"

# --- verify.yml: coverage は main での push と手動実行だけ ---
want verify-coverage-if "$VERIFY" '.jobs.coverage["if"]' \
  "github.ref == 'refs/heads/main' && (github.event_name == 'push' || github.event_name == 'workflow_dispatch')"

# --- verify.yml: concurrency は PR では ref・push では sha でグループ化 ---
want verify-concurrency-group "$VERIFY" '.concurrency.group' \
  'verify-${{ github.event_name == '"'"'pull_request'"'"' && github.ref || github.sha }}'
want verify-concurrency-cancel "$VERIFY" '.concurrency["cancel-in-progress"]' 'true'

# --- verify.yml: coverage が pull-requests: write を持たない ---
want verify-coverage-no-pr-write "$VERIFY" '((.jobs.coverage.permissions? // .permissions? // {}) | .["pull-requests"])' 'null'

# --- verify.yml: docs 系だけの PR では lint・test の cargo 系ステップだけを抜く ---
want verify-needs "$VERIFY" '.jobs.verify.needs' '[static, ael, lint, test, script-test-1, script-test-2, script-test-3, pr-size]'
DOCS_SKIP_IF="steps.docs_only.outputs.skip != 'true'"
UPLOAD_IF="\${{ !cancelled() && steps.docs_only.outputs.skip != 'true' }}"
for job in lint test; do
  want "verify-${job}-checkout-depth" "$VERIFY" ".jobs.${job}.steps[0].with[\"fetch-depth\"] // \"null\"" '0'
  want_step_count "verify-${job}-docs-only-step" "$job" docs_only 1
  for step in \
    'Install Linux native dependencies for client builds' \
    'Setup mbx cache (mr-boxington-action)' \
    'Report mbx cache state' \
    'Fetch dependencies'; do
    want_step_if "verify-${job}-conditional-${step//[^A-Za-z0-9]/_}" "$job" "$step" "$DOCS_SKIP_IF"
  done
  for step in \
    'Setup mise (official action)' \
    'Assert mise version' \
    'Trust project config'; do
    want_step_if "verify-${job}-always-${step//[^A-Za-z0-9]/_}" "$job" "$step" 'null'
  done
done
want_step_if verify-test-conditional-upload test 'Upload Test Results to Trunk' "$UPLOAD_IF"
want_step_if verify-lint-always-verify lint 'Verify (mise run verify-lint)' 'null'
want_step_if verify-test-conditional-verify test 'Verify (mise run test)' "$DOCS_SKIP_IF"

# skip=false のとき従来の検査・skip=true のとき代替の検査が動くことは、run をテストへ写さず
# workflow から取り出して stub の mise・git で実行して確かめる。env（キー集合と値）と無効化キー
# （if/shell/working-directory/continue-on-error）の不在は構造検査で確かめる。
step_run() {
  # step_run <file> <job> <step-name>: 指定 step の run を正本の workflow から取り出す。
  local file="$1" job="$2" step="$3"
  JOB="$job" STEP="$step" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .run])[0] // ""' "$file"
}
want_step_env_exact() { local got; got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .env])[0] // {} | ((.DOCS_ONLY_SKIP == "${{ steps.docs_only.outputs.skip }}") and ((keys | length) == 1))' "$VERIFY")"; [[ "$got" == "true" ]] || failures+=("$1: env is not exactly {DOCS_ONLY_SKIP: steps.docs_only.outputs.skip}"); }
want_step_no_disable_keys() { local got; got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP))])[0] | (has("if") or has("shell") or has("working-directory") or has("continue-on-error"))' "$VERIFY")"; [[ "$got" == "false" ]] || failures+=("$1: disabling key present (if/shell/working-directory/continue-on-error)"); }

# mise_commands_for <run> <skip>: run を stub の mise だけが見える PATH で実行し、
# 呼ばれた `mise ...` の引数を `<個数>:<shell quote した引数列>` の 1 行ずつ返す。
# 個数と quote を残すのは、`mise run verify-lint` と `mise "run verify-lint"` を区別するため。
# 観測するのはコマンド列という外部効果であって shell の文面ではない。
mise_commands_for() {
  local run="$1" skip="$2" dir log rc
  dir="$(mktemp -d)" || return 2
  mkdir "$dir/bin"
  cat >"$dir/bin/mise" <<'EOF_MISE_STUB'
#!/usr/bin/env bash
{
  printf '%s' "$#"
  sep=':'
  for arg in "$@"; do
    printf '%s' "$sep"
    printf '%q' "$arg"
    sep=' '
  done
  printf '\n'
} >>"$MISE_LOG"
EOF_MISE_STUB
  chmod +x "$dir/bin/mise"
  log="$dir/mise.log"; : >"$log"
  env -i MISE_LOG="$log" DOCS_ONLY_SKIP="$skip" TMPDIR="$dir" PATH="$dir/bin:/usr/bin:/bin" bash -e -c "$run" >/dev/null 2>"$dir/stderr"
  rc=$?
  if [[ "$rc" == 0 ]]; then cat "$log"; fi
  rm -rf "$dir"
  return "$rc"
}

# mise_failure_propagates <run> <skip> <fail-args>: fail-args は引数を改行で区切った文字列。
# 失敗させる呼び出しを引数の境界まで合わせ、`mise "run verify-lint"` を正しい呼び出しと誤認しない。
mise_failure_propagates() {
  local run="$1" skip="$2" fail_args="$3" dir rc
  dir="$(mktemp -d)" || return 2
  mkdir "$dir/bin"
  cat >"$dir/bin/mise" <<'EOF_MISE_FAIL_STUB'
#!/usr/bin/env bash
actual_args="$(printf '%s\n' "$@")"
if [[ "$actual_args" == "$MISE_FAIL_ARGS" ]]; then
  exit 42
fi
EOF_MISE_FAIL_STUB
  chmod +x "$dir/bin/mise"
  env -i MISE_FAIL_ARGS="$fail_args" DOCS_ONLY_SKIP="$skip" TMPDIR="$dir" PATH="$dir/bin:/usr/bin:/bin" bash -e -c "$run" >/dev/null 2>"$dir/stderr"
  rc=$?
  rm -rf "$dir"
  [[ "$rc" != 0 ]]
}

# detect_behavior_ok <run> <ok|missing>: Detect docs-only changes を fake git と共に実行する。
# ok では base の script を拾って event/base/head/merge を渡すこと、missing では skip=false に倒すことを確かめる。
detect_behavior_ok() {
  local run="$1" mode="$2" dir rc output gitlog script_args
  dir="$(mktemp -d)" || return 2
  mkdir "$dir/bin"
  cat >"$dir/bin/git" <<'EOF_GIT_STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$GIT_LOG"
if [[ "$1" == "show" ]]; then
  [[ "$FAKE_GIT_SHOW" == "ok" ]] || exit 1
  cat <<'EOF_BASE_SCRIPT'
printf '%s\n' "$@" >>"$SCRIPT_ARGS_LOG"
echo 'skip=true'
exit "${BASE_SCRIPT_EXIT:-0}"
EOF_BASE_SCRIPT
  exit 0
fi
if [[ "$1" == "rev-parse" && "$2" == "HEAD" ]]; then
  echo fake-merge
  exit 0
fi
exit 1
EOF_GIT_STUB
  chmod +x "$dir/bin/git"
  env -i GIT_LOG="$dir/git.log" SCRIPT_ARGS_LOG="$dir/script-args.log" FAKE_GIT_SHOW="$mode" \
    EVENT_NAME=pull_request BASE_SHA=base HEAD_SHA=head GITHUB_OUTPUT="$dir/github-output" \
    TMPDIR="$dir" PATH="$dir/bin:/usr/bin:/bin" bash -e -c "$run" >"$dir/stdout" 2>"$dir/stderr"
  rc=$?
  output="$(cat "$dir/github-output" 2>/dev/null)"
  gitlog="$(cat "$dir/git.log" 2>/dev/null)"
  script_args="$(cat "$dir/script-args.log" 2>/dev/null)"
  rm -rf "$dir"
  [[ "$rc" == 0 ]] || return 1
  if [[ "$mode" == "ok" ]]; then
    [[ "$output" == "skip=true" ]] || return 1
    [[ "$gitlog" == $'show base:scripts/ci-docs-only-changes\nrev-parse HEAD' ]] || return 1
    [[ "$script_args" == $'--event-name\npull_request\n--base-sha\nbase\n--head-sha\nhead\n--merge-sha\nfake-merge' ]] || return 1
    return 0
  fi
  [[ "$output" == "skip=false" ]] || return 1
  [[ "$gitlog" == 'show base:scripts/ci-docs-only-changes' ]] || return 1
  [[ -z "$script_args" ]] || return 1
}

detect_failure_propagates() {
  local run="$1" dir rc
  dir="$(mktemp -d)" || return 2
  mkdir "$dir/bin"
  cat >"$dir/bin/git" <<'EOF_GIT_FAIL_STUB'
#!/usr/bin/env bash
if [[ "$1" == "show" ]]; then
  cat <<'EOF_FAIL_BASE_SCRIPT'
echo 'skip=true'
exit "${BASE_SCRIPT_EXIT:-0}"
EOF_FAIL_BASE_SCRIPT
  exit 0
fi
if [[ "$1" == "rev-parse" && "$2" == "HEAD" ]]; then
  echo fake-merge
  exit 0
fi
exit 1
EOF_GIT_FAIL_STUB
  chmod +x "$dir/bin/git"
  env -i BASE_SCRIPT_EXIT=42 EVENT_NAME=pull_request BASE_SHA=base HEAD_SHA=head GITHUB_OUTPUT="$dir/github-output" \
    TMPDIR="$dir" PATH="$dir/bin:/usr/bin:/bin" bash -e -c "$run" >"$dir/stdout" 2>"$dir/stderr"
  rc=$?
  rm -rf "$dir"
  [[ "$rc" != 0 ]]
}

lint_verify_run="$(step_run "$VERIFY" lint 'Verify (mise run verify-lint)')"
test_verify_run="$(step_run "$VERIFY" test 'Verify (mise run test)')"
lint_detect_run="$(step_run "$VERIFY" lint 'Detect docs-only changes')"
test_detect_run="$(step_run "$VERIFY" test 'Detect docs-only changes')"
[[ -n "$lint_verify_run" && -n "$test_verify_run" && -n "$lint_detect_run" && -n "$test_detect_run" ]] || \
  failures+=("Verify / Detect の run を workflow から取り出せない")

lint_skip_commands="$(mise_commands_for "$lint_verify_run" true)"; lint_skip_rc=$?
[[ "$lint_skip_rc" == 0 && "$lint_skip_commands" == $'2:run fmt-check\n2:run toolchain-check\n2:run hk-validate' ]] || \
  failures+=("lint Verify: skip=true で軽い検査のコマンド列にならない（rc=$lint_skip_rc, commands=$(printf '%q' "$lint_skip_commands")）")
lint_full_commands="$(mise_commands_for "$lint_verify_run" false)"; lint_full_rc=$?
[[ "$lint_full_rc" == 0 && "$lint_full_commands" == '2:run verify-lint' ]] || \
  failures+=("lint Verify: skip=false で verify-lint を呼ばない（rc=$lint_full_rc, commands=$(printf '%q' "$lint_full_commands")）")
mise_failure_propagates "$lint_verify_run" false $'run\nverify-lint' || \
  failures+=("lint Verify: mise の失敗を伝播しない")
for light_command in fmt-check toolchain-check hk-validate; do
  mise_failure_propagates "$lint_verify_run" true $'run\n'"$light_command" || \
    failures+=("lint Verify: skip=true の mise run $light_command の失敗を伝播しない")
done
test_commands="$(mise_commands_for "$test_verify_run" false)"; test_rc=$?
[[ "$test_rc" == 0 && "$test_commands" == '2:run test' ]] || \
  failures+=("test Verify: mise run test を呼ばない（rc=$test_rc, commands=$(printf '%q' "$test_commands")）")
mise_failure_propagates "$test_verify_run" false $'run\ntest' || \
  failures+=("test Verify: mise の失敗を伝播しない")

[[ "$lint_detect_run" == "$test_detect_run" ]] || \
  failures+=("lint と test の Detect docs-only changes の run が一致しない")
detect_behavior_ok "$lint_detect_run" ok || \
  failures+=("Detect: base の script を event/base/head/merge 付きで実行しない")
detect_behavior_ok "$lint_detect_run" missing || \
  failures+=("Detect: base に script が無いとき skip=false に倒れない")
detect_failure_propagates "$lint_detect_run" || \
  failures+=("Detect: base の script の失敗を伝播しない")

want_step_env_exact verify-lint-verify-env-exact lint 'Verify (mise run verify-lint)'; want_step_no_disable_keys verify-lint-verify-no-disable-keys lint 'Verify (mise run verify-lint)'
# test ジョブの検査ステップは docs 系だけの PR では if で省く（上の want_step_if が条件を固定する）。env は持たず、if 以外の無効化キーも持たない。
# test ジョブが mise run verify-test（script-test を含む）を呼ぶと script-test が 2 回走るので、呼び出しは mise run test だけにする。
want_step_no_disable_keys_except_if() { local got; got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP))])[0] | (has("shell") or has("working-directory") or has("continue-on-error"))' "$VERIFY")"; [[ "$got" == "false" ]] || failures+=("$1: disabling key present (shell/working-directory/continue-on-error)"); }
want verify-test-verify-id "$VERIFY" '.jobs.test.steps[] | select(.name == "Verify (mise run test)") | .id' 'verify_test'
want verify-test-verify-no-env "$VERIFY" '.jobs.test.steps[] | select(.name == "Verify (mise run test)") | has("env")' 'false'
want verify-test-verify-count "$VERIFY" '[.jobs.test.steps[] | select(.name == "Verify (mise run test)")] | length' '1'
want_step_no_disable_keys_except_if verify-test-verify-no-disable-keys test 'Verify (mise run test)'
want verify-test-no-verify-test-call "$VERIFY" '[.jobs.test.steps[] | select((.run // "") | test("mise run (verify-test|script-test)( |$)"))] | length' '0'
for job in lint test; do want_step_no_disable_keys "verify-${job}-detect-no-disable-keys" "$job" 'Detect docs-only changes'; done

# 陰性: env の値の変更・skip の強制・Detect の出力の差し替えは検査が落ちることを確かめる。
vd="$(mktemp -d)"
sed 's|DOCS_ONLY_SKIP: \${{ steps.docs_only.outputs.skip }}|DOCS_ONLY_SKIP: "true"|' "$VERIFY" >"$vd/env.yml"; JOB=lint STEP='Verify (mise run verify-lint)' yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .env])[0] | ((.DOCS_ONLY_SKIP == "${{ steps.docs_only.outputs.skip }}") and ((keys | length) == 1))' "$vd/env.yml" | grep -qx false || failures+=("lint Verify の env の値の変更を見逃す")
mutated_lint_run=$'DOCS_ONLY_SKIP=true\n'"$lint_verify_run"
mutated_commands="$(mise_commands_for "$mutated_lint_run" false)"; mutated_rc=$?
if [[ "$mutated_rc" == 0 && "$mutated_commands" == '2:run verify-lint' ]]; then
  failures+=("lint Verify の run での skip 強制を見逃す")
fi
# 検査器の陰性ケースには workflow から取り出した run のリテラル置換ではなく、明示的に合成した run を渡す。
# 置換に依存すると、`mise run 'verify-lint'` のような振る舞いを変えない表記変更で置換が空振りし、
# 変異が掛かっていないのに失敗が伝播するため、検査器が壊れたと誤判定する。実際の振る舞いの確認は
# 上の陽性ケースが workflow の run で行い、ここでは検査器が隠蔽の構文を検出できることだけを確かめる。
if mise_failure_propagates 'mise run verify-lint || true' false $'run\nverify-lint'; then
  failures+=("lint Verify の mise 失敗の握り潰しを見逃す")
fi
for light_command in fmt-check toolchain-check hk-validate; do
  if mise_failure_propagates "mise run $light_command || true" true $'run\n'"$light_command"; then
    failures+=("lint Verify の skip=true の mise run $light_command の失敗の握り潰しを見逃す")
  fi
done
boundary_commands="$(mise_commands_for 'mise "run verify-lint"' false)"; boundary_rc=$?
if [[ "$boundary_rc" == 0 && "$boundary_commands" == '2:run verify-lint' ]]; then
  failures+=("lint Verify の引数の境界を区別しない")
fi
if mise_failure_propagates 'mise run test || true' false $'run\ntest'; then
  failures+=("test Verify の mise 失敗の握り潰しを見逃す")
fi
# 陰性: shell を指定していない step の既定は pipefail なしの bash -e なので、
# 後段が成功する pipe は CI で mise の失敗を隠す。テストも同じ shell option で実行し、この隠蔽を見逃さない。
if mise_failure_propagates 'mise run verify-lint | cat' false $'run\nverify-lint'; then
  failures+=("lint Verify の pipe での mise 失敗の隠蔽を見逃す")
fi
for light_command in fmt-check toolchain-check hk-validate; do
  if mise_failure_propagates "mise run $light_command | cat" true $'run\n'"$light_command"; then
    failures+=("lint Verify の skip=true の mise run $light_command の pipe での失敗の隠蔽を見逃す")
  fi
done
if mise_failure_propagates 'mise run test | cat' false $'run\ntest'; then
  failures+=("test Verify の pipe での mise 失敗の隠蔽を見逃す")
fi
yq '(.jobs.lint.steps[] | select(.id == "docs_only")).run = "echo \"skip=true\" >> \"$GITHUB_OUTPUT\""' "$VERIFY" >"$vd/detect.yml"
mutated_detect_run="$(step_run "$vd/detect.yml" lint 'Detect docs-only changes')"
if detect_behavior_ok "$mutated_detect_run" ok; then
  failures+=("Detect の出力の差し替えを見逃す")
fi
mutated_detect_prop_run=$'{\n'"$lint_detect_run"$'\n} || true'
if detect_failure_propagates "$mutated_detect_prop_run"; then
  failures+=("Detect の script 失敗の握り潰しを見逃す")
fi
rm -rf "$vd"

# ジョブレベルの面（defaults.run.shell の true 系は run: を空転させ、job env の BASH_ENV は run: の前に source される、container/services は実行環境を差し替える）とトップレベル env のキー集合を pin する。continue-on-error は式形式（${{ true }}）でも効くため has() の不在で見る。
JOB_FACET_EXPR='(((.defaults // null) == null) and ((.env // null) == null) and ((.container // null) == null) and ((.services // null) == null) and ((.permissions // null) == null) and (has("continue-on-error") | not))'
# lint / test はジョブの env に CARGO_TARGET_DIR を 1 つだけ持つ（下の mbx-<job>-env が固定する）。ほかの面は static と同じ。
JOB_FACET_EXPR_NOENV='(((.defaults // null) == null) and ((.container // null) == null) and ((.services // null) == null) and ((.permissions // null) == null) and (has("continue-on-error") | not))'
# lint / test と nightly.yml の test のジョブの env は CARGO_TARGET_DIR だけ（mbx-<job>-env と nightly-test-env が固定する）。
MBX_JOB_ENV_OK='.env | (.CARGO_TARGET_DIR == "${{ github.workspace }}/target" and ((keys | sort | join(",")) == "CARGO_TARGET_DIR"))'
want verify-static-job-facets "$VERIFY" ".jobs.static | $JOB_FACET_EXPR" 'true'; want verify-ael-job-facets "$VERIFY" ".jobs.ael | $JOB_FACET_EXPR" 'true'
want verify-ael-run "$VERIFY" '.jobs.ael.steps[-1] | [.run, has("if"), has("continue-on-error"), has("shell")] | join(",")' 'mise run ael-check,false,false,false'
for job in lint test; do want "verify-${job}-job-facets" "$VERIFY" ".jobs.${job} | $JOB_FACET_EXPR_NOENV" 'true'; done
for job in script-test-1 script-test-2 script-test-3; do want "verify-${job}-job-facets" "$VERIFY" ".jobs[\"${job}\"] | $JOB_FACET_EXPR" 'true'; done
want verify-top-level-env-keys "$VERIFY" '.env | keys | sort | join(",")' 'CARGO_HTTP_MULTIPLEXING,CARGO_INCREMENTAL,CARGO_NET_RETRY,CARGO_PROFILE_DEV_DEBUG,CARGO_PROFILE_TEST_DEBUG,CARGO_TARGET_DIR,MISE_SKILLS_FETCH'
# 陰性には lint / test に合わせた式を使う（JOB_FACET_EXPR は env の不在を求めるため、env を持つ lint / test では変異なしでも false を返し空転する）。
vb="$(mktemp -d)"; yq '.jobs.lint.defaults.run.shell = "true"' "$VERIFY" >"$vb/a.yml"; [[ "$(yq -r ".jobs.lint | $JOB_FACET_EXPR_NOENV" "$vb/a.yml")" == "false" ]] || failures+=("lint の defaults.run.shell の追加を見逃す"); yq '.jobs.test.env.BASH_ENV = "/tmp/x"' "$VERIFY" >"$vb/b.yml"; [[ "$(yq -r ".jobs.test | $MBX_JOB_ENV_OK" "$vb/b.yml")" == "false" ]] || failures+=("test の job env の追加を見逃す"); yq '.jobs.lint.container.image = "x"' "$VERIFY" >"$vb/c.yml"; [[ "$(yq -r ".jobs.lint | $JOB_FACET_EXPR_NOENV" "$vb/c.yml")" == "false" ]] || failures+=("lint の container の追加を見逃す"); yq '(.jobs.lint.steps[] | select(.id == "docs_only"))."continue-on-error" = "${{ true }}"' "$VERIFY" >"$vb/d.yml"; got="$(JOB=lint STEP='Detect docs-only changes' yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP))])[0] | (has("if") or has("shell") or has("working-directory") or has("continue-on-error"))' "$vb/d.yml")"; [[ "$got" == "true" ]] || failures+=("式形式の continue-on-error を見逃す"); rm -rf "$vb"

# --- verify.yml: lint / test のビルドキャッシュは jdx/mr-boxington-action（Issue #1155 の採用） ---
# Action は lint と test にだけ置く（coverage は actions/cache のまま）。保存ポリシーは既定（main への push だけ
# 保存、PR は復元のみ）のため save-on-* は置かない。Action の target ペイロードは workspace の target/ を運び、
# CARGO_TARGET_DIR で移した先は運ばないため、両ジョブとも env で target に戻す。
# Action を使うジョブ名の一覧。yq 4.54 では `.key as $k | … | select(…) | $k` が選択に関係なく全ジョブ名を返すため、
# ジョブ名と一致した uses を 1 つの文字列にしてから絞る。アンカー・エイリアス（uses: *a）も GitHub は参照先を
# 解決して実行するため、explode(.) で解決してから照合する（Action の置き場所をエイリアスで隠せないようにする）。
MBX_ACTION_JOBS='[explode(.) | .jobs | to_entries[] | .key + "=" + ([.value.steps[]? | (., .parallel[]?) | select((.uses? // "") | downcase | test("mr-boxington-action")) | .uses] | join(","))] | map(select(test("=.+"))) | map(split("=")[0]) | unique | join(",")'
want mbx-action-jobs "$VERIFY" "$MBX_ACTION_JOBS" 'lint,test'
want mbx-trial-job-removed "$VERIFY" '.jobs | has("lint-mbx-trial")' 'false'
# ジョブ <job> の Action のステップ。
mbx_action_step() { printf '%s' 'explode(.) | .jobs["'"$1"'"].steps[]? | select(.name == "Setup mbx cache (mr-boxington-action)")'; }
# Action のステップの形。env を付けられると MBX_* で Action の動作を変えられるため env も禁じる。入力は 3 つだけ。
# cache-generation にジョブ ID を含め、復元キーの接頭辞もジョブごとに分ける。接頭辞が共通だと（cache-key-suffix は
# 主キーの末尾に付くだけなので）、依存の digest が変わったときに lint と test が互いのエントリを復元してしまう。
# nightly.yml の test はジョブ ID が同じため verify.yml の test と同じ接頭辞になり、同じエントリを共有する。
mbx_action_step_ok() {
  printf '(.uses == "%s" and .id == "mbx" and ((has("env")) | not) and ((has("continue-on-error")) | not) and ((has("shell")) | not) and ((has("working-directory")) | not) and .with["cache-key-suffix"] == "${{ github.job }}" and .with["cache-generation"] == "v1-${{ github.job }}" and .with.incremental == false and ((.with | keys | sort | join(",")) == "cache-generation,cache-key-suffix,incremental"))' "$1"
}
MBX_ACTION_STEP_OK="$(mbx_action_step_ok "$MBX_ACTION")"
NIGHTLY_MBX_ACTION_STEP_OK="$(mbx_action_step_ok "$NIGHTLY_MBX_ACTION")"
MBX_JOB_NO_CACHE='[.steps[]? | select((.uses? // "") | downcase | test("^actions/cache"))] | length'
for job in lint test; do
  want "mbx-${job}-env" "$VERIFY" ".jobs.${job} | $MBX_JOB_ENV_OK" 'true'
  want "mbx-${job}-action" "$VERIFY" "$(mbx_action_step "$job")"' | '"$MBX_ACTION_STEP_OK" 'true'
  want "mbx-${job}-no-actions-cache" "$VERIFY" ".jobs.${job} | $MBX_JOB_NO_CACHE" '0'
  want "mbx-${job}-report-no-mbx-env" "$VERIFY" '[.jobs.'"$job"'.steps[] | select(.name == "Report mbx cache state") | .env | keys[] | select(test("^MBX_"))] | length' '0'
done

# verify.yml の test と nightly.yml の test は同じジョブ ID・cache-generation・cache-key-suffixで同じ
# キャッシュエントリを共有する。版の違う Action で同じエントリを読み書きしないよう、lock から別々に
# 導出した uses の一致も契約として確かめる。
[[ "$NIGHTLY_MBX_ACTION" == "$MBX_ACTION" ]] || \
  failures+=("verify.yml と nightly.yml の mr-boxington-action が一致しない（cache 共有の契約）: verify=$MBX_ACTION nightly=$NIGHTLY_MBX_ACTION")

# 手順の順序。Action は mise の導入と trust のあと、fetch と検査の前に置く（PATH の mbx と rustc でキャッシュのキーを作るため）。
MBX_LINT_ORDER='Checkout > Detect docs-only changes > Install Linux native dependencies for client builds > Setup mise (official action) > Assert mise version > Trust project config > Setup mbx cache (mr-boxington-action) > Report mbx cache state > Fetch dependencies > Verify (mise run verify-lint)'
MBX_TEST_ORDER='Checkout > Detect docs-only changes > Install Linux native dependencies for client builds > Setup mise (official action) > Assert mise version > Trust project config > Setup mbx cache (mr-boxington-action) > Report mbx cache state > Fetch dependencies > Verify (mise run test) > Upload Test Results to Trunk'
want mbx-lint-step-order "$VERIFY" '[.jobs.lint.steps[].name] | join(" > ")' "$MBX_LINT_ORDER"
want mbx-test-step-order "$VERIFY" '[.jobs.test.steps[].name] | join(" > ")' "$MBX_TEST_ORDER"
# coverage（main の push だけ）は actions/cache のまま。ジョブの env は MBX_SHARE_OUT_DIR だけ（CARGO_TARGET_DIR は
# 上書きしない）。actions/cache で target-ci を復元するジョブでは mbx の OUT_DIR 共有を切り、build script の出力を
# target-ci の中に置かせないと、復元した成果物は毎回 dirty になる。
MBX_JOB_SHARE_OUT_DIR_OFF='.env | (.MBX_SHARE_OUT_DIR == "0" and ((keys | sort | join(",")) == "MBX_SHARE_OUT_DIR"))'
want mbx-coverage-keeps-actions-cache "$VERIFY" '.jobs.coverage | '"$MBX_JOB_NO_CACHE" '2'
want mbx-coverage-env "$VERIFY" '.jobs.coverage | '"$MBX_JOB_SHARE_OUT_DIR_OFF" 'true'
want mbx-coverage-no-target-dir-override "$VERIFY" '.jobs.coverage.env | has("CARGO_TARGET_DIR")' 'false'

# --- nightly.yml: test は verify.yml の test と同じジョブ ID で同じエントリを共有する。hk-all は actions/cache のまま ---
# nightly.yml の Action のステップに if は付けない（docs 系だけの PR の判定は nightly に無い）。式全体を括弧で
# 囲む。yq 4.54 は `A and (B | not)` の右辺 (B | not) を文脈なしで評価するため、囲まないと if を付けても true になる。
NIGHTLY_TEST_ORDER='Checkout > Install Linux native dependencies for client builds > Setup mise (official action) > Assert mise version > Trust project config > Setup mbx cache (mr-boxington-action) > Report mbx cache state > Fetch dependencies > Allow unprivileged user namespaces > Verify (mise run verify-test)'
NIGHTLY_TEST_ACTION="$(mbx_action_step test)"' | ('"$NIGHTLY_MBX_ACTION_STEP_OK"' and ((has("if")) | not))'
want nightly-test-mbx-action "$NIGHTLY" "$NIGHTLY_TEST_ACTION" 'true'
want nightly-test-step-order "$NIGHTLY" '[.jobs.test.steps[].name] | join(" > ")' "$NIGHTLY_TEST_ORDER"
want nightly-test-mbx-action-count "$NIGHTLY" '[.jobs.test.steps[]? | select((.uses? // "") | downcase | test("mr-boxington-action"))] | length' '1'
want nightly-test-no-actions-cache "$NIGHTLY" '.jobs.test | '"$MBX_JOB_NO_CACHE" '0'
want nightly-test-env "$NIGHTLY" '.jobs.test | '"$MBX_JOB_ENV_OK" 'true'
want nightly-hk-all-keeps-actions-cache "$NIGHTLY" '.jobs["hk-all"] | '"$MBX_JOB_NO_CACHE" '2'
want nightly-hk-all-env "$NIGHTLY" '.jobs["hk-all"] | '"$MBX_JOB_SHARE_OUT_DIR_OFF" 'true'
want nightly-action-jobs "$NIGHTLY" "$MBX_ACTION_JOBS" 'test'
# 陰性: 変異を加えた写しでは、対応する検査の式が正常な値を返さないこと。
expect_detected() { local got; got="$(yq -r "$3" "$2" 2>/dev/null)"; [[ -n "$got" && "$got" != "$4" ]] || failures+=("$1: 変異を検出しない（got $(printf '%q' "$got")）"); }
vt="$(mktemp -d)"
yq ".jobs.coverage.steps += [{\"name\": \"x\", \"uses\": \"$MBX_ACTION\"}]" "$VERIFY" >"$vt/other.yml"; expect_detected "coverage に Action" "$vt/other.yml" "$MBX_ACTION_JOBS" "lint,test"
awk -v uses="$MBX_ACTION" '/^  pr-size:$/ { t=1 } t && /^    steps:$/ { print; print "      - name: x"; print "        uses: *mbx_uses"; t=0; next } /^        uses: jdx\/mr-boxington-action@/ && !a { print "        uses: &mbx_uses " uses; a=1; next } { print }' "$VERIFY" >"$vt/alias.yml"; expect_detected "pr-size のエイリアス経由の Action" "$vt/alias.yml" "$MBX_ACTION_JOBS" "lint,test"
yq '(.jobs.lint.steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").with.save-on-pull-request) = true' "$VERIFY" >"$vt/save.yml"; expect_detected "lint の save-on-pull-request" "$vt/save.yml" "$(mbx_action_step lint)"' | '"$MBX_ACTION_STEP_OK" "true"
yq 'del(.jobs.lint.env)' "$VERIFY" >"$vt/noenv.yml"; expect_detected "lint の env の削除" "$vt/noenv.yml" '.jobs.lint | '"$MBX_JOB_ENV_OK" "true"
yq '(.jobs.test.steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").env) = {"MBX_GC_AUTO": "0"}' "$VERIFY" >"$vt/stepenv.yml"; expect_detected "Action のステップへの env" "$vt/stepenv.yml" "$(mbx_action_step test)"' | '"$MBX_ACTION_STEP_OK" "true"
yq '(.jobs.test.steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").if) = false' "$NIGHTLY" >"$vt/nightly-if.yml"; expect_detected "nightly の Action のステップへの if" "$vt/nightly-if.yml" "$NIGHTLY_TEST_ACTION" "true"
yq '(.jobs.test.steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").uses) = "jdx/mr-boxington-action@v0.0.1"' "$NIGHTLY" >"$vt/nightly-version.yml"; expect_detected "nightly の Action の版の変更" "$vt/nightly-version.yml" "$NIGHTLY_TEST_ACTION" "true"
yq 'del(.jobs.lint.steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").with["cache-generation"])' "$VERIFY" >"$vt/gen.yml"; expect_detected "lint の cache-generation の削除" "$vt/gen.yml" "$(mbx_action_step lint)"' | '"$MBX_ACTION_STEP_OK" "true"
rm -rf "$vt"

# --- verify.yml: script-test を 3 ジョブに分けて並列に走らせる（Issue #1160） ---
# 3 ジョブの steps は --shard <m>/3 の <m> だけが違い、ほかは同じ形である。Action の版は actions.lock から
# 導出し、step のオブジェクト全文は写さない。ステップの削除・順序の変更・無効化キーの付加・checkout/mise の
# 入力の変更・cargo のキャッシュの復元は構造検査で検出し、mise の版は setup step から導出して Assert と照合する。
SCRIPT_TEST_NAMES='Checkout > Setup mise (official action) > Assert mise version > Trust project config > Allow unprivileged user namespaces > Verify (mise run script-test)'
USERNS_RUN=$'sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0\nunshare --user --map-root-user unshare --user --map-user=1000 --map-group=1000 true\nunshare -U -r -m -p -f --mount-proc true'
want nightly-test-userns-keys "$NIGHTLY" '.jobs.test.steps[] | select(.name == "Allow unprivileged user namespaces") | keys | sort | join(",")' 'name,run'
want nightly-test-userns-run "$NIGHTLY" '.jobs.test.steps[] | select(.name == "Allow unprivileged user namespaces") | .run' "$USERNS_RUN"
for m in 1 2 3; do
  job="script-test-$m"
  want "verify-${job}-name" "$VERIFY" ".jobs[\"$job\"].name" "script-test ($m/3)"
  want "verify-${job}-if" "$VERIFY" ".jobs[\"$job\"][\"if\"]" "$(dynamic_if_for "$job")"
  want "verify-${job}-needs" "$VERIFY" ".jobs[\"$job\"].needs" '[dynamic-ci]'
  want "verify-${job}-runs-on" "$VERIFY" ".jobs[\"$job\"][\"runs-on\"]" 'ubuntu-latest'
  want "verify-${job}-timeout" "$VERIFY" ".jobs[\"$job\"][\"timeout-minutes\"]" '15'
  want "verify-${job}-no-strategy" "$VERIFY" ".jobs[\"$job\"] | has(\"strategy\")" 'false'
  want "verify-${job}-no-cache-step" "$VERIFY" "[.jobs[\"$job\"].steps[]? | select((.uses // \"\") | test(\"^actions/cache\"))] | length" '0'
  want "verify-${job}-step-count" "$VERIFY" ".jobs[\"$job\"].steps | length" '6'
  want "verify-${job}-step-names" "$VERIFY" "[.jobs[\"$job\"].steps[].name] | join(\" > \")" "$SCRIPT_TEST_NAMES"
  want "verify-${job}-no-disable-step-keys" "$VERIFY" "[.jobs[\"$job\"].steps[] | select(has(\"if\") or has(\"continue-on-error\") or has(\"shell\") or has(\"working-directory\") or has(\"env\"))] | length" '0'
  want "verify-${job}-checkout-keys" "$VERIFY" ".jobs[\"$job\"].steps[0] | keys | sort | join(\",\")" 'name,uses,with'
  want "verify-${job}-mise-keys" "$VERIFY" ".jobs[\"$job\"].steps[1] | keys | sort | join(\",\")" 'name,uses,with'
  want "verify-${job}-assert-keys" "$VERIFY" ".jobs[\"$job\"].steps[2] | keys | sort | join(\",\")" 'name,run'
  want "verify-${job}-trust-keys" "$VERIFY" ".jobs[\"$job\"].steps[3] | keys | sort | join(\",\")" 'name,run'
  want "verify-${job}-userns-keys" "$VERIFY" ".jobs[\"$job\"].steps[4] | keys | sort | join(\",\")" 'name,run'
  want "verify-${job}-script-test-keys" "$VERIFY" ".jobs[\"$job\"].steps[5] | keys | sort | join(\",\")" 'name,run'
  want "verify-${job}-checkout-uses" "$VERIFY" ".jobs[\"$job\"].steps[0].uses" "$CHECKOUT_ACTION"
  want "verify-${job}-checkout-inputs" "$VERIFY" ".jobs[\"$job\"].steps[0].with | (.[\"fetch-depth\"] == 0 and .[\"persist-credentials\"] == false and ((keys | sort | join(\",\")) == \"fetch-depth,persist-credentials\"))" 'true'
  want "verify-${job}-mise-uses" "$VERIFY" ".jobs[\"$job\"].steps[] | select(.name == \"Setup mise (official action)\") | .uses" "$MISE_ACTION"
  want "verify-${job}-mise-inputs" "$VERIFY" ".jobs[\"$job\"].steps[] | select(.name == \"Setup mise (official action)\") | .with | ((.version | type) == \"!!str\" and (.version | test(\"^v[0-9]{4}\\\\.[0-9]+\\\\.[0-9]+$\")) and .install == true and .install_args == \"--locked\" and .cache == false and ((keys | sort | join(\",\")) == \"cache,install,install_args,version\"))" 'true'
  setup_version="$(JOB="$job" yq -r '.jobs[env(JOB)].steps[] | select(.name == "Setup mise (official action)") | .with.version' "$VERIFY")"
  want "verify-${job}-assert-run" "$VERIFY" ".jobs[\"$job\"].steps[] | select(.name == \"Assert mise version\") | .run" "bash scripts/assert-mise-version.sh ${setup_version#v}"
  want "verify-${job}-trust-run" "$VERIFY" ".jobs[\"$job\"].steps[] | select(.name == \"Trust project config\") | .run" 'mise trust'
  want "verify-${job}-userns-run" "$VERIFY" ".jobs[\"$job\"].steps[] | select(.name == \"Allow unprivileged user namespaces\") | .run" "$USERNS_RUN"
  want "verify-${job}-script-test-run" "$VERIFY" ".jobs[\"$job\"].steps[] | select(.name == \"Verify (mise run script-test)\") | .run" "mise run script-test -- --shard $m/3 --jobs 4"
done
want verify-script-test-steps-same "$VERIFY" \
  '[.jobs["script-test-1"].steps, .jobs["script-test-2"].steps, .jobs["script-test-3"].steps] | map(tojson | sub("--shard [0-9]+/[0-9]+"; "--shard <m>/<n>")) | unique | length' '1'
# step 名ではなく run の内容で数える。別名の step に sysctl や apparmor_parser を足す変更も検出する。
# yq 4.54 は select の結果を変数束縛の外へ直接繋ぐと選択に関係なく全ジョブ名を返すことがあるため、
# ジョブごとの件数を文字列にしてから絞る。
USERNS_JOB_LIST='[explode(.) | .jobs | to_entries[] | .key + "=" + ([.value.steps[]? | select((.run // "") | test("apparmor"))] | length | tostring)] | map(select(test("=[1-9]"))) | map(split("=")[0]) | unique | sort | join(",")'
userns_scope_mismatches() {
  # userns_scope_mismatches <workflow-dir>: verify.yml と nightly.yml では許可ジョブだけ、
  # その他の workflow では 1 件も apparmor に触れないことを、.github/workflows/*.yml と *.yaml で確かめる。
  local dir="$1" workflow base want_jobs got
  for workflow in "$dir"/*.yml "$dir"/*.yaml; do
    [[ -e "$workflow" || -L "$workflow" ]] || continue
    base="$(basename "$workflow")"
    case "$base" in
      verify.yml) want_jobs='script-test-1,script-test-2,script-test-3' ;;
      nightly.yml) want_jobs='test' ;;
      *) want_jobs='' ;;
    esac
    if ! got="$(yq -r "$USERNS_JOB_LIST" "$workflow" 2>/dev/null)"; then
      printf '%s: scan-error\n' "$base"
    elif [[ "$got" != "$want_jobs" ]]; then
      printf '%s: got %q, want %q\n' "$base" "$got" "$want_jobs"
    fi
  done
}
copy_workflow_fixtures() {
  local workflow
  mkdir -p "$1"
  for workflow in "$ROOT"/.github/workflows/*.yml "$ROOT"/.github/workflows/*.yaml; do
    [[ -e "$workflow" || -L "$workflow" ]] || continue
    cp "$workflow" "$1"/
  done
}
scope_mismatches="$(userns_scope_mismatches "$ROOT/.github/workflows")"
[[ -z "$scope_mismatches" ]] || failures+=("workflow-userns-scope: $scope_mismatches")
expect_userns_scope_detected() {
  local got
  got="$(userns_scope_mismatches "$2")"
  if [[ -z "$got" ]]; then
    failures+=("$1: 変異を検出しない")
  elif [[ "$got" == *scan-error* ]]; then
    failures+=("$1: 走査エラーで変異の検出を確かめられない: $got")
  fi
}
# 陰性: 実行に効く step キー（例: timeout-minutes）が 3 シャードすべてにそろって入っても、
# キー集合の検査で落ちる。シャード間の同一性だけではこの変異を検出できない。
vs="$(mktemp -d)"
yq '(.jobs["script-test-1"].steps[5]["timeout-minutes"] = 1) | (.jobs["script-test-2"].steps[5]["timeout-minutes"] = 1) | (.jobs["script-test-3"].steps[5]["timeout-minutes"] = 1)' "$VERIFY" >"$vs/shard-timeout.yml"
expect_detected "script-test の Verify step への timeout-minutes" "$vs/shard-timeout.yml" '.jobs["script-test-1"].steps[5] | keys | sort | join(",")' 'name,run'
copy_workflow_fixtures "$vs/workflows-verify-userns"
yq '.jobs.static.steps += [{"name":"x","run":"sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0"}]' "$VERIFY" >"$vs/verify-userns-outside.yml"
cp "$vs/verify-userns-outside.yml" "$vs/workflows-verify-userns/verify.yml"
expect_userns_scope_detected "verify の script-test 以外の user namespace 緩和" "$vs/workflows-verify-userns"
copy_workflow_fixtures "$vs/workflows-nightly-userns"
yq '.jobs["hk-all"].steps += [{"name":"x","run":"sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0"}]' "$NIGHTLY" >"$vs/nightly-userns-outside.yml"
cp "$vs/nightly-userns-outside.yml" "$vs/workflows-nightly-userns/nightly.yml"
expect_userns_scope_detected "nightly の test 以外の user namespace 緩和" "$vs/workflows-nightly-userns"
copy_workflow_fixtures "$vs/workflows-codeql-userns"
yq '.jobs.analyze.steps += [{"name":"x","run":"sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0"}]' "$ROOT/.github/workflows/codeql.yml" >"$vs/codeql-userns.yml"
cp "$vs/codeql-userns.yml" "$vs/workflows-codeql-userns/codeql.yml"
expect_userns_scope_detected "許可していない workflow での user namespace 緩和" "$vs/workflows-codeql-userns"
copy_workflow_fixtures "$vs/workflows-yaml-userns"
cp "$vs/codeql-userns.yml" "$vs/workflows-yaml-userns/codeql.yaml"
expect_userns_scope_detected "許可していない .yaml workflow での user namespace 緩和" "$vs/workflows-yaml-userns"
copy_workflow_fixtures "$vs/workflows-scan-error"
printf 'jobs: [\n' >"$vs/workflows-scan-error/codeql.yml"
[[ "$(userns_scope_mismatches "$vs/workflows-scan-error")" == *scan-error* ]] || failures+=("workflow の走査エラーを報告しない")
rm -rf "$vs"

# 集約ジョブが needs の 8 ジョブの結果を伝えること: Check results の run を workflow から取り出し、結果の組合せを与えて実際に実行する。
# 契約は static と ael が success で、lint / test / script-test-1〜3 / pr-size が success か skipped のときだけ 0 になること。
# 各入力の failure・cancelled・結果なしに加え、static と ael の skipped も変えて、集約が結果を読まない形や非 success を広く許す形を検出する。
aggregate_run="$(yq -r '.jobs.verify.steps[] | select(.name == "Check results") | .run' "$VERIFY")"
check_results() {
  # check_results <name> <want-rc> <static> <lint> <test> <script-test-1> <script-test-2> <script-test-3> <pr-size> <ael>
  local name="$1" want_rc="$2" rc
  shift 2
  env -i PATH="$PATH" STATIC_RESULT="$1" LINT_RESULT="$2" TEST_RESULT="$3" SCRIPT_TEST_1_RESULT="$4" SCRIPT_TEST_2_RESULT="$5" SCRIPT_TEST_3_RESULT="$6" PR_SIZE_RESULT="$7" AEL_RESULT="$8" bash -e -c "$aggregate_run" >/dev/null 2>&1; rc=$?
  [[ "$rc" == "$want_rc" ]] || failures+=("$name: exit $rc, want $want_rc")
}
bad_result_cases() {
  # bad_result_cases <label> <index 0-7>: static/lint/test/script-test/pr-size/ael の 1 入力だけを failure・cancelled・空値にする。
  local label="$1" index="$2" bad
  local -a values
  for bad in failure cancelled ''; do
    values=(success success success success success success success success)
    values[$index]="$bad"
    check_results "aggregate-${label}-${bad:-empty}" 1 "${values[@]}"
  done
}
check_results aggregate-all-success 0 success success success success success success success success
check_results aggregate-dynamic-ci-skips-cargo-jobs 0 success skipped skipped skipped skipped skipped success success
check_results aggregate-dynamic-ci-skips-partial 0 success success skipped success skipped success success success
check_results aggregate-static-skipped 1 skipped success success success success success success success
check_results aggregate-static-and-cargo-jobs-skipped 1 skipped skipped skipped skipped skipped skipped success success
check_results aggregate-ael-skipped 1 success success success success success success success skipped
bad_result_cases static 0
bad_result_cases lint 1
bad_result_cases test 2
bad_result_cases script-test-1 3
bad_result_cases script-test-2 4
bad_result_cases script-test-3 5
bad_result_cases pr-size 6 # 行数の上限超えが必須チェック（mise run verify）に伝わる
bad_result_cases ael 7
check_results aggregate-pr-size-skipped 0 success success success success success success skipped success # main・trunk-merge の push では走らない

# --- security-scan.yml: types とジョブごとのドラフト抑止 ---
want secscan-types "$SECSCAN" '.["on"].pull_request.types' "$TYPES"
want secscan-gitleaks-if "$SECSCAN" '.jobs.gitleaks["if"]' "$DRAFT_IF"
want secscan-semgrep-if "$SECSCAN" '.jobs.semgrep["if"]' "$DRAFT_IF"
want secscan-osv-if "$SECSCAN" '.jobs["osv-scanner"]["if"]' "$DRAFT_IF"

if [[ ${#failures[@]} -gt 0 ]]; then
  printf '%s\n' "${failures[@]}" >&2
  exit 1
fi
echo "verify-trigger: ok"
