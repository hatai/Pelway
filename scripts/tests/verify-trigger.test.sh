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
#   5. mbx 試行の影ジョブ（lint-mbx-trial）が集約の対象外で、jdx/mr-boxington-action と
#      save-on-pull-request はそこにだけ置かれ、検査の中身が lint と同じこと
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
want verify-check-results-run "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | .run | @base64' 'ZWNobyAic3RhdGljPSRTVEFUSUNfUkVTVUxUIGxpbnQ9JExJTlRfUkVTVUxUIHRlc3Q9JFRFU1RfUkVTVUxUIgppZiBbICIkU1RBVElDX1JFU1VMVCIgIT0gInN1Y2Nlc3MiIF07IHRoZW4KICBlY2hvICI6OmVycm9yOjrmpJzmn7vjgrjjg6fjg5bjgYzmiJDlip/jgZfjgabjgYTjgb7jgZvjgpPvvIhzdGF0aWM9JFNUQVRJQ19SRVNVTFQgbGludD0kTElOVF9SRVNVTFQgdGVzdD0kVEVTVF9SRVNVTFTvvIkiCiAgZXhpdCAxCmZpCmZvciByZXN1bHQgaW4gIiRMSU5UX1JFU1VMVCIgIiRURVNUX1JFU1VMVCI7IGRvCiAgaWYgWyAiJHJlc3VsdCIgIT0gInN1Y2Nlc3MiIF0gJiYgWyAiJHJlc3VsdCIgIT0gInNraXBwZWQiIF07IHRoZW4KICAgIGVjaG8gIjo6ZXJyb3I6OuaknOafu+OCuOODp+ODluOBjOaIkOWKn+OBl+OBpuOBhOOBvuOBm+OCk++8iHN0YXRpYz0kU1RBVElDX1JFU1VMVCBsaW50PSRMSU5UX1JFU1VMVCB0ZXN0PSRURVNUX1JFU1VMVO+8iSIKICAgIGV4aXQgMQogIGZpCmRvbmUK'
want verify-aggregate-needs "$VERIFY" '.jobs.verify.needs | sort' '[lint, static, test]'
want verify-check-results-env "$VERIFY" \
  '.jobs.verify.steps[] | select(.name == "Check results") | .env | (.STATIC_RESULT == "${{ needs.static.result }}" and .LINT_RESULT == "${{ needs.lint.result }}" and .TEST_RESULT == "${{ needs.test.result }}" and ((keys | sort | join(",")) == "LINT_RESULT,STATIC_RESULT,TEST_RESULT"))' 'true'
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
want verify-needs "$VERIFY" '.jobs.verify.needs' '[static, lint, test]'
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
want_step_if verify-test-always-verify test 'Verify (mise run verify-test)' 'null'

