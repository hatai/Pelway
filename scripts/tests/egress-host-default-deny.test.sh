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
# 規則は期待する 2 件と id・effect・subject・destination で照合し、追加・重複も検出する。
cat > "$TMP/check-plan.py" <<'PY'
import json, sys
errors = []
try:
    plan = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception as exc:
    print(f"plan is not JSON: {exc}")
    sys.exit(1)
runtime = sys.argv[2]
if plan.get("schema_version") != 1:
    errors.append("schema_version is not 1")
if plan.get("runtime") != runtime:
    errors.append(f"runtime is not {runtime}")
if plan.get("sandbox_network", {}).get("internal") is not True:
    errors.append("sandbox network is not internal=true")
if plan.get("egress_network", {}).get("internal") is not False:
    errors.append("egress network is not internal=false")
keys = ("id", "effect", "subject", "destination")
want = sorted([
    {"id": "sandbox-default-deny", "effect": "deny", "subject": "task-sandbox", "destination": "any-external-network"},
    {"id": "egress-gateway-allowed-exit", "effect": "allow", "subject": "egress-gateway", "destination": "external-network"},
], key=lambda r: r["id"])
got = sorted(({k: r.get(k) for k in keys} for r in plan.get("rules", [])), key=lambda r: r["id"])
if got != want:
    errors.append(f"rules differ from the expected pair: {got!r}")
commands = plan.get("commands", [])
if len(commands) != 2:
    errors.append(f"commands length {len(commands)}, want 2")
else:
    sandbox_cmd, egress_cmd = commands
    if sandbox_cmd[:3] != [runtime, "network", "create"] or "--internal" not in sandbox_cmd:
        errors.append("sandbox create command is wrong")
    if egress_cmd[:3] != [runtime, "network", "create"] or "--internal" in egress_cmd:
        errors.append("egress create command is wrong")
if errors:
    print("; ".join(errors))
    sys.exit(1)
PY

check_plan() {
  local name="$1" runtime="$2"
  if ! python3 "$TMP/check-plan.py" "$TMP/$name.out" "$runtime" >"$TMP/$name.check" 2>&1; then
    fail "$name: $(cat "$TMP/$name.check")"
  fi
}

expect_rc print_plan_podman 0 python3 "$SCRIPT" print-plan
check_plan print_plan_podman podman
expect_rc print_plan_docker 0 python3 "$SCRIPT" print-plan --runtime docker
check_plan print_plan_docker docker

