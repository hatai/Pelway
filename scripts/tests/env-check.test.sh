#!/usr/bin/env bash
# scripts/env-check と .env.schema のテスト。
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="$(cd "$ROOT_DIR/.." && pwd)"
SCRIPT="$REPO/scripts/env-check"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
failures=()

run_case() {
  local name="$1"
  shift
  local out rc
  out="$("$@" 2>&1)"
  rc=$?
  printf '%s' "$out" >"$TMP/$name.out"
  printf '%s' "$rc" >"$TMP/$name.rc"
}

# schema: 3 tier の宣言があり、agent-gh が読む認証項目名が schema に載る。
# 破壊対象: tier や項目名を schema から消す変更。
schema_report="$(python3 - "$REPO" <<'PY'
import re, sys
from pathlib import Path
repo = Path(sys.argv[1])
schema = repo / ".env.schema"
if not schema.exists():
    print("schema missing")
    sys.exit(0)
text = schema.read_text()
items = set(re.findall(r"^([A-Z][A-Z0-9_]*)[ \t]*=", text, re.M))
for tier in ("fleet", "sandbox", "collaborator"):
    if not re.search(r"^# tier: " + tier + r"$", text, re.M):
        print(f"tier missing: {tier}")
agent_gh = (repo / "scripts/agent-gh").read_text().splitlines()
secret_names = set()
config_env_names = set()
for line in agent_gh:
    if "app_token" in line or "secret PELWAY" in line:
        secret_names.update(re.findall(r"PELWAY_[A-Z0-9_]+", line))
    if re.search(r"(fnox_config|review_fnox_config)=", line):
        config_env_names.update(re.findall(r"PELWAY_[A-Z0-9_]+", line))
for name in sorted(secret_names):
    if name not in items:
        print(f"agent-gh item missing: {name}")
for name in sorted(config_env_names):
    if name not in text:
        print(f"agent-gh config env missing: {name}")
for name in (
    "PELWAY_DEV_INSTALLATION_TOKEN",
    "PELWAY_REVIEW_INSTALLATION_TOKEN",
    "PELWAY_QA_INSTALLATION_TOKEN",
    "PELWAY_COLLABORATOR_GH_LOGIN",
):
    if name not in items:
        print(f"contract item missing: {name}")
PY
)"
if [[ -n "$schema_report" ]]; then
  while IFS= read -r line; do failures+=("schema: $line"); done <<<"$schema_report"
fi

# sandbox_missing: 注入トークンが無いとき、名前だけを出して非 0 で止まる。
# 破壊対象: 不足を成功扱いする変更、値を出力へ流す変更。
secret_marker='sandbox-token-secret-marker'
unset PELWAY_DEV_INSTALLATION_TOKEN PELWAY_REVIEW_INSTALLATION_TOKEN PELWAY_QA_INSTALLATION_TOKEN
run_case sandbox_missing env -u PELWAY_DEV_INSTALLATION_TOKEN python3 -I "$SCRIPT" sandbox dev
[[ "$(cat "$TMP/sandbox_missing.rc")" == 1 ]] || failures+=("sandbox_missing: exit $(cat "$TMP/sandbox_missing.rc"), want 1")
expected=$'missing: PELWAY_DEV_INSTALLATION_TOKEN'
[[ "$(cat "$TMP/sandbox_missing.out")" == "$expected" ]] || failures+=("sandbox_missing: output is not exactly the missing item name ($(cat "$TMP/sandbox_missing.out"))")
if grep -q "$secret_marker" "$TMP/sandbox_missing.out"; then failures+=("sandbox_missing: secret value leaked"); fi

# sandbox_present: 注入トークンがあれば通り、値は出ない。
run_case sandbox_present env PELWAY_DEV_INSTALLATION_TOKEN="$secret_marker" python3 -I "$SCRIPT" sandbox dev
[[ "$(cat "$TMP/sandbox_present.rc")" == 0 ]] || failures+=("sandbox_present: exit $(cat "$TMP/sandbox_present.rc"), want 0")
[[ "$(cat "$TMP/sandbox_present.out")" == 'env-check: ok' ]] || failures+=("sandbox_present: success output is not exactly env-check: ok")
if grep -q "$secret_marker" "$TMP/sandbox_present.out"; then failures+=("sandbox_present: secret value leaked"); fi

