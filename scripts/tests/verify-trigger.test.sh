#!/usr/bin/env bash
# verify.yml と security-scan.yml のトリガー構成の検査（Issue #1035）。yq でジョブごと・キーごとに照合する
# （ファイル全体の grep では、条件が別のジョブに付け替えられても件数が同じで通ってしまうため）。
# verify.yml の lint / test と nightly.yml の test のビルドキャッシュ（jdx/mr-boxington-action）の配線も検査する
# （Issue #1155）。次の構成がそろわないと、ドラフト中の無駄な実行・main の検査欠け・PR での coverage 実行が残る:
#   1. pull_request の types に ready_for_review を含む 4 種
#   2. 検査ジョブがドラフトの PR では起動しない（ジョブごとの if）
#   3. concurrency が PR では ref・push では sha でグループ化される
#   4. coverage が main での push と手動実行だけに絞られている
#   5. script-test が 3 ジョブに分かれ（Issue #1160）、集約ジョブが 6 ジョブの結果を伝え、bot が author の
#      pull_request では script-test の失敗を集約の成否に含めない（Issue #1188）
#   6. jdx/mr-boxington-action は verify.yml の lint / test と nightly.yml の test にだけ置かれ、保存を PR に
#      広げる save-on-* が無く、Action のステップは trust の直後・fetch の直前にあること
# 1〜4 がそろわないと上記の状態が残り、5 がそろわないと script-test の結果の集約が人間の PR と bot の PR で
# 食い違うか、script-test が 2 回走る。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VERIFY="$ROOT/.github/workflows/verify.yml"
SECSCAN="$ROOT/.github/workflows/security-scan.yml"
NIGHTLY="$ROOT/.github/workflows/nightly.yml"
failures=()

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
TYPES='[opened, synchronize, reopened, ready_for_review]'

# --- verify.yml: トリガーの types ---
want verify-types "$VERIFY" '.["on"].pull_request.types' "$TYPES"

# --- verify.yml: ジョブごとのドラフト抑止 ---
want verify-static-if "$VERIFY" '.jobs.static["if"]' "$DRAFT_IF"
want verify-lint-if "$VERIFY" '.jobs.lint["if"]' "$LINT_DYNAMIC_IF"
want verify-test-if "$VERIFY" '.jobs.test["if"]' "$TEST_DYNAMIC_IF"
want verify-aggregate-if "$VERIFY" '.jobs.verify["if"]' \
  "always() && ($DRAFT_IF)"
want verify-prsize-if "$VERIFY" '.jobs["pr-size"]["if"]' \
  "github.event_name == 'pull_request' && github.event.pull_request.draft == false"

# --- verify.yml: Dynamic CI は lint / test だけをゲートし、pull_request と trunk-merge ブランチで起動する ---
want verify-dynamic-if "$VERIFY" '.jobs["dynamic-ci"]["if"]' \
  "github.event_name == 'pull_request' || startsWith(github.ref, 'refs/heads/trunk-merge/')"
want verify-dynamic-permissions "$VERIFY" \
  '.jobs["dynamic-ci"].permissions | (.contents == "read" and .["pull-requests"] == "read" and ((keys | sort | join(",")) == "contents,pull-requests"))' 'true'
want verify-dynamic-outputs "$VERIFY" \
  '.jobs["dynamic-ci"].outputs | (.lint == "${{ steps.dynamic-ci.outputs.lint }}" and .test == "${{ steps.dynamic-ci.outputs.test }}" and ((keys | sort | join(",")) == "lint,test"))' 'true'
want verify-dynamic-action "$VERIFY" \
  '.jobs["dynamic-ci"].steps[] | select(.id == "dynamic-ci") | .uses' 'trunk-io/dynamic-ci@v0.1.14'
want verify-dynamic-job-keys "$VERIFY" \
  '.jobs["dynamic-ci"].steps[] | select(.id == "dynamic-ci") | .with["job-keys"]' 'lint,test'
want verify-lint-needs "$VERIFY" '.jobs.lint.needs' '[dynamic-ci]'
want verify-test-needs "$VERIFY" '.jobs.test.needs' '[dynamic-ci]'

# --- verify.yml: 集約ジョブが needs の結果を必ず伝える ---
want verify-check-results-present "$VERIFY" \
  '[.jobs.verify.steps[]? | select(.name == "Check results")] | length' '1'