# skip=false のとき従来の検査・skip=true のとき代替の検査が動くことは run の厳密一致で pin する。部分一致では env の値の変更・
# || true の追加・Detect の出力の差し替え（要求文字列はコメントに残す）で clippy・nextest を抜けられる。env（キー集合と値）と無効化キー（if/shell/working-directory/continue-on-error）の不在も pin する。
want_step_run_exact() { local got; got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .run])[0] | @base64' "$VERIFY")"; [[ "$got" == "$4" ]] || failures+=("$1: run does not exactly match the pinned shape"); }
want_step_env_exact() { local got; got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .env])[0] // {} | ((.DOCS_ONLY_SKIP == "${{ steps.docs_only.outputs.skip }}") and ((keys | length) == 1))' "$VERIFY")"; [[ "$got" == "true" ]] || failures+=("$1: env is not exactly {DOCS_ONLY_SKIP: steps.docs_only.outputs.skip}"); }
want_step_no_disable_keys() { local got; got="$(JOB="$2" STEP="$3" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP))])[0] | (has("if") or has("shell") or has("working-directory") or has("continue-on-error"))' "$VERIFY")"; [[ "$got" == "false" ]] || failures+=("$1: disabling key present (if/shell/working-directory/continue-on-error)"); }
want_step_run_exact verify-lint-verify-run-exact lint 'Verify (mise run verify-lint)' 'aWYgW1sgIiRET0NTX09OTFlfU0tJUCIgPT0gInRydWUiIF1dOyB0aGVuCiAgbWlzZSBydW4gZm10LWNoZWNrCiAgbWlzZSBydW4gdG9vbGNoYWluLWNoZWNrCiAgbWlzZSBydW4gaGstdmFsaWRhdGUKZWxzZQogIG1pc2UgcnVuIHZlcmlmeS1saW50CmZpCg=='; want_step_run_exact verify-test-verify-run-exact test 'Verify (mise run verify-test)' 'aWYgW1sgIiRET0NTX09OTFlfU0tJUCIgPT0gInRydWUiIF1dOyB0aGVuCiAgbWlzZSBydW4gc2NyaXB0LXRlc3QKZWxzZQogIG1pc2UgcnVuIHZlcmlmeS10ZXN0CmZpCg=='; want_step_run_exact verify-lint-detect-run-exact lint 'Detect docs-only changes' 'c2NyaXB0X2ZpbGU9IiQobWt0ZW1wKSIKaWYgZ2l0IHNob3cgIiRCQVNFX1NIQTpzY3JpcHRzL2NpLWRvY3Mtb25seS1jaGFuZ2VzIiA+IiRzY3JpcHRfZmlsZSIgMj4vZGV2L251bGw7IHRoZW4KICAjIEhFQUQg44GvIGFjdGlvbnMvY2hlY2tvdXQg44GM5Y+W44Gj44Gm44GN44Gf44Oe44O844K457WQ5p6c44CCYmFzZS4uLmhlYWQg44Gu5beu5YiG44GvIFBSIOWBtOOBrgogICMg5bqn5qiZ44Gn44CB5qSc5p+744GZ44KL44OE44Oq44O844Go44Ga44KM44GG44KL44Gf44KB44CBc2NyaXB0IOWBtOOBp+ODnuODvOOCuOe1kOaenOOBqOOBrueFp+WQiOOCguihjOOBhuOAggogIGJhc2ggIiRzY3JpcHRfZmlsZSIgXAogICAgLS1ldmVudC1uYW1lICIkRVZFTlRfTkFNRSIgXAogICAgLS1iYXNlLXNoYSAiJEJBU0VfU0hBIiBcCiAgICAtLWhlYWQtc2hhICIkSEVBRF9TSEEiIFwKICAgIC0tbWVyZ2Utc2hhICIkKGdpdCByZXYtcGFyc2UgSEVBRCkiID4+ICIkR0lUSFVCX09VVFBVVCIKZWxzZQogIGVjaG8gImNpLWRvY3Mtb25seS1jaGFuZ2VzOiBiYXNlIOOBqyBzY3JpcHQg44GM54Sh44GE44Gf44KBIGZ1bGwg5a6f6KGM44Gr5YCS44GZIiA+JjIKICBlY2hvICJza2lwPWZhbHNlIiA+PiAiJEdJVEhVQl9PVVRQVVQiCmZpCg=='; want_step_run_exact verify-test-detect-run-exact test 'Detect docs-only changes' 'c2NyaXB0X2ZpbGU9IiQobWt0ZW1wKSIKaWYgZ2l0IHNob3cgIiRCQVNFX1NIQTpzY3JpcHRzL2NpLWRvY3Mtb25seS1jaGFuZ2VzIiA+IiRzY3JpcHRfZmlsZSIgMj4vZGV2L251bGw7IHRoZW4KICAjIEhFQUQg44GvIGFjdGlvbnMvY2hlY2tvdXQg44GM5Y+W44Gj44Gm44GN44Gf44Oe44O844K457WQ5p6c44CCYmFzZS4uLmhlYWQg44Gu5beu5YiG44GvIFBSIOWBtOOBrgogICMg5bqn5qiZ44Gn44CB5qSc5p+744GZ44KL44OE44Oq44O844Go44Ga44KM44GG44KL44Gf44KB44CBc2NyaXB0IOWBtOOBp+ODnuODvOOCuOe1kOaenOOBqOOBrueFp+WQiOOCguihjOOBhuOAggogIGJhc2ggIiRzY3JpcHRfZmlsZSIgXAogICAgLS1ldmVudC1uYW1lICIkRVZFTlRfTkFNRSIgXAogICAgLS1iYXNlLXNoYSAiJEJBU0VfU0hBIiBcCiAgICAtLWhlYWQtc2hhICIkSEVBRF9TSEEiIFwKICAgIC0tbWVyZ2Utc2hhICIkKGdpdCByZXYtcGFyc2UgSEVBRCkiID4+ICIkR0lUSFVCX09VVFBVVCIKZWxzZQogIGVjaG8gImNpLWRvY3Mtb25seS1jaGFuZ2VzOiBiYXNlIOOBqyBzY3JpcHQg44GM54Sh44GE44Gf44KBIGZ1bGwg5a6f6KGM44Gr5YCS44GZIiA+JjIKICBlY2hvICJza2lwPWZhbHNlIiA+PiAiJEdJVEhVQl9PVVRQVVQiCmZpCg=='
for job in lint test; do want_step_env_exact "verify-${job}-verify-env-exact" "$job" "Verify (mise run verify-${job})"; want_step_no_disable_keys "verify-${job}-verify-no-disable-keys" "$job" "Verify (mise run verify-${job})"; want_step_no_disable_keys "verify-${job}-detect-no-disable-keys" "$job" 'Detect docs-only changes'; done

