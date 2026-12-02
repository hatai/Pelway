#!/usr/bin/env bash
# scripts/agent-gh-clean-env のテスト。shell 起動時の注入に使える環境を落とし、
# 許可リストの変数とコマンド引数を保つことを確かめる。
set -uo pipefail

HELPER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/agent-gh-clean-env"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()

payload="$ROOT/bash-env-payload"
marker="$ROOT/payload-ran"
printf 'touch %q\n' "$marker" >"$payload"
child="$ROOT/child.sh"
cat >"$child" <<'EOS'
#!/usr/bin/env bash
out="$1"; shift
env | sort >"$out.env"
if declare -F injected >/dev/null; then echo present >"$out.function"; else echo absent >"$out.function"; fi
printf '<%s>\n' "$@" >"$out.args"
EOS

injected() { :; }
export -f injected
env BASH_ENV="$payload" ENV="$payload" SHELLOPTS=xtrace CUSTOM_SHOULD_DROP=1 \
  GH_TOKEN=token-value PELWAY_AGENT_HOOKS_DIR=/hooks GIT_CONFIG_PARAMETERS='core.x=1' \
  sh "$HELPER" bash "$child" "$ROOT/out" 'arg with space' 'second' >/dev/null 2>&1
rc=$?
[[ "$rc" == 0 ]] || failures+=("clean_env_exec: exit $rc, want 0")
[[ ! -e "$marker" ]] || failures+=("bash_env_removed: payload ran in the child bash")
! grep -q '^BASH_ENV=' "$ROOT/out.env" 2>/dev/null || failures+=("bash_env_removed: BASH_ENV survived")
! grep -q '^ENV=' "$ROOT/out.env" 2>/dev/null || failures+=("env_removed: ENV survived")
! grep -q '^SHELLOPTS=' "$ROOT/out.env" 2>/dev/null || failures+=("shellopts_removed: SHELLOPTS survived")
[[ "$(cat "$ROOT/out.function" 2>/dev/null)" == absent ]] || failures+=("bash_function_removed: exported bash function survived")
! grep -q '^CUSTOM_SHOULD_DROP=' "$ROOT/out.env" 2>/dev/null || failures+=("unlisted_removed: unlisted variable survived")
grep -q '^GH_TOKEN=token-value$' "$ROOT/out.env" 2>/dev/null || failures+=("allowlist_kept: GH_TOKEN missing")
grep -q '^PELWAY_AGENT_HOOKS_DIR=/hooks$' "$ROOT/out.env" 2>/dev/null || failures+=("allowlist_kept: PELWAY_AGENT_HOOKS_DIR missing")
grep -q '^GIT_CONFIG_PARAMETERS=core.x=1$' "$ROOT/out.env" 2>/dev/null || failures+=("allowlist_kept: GIT_CONFIG_PARAMETERS missing")
[[ "$(sed -n '1p' "$ROOT/out.args" 2>/dev/null)" == '<arg with space>' && "$(sed -n '2p' "$ROOT/out.args" 2>/dev/null)" == '<second>' ]] ||
  failures+=("args_preserved: arguments changed: $(cat "$ROOT/out.args" 2>/dev/null)")

sh "$HELPER" sh -c 'exit 7' >/dev/null 2>&1
rc=$?
[[ "$rc" == 7 ]] || failures+=("exit_status: exit $rc, want 7")

if ((${#failures[@]})); then
  printf '%s\n' "${failures[@]}" >&2
  exit 1
fi
echo "agent-gh-clean-env.test: ok"
