#!/usr/bin/env bash
# Issue #996: agent-sandbox が新しい Pelway worktree の mise trust を吸収すること、
# 信頼範囲がその worktree の通常ファイル mise.toml だけに限定されることを確かめる。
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
fakehome="$base/home"
state="$base/mise-state"
mkdir -p "$fakehome" "$state"

write_config() { # write_config <root>
  mkdir -p "$1/nested"
  cat >"$1/mise.toml" <<'TOML'
[env]
PELWAY_SBX_MISE_TRUST_PROBE = "ok"

[tasks.probe]
run = "printf task-ok"
TOML
  cat >"$1/nested/mise.toml" <<'TOML'
[env]
PELWAY_SBX_MISE_TRUST_PROBE = "nested"
TOML
}

init_repo() { # init_repo <root> <origin>
  mkdir -p "$(dirname "$1")"
  # T3 の linked worktree と同じく gitdir を外に置き、sandbox がネストした
  # cwd から起動されても git-common-dir が絶対パスで返る形にする。
  git init -q --separate-git-dir "$1.gitdir" "$1"
  git -C "$1" remote add origin "$2"
}

trusted_env() { # trusted_env <sandbox-root> <cwd>
  local root="$1" cwd="$2" out rc detail
  out="$(cd "$cwd" && env -i PATH="$PATH" HOME="$fakehome" \
    PELWAY_SBX_ROOT="$root" MISE_STATE_DIR="$state" \
    __MISE_REQUIRE_EXPLICIT_TRUST=1 \
    "$SCRIPT" -c 'env' 2>"$base/env.err")"
  rc=$?
  if [[ "$rc" != 0 ]]; then
    detail="$(head -n 2 "$base/env.err" | tr '\n' ' ')"
    printf '__SANDBOX_FAILED__(rc=%s): %s\n' "$rc" "$detail"
    return
  fi
  printf '%s\n' "$out" | sed -n 's/^MISE_TRUSTED_CONFIG_PATHS=//p'
}

run_sandbox() { # run_sandbox <sandbox-root> <cwd> <command>
  local root="$1" cwd="$2" command="$3"
  (cd "$cwd" && env -i PATH="$PATH" HOME="$fakehome" \
    PELWAY_SBX_ROOT="$root" MISE_STATE_DIR="$state" \
    __MISE_REQUIRE_EXPLICIT_TRUST=1 \
    "$SCRIPT" -c "$command")
}

pelway_origin='git@github.com:hatai/Pelway.git'
wt="$fakehome/.t3/worktrees/Pelway/session"
init_repo "$wt" "$pelway_origin"
write_config "$wt"

# CI の環境変数を env -i で除き、さらに mise の implicit trust を
# __MISE_REQUIRE_EXPLICIT_TRUST=1 で止める。これで mise run の自動 trust や
# CI による自動 trust ではなく、MISE_TRUSTED_CONFIG_PATHS の境界だけを見る。
out="$(trusted_env "$wt" "$wt")"
check "trusted config path" "$out" "$wt/mise.toml"

root_out="$(run_sandbox "$wt" "$wt" 'mise env --json' 2>"$base/root.err")"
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

run_sandbox "$wt" "$wt" 'mise run probe >/dev/null' 2>"$base/task.err"
task_rc=$?
check "root mise run exit" "$task_rc" "0"
if [[ "$task_rc" != 0 ]]; then
  failures+=("root mise run stderr: $(head -n 2 "$base/task.err" | tr '\n' ' ')")
fi

# 信頼範囲は root の mise.toml だけ。入れ子の mise.toml は、同じ worktree の
# 下にあっても信頼されず、読み取り系の mise コマンドは失敗する。
nested_out="$(run_sandbox "$wt" "$wt/nested" 'mise env --json' 2>"$base/nested.err")"
nested_rc=$?
if [[ "$nested_rc" == 0 ]]; then
  failures+=("nested mise env unexpectedly succeeded: $nested_out")
elif ! grep -q 'not trusted' "$base/nested.err"; then
  failures+=("nested mise env stderr lacks 'not trusted': $(head -n 3 "$base/nested.err" | tr '\n' ' ')")
fi

# root は書き込み先であって Pelway の識別ではない。T3 の別プロジェクトの
# worktree では、origin が同じでも自動信頼しない。
other="$fakehome/.t3/worktrees/Other/session"
init_repo "$other" "$pelway_origin"
write_config "$other"
out="$(trusted_env "$other" "$other")"
check "other project is not auto-trusted" "$out" ""

# Pelway の T3 worktree のパスでも、origin が Pelway でなければ自動信頼しない。
wrong_origin="$fakehome/.t3/worktrees/Pelway/wrong-origin"
init_repo "$wrong_origin" 'git@github.com:hatai/Other.git'
write_config "$wrong_origin"
out="$(trusted_env "$wrong_origin" "$wrong_origin")"
check "wrong origin is not auto-trusted" "$out" ""

# symlink の mise.toml は mise が実体へ解決するため、ファイル 1 個の保証を
# 維持できず自動信頼しない。
linked="$fakehome/.t3/worktrees/Pelway/linked"
init_repo "$linked" "$pelway_origin"
write_config "$linked"
mv "$linked/mise.toml" "$linked/mise-real.toml"
ln -s mise-real.toml "$linked/mise.toml"
out="$(trusted_env "$linked" "$linked")"
check "symlink config is not auto-trusted" "$out" ""

# ':' は MISE_TRUSTED_CONFIG_PATHS の区切り文字なので、含む root は
# 単一項目として渡せず自動信頼しない。
colon="$fakehome/.t3/worktrees/Pelway/a:b"
init_repo "$colon" "$pelway_origin"
write_config "$colon"
out="$(trusted_env "$colon" "$colon")"
check "colon root is not auto-trusted" "$out" ""

# trusted_env は sandbox の起動失敗を空文字と区別する。存在しない root では
# 失敗印が返り、negative test が起動失敗を「自動信頼しない」と誤認しない。
out="$(trusted_env "$fakehome/.t3/worktrees/Pelway/missing" "$wt")"
case "$out" in
  __SANDBOX_FAILED__*) ;;
  *) failures+=("sandbox startup failure is not distinguished: got '$out'") ;;
esac

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "PASS: agent-sandbox mise trust"