want verify-check-results-no-if "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | has("if")' 'false'
# Check results の run は期待する本文と厳密に照合し、さらに下の aggregate_* のケースで結果の組合せを与えて実際に実行する。
CHECK_RESULTS_RUN="$(cat <<'EOF'
results="static=$STATIC_RESULT lint=$LINT_RESULT test=$TEST_RESULT script-test=$SCRIPT_TEST_1_RESULT,$SCRIPT_TEST_2_RESULT,$SCRIPT_TEST_3_RESULT"
echo "$results"
if [ "$STATIC_RESULT" != "success" ]; then
  echo "::error::検査ジョブが成功していません（$results）"
  exit 1
fi
for result in "$LINT_RESULT" "$TEST_RESULT"; do
  if [ "$result" != "success" ] && [ "$result" != "skipped" ]; then
    echo "::error::検査ジョブが成功していません（$results）"
    exit 1
  fi
done
relax_script_test=false
if [ "$EVENT_NAME" = "pull_request" ]; then
  if [ "$PR_AUTHOR" = "renovate[bot]" ] || [ "$PR_AUTHOR" = "dependabot[bot]" ]; then
    relax_script_test=true
  fi
fi
script_test_failed=false
for result in "$SCRIPT_TEST_1_RESULT" "$SCRIPT_TEST_2_RESULT" "$SCRIPT_TEST_3_RESULT"; do
  if [ "$result" != "success" ] && [ "$result" != "skipped" ]; then
    script_test_failed=true
  fi
done
if [ "$script_test_failed" = true ]; then
  if [ "$relax_script_test" = true ]; then
    echo "::warning::bot の依存更新 PR のため script-test の結果を集約の失敗に含めません（$results）"
  else
    echo "::error::検査ジョブが成功していません（$results）"
    exit 1
  fi
fi
EOF
)"
want verify-check-results-run "$VERIFY" '.jobs.verify.steps[] | select(.name == "Check results") | .run' "$CHECK_RESULTS_RUN"
want verify-aggregate-needs "$VERIFY" '.jobs.verify.needs | sort' '[lint, script-test-1, script-test-2, script-test-3, static, test]'
want verify-check-results-env "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | .env | (.STATIC_RESULT == "${{ needs.static.result }}" and .LINT_RESULT == "${{ needs.lint.result }}" and .TEST_RESULT == "${{ needs.test.result }}" and .EVENT_NAME == "${{ github.event_name }}" and .PR_AUTHOR == "${{ github.event.pull_request.user.login }}" and .SCRIPT_TEST_1_RESULT == "${{ needs['"'"'script-test-1'"'"'].result }}" and .SCRIPT_TEST_2_RESULT == "${{ needs['"'"'script-test-2'"'"'].result }}" and .SCRIPT_TEST_3_RESULT == "${{ needs['"'"'script-test-3'"'"'].result }}" and ((keys | sort | join(",")) == "EVENT_NAME,LINT_RESULT,PR_AUTHOR,SCRIPT_TEST_1_RESULT,SCRIPT_TEST_2_RESULT,SCRIPT_TEST_3_RESULT,STATIC_RESULT,TEST_RESULT"))' 'true'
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
want verify-needs "$VERIFY" '.jobs.verify.needs' '[static, lint, test, script-test-1, script-test-2, script-test-3]'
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

