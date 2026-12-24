#!/usr/bin/env bash
# scripts/ops-share の単体テスト（--input だけを使い、GitHub へは出ない）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=()

# pr <login> <path...>: PR 1 件の JSON
pr() {
  local login="$1"
  shift
  jq -nc --arg l "$login" '{number: 1, author: {login: $l}, files: [$ARGS.positional[] | {path: .}]}' --args "$@"
}
expect() {
  local name="$1" want_rc="$2" want="$3" out rc
  out="$(bash "$ROOT/scripts/ops-share" --input "$tmp/in.json" 2>&1)"
  rc=$?
  [[ "$rc" == "$want_rc" && "$out" == *"$want"* ]] || failures+=("$name: rc=$rc out=[$out] want=$want_rc [$want]")
}

ops="$(pr app/pelway-dev scripts/a docs/agents/b.md AGENTS.md .github/workflows/c.yml mise.toml)"
product="$(pr hatai crates/pelway-db/src/lib.rs)"
mixed="$(pr hatai crates/pelway-db/src/lib.rs docs/worklogs/x.md)"
bot="$(pr app/renovate scripts/a)"

jq -s . <<<"$ops$product$product$product$mixed$bot" >"$tmp/in.json"
expect at_limit 0 'ops=1 total=5 share=20 limit=20 over=no'
jq -s . <<<"$ops$product$product$product" >"$tmp/in.json"
expect over_limit 0 'ops=1 total=4 share=25 limit=20 over=yes'
echo '[]' >"$tmp/in.json"
expect empty 0 'ops=0 total=0 share=0 limit=20 over=no'
jq -nc --argjson p "$product" '[range(1000) | $p]' >"$tmp/in.json"
expect truncated 2 '件数が取得の上限に達した'
echo 'not json' >"$tmp/in.json"
expect broken 2 'JSON を解析できません'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "ops-share: ok"