# fake runtime: network create / inspect / container inspect / ps だけを持つ。
# state ファイルは $FAKE_STATE/networks/<name> で、中身は internal=true|false と scope=<値>（scope が無ければ network 名から決める。none は label なし）。
# ps は $FAKE_STATE/containers にあるコンテナの ID を、network に関係なくすべて返す。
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
  if [[ -n "${FAKE_INSPECT_OVERRIDE:-}" ]]; then cat "$FAKE_INSPECT_OVERRIDE"; exit 0; fi
  if [[ ! -f "$state/networks/$name" && "$name" == netid-* ]]; then
    # Docker と同じく、正式名に一致が無いときは ID の先頭部分で探す。
    match=("$state/networks/${name#netid-}"*)
    ((${#match[@]} == 1)) && name="$(basename "${match[0]}")"
  fi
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
  if [[ "$scope" == none ]]; then
    printf '[{"name":"%s","internal":%s,"labels":{}}]\n' "$name" "$internal"
  elif [[ "${FAKE_DOCKER_STYLE:-0}" == 1 ]]; then
    printf '[{"Name":%s,"Id":"netid-'"$name"'","Internal":%s,"Labels":{"pelway.egress.scope":%s}}]\n' \
      "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$name")" \
      "$internal" \
      "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$scope")"
  else
    printf '[{"name":%s,"id":"netid-'"$name"'","internal":%s,"labels":{"pelway.egress.scope":%s}}]\n' \
      "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$name")" \
      "$internal" \
      "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$scope")"
  fi
  exit 0
fi

if [[ "$1" == "ps" ]]; then
  [[ "${FAKE_PS_FAIL:-0}" == 1 ]] && { echo "ps failed" >&2; exit 125; }
  [[ "$*" == *--filter* ]] && { echo "ps must not filter" >&2; exit 2; }
  cat "$state/containers"
  exit 0
fi

if [[ "$1" == "container" && "$2" == "inspect" ]]; then
  case "$3" in
    multi-gateway)
      printf '[{"NetworkSettings":{"Networks":{"task-a":{},"task-b":{},"pelway-egress-external":{}}},"State":{"Status":"running"}}]\n'
      ;;
    no-internal-gateway)
      printf '[{"NetworkSettings":{"Networks":{"pelway-egress-external":{}}},"State":{"Status":"running"}}]\n'
      ;;
    two-network-sandbox)
      printf '[{"Id":"id-two","NetworkSettings":{"Networks":{"task-a":{},"task-b":{}}},"HostConfig":{"Privileged":false,"CapAdd":null}}]\n'
      ;;
    id-gateway | gateway-name)
      printf '[{"Id":"id-gateway","NetworkSettings":{"Networks":{"pelway-sandbox-internal":{"NetworkID":"net-1"}}}}]\n'
      ;;
    id-sandbox2)
      # イメージから引き継いだ label は、信頼する peer の根拠にならない。
      printf '[{"Id":"id-sandbox2","Config":{"Labels":{"pelway.egress.role":"trusted-peer"}},"NetworkSettings":{"Networks":{"pelway-sandbox-internal":{"NetworkID":"net-1"}}}}]\n'
      ;;
    id-peer-external | id-gateway-external)
      printf '[{"Id":"%s","NetworkSettings":{"Networks":{"pelway-sandbox-internal":{},"pelway-egress-external":{}}}}]\n' "$3"
      ;;
    id-peer-app)
      printf '[{"Id":"id-peer-app","NetworkSettings":{"Networks":{"pelway-sandbox-internal":{},"app":{}}}}]\n'
      ;;
    id-gateway-app)
      printf '[{"Id":"id-gateway-app","NetworkSettings":{"Networks":{"pelway-sandbox-internal":{},"pelway-egress-external":{},"app":{}}}}]\n'
      ;;
    id-empty-networks)
      printf '[{"Id":"id-empty-networks","NetworkSettings":{"Networks":{}}}]\n'
      ;;
    id-by-network-id)
      printf '[{"Id":"id-by-network-id","NetworkSettings":{"Networks":{"alias":{"NetworkID":"netid-pelway-sandbox-internal"}}}}]\n'
      ;;
    id-created-by-id)
      printf '[{"Id":"id-created-by-id","NetworkSettings":{"Networks":{"netid-pelway-sandbox-internal":{"NetworkID":""}}}}]\n'
      ;;
    id-created-by-prefix)
      printf '[{"Id":"id-created-by-prefix","NetworkSettings":{"Networks":{"netid-pelway-s":{"NetworkID":""}}}}]\n'
      ;;
    id-created-ambiguous)
      printf '[{"Id":"id-created-ambiguous","NetworkSettings":{"Networks":{"netid-pelway-":{"NetworkID":""}}}}]\n'
      ;;
    id-shares-*)
      # Docker は、ほかのコンテナの network 名前空間に入ったコンテナの Networks を空で返す。
      printf '[{"Id":"%s","HostConfig":{"NetworkMode":"container:%s"},"NetworkSettings":{"Networks":{}}}]\n' "$3" "${3#id-shares-}"
      ;;
    id-elsewhere)
      printf '[{"Id":"id-elsewhere","NetworkSettings":{"Networks":{"pelway-sandbox-internal-2":{"NetworkID":"pelway-sandbox-internal-2"}}}}]\n'
      ;;
    id-slirp)
      printf '[{"Id":"id-slirp","HostConfig":{"NetworkMode":"slirp4netns"},"NetworkSettings":{}}]\n'
      ;;
    id-no-networks)
      printf '[{"Id":"id-no-networks","HostConfig":{"NetworkMode":"bridge"},"NetworkSettings":{}}]\n'
      ;;
    good-sandbox | id-good)
      printf '[{"Id":"id-good","NetworkSettings":{"Networks":{"pelway-sandbox-internal":{}}},"HostConfig":{"Privileged":false,"CapAdd":null}}]\n'
      ;;
    bad-sandbox)
      printf '[{"Id":"id-bad","NetworkSettings":{"Networks":{"pelway-sandbox-internal":{},"pelway-egress-external":{}}},"HostConfig":{"Privileged":false,"CapAdd":null}}]\n'
      ;;
    privileged-sandbox)
      printf '[{"Id":"id-privileged","NetworkSettings":{"Networks":{"pelway-sandbox-internal":{}}},"HostConfig":{"Privileged":true,"CapAdd":null}}]\n'
      ;;
    net-admin-sandbox)
      printf '[{"Id":"id-net-admin","NetworkSettings":{"Networks":{"pelway-sandbox-internal":{}}},"HostConfig":{"Privileged":false,"CapAdd":["CAP_NET_ADMIN"]}}]\n'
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

