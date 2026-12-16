#!/usr/bin/env bash
# client:verify の lint が Bun の package script 解決を通らないことの検査（Issue #1225）。
# Bun は package script 本体の posix_spawn に失敗すると、stderr に失敗を出しながら exit 0 を返すことがある。
# 失敗時には script 本体が始まらないため script 側では検出できず、verify の lint は package script 経由にしない。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

python3 -I - "$ROOT/mise.toml" <<'PY'
import re
import sys
import tomllib
from pathlib import Path

path = Path(sys.argv[1])
selftest_failures = []
bare_bun_lint = re.compile(r"(?<![\w./-])bun\s+lint(?=\s|$|[;&|])")

def listify(value):
    if isinstance(value, str): return [value]
    if isinstance(value, list): return value
    return None

def depends_refs(value, owner, failures):
    if value is None: return []
    items = listify(value)
    if items is None:
        failures.append(f"{owner}: depends の形を解釈できない: {value!r}")
        return []
    refs = []
    for item in items:
        if isinstance(item, str): refs.append(item.split()[0] if item.split() else item)
        elif isinstance(item, list) and item and isinstance(item[0], str): refs.append(item[0])
        elif isinstance(item, dict) and isinstance(item.get("task"), str): refs.append(item["task"])
        else: failures.append(f"{owner}: depends の項目を解釈できない: {item!r}")
    return refs

def run_parts(task, owner, failures):
    run = task.get("run")
    if run is None: return [], []
    items = listify(run)
    if items is None:
        failures.append(f"{owner}: run の形を解釈できない: {run!r}")
        return [], []
    commands, refs = [], []
    for item in items:
        if isinstance(item, str):
            commands.append(item)
        elif isinstance(item, dict) and isinstance(item.get("task"), str):
            refs.append(item["task"])
        elif isinstance(item, dict) and isinstance(item.get("tasks"), list) and all(isinstance(name, str) for name in item["tasks"]):
            refs.extend(item["tasks"])
        elif isinstance(item, dict) and isinstance(item.get("parallel"), list) and all(isinstance(command, str) for command in item["parallel"]):
            commands.extend(item["parallel"])
        else:
            failures.append(f"{owner}: run の項目を解釈できない: {item!r}")
    return commands, refs

def inspect_config(config):
    tasks = config.get("tasks", {})
    failures, commands_by_task, refs_by_task = [], {}, {}
    if not isinstance(tasks, dict): return ["mise.toml: tasks の形を解釈できない"]
    for name, task in tasks.items():
        if not isinstance(task, dict): continue
        commands, run_refs = run_parts(task, name, failures)
        commands_by_task[name] = commands
        refs_by_task[name] = depends_refs(task.get("depends"), name, failures) + run_refs
    missing = set()
    def closure(root):
        seen, stack = set(), [root]
        while stack:
            name = stack.pop()
            if name in seen: continue
            seen.add(name)
            if name not in tasks:
                missing.add(name)
                continue
            stack.extend(refs_by_task.get(name, []))
        return seen
    seen = set()
    for root in ["verify", "verify-lint", "verify-test", "verify-static"]: seen.update(closure(root))
    for name in sorted(missing): failures.append(f"verify: 参照先の task が無い: {name}")
    if "client:verify" not in closure("verify-static"):
        failures.append("verify-static: depends または run の task 参照から client:verify を辿れない")
    for name in sorted(seen):
        for command in commands_by_task.get(name, []):
            if "bun run" in command or bare_bun_lint.search(command):
                failures.append(f"{name}: verify のタスクが Bun の package script 解決を通る: {command}")
    client_commands = []
    for name in sorted(closure("client:verify")): client_commands.extend(commands_by_task.get(name, []))
    expected_lint = "node scripts/canary-bun.ts lint"
    if not any(command.strip() == expected_lint for command in client_commands):
        failures.append(f"client:verify: lint が {expected_lint!r} ではない")
    return failures

def fixture(client_run, include_client=True):
    depends = '"client:verify"' if include_client else ""
    return """[tasks.verify]
run = "true"
[tasks.verify-lint]
run = "true"
[tasks.verify-test]
run = "true"
[tasks.verify-static]
depends = [%s]
run = "true"
[tasks."client:verify"]
run = ["bun fmt --check", %s, "bun check"]
[tasks."client:lint"]
run = "node scripts/canary-bun.ts lint"
""" % (depends, client_run)

