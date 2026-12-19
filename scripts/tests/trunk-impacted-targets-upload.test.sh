#!/usr/bin/env bash
# Trunk Merge Queue の impacted targets を送る workflow の構造の検査。
# 次の 4 つがそろわないと、graph mode（Parallel）のキューが PR を処理できない:
#   1. main 向け pull_request で workflow が走る
#   2. GitHub Actions の OIDC token を使える
#   3. trunk-io/login で短期ログインを作る
#   4. すべての target に影響する旨を head commit ごとに送る
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORKFLOW="$ROOT/.github/workflows/impacted-targets.yml"
TRUNK_CONFIG="$ROOT/.trunk/trunk.yaml"
VERIFY="$ROOT/.github/workflows/verify.yml"
failures=()
# shellcheck source=scripts/tests/actions-lock.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/actions-lock.sh"
TRUNK_LOGIN="$(locked_action "$ROOT" .github/workflows/impacted-targets.yml trunk-io/login)"
[[ "$TRUNK_LOGIN" =~ ^trunk-io/login@ ]] || failures+=("actions.lock から trunk-io/login を導出できない: $TRUNK_LOGIN")

[[ -f "$WORKFLOW" ]] || failures+=("impacted-targets.yml が無い")


[[ -f "$TRUNK_CONFIG" ]] || failures+=(".trunk/trunk.yaml が無い")
if [[ -f "$TRUNK_CONFIG" ]]; then
  grep -qx '  required_statuses:' "$TRUNK_CONFIG" || \
    failures+=(".trunk/trunk.yaml: required_statuses が無い")
  grep -qx '    - mise run verify' "$TRUNK_CONFIG" || \
    failures+=(".trunk/trunk.yaml: mise run verify が無い")
fi

grep -qxF '    branches: [main, "trunk-merge/**"]' "$VERIFY" || \
  failures+=("verify.yml: trunk-merge/** への push trigger が無い")
# coverage は main push と手動実行だけに絞られ（verify-trigger.test.sh が pin）、
# trunk-merge の push では実行されない。旧形（PR でも実行する条件）が残っていないことを確かめる。
if grep -qxF "    if: github.event_name != 'push' || github.ref == 'refs/heads/main'" "$VERIFY"; then
  failures+=("verify.yml: coverage の古い if（trunk-merge 以外の push でも PR で実行する形）が残っている")
fi

if [[ -f "$WORKFLOW" ]]; then
  grep -qx 'name: impacted-targets' "$WORKFLOW" || \
    failures+=("impacted-targets.yml: name: impacted-targets が無い")
  grep -qx '  pull_request:' "$WORKFLOW" || \
    failures+=("impacted-targets.yml: pull_request trigger が無い")
  grep -qx '    branches: \[main\]' "$WORKFLOW" || \
    failures+=("impacted-targets.yml: branches: [main] が無い")
  grep -qx 'permissions: {}' "$WORKFLOW" || \
    failures+=("impacted-targets.yml: workflow レベルの permissions: {} が無い")
  grep -qx '      id-token: write' "$WORKFLOW" || \
    failures+=("impacted-targets.yml: job の id-token: write が無い")
  if grep -qx '      contents: read' "$WORKFLOW"; then
    failures+=("impacted-targets.yml: checkout しない job に contents: read がある")
  fi
  grep -qx "        uses: $TRUNK_LOGIN" "$WORKFLOW" || \
    failures+=("impacted-targets.yml: trunk-io/login が actions.lock と違う: $TRUNK_LOGIN")
  grep -qx '        run: trunk mergequeue upload-impacted-targets --all' "$WORKFLOW" || \
    failures+=("impacted-targets.yml: upload-impacted-targets --all が無い")

  if grep -q 'trunk-io/analytics-uploader' "$WORKFLOW"; then
    failures+=("impacted-targets.yml: analytics-uploader を混ぜている")
  fi
  if grep -q 'secrets\.TRUNK_API_TOKEN' "$WORKFLOW"; then
    failures+=("impacted-targets.yml: TRUNK_API_TOKEN を使っている")
  fi
  if grep -q 'actions/checkout' "$WORKFLOW"; then
    failures+=("impacted-targets.yml: --all の送信に不要な checkout がある")
  fi
fi

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