# 対象を 1 件に確定できない応答と、network 名を照合できない応答は verify で拒否する。
printf '[{"name":"pelway-sandbox-internal","internal":true,"labels":{"pelway.egress.scope":"sandbox-internal"}},{"name":"other","internal":true,"labels":{"pelway.egress.scope":"sandbox-internal"}}]\n' > "$TMP/multi-object.json"
expect_rc verify_multi_object 1 env FAKE_INSPECT_OVERRIDE="$TMP/multi-object.json" python3 "$SCRIPT" verify --runtime-bin "$FAKE_BIN"
expect_contains verify_multi_object_err "$TMP/verify_multi_object.err" '1 件に確定できません'
printf '[{"internal":true,"labels":{"pelway.egress.scope":"sandbox-internal"}}]\n' > "$TMP/no-name.json"
expect_rc verify_no_name 1 env FAKE_INSPECT_OVERRIDE="$TMP/no-name.json" python3 "$SCRIPT" verify --runtime-bin "$FAKE_BIN"
expect_contains verify_no_name_err "$TMP/verify_no_name.err" 'name が None'

# check-* も network 名の共通検査を通し、sandbox と egress の同名指定や不正な名前を拒否する。
expect_rc check_sandbox_same_name 1 python3 "$SCRIPT" check-sandbox good-sandbox --runtime-bin "$FAKE_BIN" --egress-network pelway-sandbox-internal
expect_contains check_sandbox_same_name_err "$TMP/check_sandbox_same_name.err" '別名'
expect_rc check_gateway_same_name 1 python3 "$SCRIPT" check-gateway good-gateway --runtime-bin "$FAKE_BIN" --egress-network pelway-sandbox-internal
expect_contains check_gateway_same_name_err "$TMP/check_gateway_same_name.err" '別名'

CONTAINERS="$FAKE_STATE/containers"
printf 'id-good\n' > "$CONTAINERS"
expect_rc check_sandbox_good 0 python3 "$SCRIPT" check-sandbox good-sandbox --runtime-bin "$FAKE_BIN"
expect_rc check_sandbox_bad 1 python3 "$SCRIPT" check-sandbox bad-sandbox --runtime-bin "$FAKE_BIN"
expect_contains check_sandbox_bad_err "$TMP/check_sandbox_bad.err" 'pelway-egress-external'
expect_rc check_sandbox_privileged 1 python3 "$SCRIPT" check-sandbox privileged-sandbox --runtime-bin "$FAKE_BIN"
expect_rc check_sandbox_net_admin 1 python3 "$SCRIPT" check-sandbox net-admin-sandbox --runtime-bin "$FAKE_BIN"
expect_contains check_sandbox_net_admin_err "$TMP/check_sandbox_net_admin.err" 'NET_ADMIN'