# 陰性: env の値の変更・|| true の追加・Detect の出力の差し替えは pin を外さなければならない（主張する条件では絶対に失敗しない test にしない）。
vd="$(mktemp -d)"
sed 's|DOCS_ONLY_SKIP: \${{ steps.docs_only.outputs.skip }}|DOCS_ONLY_SKIP: "true"|' "$VERIFY" >"$vd/env.yml"; JOB=lint STEP='Verify (mise run verify-lint)' yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .env])[0] | ((.DOCS_ONLY_SKIP == "${{ steps.docs_only.outputs.skip }}") and ((keys | length) == 1))' "$vd/env.yml" | grep -qx false || failures+=("lint Verify の env の値の変更を見逃す")
sed 's|if \[\[ "\$DOCS_ONLY_SKIP" == "true" \]\]; then|if [[ "\$DOCS_ONLY_SKIP" == "true" ]] \|\| true; then|' "$VERIFY" >"$vd/ortrue.yml"; got="$(JOB=lint STEP='Verify (mise run verify-lint)' yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .run])[0] | @base64' "$vd/ortrue.yml")"; [[ "$got" != 'aWYgW1sgIiRET0NTX09OTFlfU0tJUCIgPT0gInRydWUiIF1dOyB0aGVuCiAgbWlzZSBydW4gZm10LWNoZWNrCiAgbWlzZSBydW4gdG9vbGNoYWluLWNoZWNrCiAgbWlzZSBydW4gaGstdmFsaWRhdGUKZWxzZQogIG1pc2UgcnVuIHZlcmlmeS1saW50CmZpCg==' ]] || failures+=("lint Verify の run への || true 追加を見逃す")
yq '(.jobs.lint.steps[] | select(.id == "docs_only")).run = "echo \"skip=true\" >> \"\$GITHUB_OUTPUT\"\n# git show \"\$BASE_SHA:scripts/ci-docs-only-changes\"\n# --merge-sha \"\$(git rev-parse HEAD)\""' "$VERIFY" >"$vd/detect.yml"; got="$(JOB=lint STEP='Detect docs-only changes' yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .run])[0] | @base64' "$vd/detect.yml" 2>/dev/null)"; [[ "$got" != 'c2NyaXB0X2ZpbGU9IiQobWt0ZW1wKSIKaWYgZ2l0IHNob3cgIiRCQVNFX1NIQTpzY3JpcHRzL2NpLWRvY3Mtb25seS1jaGFuZ2VzIiA+IiRzY3JpcHRfZmlsZSIgMj4vZGV2L251bGw7IHRoZW4KICAjIEhFQUQg44GvIGFjdGlvbnMvY2hlY2tvdXQg44GM5Y+W44Gj44Gm44GN44Gf44Oe44O844K457WQ5p6c44CCYmFzZS4uLmhlYWQg44Gu5beu5YiG44GvIFBSIOWBtOOBrgogICMg5bqn5qiZ44Gn44CB5qSc5p+744GZ44KL44OE44Oq44O844Go44Ga44KM44GG44KL44Gf44KB44CBc2NyaXB0IOWBtOOBp+ODnuODvOOCuOe1kOaenOOBqOOBrueFp+WQiOOCguihjOOBhuOAggogIGJhc2ggIiRzY3JpcHRfZmlsZSIgXAogICAgLS1ldmVudC1uYW1lICIkRVZFTlRfTkFNRSIgXAogICAgLS1iYXNlLXNoYSAiJEJBU0VfU0hBIiBcCiAgICAtLWhlYWQtc2hhICIkSEVBRF9TSEEiIFwKICAgIC0tbWVyZ2Utc2hhICIkKGdpdCByZXYtcGFyc2UgSEVBRCkiID4+ICIkR0lUSFVCX09VVFBVVCIKZWxzZQogIGVjaG8gImNpLWRvY3Mtb25seS1jaGFuZ2VzOiBiYXNlIOOBqyBzY3JpcHQg44GM54Sh44GE44Gf44KBIGZ1bGwg5a6f6KGM44Gr5YCS44GZIiA+JjIKICBlY2hvICJza2lwPWZhbHNlIiA+PiAiJEdJVEhVQl9PVVRQVVQiCmZpCg==' ]] || failures+=("Detect の出力の差し替えを見逃す"); rm -rf "$vd"