# fleet_missing: 空の HOME では dev の fnox 設定と PELWAY_DEV_APP_ID を不足として検出する。
# 破壊対象: 設定ファイルや fnox 項目の欠落を見逃す変更。
empty_home="$TMP/empty-home"
mkdir -p "$empty_home"
run_case fleet_missing env -u PELWAY_AGENT_FNOX_CONFIG HOME="$empty_home" python3 -I "$SCRIPT" fleet dev
[[ "$(cat "$TMP/fleet_missing.rc")" == 1 ]] || failures+=("fleet_missing: exit $(cat "$TMP/fleet_missing.rc"), want 1")
expected=$'missing: PELWAY_DEV_FNOX_CONFIG_FILE\nmissing: PELWAY_DEV_AGE_KEY_FILE\nmissing: PELWAY_DEV_APP_ID\nmissing: PELWAY_DEV_APP_INSTALLATION_ID\nmissing: PELWAY_DEV_APP_KEY\nmissing: PELWAY_DEV_GIT_EMAIL'
[[ "$(cat "$TMP/fleet_missing.out")" == "$expected" ]] || failures+=("fleet_missing: output is not exactly the missing item names ($(cat "$TMP/fleet_missing.out"))")
grep -q '^missing: PELWAY_DEV_APP_ID$' "$TMP/fleet_missing.out" || failures+=("fleet_missing: PELWAY_DEV_APP_ID not reported")

# fleet_incomplete: 設定ファイルがあっても、age 鍵と秘密項目の欠落を検出する。
inc_home="$TMP/incomplete-home"
mkdir -p "$inc_home/.config/pelway-agent"
cat >"$inc_home/.config/pelway-agent/fnox.toml" <<'TOML'
[providers.age]
type = "age"

[secrets]
PELWAY_DEV_APP_ID = { value = "encrypted-app-id-marker" }
TOML
run_case fleet_incomplete env -u PELWAY_AGENT_FNOX_CONFIG HOME="$inc_home" python3 -I "$SCRIPT" fleet dev
[[ "$(cat "$TMP/fleet_incomplete.rc")" == 1 ]] || failures+=("fleet_incomplete: exit $(cat "$TMP/fleet_incomplete.rc"), want 1")
grep -q '^missing: PELWAY_DEV_AGE_KEY_FILE$' "$TMP/fleet_incomplete.out" || failures+=("fleet_incomplete: age key item not reported")
grep -q '^missing: PELWAY_DEV_APP_INSTALLATION_ID$' "$TMP/fleet_incomplete.out" || failures+=("fleet_incomplete: missing secret not reported")
if grep -q 'encrypted-app-id-marker' "$TMP/fleet_incomplete.out"; then failures+=("fleet_incomplete: secret value leaked"); fi

# fleet_present: dev の設定・age 鍵・4 項目があれば通り、値は出ない。
full_home="$TMP/full-home"
mkdir -p "$full_home/.config/pelway-agent" "$full_home/.config/fnox"
printf 'age-secret-key-marker\n' >"$full_home/.config/fnox/age.txt"
cat >"$full_home/.config/pelway-agent/fnox.toml" <<'TOML'
[providers.age]
type = "age"

[secrets]
PELWAY_DEV_APP_ID = { value = "encrypted-app-id-marker" }
PELWAY_DEV_APP_INSTALLATION_ID = { value = "encrypted-installation-id-marker" }
PELWAY_DEV_APP_KEY = { value = "encrypted-app-key-marker" }
PELWAY_DEV_GIT_EMAIL = { value = "encrypted-git-email-marker" }
TOML
run_case fleet_present env -u PELWAY_AGENT_FNOX_CONFIG HOME="$full_home" python3 -I "$SCRIPT" fleet dev
[[ "$(cat "$TMP/fleet_present.rc")" == 0 ]] || failures+=("fleet_present: exit $(cat "$TMP/fleet_present.rc"), want 0 ($(cat "$TMP/fleet_present.out"))")
for marker in encrypted-app-id-marker encrypted-installation-id-marker encrypted-app-key-marker encrypted-git-email-marker age-secret-key-marker; do
  if grep -q "$marker" "$TMP/fleet_present.out"; then failures+=("fleet_present: value leaked: $marker"); fi
done

# review_present: review の設定・age 鍵・3 項目があれば通る。key_file は設定ファイルからの相対パスを使う。
review_home="$TMP/review-home"
mkdir -p "$review_home/.config/pelway-agent-review"
printf 'review-age-key-marker\n' >"$review_home/.config/pelway-agent-review/age.txt"
cat >"$review_home/.config/pelway-agent-review/fnox.toml" <<'TOML'
[providers.age]
type = "age"
key_file = "age.txt"