def expect_fixture_ok(name, text):
    failures = inspect_config(tomllib.loads(text))
    if failures: selftest_failures.append(f"{name}: 合格 fixture が FAIL になった: {failures}")

def expect_fixture_failure(name, text, needle):
    failures = inspect_config(tomllib.loads(text))
    if not any(needle in failure for failure in failures):
        selftest_failures.append(f"{name}: 期待した FAIL {needle!r} が無い: {failures}")

direct = fixture('"node scripts/canary-bun.ts lint"')
indirect = fixture('{ task = "client:lint" }')
expect_fixture_ok("direct fixture", direct)
expect_fixture_ok("run の task 参照 fixture", indirect)
expect_fixture_failure("verify-static から client:verify を外した fixture", fixture('"node scripts/canary-bun.ts lint"', False), "client:verify を辿れない")
expect_fixture_failure("bun run lint fixture", fixture('"bun run lint"'), "package script")
expect_fixture_failure("bare bun lint fixture", fixture('"bun lint"'), "package script")
expect_fixture_failure(
    "run の task 参照の先が bun run lint の fixture",
    indirect.replace('run = "node scripts/canary-bun.ts lint"', 'run = "bun run lint"', 1),
    "package script",
)
if selftest_failures:
    for failure in selftest_failures: print(f"FAIL: {failure}", file=sys.stderr)
    sys.exit(1)
failures = inspect_config(tomllib.loads(path.read_text()))
if failures:
    for failure in failures: print(f"FAIL: {failure}", file=sys.stderr)
    sys.exit(1)
print("client-verify-lint-direct: static ok")
PY

find_canary_binary() {
  local client_dir="$1"
  (
    cd "$client_dir" && node --input-type=module -e '
import { currentTarget, findCanaryBinary } from "./scripts/canary-bun.ts";
const target = currentTarget();
const binary = target === undefined ? undefined : findCanaryBinary(process.cwd(), target, process.platform);
if (binary !== undefined) console.log(binary);
' 2>/dev/null
  )
}

fail_runtime() {
  echo "FAIL: client-verify-lint-runtime: $1" >&2
  exit 1
}

fixture="$(mktemp -d)"
log="$(mktemp)"
cleanup_fixture() {
  rm -rf -- "$fixture"
  rm -f -- "$log"
}
trap cleanup_fixture EXIT

mkdir -p "$fixture/client"
cp -- "$ROOT/mise.toml" "$fixture/mise.toml"
tar -C "$ROOT/client" --exclude='./node_modules' -cf - . | tar -C "$fixture/client" -xf - || fail_runtime "fixture に client を写せない"
if [[ -d "$ROOT/client/node_modules" ]]; then
  cp -a "$ROOT/client/node_modules" "$fixture/client/node_modules" || fail_runtime "fixture に node_modules を写せない"
fi
(cd "$fixture" && mise run client:bootstrap >/dev/null 2>&1) || fail_runtime "fixture の client:bootstrap が失敗した"

binary="$(find_canary_binary "$fixture/client")"
[[ -n "$binary" && -f "$binary" ]] || fail_runtime "fixture の canary の本体が見つからない"

backup="$binary.real"
mv -f -- "$binary" "$backup"
cat >"$binary" <<EOF
#!/bin/sh
if [ "\$1" = "lint" ] && { [ "\$2" = "--help" ] || [ "\$3" = "--help" ]; }; then
  echo "bun lint help"
  exit 0
fi
if [ "\$1" = "lint" ]; then
  echo "fake lint failure for client-verify regression" >&2
  exit 42
fi
exec "$backup" "\$@"
EOF
chmod 755 "$binary"

status=0
(cd "$fixture" && mise run client:verify) >"$log" 2>&1 || status=$?

if [[ "$status" -eq 0 ]]; then
  tail -n 40 "$log" >&2
  fail_runtime "失敗する lint で client:verify が exit 0 だった"
fi
if ! grep -qF "fake lint failure for client-verify regression" "$log"; then
  tail -n 40 "$log" >&2
  fail_runtime "偽の lint の出力が client:verify のログに無い"
fi
if grep -qF '[client:verify] $ bun check' "$log"; then
  tail -n 40 "$log" >&2
  fail_runtime "lint の失敗後も bun check へ進んだ"
fi

echo "client-verify-lint-runtime: client:verify exits $status with failing lint"
echo "client-verify-lint-direct: ok"