# skip=false のとき従来の検査・skip=true のとき代替の検査が動くことは run の厳密一致で pin する。部分一致では env の値の変更・
# || true の追加・Detect の出力の差し替え（要求文字列はコメントに残す）で clippy・nextest を抜けられる。env（キー集合と値）と無効化キー（if/shell/working-directory/continue-on-error）の不在も pin する。
want_step_run_exact() { local got; got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .run])[0] | @base64' "$VERIFY")"; [[ "$got" == "$4" ]] || failures+=("$1: run does not exactly match the pinned shape"); }
want_step_env_exact() { local got; got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .env])[0] // {} | ((.DOCS_ONLY_SKIP == "${{ steps.docs_only.outputs.skip }}") and ((keys | length) == 1))' "$VERIFY")"; [[ "$got" == "true" ]] || failures+=("$1: env is not exactly {DOCS_ONLY_SKIP: steps.docs_only.outputs.skip}"); }
want_step_no_disable_keys() { local got; got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP))])[0] | (has("if") or has("shell") or has("working-directory") or has("continue-on-error"))' "$VERIFY")"; [[ "$got" == "false" ]] || failures+=("$1: disabling key present (if/shell/working-directory/continue-on-error)"); }
want_step_run_exact verify-lint-verify-run-exact lint 'Verify (mise run verify-lint)' 'aWYgW1sgIiRET0NTX09OTFlfU0tJUCIgPT0gInRydWUiIF1dOyB0aGVuCiAgbWlzZSBydW4gZm10LWNoZWNrCiAgbWlzZSBydW4gdG9vbGNoYWluLWNoZWNrCiAgbWlzZSBydW4gaGstdmFsaWRhdGUKZWxzZQogIG1pc2UgcnVuIHZlcmlmeS1saW50CmZpCg=='; want_step_run_exact verify-test-verify-run-exact test 'Verify (mise run test)' 'bWlzZSBydW4gdGVzdA=='; want_step_run_exact verify-lint-detect-run-exact lint 'Detect docs-only changes' 'c2NyaXB0X2ZpbGU9IiQobWt0ZW1wKSIKaWYgZ2l0IHNob3cgIiRCQVNFX1NIQTpzY3JpcHRzL2NpLWRvY3Mtb25seS1jaGFuZ2VzIiA+IiRzY3JpcHRfZmlsZSIgMj4vZGV2L251bGw7IHRoZW4KICAjIEhFQUQg44GvIGFjdGlvbnMvY2hlY2tvdXQg44GM5Y+W44Gj44Gm44GN44Gf44Oe44O844K457WQ5p6c44CCYmFzZS4uLmhlYWQg44Gu5beu5YiG44GvIFBSIOWBtOOBrgogICMg5bqn5qiZ44Gn44CB5qSc5p+744GZ44KL44OE44Oq44O844Go44Ga44KM44GG44KL44Gf44KB44CBc2NyaXB0IOWBtOOBp+ODnuODvOOCuOe1kOaenOOBqOOBrueFp+WQiOOCguihjOOBhuOAggogIGJhc2ggIiRzY3JpcHRfZmlsZSIgXAogICAgLS1ldmVudC1uYW1lICIkRVZFTlRfTkFNRSIgXAogICAgLS1iYXNlLXNoYSAiJEJBU0VfU0hBIiBcCiAgICAtLWhlYWQtc2hhICIkSEVBRF9TSEEiIFwKICAgIC0tbWVyZ2Utc2hhICIkKGdpdCByZXYtcGFyc2UgSEVBRCkiID4+ICIkR0lUSFVCX09VVFBVVCIKZWxzZQogIGVjaG8gImNpLWRvY3Mtb25seS1jaGFuZ2VzOiBiYXNlIOOBqyBzY3JpcHQg44GM54Sh44GE44Gf44KBIGZ1bGwg5a6f6KGM44Gr5YCS44GZIiA+JjIKICBlY2hvICJza2lwPWZhbHNlIiA+PiAiJEdJVEhVQl9PVVRQVVQiCmZpCg=='; want_step_run_exact verify-test-detect-run-exact test 'Detect docs-only changes' 'c2NyaXB0X2ZpbGU9IiQobWt0ZW1wKSIKaWYgZ2l0IHNob3cgIiRCQVNFX1NIQTpzY3JpcHRzL2NpLWRvY3Mtb25seS1jaGFuZ2VzIiA+IiRzY3JpcHRfZmlsZSIgMj4vZGV2L251bGw7IHRoZW4KICAjIEhFQUQg44GvIGFjdGlvbnMvY2hlY2tvdXQg44GM5Y+W44Gj44Gm44GN44Gf44Oe44O844K457WQ5p6c44CCYmFzZS4uLmhlYWQg44Gu5beu5YiG44GvIFBSIOWBtOOBrgogICMg5bqn5qiZ44Gn44CB5qSc5p+744GZ44KL44OE44Oq44O844Go44Ga44KM44GG44KL44Gf44KB44CBc2NyaXB0IOWBtOOBp+ODnuODvOOCuOe1kOaenOOBqOOBrueFp+WQiOOCguihjOOBhuOAggogIGJhc2ggIiRzY3JpcHRfZmlsZSIgXAogICAgLS1ldmVudC1uYW1lICIkRVZFTlRfTkFNRSIgXAogICAgLS1iYXNlLXNoYSAiJEJBU0VfU0hBIiBcCiAgICAtLWhlYWQtc2hhICIkSEVBRF9TSEEiIFwKICAgIC0tbWVyZ2Utc2hhICIkKGdpdCByZXYtcGFyc2UgSEVBRCkiID4+ICIkR0lUSFVCX09VVFBVVCIKZWxzZQogIGVjaG8gImNpLWRvY3Mtb25seS1jaGFuZ2VzOiBiYXNlIOOBqyBzY3JpcHQg44GM54Sh44GE44Gf44KBIGZ1bGwg5a6f6KGM44Gr5YCS44GZIiA+JjIKICBlY2hvICJza2lwPWZhbHNlIiA+PiAiJEdJVEhVQl9PVVRQVVQiCmZpCg=='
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

