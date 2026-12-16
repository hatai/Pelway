#!/usr/bin/env bash
# scripts/env-check と .env.schema の契約テスト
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

expect_case() {
  local name="$1" want_rc="$2" want_out="$3"
  [[ "$(cat "$TMP/$name.rc")" == "$want_rc" ]] || failures+=("$name: exit $(cat "$TMP/$name.rc"), want $want_rc")
  [[ "$(cat "$TMP/$name.out")" == "$want_out" ]] || failures+=("$name: output is not exact ($(cat "$TMP/$name.out"))")
}

# schema: 3 tier の宣言があり、agent-gh が読む認証項目名が tier・role・項目名の組で schema に載る。
# 破壊対象: tier や項目名を schema から消す変更、role を付け違える変更、検査スクリプトの異常終了を見逃す変更。
python3 - "$REPO" >"$TMP/schema_report.out" 2>"$TMP/schema_report.err" <<'PY'
import re, sys
from pathlib import Path
repo = Path(sys.argv[1])
schema = repo / ".env.schema"
if not schema.exists():
    print("schema missing")
    sys.exit(0)
item_re = re.compile(r"^([A-Z][A-Z0-9_]*)[ \t]*=")
items = {}
pending = []
for line in schema.read_text().splitlines():
    if line.startswith("#"):
        pending.append(line[1:].strip())
        continue
    match = item_re.match(line) if line.strip() else None
    if match:
        attrs = {}
        for comment in pending:
            if ":" in comment and not comment.startswith("@"):
                key, value = comment.split(":", 1)
                attrs[key.strip()] = value.strip()
        items[(attrs.get("tier", ""), attrs.get("role", ""), match[1])] = attrs
    pending = []

def role_for_secret(name):
    for role in ("dev", "review", "qa"):
        if name.startswith(f"PELWAY_{role.upper()}_"):
            return role
    return None

secret_names = set()
config_env_names = set()
for line in (repo / "scripts/agent-gh").read_text().splitlines():
    if "app_token" in line or "secret PELWAY" in line:
        secret_names.update(re.findall(r"PELWAY_[A-Z0-9_]+", line))
    if re.search(r"(fnox_config|review_fnox_config)=", line):
        config_env_names.update(re.findall(r"PELWAY_[A-Z0-9_]+", line))
for name in sorted(secret_names):
    role = role_for_secret(name)
    if role is None:
        continue
    attrs = items.get(("fleet", role, name))
    if attrs is None:
        print(f"agent-gh item missing: fleet/{role}/{name}")
    elif attrs.get("kind") != "fnox-secret":
        print(f"agent-gh item kind mismatch: fleet/{role}/{name}")
for name in sorted(config_env_names):
    if not any(key[0] == "fleet" and attrs.get("kind") == "fnox-config-file" and attrs.get("path-env") == name for key, attrs in items.items()):
        print(f"agent-gh config env path-env missing: {name}")
for key in (
    ("sandbox", "dev", "PELWAY_DEV_INSTALLATION_TOKEN"),
    ("sandbox", "review", "PELWAY_REVIEW_INSTALLATION_TOKEN"),
    ("sandbox", "qa", "PELWAY_QA_INSTALLATION_TOKEN"),
    ("collaborator", "collaborator", "PELWAY_COLLABORATOR_GH_LOGIN"),
):
    if key not in items:
        print(f"contract item missing: {key[0]}/{key[1]}/{key[2]}")
PY
schema_rc=$?
[[ $schema_rc -eq 0 ]] || failures+=("schema: checker exited $schema_rc")
if [[ -s "$TMP/schema_report.err" ]]; then failures+=("schema: checker wrote stderr"); fi
if [[ -s "$TMP/schema_report.out" ]]; then
  while IFS= read -r line; do failures+=("schema: $line"); done <"$TMP/schema_report.out"
fi

