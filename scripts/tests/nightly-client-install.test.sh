#!/usr/bin/env bash
# nightly.yml の hk-all ジョブで、client_typecheck を含む hk check --all の前に
# client/ の bun 依存を入れるステップがあることを確かめる。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORKFLOW="$ROOT/.github/workflows/nightly.yml"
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

check "hk-all has one client dependency install step" \
  bash -c "[ \"$(step_count "$install_step")\" = 1 ]"
check "client dependency install runs in client" \
  bash -c "[ \"$(step_field "$install_step" '.["working-directory"]')\" = client ]"

run_script="$(step_field "$install_step" '.run')"
script_has_line() {
  grep -qxF "$1" <<< "$run_script"
}
check "client dependency install uses bun install" \
  script_has_line "bun install"
check "client dependency install uses bun install --cwd=apps/desktop" \
  script_has_line "bun install --cwd=apps/desktop"

install_index="$(step_index "$install_step")"
hk_index="$(step_index "$hk_step")"
check "client dependency install comes before hk check --all" \
  bash -c "[ \"$install_index\" -ge 0 ] && [ \"$hk_index\" -ge 0 ] && [ \"$install_index\" -lt \"$hk_index\" ]"

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
