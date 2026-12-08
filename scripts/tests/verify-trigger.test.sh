#!/usr/bin/env bash
# verify.yml と security-scan.yml のトリガー構成の検査（Issue #1035）。
# yq でジョブごと・キーごとに照合する（ファイル全体の grep では、条件が
# 別のジョブに付け替えられても件数が同じで通ってしまうため）。
# 次の構成がそろわないと、ドラフト中の無駄な実行・main の検査欠け・
# PR での coverage 実行が残る:
#   1. pull_request の types に ready_for_review を含む 4 種
#   2. 全ジョブがドラフトの PR では起動しない（ジョブごとの if）
#   3. concurrency が PR では ref・push では sha でグループ化される
#   4. coverage が main での push と手動実行だけに絞られている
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
TYPES='[opened, synchronize, reopened, ready_for_review]'

# --- verify.yml: トリガーの types ---
want verify-types "$VERIFY" '.["on"].pull_request.types' "$TYPES"

# --- verify.yml: ジョブごとのドラフト抑止 ---
want verify-static-if "$VERIFY" '.jobs.static["if"]' "$DRAFT_IF"
want verify-lint-if "$VERIFY" '.jobs.lint["if"]' "$DRAFT_IF"
want verify-test-if "$VERIFY" '.jobs.test["if"]' "$DRAFT_IF"
want verify-aggregate-if "$VERIFY" '.jobs.verify["if"]' \
  "always() && ($DRAFT_IF)"
want verify-prsize-if "$VERIFY" '.jobs["pr-size"]["if"]' \
  "github.event_name == 'pull_request' && github.event.pull_request.draft == false"

# --- verify.yml: 集約ジョブが needs の結果を必ず伝える ---
want verify-check-results-present "$VERIFY" \
  '[.jobs.verify.steps[]? | select(.name == "Check results")] | length' '1'
want verify-check-results-no-if "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | has("if")' 'false'
want verify-check-results-run "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | .run | @base64' 'ZWNobyAic3RhdGljPSRTVEFUSUNfUkVTVUxUIGxpbnQ9JExJTlRfUkVTVUxUIHRlc3Q9JFRFU1RfUkVTVUxUIgpmb3IgcmVzdWx0IGluICIkU1RBVElDX1JFU1VMVCIgIiRMSU5UX1JFU1VMVCIgIiRURVNUX1JFU1VMVCI7IGRvCiAgaWYgWyAiJHJlc3VsdCIgIT0gInN1Y2Nlc3MiIF07IHRoZW4KICAgIGVjaG8gIjo6ZXJyb3I6OuaknOafu+OCuOODp+ODluOBjOaIkOWKn+OBl+OBpuOBhOOBvuOBm+OCk++8iHN0YXRpYz0kU1RBVElDX1JFU1VMVCBsaW50PSRMSU5UX1JFU1VMVCB0ZXN0PSRURVNUX1JFU1VMVO+8iSIKICAgIGV4aXQgMQogIGZpCmRvbmUK'
want verify-aggregate-needs "$VERIFY" '.jobs.verify.needs | sort' '[lint, static, test]'
want verify-check-results-env "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | .env | (.STATIC_RESULT == "${{ needs.static.result }}" and .LINT_RESULT == "${{ needs.lint.result }}" and .TEST_RESULT == "${{ needs.test.result }}" and ((keys | sort | join(",")) == "LINT_RESULT,STATIC_RESULT,TEST_RESULT"))' 'true'
want verify-check-results-no-coe "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | (."continue-on-error" // false)' 'false'
want verify-check-results-no-shell "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | has("shell")' 'false'
AGG_ENV_EXPR='.jobs.verify | (((.defaults.run.shell // null) == null) and (((.env // {}) | length) == 0) and ((."continue-on-error" // false) == false))'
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
want verify-needs "$VERIFY" '.jobs.verify.needs' '[static, lint, test]'
DOCS_SKIP_IF="steps.docs_only.outputs.skip != 'true'"
UPLOAD_IF="\${{ !cancelled() && steps.docs_only.outputs.skip != 'true' }}"
for job in lint test; do
  want "verify-${job}-checkout-depth" "$VERIFY" ".jobs.${job}.steps[0].with[\"fetch-depth\"] // \"null\"" '0'
  want_step_count "verify-${job}-docs-only-step" "$job" docs_only 1
  want_step_run_contains "verify-${job}-docs-only-base-version" "$job" "Detect docs-only changes" 'git show "$BASE_SHA:scripts/ci-docs-only-changes"'
  want_step_run_contains "verify-${job}-docs-only-fallback" "$job" "Detect docs-only changes" 'echo "skip=false" >> "$GITHUB_OUTPUT"'
  want_step_run_not_contains "verify-${job}-docs-only-no-pr-version" "$job" "Detect docs-only changes" "bash scripts/ci-docs-only-changes"
  want_step_run_contains "verify-${job}-docs-only-merge-sha" "$job" "Detect docs-only changes" '--merge-sha "$(git rev-parse HEAD)"'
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
want_step_if verify-test-always-verify test 'Verify (mise run verify-test)' 'null'
want_step_run_contains verify-lint-docs-only-alternative-fmt lint 'Verify (mise run verify-lint)' 'mise run fmt-check'
want_step_run_contains verify-lint-docs-only-alternative-hk lint 'Verify (mise run verify-lint)' 'mise run hk-validate'
want_step_run_contains verify-test-docs-only-alternative test 'Verify (mise run verify-test)' 'mise run script-test'
# skip=false のとき従来の検査（clippy を含む verify-lint / nextest を含む verify-test）が動くこと、
# skip=true のとき代替の検査が動くこと、判定が両方の分岐につながっていることを pin する。
want_step_run_contains verify-lint-full-command lint 'Verify (mise run verify-lint)' 'mise run verify-lint'
want_step_run_contains verify-test-full-command test 'Verify (mise run verify-test)' 'mise run verify-test'
want_step_run_contains verify-lint-branch lint 'Verify (mise run verify-lint)' 'if [[ "$DOCS_ONLY_SKIP" == "true" ]]'
want_step_run_contains verify-test-branch test 'Verify (mise run verify-test)' 'if [[ "$DOCS_ONLY_SKIP" == "true" ]]'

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
