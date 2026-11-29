#!/usr/bin/env bash
# scripts/egress-host-default-deny（Issue #389）の offline 検査。
# 実際の network は作らず、print-plan の規則出力と fake runtime に対する
# apply / verify / check-* の判定を確かめる。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/egress-host-default-deny"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
failures=()

fail() { failures+=("$1"); }

expect_rc() {
  local name="$1" want="$2"
  shift 2
  "$@" >"$TMP/$name.out" 2>"$TMP/$name.err"
  local rc=$?
  if [[ "$rc" != "$want" ]]; then
    fail "$name: exit $rc, want $want (stderr: $(tail -n 2 "$TMP/$name.err" | tr '\n' ' '))"
  fi
}

expect_contains() {
  local name="$1" file="$2" text="$3"
  if ! grep -qF "$text" "$file"; then
    fail "$name: missing '$text' in $file"
  fi
}

# print-plan は JSON で、既定拒否の規則（task sandbox は外部 network を持たない、
# egress gateway だけが内部と外部を結ぶ）と、生成する network コマンドを出力する。
expect_rc print_plan_podman 0 python3 "$SCRIPT" print-plan
if [[ -s "$TMP/print_plan_podman.out" ]]; then
  cp "$TMP/print_plan_podman.out" "$TMP/plan-podman.json"
  python3 - "$TMP/plan-podman.json" <<'PY'
import json, sys
errors = []
try:
    plan = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception as exc:
    errors.append(f"plan is not JSON: {exc}")
else:
    if plan.get("schema_version") != 1:
        errors.append("schema_version is not 1")
    if plan.get("runtime") != "podman":
        errors.append("default runtime is not podman")
    sandbox = plan.get("sandbox_network", {})
    egress = plan.get("egress_network", {})
    if sandbox.get("internal") is not True:
        errors.append("sandbox network is not internal=true")
    if egress.get("internal") is not False:
        errors.append("egress network is not internal=false")
    rules = {rule.get("id"): rule for rule in plan.get("rules", [])}
    deny = rules.get("sandbox-default-deny", {})
    allow = rules.get("egress-gateway-allowed-exit", {})
    if deny.get("effect") != "deny" or deny.get("destination") != "any-external-network":
        errors.append("sandbox-default-deny rule missing or wrong")
    if allow.get("effect") != "allow" or allow.get("subject") != "egress-gateway":
        errors.append("egress-gateway-allowed-exit rule missing or wrong")
    commands = plan.get("commands", [])
    if len(commands) != 2:
        errors.append(f"commands length {len(commands)}, want 2")
    else:
        sandbox_cmd, egress_cmd = commands
        if sandbox_cmd[:3] != ["podman", "network", "create"] or "--internal" not in sandbox_cmd:
            errors.append("sandbox create command does not use podman network create --internal")
        if egress_cmd[:3] != ["podman", "network", "create"] or "--internal" in egress_cmd:
            errors.append("egress create command is wrong or unexpectedly internal")
if errors:
    print("print_plan_podman_json: " + "; ".join(errors))
    sys.exit(1)
PY
  rc=$?
  if [[ "$rc" != 0 ]]; then
    fail "print_plan_podman_json: $(python3 - "$TMP/plan-podman.json" <<'PY' 2>/dev/null || true
import sys
print(open(sys.argv[1], encoding='utf-8').read()[:200])
PY
)"
  fi
else
  fail "print_plan_podman: empty stdout"
fi

# Docker も同じ topology の規則で出力できる。
expect_rc print_plan_docker 0 python3 "$SCRIPT" print-plan --runtime docker
if [[ -s "$TMP/print_plan_docker.out" ]]; then
  python3 - "$TMP/print_plan_docker.out" <<'PY' >/dev/null
import json, sys
plan = json.load(open(sys.argv[1], encoding="utf-8"))
assert plan["runtime"] == "docker"
assert plan["commands"][0][0] == "docker"
assert plan["commands"][1][0] == "docker"
assert "--internal" in plan["commands"][0]
assert "--internal" not in plan["commands"][1]
PY
  rc=$?
  if [[ "$rc" != 0 ]]; then fail "print_plan_docker_json: docker plan does not keep the same topology"; fi
else
  fail "print_plan_docker: empty stdout"
fi

# fake runtime: network create / inspect / container inspect だけを持つ。
# state ファイルは $FAKE_STATE/networks/<name> で、中身は internal=true|false と scope=<値>（scope が無ければ network 名から決める）。
FAKE_BIN="$TMP/fake-runtime"
cat > "$FAKE_BIN" <<'FAKE'
#!/usr/bin/env bash
set -uo pipefail
printf '%s\n' "$*" >> "$FAKE_LOG"
state="${FAKE_STATE:?}"
mkdir -p "$state/networks"

last_arg() { eval "printf '%s' \"\${$#}\""; }

if [[ "$1" == "network" && "$2" == "exists" ]]; then
  [[ -f "$state/networks/$3" ]]
  exit $?
fi

