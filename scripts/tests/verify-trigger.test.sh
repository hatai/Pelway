#!/usr/bin/env bash
# verify.yml と security-scan.yml のトリガー構成の検査（Issue #1035）。
# yq でジョブごと・キーごとに照合する（ファイル全体の grep では、条件が
# 別のジョブに付け替えられても件数が同じで通ってしまうため）。
# 次の構成がそろわないと、ドラフト中の無駄な実行・main の検査欠け・
# PR での coverage 実行が残る:
#   1. pull_request の types に ready_for_review を含む 4 種
#   2. 検査ジョブがドラフトの PR では起動しない（ジョブごとの if）
#   3. concurrency が PR では ref・push では sha でグループ化される
#   4. coverage が main での push と手動実行だけに絞られている
#   5. script-test が 3 ジョブに分かれ（Issue #1160）、集約ジョブが 6 ジョブの結果を伝える
#   6. mbx 試行の影ジョブ（lint / test）が集約の対象外で、Action と PR での保存が試行に閉じる
# 1〜4 がそろわないと上記の状態が残り、5 がそろわないと script-test の失敗が必須チェックに伝わらないか
# script-test が 2 回走り、6 がそろわないと試行の測定が本体の検査やキャッシュに混ざる。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VERIFY="$ROOT/.github/workflows/verify.yml"
SECSCAN="$ROOT/.github/workflows/security-scan.yml"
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
for result in "$LINT_RESULT" "$TEST_RESULT" "$SCRIPT_TEST_1_RESULT" "$SCRIPT_TEST_2_RESULT" "$SCRIPT_TEST_3_RESULT"; do
  if [ "$result" != "success" ] && [ "$result" != "skipped" ]; then
    echo "::error::検査ジョブが成功していません（$results）"
    exit 1
  fi
done
EOF
)"
want verify-check-results-run "$VERIFY" '.jobs.verify.steps[] | select(.name == "Check results") | .run' "$CHECK_RESULTS_RUN"
want verify-aggregate-needs "$VERIFY" '.jobs.verify.needs | sort' '[lint, script-test-1, script-test-2, script-test-3, static, test]'
want verify-check-results-env "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | .env | (.STATIC_RESULT == "${{ needs.static.result }}" and .LINT_RESULT == "${{ needs.lint.result }}" and .TEST_RESULT == "${{ needs.test.result }}" and .SCRIPT_TEST_1_RESULT == "${{ needs['"'"'script-test-1'"'"'].result }}" and .SCRIPT_TEST_2_RESULT == "${{ needs['"'"'script-test-2'"'"'].result }}" and .SCRIPT_TEST_3_RESULT == "${{ needs['"'"'script-test-3'"'"'].result }}" and ((keys | sort | join(",")) == "LINT_RESULT,SCRIPT_TEST_1_RESULT,SCRIPT_TEST_2_RESULT,SCRIPT_TEST_3_RESULT,STATIC_RESULT,TEST_RESULT"))' 'true'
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
    'Restore cargo registry cache' \
    'Restore build cache' \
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
JOB_FACET_EXPR='(((.defaults // null) == null) and ((.env // null) == null) and ((.container // null) == null) and ((.services // null) == null) and ((.permissions // null) == null) and (has("continue-on-error") | not))'; for job in static lint test script-test-1 script-test-2 script-test-3; do want "verify-${job}-job-facets" "$VERIFY" ".jobs[\"${job}\"] | $JOB_FACET_EXPR" 'true'; done
want verify-top-level-env-keys "$VERIFY" '.env | keys | sort | join(",")' 'CARGO_HTTP_MULTIPLEXING,CARGO_INCREMENTAL,CARGO_NET_RETRY,CARGO_PROFILE_DEV_DEBUG,CARGO_PROFILE_TEST_DEBUG,CARGO_TARGET_DIR,MISE_RUST_MR_BOXINGTON'
vb="$(mktemp -d)"; yq '.jobs.lint.defaults.run.shell = "true"' "$VERIFY" >"$vb/a.yml"; [[ "$(yq -r ".jobs.lint | $JOB_FACET_EXPR" "$vb/a.yml")" == "false" ]] || failures+=("lint の defaults.run.shell の追加を見逃す"); yq '.jobs.test.env.BASH_ENV = "/tmp/x"' "$VERIFY" >"$vb/b.yml"; [[ "$(yq -r ".jobs.test | $JOB_FACET_EXPR" "$vb/b.yml")" == "false" ]] || failures+=("test の job env の追加を見逃す"); yq '.jobs.lint.container.image = "x"' "$VERIFY" >"$vb/c.yml"; [[ "$(yq -r ".jobs.lint | $JOB_FACET_EXPR" "$vb/c.yml")" == "false" ]] || failures+=("lint の container の追加を見逃す"); yq '(.jobs.lint.steps[] | select(.id == "docs_only"))."continue-on-error" = "${{ true }}"' "$VERIFY" >"$vb/d.yml"; got="$(JOB=lint STEP='Detect docs-only changes' yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP))])[0] | (has("if") or has("shell") or has("working-directory") or has("continue-on-error"))' "$vb/d.yml")"; [[ "$got" == "true" ]] || failures+=("式形式の continue-on-error を見逃す"); rm -rf "$vb"