# 陰性: env の値の変更・|| true の追加・Detect の出力の差し替えは pin を外さなければならない（主張する条件では絶対に失敗しない test にしない）。
vd="$(mktemp -d)"
sed 's|DOCS_ONLY_SKIP: \${{ steps.docs_only.outputs.skip }}|DOCS_ONLY_SKIP: "true"|' "$VERIFY" >"$vd/env.yml"; JOB=lint STEP='Verify (mise run verify-lint)' yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .env])[0] | ((.DOCS_ONLY_SKIP == "${{ steps.docs_only.outputs.skip }}") and ((keys | length) == 1))' "$vd/env.yml" | grep -qx false || failures+=("lint Verify の env の値の変更を見逃す")
sed 's|if \[\[ "\$DOCS_ONLY_SKIP" == "true" \]\]; then|if [[ "\$DOCS_ONLY_SKIP" == "true" ]] \|\| true; then|' "$VERIFY" >"$vd/ortrue.yml"; got="$(JOB=lint STEP='Verify (mise run verify-lint)' yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .run])[0] | @base64' "$vd/ortrue.yml")"; [[ "$got" != 'aWYgW1sgIiRET0NTX09OTFlfU0tJUCIgPT0gInRydWUiIF1dOyB0aGVuCiAgbWlzZSBydW4gZm10LWNoZWNrCiAgbWlzZSBydW4gdG9vbGNoYWluLWNoZWNrCiAgbWlzZSBydW4gaGstdmFsaWRhdGUKZWxzZQogIG1pc2UgcnVuIHZlcmlmeS1saW50CmZpCg==' ]] || failures+=("lint Verify の run への || true 追加を見逃す")
yq '(.jobs.lint.steps[] | select(.id == "docs_only")).run = "echo \"skip=true\" >> \"\$GITHUB_OUTPUT\"\n# git show \"\$BASE_SHA:scripts/ci-docs-only-changes\"\n# --merge-sha \"\$(git rev-parse HEAD)\""' "$VERIFY" >"$vd/detect.yml"; got="$(JOB=lint STEP='Detect docs-only changes' yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .run])[0] | @base64' "$vd/detect.yml" 2>/dev/null)"; [[ "$got" != 'c2NyaXB0X2ZpbGU9IiQobWt0ZW1wKSIKaWYgZ2l0IHNob3cgIiRCQVNFX1NIQTpzY3JpcHRzL2NpLWRvY3Mtb25seS1jaGFuZ2VzIiA+IiRzY3JpcHRfZmlsZSIgMj4vZGV2L251bGw7IHRoZW4KICAjIEhFQUQg44GvIGFjdGlvbnMvY2hlY2tvdXQg44GM5Y+W44Gj44Gm44GN44Gf44Oe44O844K457WQ5p6c44CCYmFzZS4uLmhlYWQg44Gu5beu5YiG44GvIFBSIOWBtOOBrgogICMg5bqn5qiZ44Gn44CB5qSc5p+744GZ44KL44OE44Oq44O844Go44Ga44KM44GG44KL44Gf44KB44CBc2NyaXB0IOWBtOOBp+ODnuODvOOCuOe1kOaenOOBqOOBrueFp+WQiOOCguihjOOBhuOAggogIGJhc2ggIiRzY3JpcHRfZmlsZSIgXAogICAgLS1ldmVudC1uYW1lICIkRVZFTlRfTkFNRSIgXAogICAgLS1iYXNlLXNoYSAiJEJBU0VfU0hBIiBcCiAgICAtLWhlYWQtc2hhICIkSEVBRF9TSEEiIFwKICAgIC0tbWVyZ2Utc2hhICIkKGdpdCByZXYtcGFyc2UgSEVBRCkiID4+ICIkR0lUSFVCX09VVFBVVCIKZWxzZQogIGVjaG8gImNpLWRvY3Mtb25seS1jaGFuZ2VzOiBiYXNlIOOBqyBzY3JpcHQg44GM54Sh44GE44Gf44KBIGZ1bGwg5a6f6KGM44Gr5YCS44GZIiA+JjIKICBlY2hvICJza2lwPWZhbHNlIiA+PiAiJEdJVEhVQl9PVVRQVVQiCmZpCg==' ]] || failures+=("Detect の出力の差し替えを見逃す"); rm -rf "$vd"

