#!/usr/bin/env bash
# agent-signed-commit-ruleset の定義と適用手順の存在確認。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
JSON="$ROOT/scripts/setup/agent-signed-commit-ruleset.json"
DOC="$ROOT/docs/agents/agent-rulesets.md"
failures=()

python3 - "$JSON" <<'PY' || failures+=("ruleset json invalid")
import json, sys
p = json.load(open(sys.argv[1]))
assert p["name"] == "agent-signed-commits"
assert p["target"] == "branch"
assert p["enforcement"] == "active"
assert p["bypass_actors"] == []
assert p["conditions"]["ref_name"]["include"] == ["~ALL"]
assert p["conditions"]["ref_name"]["exclude"] == []
assert p["rules"] == [{"type": "required_signatures"}]
PY

for needle in \
  '事故防止' \
  'createCommitOnBranch' \
  'Issue #685 の修正が main に入っていること' \
  'gh api repos/hatai/Pelway/rulesets -X POST' \
  'gh api repos/hatai/Pelway/rulesets/<id> -X PUT' \
  'gh api repos/hatai/Pelway/rulesets/<id> -X PUT --input /tmp/agent-signed-commit-ruleset-disabled.json' \
  'mise run verify' \
  'pr-size'; do
  grep -qF "$needle" "$DOC" || failures+=("doc lacks: $needle")
done

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