# --- verify.yml: Issue #1155 の試行の影ジョブ lint / test (mbx trial) ---
# 集約の対象外（verify-aggregate-needs が固定する）。jdx/mr-boxington-action は 2 つの影ジョブにだけ置く。
# 検査の中身は本体ジョブと同じにし、キャッシュの段と記録用の Report だけを足す。
TRIAL_BRANCH='agent/1155-mr-boxington-ci-trial'
TRIAL_IF="github.event_name != 'pull_request' || github.event.pull_request.draft == false || github.head_ref == '$TRIAL_BRANCH'"
TRIAL_SAVE_ON_PR="\${{ github.head_ref == '$TRIAL_BRANCH' }}"
MBX_ACTION_JOBS='[explode(.) | .jobs | to_entries[] | .key + "=" + ([.value.steps[]? | (., .parallel[]?) | select((.uses? // "") | downcase | test("mr-boxington-action")) | .uses] | join(","))] | map(select(test("=.+"))) | map(split("=")[0]) | sort | join(",")'
want mbx-action-jobs "$VERIFY" "$MBX_ACTION_JOBS" 'lint-mbx-trial,test-mbx-trial'

step_json() { JOB="$2" STEP="$3" yq -o=json -I=0 'sort_keys(..) | .jobs[env(JOB)].steps[] | select(.name == env(STEP))' "$1" 2>/dev/null; }

