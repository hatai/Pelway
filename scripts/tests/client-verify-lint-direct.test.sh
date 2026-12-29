#!/usr/bin/env bash
# client:verify の lint が Bun の package script 解決を通らないことの検査（Issue #1225）。
# Bun は package script 本体の posix_spawn に失敗すると、stderr に失敗を出しながら exit 0 を返すことがある。
# 失敗時には script 本体が始まらないため script 側では検出できず、verify の lint は package script 経由にしない。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

fail_runtime() {
  echo "FAIL: client-verify-lint-runtime: $1" >&2
  exit 1
}

fixture="$(mktemp -d)" || fail_runtime "一時ディレクトリを作れない"
[[ -n "$fixture" && "$fixture" == /* && "$fixture" != "/" && -d "$fixture" ]] ||
  fail_runtime "一時ディレクトリのパスを確かめられない"
log="$(mktemp)" || fail_runtime "ログの一時ファイルを作れない"
caller_state="$fixture/caller-state"
mise_state="$fixture/mise-state"
tool_state="$fixture/tool-state"
mise_config="$fixture/mise-config"
mkdir -p "$caller_state" "$mise_config" || fail_runtime "状態ディレクトリの fixture を作れない"
export MISE_STATE_DIR="$tool_state"
export MISE_CONFIG_DIR="$mise_config"
export MISE_TRUSTED_CONFIG_PATHS="$ROOT/mise.toml:$fixture/mise.toml"
cleanup_fixture() {
  rm -rf -- "$fixture"
  rm -f -- "$log"
}
trap cleanup_fixture EXIT

static_checker="$fixture/client-verify-lint-static.py"
cat >"$static_checker" <<'PY'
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
if len(sys.argv) > 2 and sys.argv[2] == "--write-detached":
    Path(sys.argv[3]).write_text(fixture('"node scripts/canary-bun.ts lint"', False))
    sys.exit(0)
failures = inspect_config(tomllib.loads(path.read_text()))
if failures:
    for failure in failures: print(f"FAIL: {failure}", file=sys.stderr)
    sys.exit(1)
print("client-verify-lint-direct: static ok")
PY

python3 -I "$static_checker" "$ROOT/mise.toml" || exit $?
detached_config="$fixture/mise-without-client-verify.toml"
python3 -I "$static_checker" "$ROOT/mise.toml" --write-detached "$detached_config" >/dev/null
detached_log="$fixture/static-detached.log"
if python3 -I "$static_checker" "$detached_config" >"$detached_log" 2>&1; then
  cat "$detached_log" >&2
  fail_runtime "verify-static から client:verify を外した設定で静的検査が exit 0 だった"
fi
if ! grep -qF "client:verify を辿れない" "$detached_log"; then
  cat "$detached_log" >&2
  fail_runtime "verify-static から client:verify を外した設定で到達性の FAIL が出ない"
fi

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

mkdir -p "$fixture/client"
cp -- "$ROOT/mise.toml" "$fixture/mise.toml"
# mise.lock が無いと、mise は全部のツールのロックを通信して作り直す（その終了時に mise が落ちることがある）。
cp -- "$ROOT/mise.lock" "$fixture/mise.lock"
if ! tar -C "$ROOT/client" --exclude='node_modules' -cf - . | tar -C "$fixture/client" -xf -; then
  fail_runtime "fixture に client を写せない"
fi
bootstrap_log="$fixture/bootstrap.log"
mkdir -p "$fixture/bun-cache"
mise_calls="$fixture/mise-calls.log"
mise() {
  printf '%s cache=%s state=%s\n' "$*" "${BUN_INSTALL_CACHE_DIR-unset}" "$mise_state" >>"$mise_calls"
  (
    export MISE_STATE_DIR="$mise_state"
    export MISE_AUTO_INSTALL=false MISE_EXEC_AUTO_INSTALL=false MISE_NOT_FOUND_AUTO_INSTALL=false
    command mise "$@"
  )
}
if ! (cd "$fixture" && BUN_INSTALL_CACHE_DIR="$fixture/bun-cache" MISE_STATE_DIR="$caller_state" mise run client:bootstrap) >"$bootstrap_log" 2>&1; then
  tail -n 40 "$bootstrap_log" >&2
  fail_runtime "fixture の client:bootstrap が失敗した"
fi
binary="$(find_canary_binary "$fixture/client")" || fail_runtime "fixture の canary の本体を解決できない"
[[ -n "$binary" && -f "$binary" ]] || fail_runtime "fixture の canary の本体が見つからない"
[[ ! -L "$fixture/client/node_modules" ]] || fail_runtime "fixture の node_modules がシンボリックリンクになっている"
fixture_real="$(realpath -- "$fixture")"
binary_real="$(realpath -- "$binary")"
case "$binary_real" in
  "$fixture_real"/*) ;;
  *) fail_runtime "canary の本体の実体が fixture の外にある: $binary_real" ;;
esac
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
(cd "$fixture" && BUN_INSTALL_CACHE_DIR="$fixture/bun-cache" MISE_STATE_DIR="$caller_state" mise run client:verify) >"$log" 2>&1 || status=$?
grep -qF "run client:bootstrap cache=$fixture/bun-cache state=$mise_state" "$mise_calls" || fail_runtime "client:bootstrap に fixture の Bun cache と mise state が渡っていない"
grep -qF "run client:verify cache=$fixture/bun-cache state=$mise_state" "$mise_calls" || fail_runtime "client:verify に fixture の Bun cache と mise state が渡っていない"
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
if [[ -z "$(find "$mise_state" -mindepth 1 -print -quit)" ]]; then
  fail_runtime "fixture 専用の MISE_STATE_DIR に mise の記録が無い"
fi
if [[ -n "$(find "$caller_state" -mindepth 1 -print -quit)" ]]; then
  find "$caller_state" -mindepth 1 -maxdepth 3 -print >&2
  fail_runtime "mise の状態が呼び出し元の MISE_STATE_DIR に残った"
fi

echo "client-verify-lint-runtime: client:verify exits $status with failing lint"
echo "client-verify-lint-direct: ok"
