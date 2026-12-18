#!/usr/bin/env bash
# scripts/env-check と .env.schema の契約テスト
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="$(cd "$ROOT_DIR/.." && pwd)"
SCRIPT="$REPO/scripts/env-check"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
failures=()
unset XDG_CONFIG_HOME PELWAY_AGENT_FNOX_CONFIG PELWAY_AGENT_FNOX_CONFIG_REVIEW PELWAY_AGENT_TOKEN_PROVIDER PELWAY_AGENT_TOKEN PELWAY_AGENT_TOKEN_FILE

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

check_case() {
  local name="$1" want_rc="$2" want_out="$3"
  shift 3
  run_case "$name" "$@"
  expect_case "$name" "$want_rc" "$want_out"
}

# schema: agent-gh の完全な PELWAY_* 名を git grep で拾い、schema の項目か path-env と突き合わせる。
# 破壊対象: role ごとの path-env の付け違い、sandbox を fnox 設定へ戻す変更、抽出結果 0 件を成功扱いする変更。
(cd "$REPO" && git grep -h 'PELWAY_' -- scripts/agent-gh) | grep -oE 'PELWAY_[A-Z0-9_]+' | sort -u >"$TMP/agent_names.raw"
[[ -s "$TMP/agent_names.raw" ]] || failures+=("schema: extracted zero PELWAY names")
python3 - "$REPO" "$TMP/agent_names.raw" >"$TMP/schema_report.out" 2>"$TMP/schema_report.err" <<'PY'
import re, sys
from pathlib import Path
repo = Path(sys.argv[1])
raw = Path(sys.argv[2]).read_text().splitlines()
names = sorted({x for x in raw if not x.endswith('_')})
if not names:
    print('extracted zero complete PELWAY names')
item_re = re.compile(r'^([A-Z][A-Z0-9_]*)[ \t]*=')
items = {}
pending = []
for line in (repo / '.env.schema').read_text().splitlines():
    if line.startswith('#'):
        pending.append(line[1:].strip())
        continue
    match = item_re.match(line) if line.strip() else None
    if match:
        attrs = {}
        for comment in pending:
            for word in comment.split():
                if ':' not in word or word.startswith('@'):
                    continue
                key, value = word.split(':', 1)
                attrs[key] = value
        items[(attrs.get('tier', ''), attrs.get('role', ''), match[1])] = attrs
    pending = []
internal = {
    'PELWAY_AGENT_CLEAN_ENV': 'scripts/agent-gh-clean-env の内部切替',
    'PELWAY_AGENT_HOOKS_DIR': 'hook 探索の内部変数',
    'PELWAY_AGENT_ORIGINAL_HOOK': 'hook 引き継ぎの内部変数',
    'PELWAY_AGENT_PR_SIZE_GATE': 'push の門の内部変数',
    'PELWAY_AGENT_PUSH_EMAIL': 'push 名義の内部変数',
    'PELWAY_AGENT_PUSH_GUIDE': 'push 案内の内部変数',
    'PELWAY_AGENT_PUSH_NAME': 'push 名義の内部変数',
    'PELWAY_AGENT_SKIP_RESIGN': '再署名の運用例外',
    'PELWAY_AGENT_SKIP_VERIFY_GATE': 'verify の門の運用例外',
    'PELWAY_AGENT_VERIFY_GATE': 'verify の門の内部変数',
    'PELWAY_AGENT_TOKEN_VALIDATION': 'agent-gh 内部の検証モード切替',
}
for name in names:
    if name in internal:
        continue
    role = next((r for r in ('dev', 'review', 'qa') if name.startswith(f'PELWAY_{r.upper()}_')), None)
    if role:
        attrs = items.get(('fleet', role, name))
        if attrs is None:
            print(f'agent-gh item missing: fleet/{role}/{name}')
        elif attrs.get('kind') != 'fnox-secret':
            print(f'agent-gh item kind mismatch: fleet/{role}/{name}')
    elif not any(key[2] == name or attrs.get('path-env') == name for key, attrs in items.items()):
        print(f'agent-gh name missing from schema or path-env: {name}')