# sandbox: 注入トークンが無いとき、role ごとに名前だけを出して非 0 で止まる。あれば通り、値は出ない。
# 破壊対象: 不足を成功扱いする変更、値を出力へ流す変更、review / qa の項目名だけを壊す変更。
secret_marker='test-secret-value-never-print'
unset PELWAY_DEV_INSTALLATION_TOKEN PELWAY_REVIEW_INSTALLATION_TOKEN PELWAY_QA_INSTALLATION_TOKEN
for sandbox_role in dev review qa; do
  token_name="PELWAY_${sandbox_role^^}_INSTALLATION_TOKEN"
  missing_case="sandbox_${sandbox_role}_missing"
  present_case="sandbox_${sandbox_role}_present"
  run_case "$missing_case" env -u "$token_name" python3 -I "$SCRIPT" sandbox "$sandbox_role"
  expect_case "$missing_case" 1 "missing: $token_name"
  if grep -q "$secret_marker" "$TMP/$missing_case.out"; then failures+=("$missing_case: secret value leaked"); fi
  run_case "$present_case" env "$token_name=$secret_marker" python3 -I "$SCRIPT" sandbox "$sandbox_role"
  expect_case "$present_case" 0 'env-check: ok'
  if grep -q "$secret_marker" "$TMP/$present_case.out"; then failures+=("$present_case: secret value leaked"); fi
done

write_fnox_config() {
  local path="$1" provider="$2" key_file="$3" unrelated="$4" name
  shift 4
  mkdir -p "$(dirname "$path")"
  {
    printf '[providers.%s]\ntype = "age"\n' "$provider"
    if [[ -n "$key_file" ]]; then printf 'key_file = "%s"\n' "$key_file"; fi
    printf '\n'
    if [[ -n "$unrelated" ]]; then printf '[providers.unrelated]\ntype = "age"\nkey_file = "unrelated-age.txt"\n\n'; fi
    printf '[secrets]\n'
    for name in "$@"; do
      printf '%s = { value = "encrypted-secret-marker", provider = "%s" }\n' "$name" "$provider"
    done
  } >"$path"
}

# fleet_missing: 空の HOME では dev の fnox 設定と PELWAY_DEV_APP_ID を不足として検出する。
empty_home="$TMP/empty-home"
mkdir -p "$empty_home"
run_case fleet_missing env -u PELWAY_AGENT_FNOX_CONFIG HOME="$empty_home" python3 -I "$SCRIPT" fleet dev
expected=$'missing: PELWAY_DEV_FNOX_CONFIG_FILE\nmissing: PELWAY_DEV_AGE_KEY_FILE\nmissing: PELWAY_DEV_APP_ID\nmissing: PELWAY_DEV_APP_INSTALLATION_ID\nmissing: PELWAY_DEV_APP_KEY\nmissing: PELWAY_DEV_GIT_EMAIL'
expect_case fleet_missing 1 "$expected"

# fleet_incomplete: 設定ファイルがあっても、age 鍵と秘密項目の欠落を検出する。
inc_home="$TMP/incomplete-home"
write_fnox_config "$inc_home/.config/pelway-agent/fnox.toml" age '' '' PELWAY_DEV_APP_ID
run_case fleet_incomplete env -u PELWAY_AGENT_FNOX_CONFIG HOME="$inc_home" python3 -I "$SCRIPT" fleet dev
[[ "$(cat "$TMP/fleet_incomplete.rc")" == 1 ]] || failures+=("fleet_incomplete: exit $(cat "$TMP/fleet_incomplete.rc"), want 1")
grep -q '^missing: PELWAY_DEV_AGE_KEY_FILE$' "$TMP/fleet_incomplete.out" || failures+=("fleet_incomplete: age key item not reported")
grep -q '^missing: PELWAY_DEV_APP_INSTALLATION_ID$' "$TMP/fleet_incomplete.out" || failures+=("fleet_incomplete: missing secret not reported")
if grep -q 'encrypted-secret-marker' "$TMP/fleet_incomplete.out"; then failures+=("fleet_incomplete: secret value leaked"); fi

# fleet_unicode_config: UTF-8 として読めない fnox 設定は traceback ではなく不足項目名になる。
unicode_home="$TMP/unicode-home"
mkdir -p "$unicode_home/.config/pelway-agent" "$unicode_home/.config/fnox"
printf 'age-secret-key-marker\n' >"$unicode_home/.config/fnox/age.txt"
python3 -c 'import sys; from pathlib import Path; Path(sys.argv[1]).write_bytes("[providers.age]\ntype = \"age\"\n".encode("utf-16"))' "$unicode_home/.config/pelway-agent/fnox.toml"
run_case fleet_unicode_config env -u PELWAY_AGENT_FNOX_CONFIG HOME="$unicode_home" python3 -I "$SCRIPT" fleet dev
expected=$'missing: PELWAY_DEV_FNOX_CONFIG_FILE\nmissing: PELWAY_DEV_APP_ID\nmissing: PELWAY_DEV_APP_INSTALLATION_ID\nmissing: PELWAY_DEV_APP_KEY\nmissing: PELWAY_DEV_GIT_EMAIL'
expect_case fleet_unicode_config 1 "$expected"

