#!/usr/bin/env bash
# Issue #996: agent-sandbox が新しい worktree の mise trust を吸収すること、
# 信頼範囲がその worktree の mise.toml だけに限定されることを確かめる。
set -uo pipefail

TOP="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$TOP/agent-sandbox/sandbox-shell"
failures=()

check() { # check <name> <actual> <expected>
  if [[ "$2" != "$3" ]]; then
    failures+=("$1: got '$2', want '$3'")
  fi
}

if ! command -v bwrap >/dev/null 2>&1; then
  echo "SKIP: bwrap not installed"
  exit 0
fi
if ! command -v mise >/dev/null 2>&1; then
  echo "SKIP: mise not installed"
  exit 0
fi

base="$(mktemp -d)"
trap 'rm -rf "$base"' EXIT
wt="$base/worktree"
state="$base/mise-state"
mkdir -p "$wt/nested" "$state"
cat >"$wt/mise.toml" <<'EOF'
[env]
PELWAY_SBX_MISE_TRUST_PROBE = "ok"

[tasks.probe]
run = "printf task-ok"
EOF
cat >"$wt/nested/mise.toml" <<'EOF'
[env]
PELWAY_SBX_MISE_TRUST_PROBE = "nested"
EOF

run_sandbox() { # run_sandbox <cwd> <command>
  local cwd="$1" command="$2"
  (cd "$cwd" && env -u MISE_TRUSTED_CONFIG_PATHS \
    PELWAY_SBX_ROOT="$wt" MISE_STATE_DIR="$state" \
    "$SCRIPT" -c "$command")
}

# sandbox は、呼び出し元の MISE_TRUSTED_CONFIG_PATHS が空でも、worktree の
# mise.toml だけを信頼対象に足す。ファイルだけを指すことで、同じ worktree に
# 後から置かれる入れ子の mise.toml まで信頼しない。
env_out="$(run_sandbox "$wt" 'env' 2>"$base/env.err")"
out="$(printf '%s\n' "$env_out" | sed -n 's/^MISE_TRUSTED_CONFIG_PATHS=//p')"
check "trusted config path" "$out" "$wt/mise.toml"

# mise env は implicit trust を持たない読み取り系コマンドなので、新しい
# worktree と空の MISE_STATE_DIR では、実行経路側の trust が無ければ失敗する。
root_out="$(run_sandbox "$wt" 'mise env --json' 2>"$base/root.err")"
root_rc=$?
check "root mise env exit" "$root_rc" "0"
if [[ "$root_rc" == 0 ]]; then
  probe="$(python3 - "$root_out" <<'PY'
import json
import sys
try:
    print(json.loads(sys.argv[1]).get("PELWAY_SBX_MISE_TRUST_PROBE", ""))
except Exception:
    print("")
PY
)"
  check "root mise env probe" "$probe" "ok"
else
  failures+=("root mise env stderr: $(head -n 2 "$base/root.err" | tr '\n' ' ')")
fi

# mise run も同じ信頼で通る。verify は入れ子の mise run を呼ぶため、
# 環境変数がタスク実行の子プロセスにも届くことをここで確かめる。
run_sandbox "$wt" 'mise run probe >/dev/null' 2>"$base/task.err"
task_rc=$?
check "root mise run exit" "$task_rc" "0"
if [[ "$task_rc" != 0 ]]; then
  failures+=("root mise run stderr: $(head -n 2 "$base/task.err" | tr '\n' ' ')")
fi

# 信頼範囲は root の mise.toml だけ。入れ子の mise.toml は、同じ worktree の
# 下にあっても信頼されず、読み取り系の mise コマンドは失敗する。
nested_out="$(run_sandbox "$wt/nested" 'mise env --json' 2>"$base/nested.err")"
nested_rc=$?
if [[ "$nested_rc" == 0 ]]; then
  failures+=("nested mise env unexpectedly succeeded: $nested_out")
elif ! grep -q 'not trusted' "$base/nested.err"; then
  failures+=("nested mise env stderr lacks 'not trusted': $(head -n 3 "$base/nested.err" | tr '\n' ' ')")
fi

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "PASS: agent-sandbox mise trust"