# ジョブレベルの面（defaults.run.shell の true 系は run: を空転させ、job env の BASH_ENV は run: の前に source される、container/services は実行環境を差し替える）とトップレベル env のキー集合を pin する。continue-on-error は式形式（${{ true }}）でも効くため has() の不在で見る。
JOB_FACET_EXPR='(((.defaults // null) == null) and ((.env // null) == null) and ((.container // null) == null) and ((.services // null) == null) and ((.permissions // null) == null) and (has("continue-on-error") | not))'; for job in static lint test; do want "verify-${job}-job-facets" "$VERIFY" ".jobs.${job} | $JOB_FACET_EXPR" 'true'; done
want verify-top-level-env-keys "$VERIFY" '.env | keys | sort | join(",")' 'CARGO_HTTP_MULTIPLEXING,CARGO_INCREMENTAL,CARGO_NET_RETRY,CARGO_PROFILE_DEV_DEBUG,CARGO_PROFILE_TEST_DEBUG,CARGO_TARGET_DIR'
vb="$(mktemp -d)"; yq '.jobs.lint.defaults.run.shell = "true"' "$VERIFY" >"$vb/a.yml"; [[ "$(yq -r ".jobs.lint | $JOB_FACET_EXPR" "$vb/a.yml")" == "false" ]] || failures+=("lint の defaults.run.shell の追加を見逃す"); yq '.jobs.test.env.BASH_ENV = "/tmp/x"' "$VERIFY" >"$vb/b.yml"; [[ "$(yq -r ".jobs.test | $JOB_FACET_EXPR" "$vb/b.yml")" == "false" ]] || failures+=("test の job env の追加を見逃す"); yq '.jobs.lint.container.image = "x"' "$VERIFY" >"$vb/c.yml"; [[ "$(yq -r ".jobs.lint | $JOB_FACET_EXPR" "$vb/c.yml")" == "false" ]] || failures+=("lint の container の追加を見逃す"); yq '(.jobs.lint.steps[] | select(.id == "docs_only"))."continue-on-error" = "${{ true }}"' "$VERIFY" >"$vb/d.yml"; got="$(JOB=lint STEP='Detect docs-only changes' yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP))])[0] | (has("if") or has("shell") or has("working-directory") or has("continue-on-error"))' "$vb/d.yml")"; [[ "$got" == "true" ]] || failures+=("式形式の continue-on-error を見逃す"); rm -rf "$vb"