for job in lint-mbx-trial test-mbx-trial; do
  case "$job" in
    lint-mbx-trial)
      base_job=lint
      display_name='lint (mbx trial)'
      verify_step='Verify (mise run verify-lint)'
      runner='checklane-2vcpu-ubuntu-2404'
      ;;
    test-mbx-trial)
      base_job='test'
      display_name='test (mbx trial)'
      verify_step='Verify (mise run test)'
      runner='checklane-4vcpu-ubuntu-2404'
      ;;
  esac
  want "${job}-present" "$VERIFY" ".jobs[\"$job\"] | (.name == \"$display_name\" and has(\"steps\"))" 'true'
  want "${job}-no-needs" "$VERIFY" ".jobs[\"$job\"] | (has(\"steps\") and ((has(\"needs\")) | not))" 'true'
  want "${job}-if" "$VERIFY" ".jobs[\"$job\"][\"if\"]" "$TRIAL_IF"
  want "${job}-runs-on" "$VERIFY" ".jobs[\"$job\"][\"runs-on\"]" "$runner"
  want "${job}-timeout" "$VERIFY" ".jobs[\"$job\"][\"timeout-minutes\"]" '30'
  want "${job}-env" "$VERIFY" ".jobs[\"$job\"].env | (.CARGO_TARGET_DIR == \"\${{ github.workspace }}/target\" and ((keys | sort | join(\",\")) == \"CARGO_TARGET_DIR\"))" 'true'

  action_expr="explode(.) | .jobs[\"$job\"].steps[]? | select((.uses? // \"\") | downcase | test(\"mr-boxington-action\"))"
  want "${job}-action-ref" "$VERIFY" "$action_expr | .uses" 'jdx/mr-boxington-action@v1.10.0'
  want "${job}-action-with" "$VERIFY" "$action_expr | .with | (.[\"cache-key-suffix\"] == \"\${{ github.job }}\" and .[\"cache-generation\"] == \"trial-1155-\${{ github.job }}\" and .incremental == true and .[\"save-on-pull-request\"] == \"$TRIAL_SAVE_ON_PR\" and ((keys | sort | join(\",\")) == \"cache-generation,cache-key-suffix,incremental,save-on-pull-request\"))" 'true'
  action_step_expr="explode(.) | .jobs[\"$job\"].steps[] | select(.name == \"Setup mbx cache (mr-boxington-action)\")"
  want "${job}-action-id" "$VERIFY" "$action_step_expr | .id" 'mbx'
  want "${job}-action-no-extra" "$VERIFY" "$action_step_expr | (has(\"env\") or has(\"shell\") or has(\"working-directory\") or has(\"continue-on-error\"))" 'false'
  want_step_if "${job}-action-skip" "$job" 'Setup mbx cache (mr-boxington-action)' "$DOCS_SKIP_IF"
  want_step_if "${job}-report-skip" "$job" 'Report mbx cache state' "$DOCS_SKIP_IF"
  want "${job}-checkout-depth" "$VERIFY" ".jobs[\"$job\"].steps[0].with[\"fetch-depth\"] // \"null\"" '0'
  want_step_count "${job}-docs-only-step" "$job" docs_only 1
  for step in 'Install Linux native dependencies for client builds' 'Fetch dependencies'; do
    want_step_if "${job}-conditional-${step//[^A-Za-z0-9]/_}" "$job" "$step" "$DOCS_SKIP_IF"
  done
  for step in 'Setup mise (official action)' 'Assert mise version' 'Trust project config'; do
    want_step_if "${job}-always-${step//[^A-Za-z0-9]/_}" "$job" "$step" 'null'
  done
  if [[ "$job" == test-mbx-trial ]]; then
    want_step_if "${job}-conditional-verify" "$job" "$verify_step" "$DOCS_SKIP_IF"
  else
    want_step_if "${job}-always-verify" "$job" "$verify_step" 'null'
  fi
  if [[ "$job" == lint-mbx-trial ]]; then
    want_step_no_disable_keys "${job}-verify-no-disable-keys" "$job" "$verify_step"
  fi
  want_step_no_disable_keys "${job}-detect-no-disable-keys" "$job" 'Detect docs-only changes'

  # 検査の中身は、キャッシュの段と記録用の Report を除いて本体ジョブと同じにする。定数を複製せず、
  # ステップ全体を正規化した JSON で比べる。test の Trunk へのアップロードは測定対象ではないため影ジョブに置かない。
  for step in 'Checkout' 'Detect docs-only changes' 'Install Linux native dependencies for client builds' 'Setup mise (official action)' 'Assert mise version' 'Trust project config' 'Fetch dependencies' "$verify_step"; do
    a="$(step_json "$VERIFY" "$base_job" "$step")"; b="$(step_json "$VERIFY" "$job" "$step")"
    [[ -n "$b" && "$a" == "$b" ]] || failures+=("${job}-step-same-as-${base_job}: '$step' が ${base_job} と違う")
  done

  report_expr=".jobs[\"$job\"].steps[] | select(.name == \"Report mbx cache state\")"
  want "${job}-report-env" "$VERIFY" "$report_expr | .env | (.TRIAL_MBX_VERSION == \"\${{ steps.mbx.outputs.mbx-version }}\" and .TRIAL_CACHE_HIT == \"\${{ steps.mbx.outputs.cache-hit }}\" and .TRIAL_CACHE_SAVE == \"\${{ steps.mbx.outputs.cache-save-eligible }}\" and .TRIAL_CACHE_SAVE_REASON == \"\${{ steps.mbx.outputs.cache-save-reason }}\" and .TRIAL_CACHE_KEY == \"\${{ steps.mbx.outputs.cache-primary-key }}\" and ((keys | sort | join(\",\")) == \"TRIAL_CACHE_HIT,TRIAL_CACHE_KEY,TRIAL_CACHE_SAVE,TRIAL_CACHE_SAVE_REASON,TRIAL_MBX_VERSION\"))" 'true'
  want_step_run_contains "${job}-report-run" "$job" 'Report mbx cache state' 'mbx=${TRIAL_MBX_VERSION} cache-hit=${TRIAL_CACHE_HIT} save=${TRIAL_CACHE_SAVE} (${TRIAL_CACHE_SAVE_REASON}) key=${TRIAL_CACHE_KEY}'

  expected_order="Checkout > Detect docs-only changes > Install Linux native dependencies for client builds > Setup mise (official action) > Assert mise version > Trust project config > Setup mbx cache (mr-boxington-action) > Report mbx cache state > Fetch dependencies > $verify_step"
  want "${job}-step-order" "$VERIFY" "[.jobs[\"$job\"].steps[].name] | join(\" > \")" "$expected_order"
