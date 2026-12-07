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
want verify-aggregate-no-defshell-env "$VERIFY" \
  '.jobs.verify | (((.defaults.run.shell // null) == null) and (((.env // {}) | length) == 0) and ((."continue-on-error" // false) == false))' 'true'
vb="$(mktemp -d)" && yq '.jobs.verify["continue-on-error"] = true' "$VERIFY" >"$vb/verify.yml" && [[ "$(yq -r '.jobs.verify | (((.defaults.run.shell // null) == null) and (((.env // {}) | length) == 0) and ((."continue-on-error" // false) == false))' "$vb/verify.yml")" == "false" ]] || failures+=("verify job の continue-on-error: true を見逃す"); rm -rf "$vb"

# --- verify.yml: coverage は main での push と手動実行だけ ---
want verify-coverage-if "$VERIFY" '.jobs.coverage["if"]' \
  "github.ref == 'refs/heads/main' && (github.event_name == 'push' || github.event_name == 'workflow_dispatch')"

# --- verify.yml: concurrency は PR では ref・push では sha でグループ化 ---
want verify-concurrency-group "$VERIFY" '.concurrency.group' \
  'verify-${{ github.event_name == '"'"'pull_request'"'"' && github.ref || github.sha }}'
want verify-concurrency-cancel "$VERIFY" '.concurrency["cancel-in-progress"]' 'true'

# --- verify.yml: coverage が pull-requests: write を持たない ---
want verify-coverage-no-pr-write "$VERIFY" '((.jobs.coverage.permissions? // .permissions? // {}) | .["pull-requests"])' 'null'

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