# fleet_present: dev の設定・age 鍵・4 項目があれば通り、値は出ない。
full_home="$TMP/full-home"
mkdir -p "$full_home/.config/fnox"
printf 'age-secret-key-marker\n' >"$full_home/.config/fnox/age.txt"
write_fnox_config "$full_home/.config/pelway-agent/fnox.toml" age '' '' PELWAY_DEV_APP_ID PELWAY_DEV_APP_INSTALLATION_ID PELWAY_DEV_APP_KEY PELWAY_DEV_GIT_EMAIL
run_case fleet_present env -u PELWAY_AGENT_FNOX_CONFIG HOME="$full_home" python3 -I "$SCRIPT" fleet dev
expect_case fleet_present 0 'env-check: ok'

# fleet_provider_key_scope: 無関係な provider の鍵では dev の鍵不足を埋められず、無関係な provider の鍵不足でも落ちない。
provider_home="$TMP/provider-home"
write_fnox_config "$provider_home/.config/pelway-agent/fnox.toml" age '' yes PELWAY_DEV_APP_ID PELWAY_DEV_APP_INSTALLATION_ID PELWAY_DEV_APP_KEY PELWAY_DEV_GIT_EMAIL
printf 'unrelated-age-key-marker\n' >"$provider_home/.config/pelway-agent/unrelated-age.txt"
run_case fleet_unrelated_key_cannot_substitute env -u PELWAY_AGENT_FNOX_CONFIG HOME="$provider_home" python3 -I "$SCRIPT" fleet dev
[[ "$(cat "$TMP/fleet_unrelated_key_cannot_substitute.rc")" == 1 ]] || failures+=("fleet_unrelated_key_cannot_substitute: exit $(cat "$TMP/fleet_unrelated_key_cannot_substitute.rc"), want 1")
grep -q '^missing: PELWAY_DEV_AGE_KEY_FILE$' "$TMP/fleet_unrelated_key_cannot_substitute.out" || failures+=("fleet_unrelated_key_cannot_substitute: age key item not reported")
mkdir -p "$provider_home/.config/fnox"
printf 'age-secret-key-marker\n' >"$provider_home/.config/fnox/age.txt"
rm "$provider_home/.config/pelway-agent/unrelated-age.txt"
run_case fleet_unrelated_key_not_required env -u PELWAY_AGENT_FNOX_CONFIG HOME="$provider_home" python3 -I "$SCRIPT" fleet dev
expect_case fleet_unrelated_key_not_required 0 'env-check: ok'

# review_present: review の設定・age 鍵・3 項目があれば通る。key_file は設定ファイルからの相対パスを使う。
review_home="$TMP/review-home"
mkdir -p "$review_home/.config/pelway-agent-review"
printf 'review-age-key-marker\n' >"$review_home/.config/pelway-agent-review/age.txt"
write_fnox_config "$review_home/.config/pelway-agent-review/fnox.toml" review_age age.txt '' PELWAY_REVIEW_APP_ID PELWAY_REVIEW_APP_INSTALLATION_ID PELWAY_REVIEW_APP_KEY
run_case review_present env -u PELWAY_AGENT_FNOX_CONFIG_REVIEW HOME="$review_home" python3 -I "$SCRIPT" fleet review
expect_case review_present 0 'env-check: ok'