if [[ "$1" == "network" && "$2" == "create" ]]; then
  name="$(last_arg "$@")"
  internal=false
  for arg in "$@"; do
    [[ "$arg" == "--internal" ]] && internal=true
  done
  scope=egress-external
  for arg in "$@"; do
    case "$arg" in pelway.egress.scope=*) scope="${arg#pelway.egress.scope=}" ;; esac
  done
  printf 'internal=%s\nscope=%s\n' "$internal" "$scope" > "$state/networks/$name"
  echo "$name"
  exit 0
fi

if [[ "$1" == "network" && "$2" == "inspect" ]]; then
  name="$3"
  if [[ ! -f "$state/networks/$name" ]]; then
    echo "no such network" >&2
    exit 1
  fi
  internal=$(sed -n 's/^internal=//p' "$state/networks/$name")
  scope=$(sed -n 's/^scope=//p' "$state/networks/$name")
  if [[ -z "$scope" ]]; then
    scope=egress-external
    [[ "$name" == "pelway-sandbox-internal" ]] && scope=sandbox-internal
  fi
  if [[ "${FAKE_DOCKER_STYLE:-0}" == 1 ]]; then
    printf '[{"Name":%s,"Internal":%s,"Labels":{"pelway.egress.scope":%s}}]\n' \
      "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$name")" \
      "$internal" \
      "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$scope")"
  else
    printf '[{"name":%s,"internal":%s,"labels":{"pelway.egress.scope":%s}}]\n' \
      "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$name")" \
      "$internal" \
      "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$scope")"
  fi
  exit 0
fi

if [[ "$1" == "container" && "$2" == "inspect" ]]; then
  case "$3" in
    good-sandbox)
      printf '[{"NetworkSettings":{"Networks":{"pelway-sandbox-internal":{}}},"HostConfig":{"Privileged":false,"CapAdd":null}}]\n'
      ;;
    bad-sandbox)
      printf '[{"NetworkSettings":{"Networks":{"pelway-sandbox-internal":{},"pelway-egress-external":{}}},"HostConfig":{"Privileged":false,"CapAdd":null}}]\n'
      ;;
    privileged-sandbox)
      printf '[{"NetworkSettings":{"Networks":{"pelway-sandbox-internal":{}}},"HostConfig":{"Privileged":true,"CapAdd":null}}]\n'
      ;;
    net-admin-sandbox)
      printf '[{"NetworkSettings":{"Networks":{"pelway-sandbox-internal":{}}},"HostConfig":{"Privileged":false,"CapAdd":["CAP_NET_ADMIN"]}}]\n'
      ;;
    good-gateway)
      printf '[{"NetworkSettings":{"Networks":{"pelway-sandbox-internal":{},"pelway-egress-external":{}}},"State":{"Status":"running"}}]\n'
      ;;
    extra-gateway)
      printf '[{"NetworkSettings":{"Networks":{"pelway-sandbox-internal":{},"pelway-egress-external":{},"app":{}}},"State":{"Status":"running"}}]\n'
      ;;
    stopped-gateway)
      printf '[{"NetworkSettings":{"Networks":{"pelway-sandbox-internal":{},"pelway-egress-external":{}}},"State":{"Status":"exited"}}]\n'
      ;;
    bad-gateway)
      printf '[{"NetworkSettings":{"Networks":{"pelway-sandbox-internal":{}}},"State":{"Status":"running"}}]\n'
      ;;
    malformed)
      printf 'not-json\n'
      ;;
    *)
      echo "no such container" >&2
      exit 1
      ;;
  esac
  exit 0
fi

echo "unexpected command: $*" >&2
exit 2
FAKE
chmod +x "$FAKE_BIN"
export FAKE_LOG="$TMP/runtime.log" FAKE_STATE="$TMP/runtime-state"
: > "$FAKE_LOG"

# apply は欠けた 2 つの network を作り、作ったあと inspect で検証する。
expect_rc apply_missing 0 python3 "$SCRIPT" apply --runtime-bin "$FAKE_BIN"
expect_contains apply_missing_log_sandbox "$FAKE_LOG" 'network create --internal'
expect_contains apply_missing_log_egress "$FAKE_LOG" 'network create --label pelway.egress.scope=egress-external pelway-egress-external'

# verify は両方そろった状態で成功する。
expect_rc verify_complete 0 python3 "$SCRIPT" verify --runtime-bin "$FAKE_BIN"

# sandbox network が internal でない既存状態は verify で失敗する（fail-closed）。
mkdir -p "$FAKE_STATE/networks"
printf 'internal=false\n' > "$FAKE_STATE/networks/pelway-sandbox-internal"
expect_rc verify_non_internal 1 python3 "$SCRIPT" verify --runtime-bin "$FAKE_BIN"
expect_contains verify_non_internal_err "$TMP/verify_non_internal.err" 'internal が False です'

# 片方の network だけがある状態は verify で失敗する。
printf 'internal=true\n' > "$FAKE_STATE/networks/pelway-sandbox-internal"
rm -f "$FAKE_STATE/networks/pelway-egress-external"
expect_rc verify_partial 1 python3 "$SCRIPT" verify --runtime-bin "$FAKE_BIN"
expect_contains verify_partial_err "$TMP/verify_partial.err" 'pelway-egress-external'