# check_sandbox_case <名前> <期待する終了コード> <ホストにいるコンテナの ID（空白区切り）> <stderr に含む文字列> [追加の引数...]
check_sandbox_case() {
  local name="$1" want="$2" ids="$3" text="$4"
  shift 4
  tr ' ' '\n' <<<"$ids" > "$CONTAINERS"
  expect_rc "$name" "$want" python3 "$SCRIPT" check-sandbox good-sandbox --runtime-bin "$FAKE_BIN" "$@"
  [[ -z "$text" ]] || expect_contains "${name}_err" "$TMP/$name.err" "$text"
}

# 同じ内部 network には、--trusted-peer か --egress-gateway で渡したコンテナだけが同居できる。
# それ以外は、停止中でも、信頼する peer を名乗る label があっても、2 つ目の task sandbox として数える。
: > "$FAKE_LOG"
check_sandbox_case check_sandbox_trusted_peer 0 'id-good id-gateway' '' --trusted-peer gateway-name
expect_contains check_sandbox_lists_stopped "$FAKE_LOG" 'ps --all '
check_sandbox_case check_sandbox_unlisted_peer 1 'id-good id-gateway' 'id-gateway'
check_sandbox_case check_sandbox_shared 1 'id-good id-gateway id-sandbox2' 'id-sandbox2' --trusted-peer gateway-name
check_sandbox_case check_sandbox_shared_by_network_id 1 'id-good id-by-network-id' 'id-by-network-id'
check_sandbox_case check_sandbox_shared_by_id 1 'id-good id-created-by-id' 'id-created-by-id'
check_sandbox_case check_sandbox_shared_by_prefix 1 'id-good id-created-by-prefix' 'id-created-by-prefix'
check_sandbox_case check_sandbox_created_ambiguous 1 'id-good id-created-ambiguous' 'netid-pelway-'
# 別の network の正式名が、検査対象の network の ID の先頭部分と同じでも、同居とみなさない。
printf 'internal=true\n' > "$FAKE_STATE/networks/netid-pelway-s"
check_sandbox_case check_sandbox_name_like_id 0 'id-good id-created-by-prefix' ''
rm "$FAKE_STATE/networks/netid-pelway-s"
# network 名前空間を共有するコンテナは、共有する相手と同じ network にいるとみなす。
check_sandbox_case check_sandbox_shares_target 1 'id-good id-shares-id-good' 'id-shares-id-good'
check_sandbox_case check_sandbox_shares_gateway 1 'id-good id-gateway id-shares-id-gateway' 'id-shares-id-gateway' --trusted-peer gateway-name
check_sandbox_case check_sandbox_shares_unknown 1 'id-good id-shares-id-gone' 'id-gone'
check_sandbox_case check_sandbox_self_trusted 1 'id-good' '検査対象' --trusted-peer good-sandbox
check_sandbox_case check_sandbox_trusted_unknown 1 'id-good' 'no-such-peer' --trusted-peer no-such-peer