# --- verify.yml: Issue #1155 の試行の影ジョブ lint (mbx trial) ---
# 集約の対象外（verify-aggregate-needs が固定する）。jdx/mr-boxington-action と、保存を PR に広げる
# save-on-pull-request はこのジョブにだけ置く。検査の中身は lint と同じ（Verify と Detect の run はバイト単位で一致）。
want mbx-trial-present "$VERIFY" '.jobs["lint-mbx-trial"] | (.name == "lint (mbx trial)" and has("steps"))' 'true'
want mbx-trial-no-needs "$VERIFY" '.jobs["lint-mbx-trial"] | (has("steps") and ((has("needs")) | not))' 'true'
want mbx-trial-if "$VERIFY" '.jobs["lint-mbx-trial"]["if"]' "$DRAFT_IF"
want mbx-trial-runs-on "$VERIFY" '.jobs["lint-mbx-trial"]["runs-on"]' 'checklane-2vcpu-ubuntu-2404'
want mbx-trial-env "$VERIFY" '.jobs["lint-mbx-trial"].env | (.CARGO_TARGET_DIR == "${{ github.workspace }}/target" and ((keys | sort | join(",")) == "CARGO_TARGET_DIR"))' 'true'
# Action を使うジョブ名の一覧。yq 4.54 では `.key as $k | … | select(…) | $k` が選択に関係なく全ジョブ名を返すため、
# ジョブ名と一致した uses を 1 つの文字列にしてから絞る。アンカー・エイリアス（uses: *a）も GitHub は参照先を
# 解決して実行するため、explode(.) で解決してから照合する（本体のジョブへの紛れ込みをエイリアスで隠せないようにする）。
MBX_ACTION_JOBS='[explode(.) | .jobs | to_entries[] | .key + "=" + ([.value.steps[]? | (., .parallel[]?) | select((.uses? // "") | downcase | test("mr-boxington-action")) | .uses] | join(","))] | map(select(test("=.+"))) | map(split("=")[0]) | unique | join(",")'
want mbx-action-jobs "$VERIFY" "$MBX_ACTION_JOBS" 'lint-mbx-trial'
MBX_TRIAL_ACTION='explode(.) | .jobs["lint-mbx-trial"].steps[]? | select((.uses? // "") | downcase | test("mr-boxington-action"))'
want mbx-action-ref "$VERIFY" "$MBX_TRIAL_ACTION"' | .uses' 'jdx/mr-boxington-action@v1.10.0'
want mbx-action-with "$VERIFY" "$MBX_TRIAL_ACTION"' | .with | (.["cache-key-suffix"] == "${{ github.job }}" and .["cache-generation"] == "trial-1155" and .["save-on-pull-request"] == true and ((keys | sort | join(",")) == "cache-generation,cache-key-suffix,save-on-pull-request"))' 'true'
MBX_TRIAL_ACTION_STEP='explode(.) | .jobs["lint-mbx-trial"].steps[] | select(.name == "Setup mbx cache (mr-boxington-action)")'
# Action のステップに env を付けられると MBX_* で Action の動作を変えられてジョブ env の固定 (mbx-trial-env) を迂回できるため、env も禁じる。
MBX_TRIAL_ACTION_KEYS='(has("continue-on-error") or has("shell") or has("working-directory") or has("env"))'
want mbx-trial-action-id "$VERIFY" "$MBX_TRIAL_ACTION_STEP"' | .id' 'mbx'
want mbx-trial-action-no-extra "$VERIFY" "$MBX_TRIAL_ACTION_STEP"' | '"$MBX_TRIAL_ACTION_KEYS" 'false'
want_step_if mbx-trial-action-skip lint-mbx-trial 'Setup mbx cache (mr-boxington-action)' "$DOCS_SKIP_IF"
want_step_if mbx-trial-report-skip lint-mbx-trial 'Report mbx cache state' "$DOCS_SKIP_IF"
want "mbx-trial-checkout-depth" "$VERIFY" '.jobs["lint-mbx-trial"].steps[0].with["fetch-depth"] // "null"' '0'
want_step_count mbx-trial-docs-only-step lint-mbx-trial docs_only 1
for step in 'Install Linux native dependencies for client builds' 'Fetch dependencies'; do want_step_if "mbx-trial-conditional-${step//[^A-Za-z0-9]/_}" lint-mbx-trial "$step" "$DOCS_SKIP_IF"; done
for step in 'Setup mise (official action)' 'Assert mise version' 'Trust project config'; do want_step_if "mbx-trial-always-${step//[^A-Za-z0-9]/_}" lint-mbx-trial "$step" 'null'; done
want_step_if mbx-trial-always-verify lint-mbx-trial 'Verify (mise run verify-lint)' 'null'
want_step_env_exact mbx-trial-verify-env-exact lint-mbx-trial 'Verify (mise run verify-lint)'
want_step_no_disable_keys mbx-trial-verify-no-disable-keys lint-mbx-trial 'Verify (mise run verify-lint)'
want_step_no_disable_keys mbx-trial-detect-no-disable-keys lint-mbx-trial 'Detect docs-only changes'
# 検査の中身が lint と同じことは、ステップ全体を正規化した JSON（キー順を揃え、コメントを落とす）で比べる。
# 対象は導入から検査まで（キャッシュの段と記録用の Report を除く）。定数を複製しない。
step_json() { JOB="$2" STEP="$3" yq -o=json -I=0 'sort_keys(..) | .jobs[env(JOB)].steps[] | select(.name == env(STEP))' "$1" 2>/dev/null; }
for step in 'Checkout' 'Detect docs-only changes' 'Install Linux native dependencies for client builds' 'Setup mise (official action)' 'Assert mise version' 'Trust project config' 'Fetch dependencies' 'Verify (mise run verify-lint)'; do
  a="$(step_json "$VERIFY" lint "$step")"; b="$(step_json "$VERIFY" lint-mbx-trial "$step")"; [[ -n "$b" && "$a" == "$b" ]] || failures+=("mbx-trial-step-same-as-lint: '$step' が lint と違う")