# sandbox は内部 network だけでよい。外部 network にも接続したものは拒否する。
printf 'internal=true\n' > "$FAKE_STATE/networks/pelway-sandbox-internal"
printf 'internal=false\n' > "$FAKE_STATE/networks/pelway-egress-external"
expect_rc check_sandbox_good 0 python3 "$SCRIPT" check-sandbox good-sandbox --runtime-bin "$FAKE_BIN"
expect_rc check_sandbox_bad 1 python3 "$SCRIPT" check-sandbox bad-sandbox --runtime-bin "$FAKE_BIN"
expect_contains check_sandbox_bad_err "$TMP/check_sandbox_bad.err" 'pelway-egress-external'
expect_rc check_sandbox_privileged 1 python3 "$SCRIPT" check-sandbox privileged-sandbox --runtime-bin "$FAKE_BIN"
expect_rc check_sandbox_net_admin 1 python3 "$SCRIPT" check-sandbox net-admin-sandbox --runtime-bin "$FAKE_BIN"
expect_contains check_sandbox_net_admin_err "$TMP/check_sandbox_net_admin.err" 'NET_ADMIN'

# egress gateway は内部 network と外部 network のちょうど 2 つに接続していること。
expect_rc check_gateway_good 0 python3 "$SCRIPT" check-gateway good-gateway --runtime-bin "$FAKE_BIN"
expect_rc check_gateway_bad 1 python3 "$SCRIPT" check-gateway bad-gateway --runtime-bin "$FAKE_BIN"
expect_contains check_gateway_bad_err "$TMP/check_gateway_bad.err" 'pelway-egress-external'
expect_rc check_gateway_extra 1 python3 "$SCRIPT" check-gateway extra-gateway --runtime-bin "$FAKE_BIN"
expect_contains check_gateway_extra_err "$TMP/check_gateway_extra.err" 'app'

# egress gateway が止まっているときは、接続がそろっていても許可された出口としない。
expect_rc check_gateway_stopped 1 python3 "$SCRIPT" check-gateway stopped-gateway --runtime-bin "$FAKE_BIN"
expect_contains check_gateway_stopped_err "$TMP/check_gateway_stopped.err" 'running'

# runtime の出力が壊れているときは検査を通さない。
expect_rc check_gateway_malformed 1 python3 "$SCRIPT" check-gateway malformed --runtime-bin "$FAKE_BIN"


# Docker の network inspect は Name / Internal / Labels の形を返す。Docker には
# `network exists` が無いため、Docker では inspect の成否で存在を確かめる。
# apply を network が無い状態とある状態の両方で動かし、exists を使わず、
# 既存 network を作り直さないことを確かめる。
DOCKER_STATE="$TMP/docker-runtime-state"
: > "$FAKE_LOG"
expect_rc apply_docker_missing 0 env FAKE_DOCKER_STYLE=1 FAKE_STATE="$DOCKER_STATE" python3 "$SCRIPT" apply --runtime docker --runtime-bin "$FAKE_BIN"
expect_contains apply_docker_missing_inspect "$FAKE_LOG" 'network inspect pelway-sandbox-internal'
expect_contains apply_docker_missing_create "$FAKE_LOG" 'network create --internal'
if grep -q '^network exists ' "$FAKE_LOG"; then
  fail 'apply_docker_missing: docker runtime must not use network exists'
fi

: > "$FAKE_LOG"
expect_rc apply_docker_existing 0 env FAKE_DOCKER_STYLE=1 FAKE_STATE="$DOCKER_STATE" python3 "$SCRIPT" apply --runtime docker --runtime-bin "$FAKE_BIN"
if grep -q '^network exists ' "$FAKE_LOG"; then
  fail 'apply_docker_existing: docker runtime must not use network exists'
fi
if grep -q '^network create ' "$FAKE_LOG"; then
  fail 'apply_docker_existing: existing networks must not be recreated'
fi

printf 'internal=false\n' > "$DOCKER_STATE/networks/pelway-sandbox-internal"
expect_rc verify_docker_non_internal 1 env FAKE_DOCKER_STYLE=1 FAKE_STATE="$DOCKER_STATE" python3 "$SCRIPT" verify --runtime docker --runtime-bin "$FAKE_BIN"
expect_contains verify_docker_non_internal_err "$TMP/verify_docker_non_internal.err" 'internal が False です'

printf 'internal=true\n' > "$FAKE_STATE/networks/pelway-sandbox-internal"
printf 'internal=false\n' > "$FAKE_STATE/networks/pelway-egress-external"
expect_rc verify_docker_style 0 env FAKE_DOCKER_STYLE=1 python3 "$SCRIPT" verify --runtime docker --runtime-bin "$FAKE_BIN"

# 未対応 runtime は引数エラー。
expect_rc bad_runtime 2 python3 "$SCRIPT" print-plan --runtime containerd

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "egress-host-default-deny: ok"