# 外部 network に接続してよいのは、--egress-gateway で渡したコンテナだけ。
check_sandbox_case check_sandbox_peer_external 1 'id-good id-peer-external' 'pelway-egress-external' --trusted-peer id-peer-external
check_sandbox_case check_sandbox_gateway 0 'id-good id-gateway-external' '' --egress-gateway id-gateway-external
check_sandbox_case check_sandbox_gateway_and_peer 0 'id-good id-gateway-external id-gateway' '' --egress-gateway id-gateway-external --trusted-peer gateway-name
check_sandbox_case check_sandbox_both_roles 1 'id-good id-gateway-external' 'pelway-egress-external' --egress-gateway id-gateway-external --trusted-peer id-gateway-external
check_sandbox_case check_sandbox_self_gateway 1 'id-good' '検査対象' --egress-gateway good-sandbox
# 信頼する peer は、internal network なら管理 label の無いものにも接続できる。gateway は管理 label のある内部 network に限る。
printf 'internal=true\nscope=none\n' > "$FAKE_STATE/networks/app"
check_sandbox_case check_sandbox_peer_unlabeled_internal 0 'id-good id-peer-app' '' --trusted-peer id-peer-app
check_sandbox_case check_sandbox_gateway_extra 1 'id-good id-gateway-app' 'network app' --egress-gateway id-gateway-app
printf 'internal=false\nscope=none\n' > "$FAKE_STATE/networks/app"
check_sandbox_case check_sandbox_peer_other_external 1 'id-good id-peer-app' 'app' --trusted-peer id-peer-app
rm "$FAKE_STATE/networks/app"
# 渡したコンテナの接続を読めないときは合格にしない。
check_sandbox_case check_sandbox_trusted_unreadable 1 'id-good id-no-networks' 'id-no-networks' --trusted-peer id-no-networks
check_sandbox_case check_sandbox_trusted_empty 1 'id-good id-empty-networks' 'id-empty-networks' --trusted-peer id-empty-networks
check_sandbox_case check_sandbox_trusted_network_gone 1 'id-good id-peer-app' 'no such network' --trusted-peer id-peer-app
check_sandbox_case check_sandbox_gateway_unreadable 1 'id-good id-no-networks' 'id-no-networks' --egress-gateway id-no-networks

# 名前の似た別の network や、runtime の network を使わないコンテナは、同居とみなさない。
check_sandbox_case check_sandbox_elsewhere 0 'id-good id-elsewhere id-slirp id-shares-id-elsewhere' ''

# 一覧やコンテナの接続を読めない、または一覧に検査対象がいないときは合格にしない。
check_sandbox_case check_sandbox_peer_gone 1 'id-good id-gone' 'id-gone'
check_sandbox_case check_sandbox_peer_unreadable 1 'id-good id-no-networks' 'id-no-networks'
check_sandbox_case check_sandbox_ps_empty 1 '' '一覧'
check_sandbox_case check_sandbox_ps_without_target 1 'id-gateway' '一覧'
printf 'id-good\n' > "$CONTAINERS"
expect_rc check_sandbox_ps_fail 1 env FAKE_PS_FAIL=1 python3 "$SCRIPT" check-sandbox good-sandbox --runtime-bin "$FAKE_BIN"
expect_contains check_sandbox_ps_fail_err "$TMP/check_sandbox_ps_fail.err" 'ps failed'
printf 'not-json\n' > "$TMP/not-json"
expect_rc check_sandbox_network_unreadable 1 env FAKE_INSPECT_OVERRIDE="$TMP/not-json" python3 "$SCRIPT" check-sandbox good-sandbox --runtime-bin "$FAKE_BIN"
expect_contains check_sandbox_network_unreadable_err "$TMP/check_sandbox_network_unreadable.err" 'JSON'

# 内部 network の属性か label が違えば、名前が合っていても task sandbox を合格にしない。
printf 'internal=false\n' > "$FAKE_STATE/networks/pelway-sandbox-internal"
expect_rc check_sandbox_non_internal 1 python3 "$SCRIPT" check-sandbox good-sandbox --runtime-bin "$FAKE_BIN"
printf 'internal=true\n' > "$FAKE_STATE/networks/pelway-sandbox-internal"

