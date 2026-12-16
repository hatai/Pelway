#!/usr/bin/env bash
# client:verify の lint が Bun の package script 解決を通らないことの検査（Issue #1225）。
# Bun は package script 本体の posix_spawn に失敗すると、stderr に失敗を出しながら exit 0 を返すことがある。
# 失敗時には script 本体が始まらないため script 側では検出できず、verify の lint は package script 経由にしない。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

python3 -I - "$ROOT/mise.toml" <<'PY'
import sys
import tomllib
from pathlib import Path

path = Path(sys.argv[1])
config = tomllib.loads(path.read_text())
tasks = config.get("tasks", {})
failures = []

def run_text(task):
    run = task.get("run")
    if isinstance(run, str):
        return [run]
    if isinstance(run, list):
        return [item for item in run if isinstance(item, str)]
    return []

verify_roots = ["verify", "verify-lint", "verify-test", "verify-static"]
seen = set()
stack = list(verify_roots)
while stack:
    name = stack.pop()
    if name in seen or name not in tasks:
        continue
    seen.add(name)
    task = tasks[name]
    depends = task.get("depends", [])
    if isinstance(depends, str):
        depends = [depends]
    if not isinstance(depends, list):
        failures.append(f"{name}: depends の形を解釈できない: {depends!r}")
        continue
    for item in depends:
        if isinstance(item, str):
            stack.append(item)
        elif isinstance(item, dict) and isinstance(item.get("task"), str):
            stack.append(item["task"])
        else:
            failures.append(f"{name}: depends の項目を解釈できない: {item!r}")

for name in sorted(seen):
    for command in run_text(tasks[name]):
        if "bun run" in command:
            failures.append(f"{name}: verify のタスクが Bun の package script 解決を通る: {command}")

client_verify = tasks.get("client:verify", {})
run = client_verify.get("run")
expected_lint = "node scripts/canary-bun.ts lint"
if not isinstance(run, list) or expected_lint not in run:
    failures.append(f"client:verify: lint が {expected_lint!r} ではない: {run!r}")
if isinstance(run, list) and "bun run lint" in run:
    failures.append("client:verify: lint が bun run lint のまま")

if failures:
    for failure in failures:
        print(f"FAIL: {failure}", file=sys.stderr)
    sys.exit(1)
print("client-verify-lint-direct: ok")
PY