done

# 陰性: 本体ジョブへの混入、ジョブ間で共有される cache-generation、Draft 条件の欠落、Action ステップへの env 付加を見逃さない。
expect_detected() { local got; got="$(yq -r "$3" "$2" 2>/dev/null)"; [[ -n "$got" && "$got" != "$4" ]] || failures+=("$1: 変異を検出しない（got $(printf '%q' "$got")）"); }
vt="$(mktemp -d)"
yq '.jobs.lint.steps += [{"name": "x", "uses": "jdx/mr-boxington-action@v1.10.0"}]' "$VERIFY" >"$vt/other.yml"; expect_detected "lint に Action" "$vt/other.yml" "$MBX_ACTION_JOBS" "lint-mbx-trial,test-mbx-trial"
yq '(.jobs["lint-mbx-trial"].steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").with["cache-generation"]) = "trial-1155"' "$VERIFY" >"$vt/generation.yml"; expect_detected "lint trial の cache-generation の変更" "$vt/generation.yml" 'explode(.) | .jobs["lint-mbx-trial"].steps[]? | select((.uses? // "") | downcase | test("mr-boxington-action")) | .with | (.["cache-key-suffix"] == "${{ github.job }}" and .["cache-generation"] == "trial-1155-${{ github.job }}" and .incremental == true and .["save-on-pull-request"] == "'"$TRIAL_SAVE_ON_PR"'" and ((keys | sort | join(",")) == "cache-generation,cache-key-suffix,incremental,save-on-pull-request"))' "true"
yq '.jobs["lint-mbx-trial"]["if"] = "github.event_name != '\''pull_request'\'' || github.event.pull_request.draft == false"' "$VERIFY" >"$vt/draft.yml"; expect_detected "lint trial の Draft 例外の削除" "$vt/draft.yml" '.jobs["lint-mbx-trial"]["if"]' "$TRIAL_IF"
yq '(.jobs["test-mbx-trial"].steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").env) = {"MBX_GC_AUTO": "0"}' "$VERIFY" >"$vt/stepenv.yml"; expect_detected "test trial の Action ステップへの env" "$vt/stepenv.yml" 'explode(.) | .jobs["test-mbx-trial"].steps[] | select(.name == "Setup mbx cache (mr-boxington-action)") | (has("env") or has("shell") or has("working-directory") or has("continue-on-error"))' "false"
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
  uses: jdx/mise-action@v5.4.0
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
# 6 ジョブすべてが success か skipped のときだけ 0 になる。script-test の失敗・打ち切り・結果なしの 3 ケースは、集約が
# script-test の 3 ジョブを読まない形だと 0 を返すので、検出できる。
aggregate_run="$(yq -r '.jobs.verify.steps[] | select(.name == "Check results") | .run' "$VERIFY")"
check_results() {
  # check_results <name> <want-rc> <static> <lint> <test> <script-test-1> <script-test-2> <script-test-3>
  local name="$1" want_rc="$2" rc
  shift 2
  env -i PATH="$PATH" STATIC_RESULT="$1" LINT_RESULT="$2" TEST_RESULT="$3" SCRIPT_TEST_1_RESULT="$4" SCRIPT_TEST_2_RESULT="$5" SCRIPT_TEST_3_RESULT="$6" bash -e -c "$aggregate_run" >/dev/null 2>&1; rc=$?
  [[ "$rc" == "$want_rc" ]] || failures+=("$name: exit $rc, want $want_rc")
}
check_results aggregate-all-success 0 success success success success success success
check_results aggregate-dynamic-ci-skips-cargo-jobs 0 success skipped skipped skipped skipped skipped
check_results aggregate-static-failure 1 failure success success success success success
check_results aggregate-lint-failure 1 success failure success success success success
check_results aggregate-test-failure 1 success success failure success success success
check_results aggregate-script-test-1-failure 1 success success success failure success success
check_results aggregate-script-test-2-cancelled 1 success success success success cancelled success
check_results aggregate-script-test-3-empty 1 success success success success success ''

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