text = (repo / 'scripts/agent-gh').read_text()
dev_env = re.search(r'^fnox_config="\$\{(PELWAY_[A-Z0-9_]+):-', text, re.M)
review_env = re.search(r'^review_fnox_config="\$\{(PELWAY_[A-Z0-9_]+):-', text, re.M)
qa_env = re.search(r'qa ロールは (PELWAY_[A-Z0-9_]+) が必要', text)
if not (dev_env and review_env and qa_env):
    print('agent-gh role config env extraction failed')
else:
    expected = {'dev': dev_env[1], 'review': review_env[1], 'qa': qa_env[1]}
    for role, env_name in expected.items():
        item = f'PELWAY_{role.upper()}_FNOX_CONFIG_FILE'
        attrs = items.get(('fleet', role, item))
        if attrs is None:
            print(f'fleet/{role}: config file item missing')
        elif attrs.get('kind') != 'fnox-config-file':
            print(f'fleet/{role}: config file kind mismatch')
        elif attrs.get('path-env') != env_name:
            print(f'fleet/{role}: path-env {attrs.get("path-env")} != {env_name}')
for role in ('dev', 'review', 'qa'):
    old = f'PELWAY_{role.upper()}_INSTALLATION_TOKEN'
    if any(key[0] == 'sandbox' and key[2] == old for key in items):
        print(f'sandbox still declares injection token: {old}')
attrs = items.get(('fleet', 'qa', 'PELWAY_AGENT_FNOX_CONFIG'))
if attrs is None or attrs.get('kind') != 'env-var':
    print('fleet/qa: PELWAY_AGENT_FNOX_CONFIG env-var item missing')
sandbox_expected = {
    'PELWAY_AGENT_TOKEN_PROVIDER': 'env-token-provider',
    'PELWAY_AGENT_TOKEN': 'env-token',
    'PELWAY_AGENT_TOKEN_FILE': 'env-token-file',
}
for name, kind in sandbox_expected.items():
    attrs = items.get(('sandbox', 'shared', name))
    if attrs is None:
        print(f'sandbox/shared: {name} missing')
    elif attrs.get('kind') != kind:
        print(f'sandbox/shared: {name} kind {attrs.get("kind")} != {kind}')
if any(key[0] == 'sandbox' and attrs.get('kind') == 'fnox-config-file' for key, attrs in items.items()):
    print('sandbox still requires a fnox config file')
if ('collaborator', 'collaborator', 'PELWAY_COLLABORATOR_GH_LOGIN') not in items:
    print('contract item missing: collaborator/PELWAY_COLLABORATOR_GH_LOGIN')
PY
schema_rc=$?
[[ $schema_rc -eq 0 ]] || failures+=("schema: checker exited $schema_rc")
[[ ! -s "$TMP/schema_report.err" ]] || failures+=("schema: checker wrote stderr")
while IFS= read -r line; do failures+=("schema: $line"); done <"$TMP/schema_report.out"
if grep -Eq 'python3|tomllib' "$SCRIPT" || grep -Fq 'python3 -I scripts/env-check' "$REPO/mise.toml"; then
  failures+=("implementation: env-check still depends on Python")
fi

write_fnox_config() {
  local path="$1" provider="$2" key_file="$3" unrelated="$4" name
  shift 4
  mkdir -p "$(dirname "$path")"
  {
    printf '[providers.%s]\ntype = "age"\n' "$provider"
    [[ -z "$key_file" ]] || printf 'key_file = "%s"\n' "$key_file"
    printf '\n'
    [[ -z "$unrelated" ]] || printf '[providers.unrelated]\ntype = "age"\nkey_file = "unrelated-age.txt"\n\n'
    printf '[secrets]\n'
    for name in "$@"; do
      printf '%s = { value = "encrypted-secret-marker", provider = "%s" }\n' "$name" "$provider"
    done
  } >"$path"
}

empty_home="$TMP/empty-home"
mkdir -p "$empty_home"