[secrets]
PELWAY_REVIEW_APP_ID = { value = "encrypted-review-app-id-marker" }
PELWAY_REVIEW_APP_INSTALLATION_ID = { value = "encrypted-review-installation-id-marker" }
PELWAY_REVIEW_APP_KEY = { value = "encrypted-review-app-key-marker" }
TOML
run_case review_present env -u PELWAY_AGENT_FNOX_CONFIG_REVIEW HOME="$review_home" python3 -I "$SCRIPT" fleet review
[[ "$(cat "$TMP/review_present.rc")" == 0 ]] || failures+=("review_present: exit $(cat "$TMP/review_present.rc"), want 0 ($(cat "$TMP/review_present.out"))")
for marker in encrypted-review-app-id-marker encrypted-review-installation-id-marker encrypted-review-app-key-marker review-age-key-marker; do
  if grep -q "$marker" "$TMP/review_present.out"; then failures+=("review_present: value leaked: $marker"); fi
done

# qa_requires_config_env: qa は PELWAY_AGENT_FNOX_CONFIG が無いと不足になる。
run_case qa_requires_config_env env -u PELWAY_AGENT_FNOX_CONFIG HOME="$empty_home" python3 -I "$SCRIPT" fleet qa
grep -q '^missing: PELWAY_AGENT_FNOX_CONFIG$' "$TMP/qa_requires_config_env.out" || failures+=("qa_requires_config_env: config env not reported")

# qa_present: qa は PELWAY_AGENT_FNOX_CONFIG が指す設定、既定の age 鍵、3 項目で通る。
qa_home="$TMP/qa-home"
mkdir -p "$qa_home/.config/pelway-agent-qa"
printf 'qa-age-key-marker\n' >"$qa_home/.config/pelway-agent-qa/age.txt"
cat >"$qa_home/.config/pelway-agent-qa/fnox.toml" <<'TOML'
[providers.age]
type = "age"

[secrets]
PELWAY_QA_APP_ID = { value = "encrypted-qa-app-id-marker" }
PELWAY_QA_INSTALLATION_ID = { value = "encrypted-qa-installation-id-marker" }
PELWAY_QA_PRIVATE_KEY = { value = "encrypted-qa-private-key-marker" }
TOML
run_case qa_present env PELWAY_AGENT_FNOX_CONFIG="$qa_home/.config/pelway-agent-qa/fnox.toml" HOME="$qa_home" python3 -I "$SCRIPT" fleet qa
[[ "$(cat "$TMP/qa_present.rc")" == 0 ]] || failures+=("qa_present: exit $(cat "$TMP/qa_present.rc"), want 0 ($(cat "$TMP/qa_present.out"))")
for marker in encrypted-qa-app-id-marker encrypted-qa-installation-id-marker encrypted-qa-private-key-marker qa-age-key-marker; do
  if grep -q "$marker" "$TMP/qa_present.out"; then failures+=("qa_present: value leaked: $marker"); fi
done

# collaborator: gh auth status の成否を PELWAY_COLLABORATOR_GH_LOGIN に対応づける。
fake_bin="$TMP/bin"
mkdir -p "$fake_bin"
cat >"$fake_bin/gh" <<'EOS'
#!/usr/bin/env bash
if [[ "${FAKE_GH_AUTH_RC:-1}" == 0 ]]; then exit 0; fi
exit 1
EOS
chmod +x "$fake_bin/gh"
run_case collaborator_missing env PATH="$fake_bin:/usr/bin:/bin" FAKE_GH_AUTH_RC=1 python3 -I "$SCRIPT" collaborator
[[ "$(cat "$TMP/collaborator_missing.rc")" == 1 ]] || failures+=("collaborator_missing: exit $(cat "$TMP/collaborator_missing.rc"), want 1")
expected=$'missing: PELWAY_COLLABORATOR_GH_LOGIN'
[[ "$(cat "$TMP/collaborator_missing.out")" == "$expected" ]] || failures+=("collaborator_missing: output is not exactly the missing item name ($(cat "$TMP/collaborator_missing.out"))")
run_case collaborator_present env PATH="$fake_bin:/usr/bin:/bin" FAKE_GH_AUTH_RC=0 python3 -I "$SCRIPT" collaborator
[[ "$(cat "$TMP/collaborator_present.rc")" == 0 ]] || failures+=("collaborator_present: exit $(cat "$TMP/collaborator_present.rc"), want 0")

# bad_args: tier・role の誤りは終了コード 2。
run_case bad_args python3 -I "$SCRIPT" fleet
[[ "$(cat "$TMP/bad_args.rc")" == 2 ]] || failures+=("bad_args: exit $(cat "$TMP/bad_args.rc"), want 2")

if ((${#failures[@]})); then
  printf '%s\n' "${failures[@]}" >&2
  exit 1
fi
echo "env-check.test: ok"