# 正しい内部 network でも、2 つに接続した task sandbox は拒否する。
printf 'internal=true\nscope=sandbox-internal\n' | tee "$FAKE_STATE/networks/task-a" > "$FAKE_STATE/networks/task-b"
printf 'id-two\n' > "$CONTAINERS"
expect_rc check_sandbox_two_networks 1 python3 "$SCRIPT" check-sandbox two-network-sandbox --runtime-bin "$FAKE_BIN" --sandbox-network task-a
expect_contains check_sandbox_two_networks_err "$TMP/check_sandbox_two_networks.err" 'task-b'

# egress gateway は、task sandbox ごとの内部 network 1 つ以上と外部 network ちょうど 1 つに接続していること。
expect_rc check_gateway_multi 0 python3 "$SCRIPT" check-gateway multi-gateway --runtime-bin "$FAKE_BIN"
expect_rc check_gateway_multi_named 0 python3 "$SCRIPT" check-gateway multi-gateway --runtime-bin "$FAKE_BIN" --sandbox-network task-b
expect_rc check_gateway_named_missing 1 python3 "$SCRIPT" check-gateway multi-gateway --runtime-bin "$FAKE_BIN" --sandbox-network task-c
expect_contains check_gateway_named_missing_err "$TMP/check_gateway_named_missing.err" 'task-c'
expect_rc check_gateway_no_internal 1 python3 "$SCRIPT" check-gateway no-internal-gateway --runtime-bin "$FAKE_BIN"
expect_contains check_gateway_no_internal_err "$TMP/check_gateway_no_internal.err" '内部 network'

# check_gateway_task_b <名前> <task-b の state> : 2 つ目の内部 network が規則と違えば拒否する。
check_gateway_task_b() {
  printf '%b' "$2" > "$FAKE_STATE/networks/task-b"
  expect_rc "$1" 1 python3 "$SCRIPT" check-gateway multi-gateway --runtime-bin "$FAKE_BIN"
  expect_contains "$1_err" "$TMP/$1.err" 'task-b'
}
check_gateway_task_b check_gateway_unlabeled 'internal=true\nscope=none\n'
check_gateway_task_b check_gateway_non_internal 'internal=false\nscope=sandbox-internal\n'
check_gateway_task_b check_gateway_second_external 'internal=false\nscope=egress-external\n'
expect_rc check_gateway_network_unreadable 1 env FAKE_INSPECT_OVERRIDE="$TMP/not-json" python3 "$SCRIPT" check-gateway good-gateway --runtime-bin "$FAKE_BIN"
expect_contains check_gateway_network_unreadable_err "$TMP/check_gateway_network_unreadable.err" 'JSON'

expect_rc check_gateway_good 0 python3 "$SCRIPT" check-gateway good-gateway --runtime-bin "$FAKE_BIN"
expect_rc check_gateway_bad 1 python3 "$SCRIPT" check-gateway bad-gateway --runtime-bin "$FAKE_BIN"
expect_contains check_gateway_bad_err "$TMP/check_gateway_bad.err" 'pelway-egress-external'
expect_rc check_gateway_extra 1 python3 "$SCRIPT" check-gateway extra-gateway --runtime-bin "$FAKE_BIN"
expect_contains check_gateway_extra_err "$TMP/check_gateway_extra.err" 'app'

# egress gateway が止まっているときは、接続がそろっていても許可された出口としない。
expect_rc check_gateway_stopped 1 python3 "$SCRIPT" check-gateway stopped-gateway --runtime-bin "$FAKE_BIN"
expect_contains check_gateway_stopped_err "$TMP/check_gateway_stopped.err" 'running'

# check-gateway は接続と稼働状態を 1 回の inspect で読む（入れ替え運用で別々のコンテナの結果を合成しない）。
: > "$FAKE_LOG"
expect_rc check_gateway_one_inspect 0 python3 "$SCRIPT" check-gateway good-gateway --runtime-bin "$FAKE_BIN"
[[ "$(grep -c '^container inspect ' "$FAKE_LOG")" == 1 ]] || fail 'check_gateway_one_inspect: container inspect が 1 回ではない'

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