# ジョブレベルの面（defaults.run.shell の true 系は run: を空転させ、job env の BASH_ENV は run: の前に source される、container/services は実行環境を差し替える）とトップレベル env のキー集合を pin する。continue-on-error は式形式（${{ true }}）でも効くため has() の不在で見る。
JOB_FACET_EXPR='(((.defaults // null) == null) and ((.env // null) == null) and ((.container // null) == null) and ((.services // null) == null) and ((.permissions // null) == null) and (has("continue-on-error") | not))'
# lint / test はジョブの env に CARGO_TARGET_DIR を 1 つだけ持つ（下の mbx-<job>-env が固定する）。ほかの面は static と同じ。
JOB_FACET_EXPR_NOENV='(((.defaults // null) == null) and ((.container // null) == null) and ((.services // null) == null) and ((.permissions // null) == null) and (has("continue-on-error") | not))'
# lint / test と nightly.yml の test のジョブの env は CARGO_TARGET_DIR だけ（mbx-<job>-env と nightly-test-env が固定する）。
MBX_JOB_ENV_OK='.env | (.CARGO_TARGET_DIR == "${{ github.workspace }}/target" and ((keys | sort | join(",")) == "CARGO_TARGET_DIR"))'
want verify-static-job-facets "$VERIFY" ".jobs.static | $JOB_FACET_EXPR" 'true'; for job in lint test; do want "verify-${job}-job-facets" "$VERIFY" ".jobs.${job} | $JOB_FACET_EXPR_NOENV" 'true'; done
for job in script-test-1 script-test-2 script-test-3; do want "verify-${job}-job-facets" "$VERIFY" ".jobs[\"${job}\"] | $JOB_FACET_EXPR" 'true'; done
want verify-top-level-env-keys "$VERIFY" '.env | keys | sort | join(",")' 'CARGO_HTTP_MULTIPLEXING,CARGO_INCREMENTAL,CARGO_NET_RETRY,CARGO_PROFILE_DEV_DEBUG,CARGO_PROFILE_TEST_DEBUG,CARGO_TARGET_DIR'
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
MBX_ACTION_STEP_OK='(.uses == "jdx/mr-boxington-action@v1.10.0" and .id == "mbx" and ((has("env")) | not) and ((has("continue-on-error")) | not) and ((has("shell")) | not) and ((has("working-directory")) | not) and .with["cache-key-suffix"] == "${{ github.job }}" and .with["cache-generation"] == "v1-${{ github.job }}" and .with.incremental == false and ((.with | keys | sort | join(",")) == "cache-generation,cache-key-suffix,incremental"))'
MBX_JOB_NO_CACHE='[.steps[]? | select((.uses? // "") | downcase | test("^actions/cache"))] | length'
for job in lint test; do
  want "mbx-${job}-env" "$VERIFY" ".jobs.${job} | $MBX_JOB_ENV_OK" 'true'
  want "mbx-${job}-action" "$VERIFY" "$(mbx_action_step "$job")"' | '"$MBX_ACTION_STEP_OK" 'true'
  want "mbx-${job}-no-actions-cache" "$VERIFY" ".jobs.${job} | $MBX_JOB_NO_CACHE" '0'
  want "mbx-${job}-report-no-mbx-env" "$VERIFY" '[.jobs.'"$job"'.steps[] | select(.name == "Report mbx cache state") | .env | keys[] | select(test("^MBX_"))] | length' '0'