# sandbox: env provider の指定と注入元（token か mode 0600 の token file のどちらか一方）を role ごとに確かめる。
# fnox 設定は sandbox の契約の代替にしない。
secret_marker='sandbox-injected-token-secret'
expected_missing=$'missing: PELWAY_AGENT_TOKEN_PROVIDER\nmissing: PELWAY_AGENT_TOKEN\nmissing: PELWAY_AGENT_TOKEN_FILE'
for sandbox_role in dev review qa; do
  check_case "sandbox_${sandbox_role}_missing" 1 "$expected_missing" env -u PELWAY_AGENT_TOKEN_PROVIDER -u PELWAY_AGENT_TOKEN -u PELWAY_AGENT_TOKEN_FILE HOME="$empty_home" bash "$SCRIPT" sandbox "$sandbox_role"
  check_case "sandbox_${sandbox_role}_present" 0 'env-check: ok' env -u PELWAY_AGENT_TOKEN_FILE PELWAY_AGENT_TOKEN_PROVIDER=env PELWAY_AGENT_TOKEN="$secret_marker" HOME="$empty_home" bash "$SCRIPT" sandbox "$sandbox_role"
  if grep -q "$secret_marker" "$TMP/sandbox_${sandbox_role}_present.out"; then failures+=("sandbox_${sandbox_role}_present: secret value leaked"); fi
done
fnox_home="$TMP/sandbox-fnox-home"
mkdir -p "$fnox_home/.config/pelway-agent"
: >"$fnox_home/.config/pelway-agent/fnox.toml"
check_case sandbox_fnox_not_substitute 1 "$expected_missing" env -u PELWAY_AGENT_TOKEN_PROVIDER -u PELWAY_AGENT_TOKEN -u PELWAY_AGENT_TOKEN_FILE HOME="$fnox_home" bash "$SCRIPT" sandbox dev
sandbox_token_file="$TMP/sandbox-token-file"
printf '%s' "$secret_marker" >"$sandbox_token_file"
chmod 600 "$sandbox_token_file"
leak_bin="$TMP/leak-bin"; mkdir -p "$leak_bin"
for probe in dirname awk stat; do printf '%s\n' '#!/usr/bin/env bash' "echo $probe >>\"\$ENV_CHECK_PROBE_LOG\"" "[[ -z \${PELWAY_AGENT_TOKEN+x} && -z \${PELWAY_AGENT_TOKEN_FILE+x} ]] || echo exported >>\"\$ENV_CHECK_LEAK_LOG\"" "exec /usr/bin/$probe \"\$@\"" >"$leak_bin/$probe"; chmod +x "$leak_bin/$probe"; done
leak_env() { env PATH="$leak_bin:/usr/bin:/bin" ENV_CHECK_LEAK_LOG="$TMP/leak.log" ENV_CHECK_PROBE_LOG="$TMP/probe.log" "$@"; }
check_case sandbox_token_file 0 'env-check: ok' leak_env PELWAY_AGENT_TOKEN_PROVIDER=env PELWAY_AGENT_TOKEN_FILE="$sandbox_token_file" bash "$SCRIPT" sandbox dev
for probe in dirname awk stat; do grep -qx "$probe" "$TMP/probe.log" || failures+=("sandbox_token_file: $probe probe did not start"); done
[[ ! -s "$TMP/leak.log" ]] || failures+=("sandbox_token_file: token env reached child")
chmod 644 "$sandbox_token_file"
check_case sandbox_token_file_mode 1 'missing: PELWAY_AGENT_TOKEN_FILE' env -u PELWAY_AGENT_TOKEN PELWAY_AGENT_TOKEN_PROVIDER=env PELWAY_AGENT_TOKEN_FILE="$sandbox_token_file" bash "$SCRIPT" sandbox dev
chmod 600 "$sandbox_token_file"
ln -s "$sandbox_token_file" "$TMP/sandbox-token-link"
check_case sandbox_token_file_symlink 1 'missing: PELWAY_AGENT_TOKEN_FILE' env -u PELWAY_AGENT_TOKEN PELWAY_AGENT_TOKEN_PROVIDER=env PELWAY_AGENT_TOKEN_FILE="$TMP/sandbox-token-link" bash "$SCRIPT" sandbox dev
cp "$sandbox_token_file" "$empty_home/sandbox-token"
check_case sandbox_token_file_tilde 1 'missing: PELWAY_AGENT_TOKEN_FILE' env -u PELWAY_AGENT_TOKEN PELWAY_AGENT_TOKEN_PROVIDER=env PELWAY_AGENT_TOKEN_FILE='~/sandbox-token' HOME="$empty_home" bash "$SCRIPT" sandbox dev
: >"$TMP/sandbox-token-empty"
check_case sandbox_token_file_empty 1 'missing: PELWAY_AGENT_TOKEN_FILE' env -u PELWAY_AGENT_TOKEN PELWAY_AGENT_TOKEN_PROVIDER=env PELWAY_AGENT_TOKEN_FILE="$TMP/sandbox-token-empty" bash "$SCRIPT" sandbox dev
python3 -c 'import sys; from pathlib import Path; Path(sys.argv[1]).write_text("x" * int(sys.argv[2]))' "$TMP/sandbox-token-empty" 4096
chmod 600 "$TMP/sandbox-token-empty"
check_case sandbox_token_file_limit 0 'env-check: ok' env -u PELWAY_AGENT_TOKEN PELWAY_AGENT_TOKEN_PROVIDER=env PELWAY_AGENT_TOKEN_FILE="$TMP/sandbox-token-empty" bash "$SCRIPT" sandbox dev
python3 -c 'import sys; from pathlib import Path; Path(sys.argv[1]).write_text("x" * int(sys.argv[2]))' "$TMP/sandbox-token-empty" 4097
check_case sandbox_token_file_oversize 1 'missing: PELWAY_AGENT_TOKEN_FILE' env -u PELWAY_AGENT_TOKEN PELWAY_AGENT_TOKEN_PROVIDER=env PELWAY_AGENT_TOKEN_FILE="$TMP/sandbox-token-empty" bash "$SCRIPT" sandbox dev
: >"$TMP/probe.log"; : >"$TMP/leak.log"
check_case sandbox_token_both 1 $'missing: PELWAY_AGENT_TOKEN\nmissing: PELWAY_AGENT_TOKEN_FILE' leak_env PELWAY_AGENT_TOKEN_PROVIDER=env PELWAY_AGENT_TOKEN="$secret_marker" PELWAY_AGENT_TOKEN_FILE="$sandbox_token_file" bash "$SCRIPT" sandbox dev
[[ ! -s "$TMP/leak.log" ]] || failures+=("sandbox_token_both: token env reached child")
for probe in dirname awk; do grep -qx "$probe" "$TMP/probe.log" || failures+=("sandbox_token_both: $probe probe did not start"); done
check_case sandbox_provider_wrong 1 'missing: PELWAY_AGENT_TOKEN_PROVIDER' env -u PELWAY_AGENT_TOKEN_FILE PELWAY_AGENT_TOKEN_PROVIDER=fnox PELWAY_AGENT_TOKEN="$secret_marker" bash "$SCRIPT" sandbox dev
check_case sandbox_token_whitespace 1 'missing: PELWAY_AGENT_TOKEN' env -u PELWAY_AGENT_TOKEN_FILE PELWAY_AGENT_TOKEN_PROVIDER=env PELWAY_AGENT_TOKEN="bad token" bash "$SCRIPT" sandbox dev