# review_default_age_key: key_file が無いときは role 用の場所ではなく fnox 既定の age 鍵を使う。
review_default_home="$TMP/review-default-home"
mkdir -p "$review_default_home/.config/pelway-agent-review"
printf 'review-age-key-marker\n' >"$review_default_home/.config/pelway-agent-review/age.txt"
write_fnox_config "$review_default_home/.config/pelway-agent-review/fnox.toml" review_age '' '' PELWAY_REVIEW_APP_ID PELWAY_REVIEW_APP_INSTALLATION_ID PELWAY_REVIEW_APP_KEY
run_case review_default_key_not_role_path env -u PELWAY_AGENT_FNOX_CONFIG_REVIEW HOME="$review_default_home" python3 -I "$SCRIPT" fleet review
expect_case review_default_key_not_role_path 1 $'missing: PELWAY_REVIEW_AGE_KEY_FILE\nmissing: PELWAY_REVIEW_APP_ID\nmissing: PELWAY_REVIEW_APP_INSTALLATION_ID\nmissing: PELWAY_REVIEW_APP_KEY'
mkdir -p "$review_default_home/.config/fnox"
printf 'age-secret-key-marker\n' >"$review_default_home/.config/fnox/age.txt"
run_case review_default_key_present env -u PELWAY_AGENT_FNOX_CONFIG_REVIEW HOME="$review_default_home" python3 -I "$SCRIPT" fleet review
expect_case review_default_key_present 0 'env-check: ok'
rm "$review_default_home/.config/fnox/age.txt"
mkdir -p "$review_default_home/xdg/fnox"
printf 'age-secret-key-marker\n' >"$review_default_home/xdg/fnox/age.txt"
run_case review_default_key_xdg env -u PELWAY_AGENT_FNOX_CONFIG_REVIEW XDG_CONFIG_HOME="$review_default_home/xdg" HOME="$review_default_home" python3 -I "$SCRIPT" fleet review
expect_case review_default_key_xdg 0 'env-check: ok'

# qa_requires_config_env: qa は PELWAY_AGENT_FNOX_CONFIG が無いと不足になる。
run_case qa_requires_config_env env -u PELWAY_AGENT_FNOX_CONFIG HOME="$empty_home" python3 -I "$SCRIPT" fleet qa
grep -q '^missing: PELWAY_AGENT_FNOX_CONFIG$' "$TMP/qa_requires_config_env.out" || failures+=("qa_requires_config_env: config env not reported")

# qa_present: qa は PELWAY_AGENT_FNOX_CONFIG が指す設定、age 鍵、3 項目で通る。
qa_home="$TMP/qa-home"
mkdir -p "$qa_home/.config/pelway-agent-qa"
printf 'qa-age-key-marker\n' >"$qa_home/.config/pelway-agent-qa/age.txt"
write_fnox_config "$qa_home/.config/pelway-agent-qa/fnox.toml" qa_age age.txt '' PELWAY_QA_APP_ID PELWAY_QA_INSTALLATION_ID PELWAY_QA_PRIVATE_KEY
run_case qa_present env PELWAY_AGENT_FNOX_CONFIG="$qa_home/.config/pelway-agent-qa/fnox.toml" HOME="$qa_home" python3 -I "$SCRIPT" fleet qa
expect_case qa_present 0 'env-check: ok'

# collaborator: github.com への gh auth status の成否を PELWAY_COLLABORATOR_GH_LOGIN に対応づける。
# 破壊対象: hostname を指定せず Enterprise だけの login を成功扱いする変更。
fake_bin="$TMP/bin"
mkdir -p "$fake_bin"
cat >"$fake_bin/gh" <<'EOS'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "${FAKE_GH_ARGS_LOG:?}"
if [[ "$*" == "auth status --hostname github.com" ]]; then
  exit "${FAKE_GH_COM_AUTH_RC:-1}"
fi
exit 0
EOS
chmod +x "$fake_bin/gh"
run_case collaborator_missing env PATH="$fake_bin:/usr/bin:/bin" FAKE_GH_ARGS_LOG="$TMP/gh-args.log" FAKE_GH_COM_AUTH_RC=1 python3 -I "$SCRIPT" collaborator
expect_case collaborator_missing 1 'missing: PELWAY_COLLABORATOR_GH_LOGIN'
run_case collaborator_present env PATH="$fake_bin:/usr/bin:/bin" FAKE_GH_ARGS_LOG="$TMP/gh-args.log" FAKE_GH_COM_AUTH_RC=0 python3 -I "$SCRIPT" collaborator
expect_case collaborator_present 0 'env-check: ok'
expected=$'auth\nstatus\n--hostname\ngithub.com'
[[ "$(head -4 "$TMP/gh-args.log")" == "$expected" ]] || failures+=("collaborator: gh was not called with auth status --hostname github.com")

# bad_args: tier・role の誤りは終了コード 2。
run_case bad_args python3 -I "$SCRIPT" fleet
[[ "$(cat "$TMP/bad_args.rc")" == 2 ]] || failures+=("bad_args: exit $(cat "$TMP/bad_args.rc"), want 2")

if ((${#failures[@]})); then
  printf '%s\n' "${failures[@]}" >&2
  exit 1
fi
echo "env-check.test: ok"