done
# 手順の順序。Action は mise の導入と trust のあと、fetch と検査の前に置く（PATH の mbx と rustc でキャッシュのキーを作るため）。
MBX_TRIAL_STEP_ORDER='Checkout > Detect docs-only changes > Install Linux native dependencies for client builds > Setup mise (official action) > Assert mise version > Trust project config > Setup mbx cache (mr-boxington-action) > Report mbx cache state > Fetch dependencies > Verify (mise run verify-lint)'
MBX_TRIAL_ORDER='[.jobs["lint-mbx-trial"].steps[].name] | join(" > ")'
want mbx-trial-step-order "$VERIFY" "$MBX_TRIAL_ORDER" "$MBX_TRIAL_STEP_ORDER"
# 陰性: 変異を加えた写しでは、対応する検査の式が正常な値を返さないこと。
expect_detected() { local got; got="$(yq -r "$3" "$2" 2>/dev/null)"; [[ -n "$got" && "$got" != "$4" ]] || failures+=("$1: 変異を検出しない（got $(printf '%q' "$got")）"); }
vt="$(mktemp -d)"
yq '.jobs.lint.steps += [{"name": "x", "uses": "jdx/mr-boxington-action@v1.10.0"}]' "$VERIFY" >"$vt/other.yml"; expect_detected "lint に Action" "$vt/other.yml" "$MBX_ACTION_JOBS" "lint-mbx-trial"
awk '/^  test:$/ { t=1 } t && /^    steps:$/ { print; print "      - name: x"; print "        uses: *mbx_uses"; t=0; next } /^        uses: jdx\/mr-boxington-action@v1\.10\.0$/ { print "        uses: &mbx_uses jdx/mr-boxington-action@v1.10.0"; next } { print }' "$VERIFY" >"$vt/alias.yml"; expect_detected "test のエイリアス経由の Action" "$vt/alias.yml" "$MBX_ACTION_JOBS" "lint-mbx-trial"
yq '(.jobs["lint-mbx-trial"].steps[] | select(.name == "Detect docs-only changes").env.BASE_SHA) = "${{ github.event.pull_request.head.sha }}"' "$VERIFY" >"$vt/detect.yml"; [[ "$(step_json "$vt/detect.yml" lint-mbx-trial 'Detect docs-only changes')" != "$(step_json "$vt/detect.yml" lint 'Detect docs-only changes')" ]] || failures+=("Detect の env の変更を検出しない")
yq '.jobs["lint-mbx-trial"].steps |= map(select(.name != "Trust project config"))' "$VERIFY" >"$vt/order.yml"; expect_detected "手順の削除" "$vt/order.yml" "$MBX_TRIAL_ORDER" "$MBX_TRIAL_STEP_ORDER"
yq '(.jobs["lint-mbx-trial"].steps[] | select(.name == "Setup mbx cache (mr-boxington-action)").env) = {"MBX_GC_AUTO": "0"}' "$VERIFY" >"$vt/stepenv.yml"; expect_detected "Action のステップへの env" "$vt/stepenv.yml" "$MBX_TRIAL_ACTION_STEP"' | '"$MBX_TRIAL_ACTION_KEYS" "false"
rm -rf "$vt"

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