# fleet_missing: 空の HOME では dev の設定・age 鍵・fnox 項目を不足として検出する。
run_case fleet_missing env HOME="$empty_home" bash "$SCRIPT" fleet dev
expected=$'missing: PELWAY_DEV_FNOX_CONFIG_FILE\nmissing: PELWAY_DEV_AGE_KEY_FILE\nmissing: PELWAY_DEV_APP_ID\nmissing: PELWAY_DEV_APP_INSTALLATION_ID\nmissing: PELWAY_DEV_APP_KEY\nmissing: PELWAY_DEV_GIT_EMAIL'
expect_case fleet_missing 1 "$expected"

# fleet_unicode_config: UTF-8 として読めない設定は、traceback ではなく設定が無いときと同じ不足になる。
unicode_home="$TMP/unicode-home"
mkdir -p "$unicode_home/.config/pelway-agent" "$unicode_home/.config/fnox"
printf 'age-secret-key-marker\n' >"$unicode_home/.config/fnox/age.txt"
python3 -c 'import sys; from pathlib import Path; Path(sys.argv[1]).write_bytes("[providers.age]\ntype = \"age\"\n".encode("utf-16"))' "$unicode_home/.config/pelway-agent/fnox.toml"
check_case fleet_unicode_config 1 "$expected" env HOME="$unicode_home" bash "$SCRIPT" fleet dev

