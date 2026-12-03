#!/usr/bin/env bash
# nightly.yml の hk-all ジョブで、client_typecheck を含む hk check --all の前に
# client/ の依存を mise run client:bootstrap で入れるステップがあることを確かめる。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORKFLOW="${NIGHTLY_CLIENT_INSTALL_WORKFLOW:-$ROOT/.github/workflows/nightly.yml}"
failures=()

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}

step_count() {
  STEP_NAME="$1" yq -r \
    '[.jobs["hk-all"].steps[] | select(.name == env(STEP_NAME))] | length' \
    "$WORKFLOW"
}

step_field() {
  local step_name="$1" expression="$2"
  STEP_NAME="$step_name" yq -r \
    ".jobs[\"hk-all\"].steps[] | select(.name == env(STEP_NAME)) | $expression" \
    "$WORKFLOW"
}

step_index() {
  STEP_NAME="$1" yq -r \
    '[.jobs["hk-all"].steps | to_entries | map(select(.value.name == env(STEP_NAME)) | .key) | .[0] // -1] | .[0]' \
    "$WORKFLOW"
}

install_step='Install client dependencies'
hk_step='hk check --all'

install_step_count_is_one() {
  [[ "$(step_count "$install_step")" -eq 1 ]]
}
check "hk-all has one client dependency install step" \
  install_step_count_is_one

run_script="$(step_field "$install_step" '.run')"
install_uses_client_bootstrap() {
  [[ "${run_script%$'\n'}" == "mise run client:bootstrap" ]]
}
check "client dependency install uses client:bootstrap" \
  install_uses_client_bootstrap

install_has_no_if() {
  [[ "$(step_field "$install_step" 'has("if")')" == false ]]
}
check "client dependency install has no extra execution condition" \
  install_has_no_if

install_index="$(step_index "$install_step")"
hk_index="$(step_index "$hk_step")"
install_comes_before_hk() {
  [[ "$install_index" -ge 0 && "$hk_index" -ge 0 && "$install_index" -lt "$hk_index" ]]
}
check "client dependency install comes before hk check --all" \
  install_comes_before_hk

if [[ "${NIGHTLY_CLIENT_INSTALL_SELF_TEST:-1}" != 0 ]]; then
  mutated_workflow="$(mktemp)"
  trap 'rm -f "$mutated_workflow"' EXIT
  awk '
    $0 == "      - name: Install client dependencies" && !done {
      print
      print "        if: false"
      done = 1
      next
    }
    { print }
  ' "$WORKFLOW" > "$mutated_workflow"

  skip_condition_is_detected() {
    local workflow="$1" output rc
    output="$(NIGHTLY_CLIENT_INSTALL_WORKFLOW="$workflow" NIGHTLY_CLIENT_INSTALL_SELF_TEST=0 bash "${BASH_SOURCE[0]}" 2>&1)"
    rc=$?
    [[ $rc -ne 0 && "$output" == *"FAIL client dependency install has no extra execution condition"* ]]
  }
  check "client dependency install skip condition is detected" \
    skip_condition_is_detected "$mutated_workflow"
fi

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