done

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
NIGHTLY_TEST_ORDER='Checkout > Install Linux native dependencies for client builds > Setup mise (official action) > Assert mise version > Trust project config > Setup mbx cache (mr-boxington-action) > Report mbx cache state > Fetch dependencies > Verify (mise run verify-test)'
NIGHTLY_TEST_ACTION="$(mbx_action_step test)"' | ('"$MBX_ACTION_STEP_OK"' and ((has("if")) | not))'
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
yq '.jobs.coverage.steps += [{"name": "x", "uses": "jdx/mr-boxington-action@v1.10.0"}]' "$VERIFY" >"$vt/other.yml"; expect_detected "coverage に Action" "$vt/other.yml" "$MBX_ACTION_JOBS" "lint,test"
awk '/^  pr-size:$/ { t=1 } t && /^    steps:$/ { print; print "      - name: x"; print "        uses: *mbx_uses"; t=0; next } /^        uses: jdx\/mr-boxington-action@v1\.10\.0$/ && !a { print "        uses: &mbx_uses jdx/mr-boxington-action@v1.10.0"; a=1; next } { print }' "$VERIFY" >"$vt/alias.yml"; expect_detected "pr-size のエイリアス経由の Action" "$vt/alias.yml" "$MBX_ACTION_JOBS" "lint,test"
yq '(.jobs.lint.steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").with.save-on-pull-request) = true' "$VERIFY" >"$vt/save.yml"; expect_detected "lint の save-on-pull-request" "$vt/save.yml" "$(mbx_action_step lint)"' | '"$MBX_ACTION_STEP_OK" "true"
yq 'del(.jobs.lint.env)' "$VERIFY" >"$vt/noenv.yml"; expect_detected "lint の env の削除" "$vt/noenv.yml" '.jobs.lint | '"$MBX_JOB_ENV_OK" "true"
yq '(.jobs.test.steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").env) = {"MBX_GC_AUTO": "0"}' "$VERIFY" >"$vt/stepenv.yml"; expect_detected "Action のステップへの env" "$vt/stepenv.yml" "$(mbx_action_step test)"' | '"$MBX_ACTION_STEP_OK" "true"
yq '(.jobs.test.steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").if) = false' "$NIGHTLY" >"$vt/nightly-if.yml"; expect_detected "nightly の Action のステップへの if" "$vt/nightly-if.yml" "$NIGHTLY_TEST_ACTION" "true"
yq 'del(.jobs.lint.steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").with["cache-generation"])' "$VERIFY" >"$vt/gen.yml"; expect_detected "lint の cache-generation の削除" "$vt/gen.yml" "$(mbx_action_step lint)"' | '"$MBX_ACTION_STEP_OK" "true"
rm -rf "$vt"

# --- verify.yml: script-test を 3 ジョブに分けて並列に走らせる（Issue #1160） ---
# 3 ジョブの steps は --shard <m>/3 の <m> だけが違い、ほかは同じ形である。キーの並びは比べない（yq でキーを並べ替えてから
# JSON で照合する）。ステップの削除・順序の変更・無効化キー（if・continue-on-error）の付加・cargo のキャッシュの復元は、形のずれとして検出できる。
SORT_KEYS='explode(.) | (..) |= (if tag == "!!map" then (to_entries | sort_by(.key) | from_entries) else . end)'
SCRIPT_TEST_STEPS="$(yq -o=json -I=0 "$SORT_KEYS" - <<'EOF'
- name: Checkout
  uses: actions/checkout@v7.0.1
  with:
    fetch-depth: 0
    persist-credentials: false
- name: Setup mise (official action)
  uses: jdx/mise-action@v5.5.0
  with:
    version: v2026.12.0
    install: true
    install_args: --locked
    cache: false
- name: Assert mise version
  run: bash scripts/assert-mise-version.sh 2026.12.0
- name: Trust project config
  run: mise trust
- name: Verify (mise run script-test)
  run: mise run script-test -- --shard 1/3
