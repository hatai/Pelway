#!/usr/bin/env bash
# shellcheck shell=bash
# actions.lock から workflow ごとの Action の uses を導出する。依存更新で変わる版を
# 各テストへ複写しないための共有 helper。
locked_action() {
  # locked_action <repo-root> <workflow-path> <owner/repo>
  local root="$1" workflow="$2" repo="$3"
  WF="$workflow" REPO="$repo" yq -r '[.workflows[strenv(WF)][]? | select((split("@")[0] | downcase) == (strenv(REPO) | downcase))] | if length == 1 then .[0] else "" end' "$root/.github/workflows/actions.lock" 2>/dev/null
}
