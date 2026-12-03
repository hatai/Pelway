#!/usr/bin/env bash
# cargo-nextest の JUnit XML を Trunk の test collection feM4PSyc へ送る構造の検査。
# 次の 3 箇所がそろわないと、アップロードが欠けたり 2 回目の nextest 実行で
# 1 回目のレポートが上書きされたりする:
#   1. .config/nextest.toml が ci profile の retry を止めて JUnit XML を出す
#   2. mise.toml の test タスクが pelway-gateway all-features に別 profile を使う
#   3. verify.yml の test ジョブが両方の junit.xml を collection feM4PSyc へ送る
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
NEXTEST="$ROOT/.config/nextest.toml"
MISE="$ROOT/mise.toml"
WORKFLOW="$ROOT/.github/workflows/verify.yml"
failures=()

section() {
  awk -v section="$1" '
    $0 == section { in_section = 1; next }
    in_section && /^\[/ { exit }
    in_section { print }
  ' "$NEXTEST"
}

# verify.yml からジョブ 1 つ分のブロック（"^  <job>:" から次の同位ジョブまで）を取り出す。
job_block() {
  awk -v job="$1" '
    $0 == "  " job ":" { in_job = 1; next }
    in_job && /^  [a-z][a-z-]*:$/ { exit }
    in_job { print }
  ' "$WORKFLOW"
}

ci="$(section '[profile.ci]')"
[[ -n "$ci" ]] || failures+=(".config/nextest.toml: [profile.ci] が見つからない")
if [[ -n "$ci" ]]; then
  grep -qx 'fail-fast = false' <<<"$ci" || \
    failures+=(".config/nextest.toml: profile.ci の fail-fast = false が無い")
  grep -qx 'retries = 0' <<<"$ci" || \
    failures+=(".config/nextest.toml: profile.ci の retries = 0 が無い")
fi

ci_junit="$(section '[profile.ci.junit]')"
[[ -n "$ci_junit" ]] || failures+=(".config/nextest.toml: [profile.ci.junit] が見つからない")
if [[ -n "$ci_junit" ]]; then
  grep -qx 'path = "junit.xml"' <<<"$ci_junit" || \
    failures+=(".config/nextest.toml: profile.ci.junit の path = \"junit.xml\" が無い")
fi

ci_all_features="$(section '[profile.ci-all-features]')"
[[ -n "$ci_all_features" ]] || failures+=(".config/nextest.toml: [profile.ci-all-features] が見つからない")
if [[ -n "$ci_all_features" ]]; then
  grep -qx 'inherits = "ci"' <<<"$ci_all_features" || \
    failures+=(".config/nextest.toml: profile.ci-all-features の inherits = \"ci\" が無い")
fi

test_task="$(awk '/^\[tasks\.test\]/{f=1; next} /^\[/{f=0} f' "$MISE")"
[[ -n "$test_task" ]] || failures+=("mise.toml: [tasks.test] が見つからない")
if [[ -n "$test_task" ]]; then
  grep -qF -- 'cargo nextest run --workspace --locked --profile ci' <<<"$test_task" || \
    failures+=("mise.toml: workspace の nextest 実行に --profile ci が無い")
  grep -qF -- 'cargo nextest run -p pelway-gateway --all-features --locked --profile ci-all-features' <<<"$test_task" || \
    failures+=("mise.toml: pelway-gateway all-features の nextest 実行に --profile ci-all-features が無い")
fi

test_job="$(job_block test)"
[[ -n "$test_job" ]] || failures+=("verify.yml: test ジョブのブロックが見つからない")
if [[ -n "$test_job" ]]; then
  verify_line="$(grep -nF 'name: Verify (mise run verify-test)' <<<"$test_job" | cut -d: -f1)"
  upload_line="$(grep -nF 'name: Upload Test Results to Trunk' <<<"$test_job" | cut -d: -f1)"
  [[ -n "$verify_line" ]] || failures+=("verify.yml: test ジョブに verify-test のステップが無い")
  [[ -n "$upload_line" ]] || failures+=("verify.yml: test ジョブに Trunk upload のステップが無い")
  if [[ -n "$verify_line" && -n "$upload_line" && "$upload_line" -le "$verify_line" ]]; then
    failures+=("verify.yml: Trunk upload が verify-test の前に置かれている")
  fi

  upload=""
  if [[ -n "$upload_line" ]]; then
    upload="$(sed -n "${upload_line},\$p" <<<"$test_job")"
  fi
  if [[ -n "$upload" ]]; then
    grep -qF 'id: verify_test' <<<"$test_job" || \
      failures+=("verify.yml: verify-test ステップに id: verify_test が無い")
    grep -qF 'if: ${{ !cancelled() }}' <<<"$upload" || \
      failures+=("verify.yml: Trunk upload に if: !cancelled() が無い")
    grep -qF 'continue-on-error: true' <<<"$upload" || \
      failures+=("verify.yml: Trunk upload に continue-on-error: true が無い")
    grep -qF 'uses: trunk-io/analytics-uploader@v3.0.0' <<<"$upload" || \
      failures+=("verify.yml: Trunk upload の uses: trunk-io/analytics-uploader@v3.0.0 が無い")
    grep -qF 'TRUNK_API_TOKEN: ${{ secrets.TRUNK_API_TOKEN }}' <<<"$upload" || \
      failures+=("verify.yml: Trunk upload の env に TRUNK_API_TOKEN が無い")
    grep -qF 'TRUNK_TEST_COLLECTION_ID: feM4PSyc' <<<"$upload" || \
      failures+=("verify.yml: Trunk upload の env に collection feM4PSyc が無い")
    grep -qF 'junit-paths: target/nextest/**/junit.xml' <<<"$upload" || \
      failures+=("verify.yml: Trunk upload の junit-paths が target/nextest/**/junit.xml でない")
    grep -qF 'org-slug: ${{ vars.TRUNK_ORG_URL_SLUG }}' <<<"$upload" || \
      failures+=("verify.yml: Trunk upload に org-slug が無い")
    grep -qF 'test-collection-id: feM4PSyc' <<<"$upload" || \
      failures+=("verify.yml: Trunk upload の input に collection feM4PSyc が無い")
    grep -qF 'token: ${{ secrets.TRUNK_API_TOKEN }}' <<<"$upload" || \
      failures+=("verify.yml: Trunk upload の input に token が無い")
    grep -qF 'previous-step-outcome: ${{ steps.verify_test.outcome }}' <<<"$upload" || \
      failures+=("verify.yml: Trunk upload に verify_test の previous-step-outcome が無い")
  fi
fi

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