EOF
)"
want_json() {
  # want_json <name> <file> <yq-expression> <expected-json>
  local got
  got="$(yq -o=json -I=0 "$3" "$2")"
  [[ "$got" == "$4" ]] || failures+=("$1: got $got, want $4")
}
for m in 1 2 3; do
  job="script-test-$m"
  want "verify-${job}-name" "$VERIFY" ".jobs[\"$job\"].name" "script-test ($m/3)"
  want "verify-${job}-if" "$VERIFY" ".jobs[\"$job\"][\"if\"]" "$TEST_DYNAMIC_IF"
  want "verify-${job}-needs" "$VERIFY" ".jobs[\"$job\"].needs" '[dynamic-ci]'
  want "verify-${job}-runs-on" "$VERIFY" ".jobs[\"$job\"][\"runs-on\"]" 'checklane-2vcpu-ubuntu-2404'
  want "verify-${job}-timeout" "$VERIFY" ".jobs[\"$job\"][\"timeout-minutes\"]" '15'
  want "verify-${job}-no-strategy" "$VERIFY" ".jobs[\"$job\"] | has(\"strategy\")" 'false'
  want "verify-${job}-no-cache-step" "$VERIFY" "[.jobs[\"$job\"].steps[]? | select((.uses // \"\") | test(\"^actions/cache\"))] | length" '0'
  want_json "verify-${job}-steps-exact" "$VERIFY" "$SORT_KEYS | .jobs[\"$job\"].steps" "${SCRIPT_TEST_STEPS/--shard 1\/3/--shard $m/3}"
done
want verify-script-test-steps-same "$VERIFY" \
  '[.jobs["script-test-1"].steps, .jobs["script-test-2"].steps, .jobs["script-test-3"].steps] | map(tojson | sub("--shard [0-9]+/[0-9]+"; "--shard <m>/<n>")) | unique | length' '1'

# 集約ジョブが needs の 6 ジョブの結果を伝えること: Check results の run を workflow から取り出し、結果の組合せを与えて実際に実行する。
# 人間の PR・push・workflow_dispatch では static が success で、lint / test / script-test の 5 ジョブが success か skipped のときだけ 0 になる。pull_request の author が
# renovate[bot] / dependabot[bot] のときだけ script-test の失敗・打ち切り・結果なしを 0 にし、static / lint / test の失敗は 1 のままにする。
aggregate_run="$(yq -r '.jobs.verify.steps[] | select(.name == "Check results") | .run' "$VERIFY")"
check_results() {
  # check_results <name> <want-rc> <event-name> <pr-author> <static> <lint> <test> <script-test-1> <script-test-2> <script-test-3>
  local name="$1" want_rc="$2" rc
  shift 2
  env -i PATH="$PATH" EVENT_NAME="$1" PR_AUTHOR="$2" STATIC_RESULT="$3" LINT_RESULT="$4" TEST_RESULT="$5" SCRIPT_TEST_1_RESULT="$6" SCRIPT_TEST_2_RESULT="$7" SCRIPT_TEST_3_RESULT="$8" bash -e -c "$aggregate_run" >/dev/null 2>&1; rc=$?
  [[ "$rc" == "$want_rc" ]] || failures+=("$name: exit $rc, want $want_rc")
}
check_results aggregate-all-success 0 pull_request hatai success success success success success success
check_results aggregate-dynamic-ci-skips-cargo-jobs 0 pull_request hatai success skipped skipped skipped skipped skipped
check_results aggregate-static-failure 1 pull_request hatai failure success success success success success
check_results aggregate-lint-failure 1 pull_request hatai success failure success success success success
check_results aggregate-test-failure 1 pull_request hatai success success failure success success success
check_results aggregate-script-test-1-failure 1 pull_request hatai success success success failure success success
check_results aggregate-script-test-2-cancelled 1 pull_request hatai success success success success cancelled success
check_results aggregate-script-test-3-empty 1 pull_request hatai success success success success success ''
check_results aggregate-renovate-script-test-failure 0 pull_request 'renovate[bot]' success success success failure success success
check_results aggregate-dependabot-script-test-cancelled 0 pull_request 'dependabot[bot]' success success success success cancelled success
check_results aggregate-renovate-script-test-empty 0 pull_request 'renovate[bot]' success success success success success ''
check_results aggregate-push-author-bot-script-test-failure 1 push 'dependabot[bot]' success success success failure success success
check_results aggregate-dispatch-author-bot-script-test-failure 1 workflow_dispatch 'renovate[bot]' success success success failure success success
check_results aggregate-bot-static-failure 1 pull_request 'renovate[bot]' failure success success success success success
check_results aggregate-bot-lint-failure 1 pull_request 'renovate[bot]' success failure success success success success
check_results aggregate-bot-test-failure 1 pull_request 'dependabot[bot]' success success failure success success success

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