# fleet_incomplete: fnox の名前の判定は設定ファイルの読み取りまでなので、設定が読めれば残る不足は age 鍵だけ。
inc_home="$TMP/incomplete-home"
write_fnox_config "$inc_home/.config/pelway-agent/fnox.toml" age '' '' PELWAY_DEV_APP_ID
sed -i 's/, provider = "age"//' "$inc_home/.config/pelway-agent/fnox.toml"
check_case fleet_incomplete 1 'missing: PELWAY_DEV_AGE_KEY_FILE' env HOME="$inc_home" bash "$SCRIPT" fleet dev
if grep -q 'encrypted-secret-marker' "$TMP/fleet_incomplete.out"; then failures+=("fleet_incomplete: secret value leaked"); fi

# fleet_present: dev の設定と fnox 既定の age 鍵があれば通り、値は出ない。
full_home="$TMP/full-home"
mkdir -p "$full_home/.config/fnox"
printf 'age-secret-key-marker\n' >"$full_home/.config/fnox/age.txt"
write_fnox_config "$full_home/.config/pelway-agent/fnox.toml" age '' '' PELWAY_DEV_APP_ID PELWAY_DEV_APP_INSTALLATION_ID PELWAY_DEV_APP_KEY PELWAY_DEV_GIT_EMAIL
sed -i 's/, provider = "age"//' "$full_home/.config/pelway-agent/fnox.toml"
check_case fleet_present 0 'env-check: ok' env HOME="$full_home" bash "$SCRIPT" fleet dev
if grep -q 'encrypted-secret-marker\|age-secret-key-marker' "$TMP/fleet_present.out"; then failures+=("fleet_present: secret value leaked"); fi
check_case fleet_config_tilde 1 "$expected" env HOME="$full_home" PELWAY_AGENT_FNOX_CONFIG='~/.config/pelway-agent/fnox.toml' bash "$SCRIPT" fleet dev

# fleet_provider_key_scope: 対象の秘密が参照する provider の鍵だけを見る。schema 既定の provider や無関係な provider は要求しない。
provider_home="$TMP/provider-home"
write_fnox_config "$provider_home/.config/pelway-agent/fnox.toml" team_age team-age.txt yes PELWAY_DEV_APP_ID PELWAY_DEV_APP_INSTALLATION_ID PELWAY_DEV_APP_KEY PELWAY_DEV_GIT_EMAIL
printf 'team-age-key-marker\n' >"$provider_home/.config/pelway-agent/team-age.txt"
check_case fleet_custom_provider_present 0 'env-check: ok' env HOME="$provider_home" bash "$SCRIPT" fleet dev
sed -i 's/, provider = "team_age"//' "$provider_home/.config/pelway-agent/fnox.toml"
sed -i '1i default_provider = "team_age"' "$provider_home/.config/pelway-agent/fnox.toml"
check_case fleet_default_provider_present 0 'env-check: ok' env HOME="$provider_home" bash "$SCRIPT" fleet dev
rm "$provider_home/.config/pelway-agent/team-age.txt"
check_case fleet_custom_provider_missing 1 'missing: PELWAY_DEV_AGE_KEY_FILE' env HOME="$provider_home" bash "$SCRIPT" fleet dev

# review_present: key_file は設定ファイルからの相対パスを使う。
review_home="$TMP/review-home"
mkdir -p "$review_home/.config/pelway-agent-review"
printf 'review-age-key-marker\n' >"$review_home/.config/pelway-agent-review/age.txt"
write_fnox_config "$review_home/.config/pelway-agent-review/fnox.toml" review_age age.txt '' PELWAY_REVIEW_APP_ID PELWAY_REVIEW_APP_INSTALLATION_ID PELWAY_REVIEW_APP_KEY
check_case review_present 0 'env-check: ok' env HOME="$review_home" bash "$SCRIPT" fleet review

