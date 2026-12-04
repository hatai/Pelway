#!/usr/bin/env bash
# verify.yml と security-scan.yml のトリガー構成の検査（Issue #1035）。
# 次の構成がそろわないと、ドラフト中の無駄な実行・main の自己キャンセル・
# PR での coverage 実行が残る:
#   1. pull_request の types に ready_for_review を含む 4 種
#   2. 全ジョブがドラフトの PR では起動しない（job レベルの if）
#   3. cancel-in-progress が main では無効
#   4. coverage が main push と手動実行だけに絞られている
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VERIFY="$ROOT/.github/workflows/verify.yml"
SECSCAN="$ROOT/.github/workflows/security-scan.yml"
failures=()

TYPES='    types: [opened, synchronize, reopened, ready_for_review]'
DRAFT_IF="    if: github.event_name != 'pull_request' || github.event.pull_request.draft == false"

# --- verify.yml ---
grep -qxF "$TYPES" "$VERIFY" || \
  failures+=("verify.yml: pull_request types（ready_for_review を含む 4 種）が無い")

# ドラフト抑止の if は static / lint / test の 3 ジョブに必要（集約は always() 付きの別形）。
count=$(grep -cxF "$DRAFT_IF" "$VERIFY")
[[ "$count" -eq 3 ]] || \
  failures+=("verify.yml: ドラフト抑止の if が 3 ジョブ（static/lint/test）に無い（$count 件）")

grep -qxF "    if: always() && (github.event_name != 'pull_request' || github.event.pull_request.draft == false)" "$VERIFY" || \
  failures+=("verify.yml: 集約 verify ジョブのドラフト抑止つき if が無い")

grep -qxF "    if: github.event_name == 'pull_request' && github.event.pull_request.draft == false" "$VERIFY" || \
  failures+=("verify.yml: pr-size のドラフト抑止つき if が無い")

grep -qxF "  cancel-in-progress: \${{ github.ref != 'refs/heads/main' }}" "$VERIFY" || \
  failures+=("verify.yml: main では cancel-in-progress を効かせない条件が無い")

grep -qxF "    if: (github.event_name == 'push' && github.ref == 'refs/heads/main') || github.event_name == 'workflow_dispatch'" "$VERIFY" || \
  failures+=("verify.yml: coverage を main push と手動実行に絞る if が無い")

if grep -qxF "    if: github.event_name != 'push' || github.ref == 'refs/heads/main'" "$VERIFY"; then
  failures+=("verify.yml: coverage の古い if（PR でも実行する形）が残っている")
fi

# --- security-scan.yml ---
grep -qxF "$TYPES" "$SECSCAN" || \
  failures+=("security-scan.yml: pull_request types（ready_for_review を含む 4 種）が無い")

count=$(grep -cxF "$DRAFT_IF" "$SECSCAN")
[[ "$count" -eq 3 ]] || \
  failures+=("security-scan.yml: ドラフト抑止の if が 3 ジョブ（gitleaks/semgrep/osv-scanner）に無い（$count 件）")

if [[ ${#failures[@]} -gt 0 ]]; then
  printf '%s\n' "${failures[@]}" >&2
  exit 1
fi
echo "verify-trigger: ok"