# review_default_age_key: key_file が無いときは role 用の場所ではなく fnox 既定の場所（XDG_CONFIG_HOME があればその下）を使う。
review_default_home="$TMP/review-default-home"
mkdir -p "$review_default_home/.config/pelway-agent-review"
printf 'review-age-key-marker\n' >"$review_default_home/.config/pelway-agent-review/age.txt"
write_fnox_config "$review_default_home/.config/pelway-agent-review/fnox.toml" review_age '' '' PELWAY_REVIEW_APP_ID PELWAY_REVIEW_APP_INSTALLATION_ID PELWAY_REVIEW_APP_KEY
check_case review_default_key_not_role_path 1 'missing: PELWAY_REVIEW_AGE_KEY_FILE' env HOME="$review_default_home" bash "$SCRIPT" fleet review
mkdir -p "$review_default_home/xdg/fnox"
printf 'age-secret-key-marker\n' >"$review_default_home/xdg/fnox/age.txt"
check_case review_default_key_xdg 0 'env-check: ok' env XDG_CONFIG_HOME="$review_default_home/xdg" HOME="$review_default_home" bash "$SCRIPT" fleet review

# qa_requires_config_env: qa は PELWAY_AGENT_FNOX_CONFIG が無いと不足になる。
run_case qa_requires_config_env env HOME="$empty_home" bash "$SCRIPT" fleet qa
[[ "$(cat "$TMP/qa_requires_config_env.rc")" == 1 ]] || failures+=("qa_requires_config_env: exit $(cat "$TMP/qa_requires_config_env.rc"), want 1")
grep -q '^missing: PELWAY_AGENT_FNOX_CONFIG$' "$TMP/qa_requires_config_env.out" || failures+=("qa_requires_config_env: config env not reported")

# qa_present: qa は既定パスの外に置いた設定を PELWAY_AGENT_FNOX_CONFIG で指して通る。代入形式・オプション形式の相対ファイル名でも awk・iconv が引数として解釈せず、標準入力で読む。
qa_home="$TMP/qa-home"
mkdir -p "$qa_home/outside-qa"
printf 'qa-age-key-marker\n' >"$qa_home/outside-qa/age.txt"
write_fnox_config "$qa_home/outside-qa/x=y" qa_age age.txt '' PELWAY_QA_APP_ID PELWAY_QA_INSTALLATION_ID PELWAY_QA_PRIVATE_KEY
check_case qa_present 0 'env-check: ok' env -C "$qa_home/outside-qa" PELWAY_AGENT_FNOX_CONFIG='x=y' HOME="$qa_home" bash "$SCRIPT" fleet qa
ln "$qa_home/outside-qa/x=y" "$qa_home/outside-qa/-o"
check_case qa_present_dashfile 0 'env-check: ok' env -C "$qa_home/outside-qa" PELWAY_AGENT_FNOX_CONFIG='-o' HOME="$qa_home" bash "$SCRIPT" fleet qa

# collaborator: github.com への gh auth status の成否を PELWAY_COLLABORATOR_GH_LOGIN に対応づける。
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
check_case collaborator_missing 1 'missing: PELWAY_COLLABORATOR_GH_LOGIN' env PATH="$fake_bin:/usr/bin:/bin" FAKE_GH_ARGS_LOG="$TMP/gh-args.log" FAKE_GH_COM_AUTH_RC=1 bash "$SCRIPT" collaborator
check_case collaborator_present 0 'env-check: ok' env PATH="$fake_bin:/usr/bin:/bin" FAKE_GH_ARGS_LOG="$TMP/gh-args.log" FAKE_GH_COM_AUTH_RC=0 bash "$SCRIPT" collaborator
expected=$'auth\nstatus\n--hostname\ngithub.com'
[[ "$(head -4 "$TMP/gh-args.log")" == "$expected" ]] || failures+=("collaborator: gh was not called with auth status --hostname github.com")

# bad_args: tier・role の誤りは終了コード 2。
run_case bad_args bash "$SCRIPT" fleet
[[ "$(cat "$TMP/bad_args.rc")" == 2 ]] || failures+=("bad_args: exit $(cat "$TMP/bad_args.rc"), want 2")

if ((${#failures[@]})); then
  printf '%s\n' "${failures[@]}" >&2
  exit 1
fi
echo "env-check.test: ok"
