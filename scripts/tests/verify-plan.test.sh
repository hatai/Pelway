#!/usr/bin/env bash
# scripts/verify-plan と hk.pkl の差分ベース検証のテスト。
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PLANNER="$REPO/scripts/verify-plan"
HK_BIN="$(mise which hk 2>/dev/null || command -v hk || true)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()
fail() { failures+=("$1"); }
check_py() {
  local name="$1" out="$2" expr="$3"
  python3 -I -c 'import json, sys; d=json.loads(sys.stdin.read()); assert eval(sys.argv[1], {"d": d}), d' "$expr" <<<"$out" 2>/dev/null || fail "$name: $expr (got: $out)"
}
plan_files() { python3 -I "$PLANNER" --root "$REPO" --json "$@"; }

# 1. Live repo --file checks (split example paths so this test doesn't self-match them)
p_doc="docs/worklogs""/2099-01-01-inventory.md"
p_auth="crates/pelway-http""/src/auth.rs"
p_hlib="crates/pelway-http""/src/lib.rs"
p_clib="crates/pelway-contract""/src/lib.rs"
p_glib="crates/pelway-gateway""/src/lib.rs"
p_ipc="client/apps/desktop""/src/main/ipc.ts"
p_alert="scripts/agent-gh""-write-alert.py"
p_wf=".github/workflows""/verify.yml"
check_py docs_only "$(plan_files --file "$p_doc")" \
  'd["mode"]=="targeted" and d["hk_check"] and not d["rust_fmt"] and not d["rust_all"] and d["rust_crates"]==[] and not d["client_verify"] and d["script_tests"]==[]'
check_py http_auth "$(plan_files --file "$p_auth")" \
  'd["mode"]=="targeted" and d["rust_fmt"] and d["rust_crates"]==["pelway-client-ui","pelway-http"] and not d["client_verify"] and not d["contract_typegen_check"] and d["script_tests"]==[]'
check_py http_lib_codeql "$(plan_files --file "$p_hlib")" \
  '"scripts/tests/codeql-suppressions.test.sh" in d["script_tests"]'
check_py contract_rdeps "$(plan_files --file "$p_clib")" \
  'd["mode"]=="targeted" and d["contract_typegen_check"] and d["client_verify"] and {"pelway-contract","pelway-client-core","pelway-client-ui","pelway-http","pelway-runner","pelway-db"} <= set(d["rust_crates"]) and "scripts/tests/contract-typegen.test.sh" in d["script_tests"]'
check_py gateway_only "$(plan_files --file "$p_glib")" \
  'd["mode"]=="targeted" and d["rust_crates"]==["pelway-gateway"]'
check_py client_ipc "$(plan_files --file "$p_ipc")" \
  'd["mode"]=="targeted" and d["client_verify"] and not d["rust_fmt"] and d["rust_crates"]==[] and "scripts/tests/repo-doc-invariants.test.sh" in d["script_tests"]'
check_py script_1hop "$(plan_files --file "$p_alert")" \
  'd["mode"]=="targeted" and d["shellcheck"] and {"scripts/tests/agent-gh-resign.test.sh","scripts/tests/conductor-watch-resign-alert.test.sh"} <= set(d["script_tests"])'
check_py workflow_verify "$(plan_files --file "$p_wf")" \
  'd["mode"]=="targeted" and d["actions_lock_check"] and d["arbitre_check"] and {"scripts/tests/verify-trigger.test.sh","scripts/tests/actions-lock-check.test.sh"} <= set(d["script_tests"])'
for p in mise.toml mise.lock scripts/verify-plan unexpected.xyz; do
  check_py "full_$p" "$(plan_files --file "$p")" 'd["mode"]=="full"'
done
check_py explicit_all "$(plan_files --all --file "$p_doc")" 'd["mode"]=="full"'

# 2. Temp git repo + minimal Cargo workspace + fake cargo runner checks
T="$ROOT/ws"
mkdir -p "$T/crates/a/src" "$T/crates/b/src" "$T/crates/c/src" "$T/crates/pelway-gateway/src" "$T/docs/worklogs" "$ROOT/bin"
cat >"$T/Cargo.toml" <<'EOF'
[workspace]
resolver = "3"
members = ["crates/*"]
EOF
for d in a b c pelway-gateway; do
  name="pkg-$d"; [[ "$d" == pelway-gateway ]] && name="pelway-gateway"
  printf '[package]\nname = "%s"\nversion = "0.1.0"\nedition = "2021"\n' "$name" >"$T/crates/$d/Cargo.toml"
  printf 'pub fn f() {}\n' >"$T/crates/$d/src/lib.rs"
done
printf '\n[dependencies]\npkg-a = { path = "../a" }\n' >>"$T/crates/b/Cargo.toml"
cp "$REPO/hk.pkl" "$T/hk.pkl"
printf 'pub fn extra() {}\n' >"$T/crates/a/src/extra.rs"
printf '# readme\n' >"$T/README.md"
git -C "$T" init -q -b main
git -C "$T" config user.name test
git -C "$T" config user.email test@example.invalid
git -C "$T" add -A && git -C "$T" commit -q -m init
git -C "$T" update-ref refs/remotes/origin/main HEAD

check_py empty_diff "$(python3 -I "$PLANNER" --root "$T" --json)" 'd["mode"]=="full"'
check_py bad_base "$(python3 -I "$PLANNER" --root "$T" --json --base nonexistent-ref)" 'd["mode"]=="full"'

git -C "$T" checkout -q -b rename-escape
mkdir -p "$T/docs/worklogs"
git -C "$T" mv crates/a/src/extra.rs docs/worklogs/moved.rs
check_py rename_escape "$(python3 -I "$PLANNER" --root "$T" --json)" \
  'd["mode"]=="targeted" and d["rust_crates"]==["pkg-a","pkg-b"]'
git -C "$T" reset -q --hard HEAD && git -C "$T" clean -fdq

cat >"$ROOT/bin/cargo" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "metadata" ]]; then
  exec "$REAL_CARGO" "$@"
fi
printf '%s\n' "$*" >>"$FAKE_CARGO_LOG"
EOF
chmod +x "$ROOT/bin/cargo"
REAL_CARGO="$(mise which cargo 2>/dev/null || command -v cargo)"
CARGO_LOG="$ROOT/cargo.log"
run_fake() { : >"$CARGO_LOG"; PATH="$ROOT/bin:$PATH" REAL_CARGO="$REAL_CARGO" FAKE_CARGO_LOG="$CARGO_LOG" python3 -I "$PLANNER" --root "$T" "$@"; }

printf '// edit a\n' >>"$T/crates/a/src/lib.rs"
git -C "$T" add crates/a/src/lib.rs
run_fake --staged --run-rust-clippy || fail "staged_clippy_a exit"
grep -qF 'clippy -p pkg-a -p pkg-b --all-targets --locked --quiet -- -D warnings' "$CARGO_LOG" || fail "staged_clippy_a args: $(cat "$CARGO_LOG")"
run_fake --run-rust-test || fail "run_test_a exit"
grep -qF 'nextest run -p pkg-a -p pkg-b --locked --no-tests=pass' "$CARGO_LOG" || fail "run_test_a args: $(cat "$CARGO_LOG")"
git -C "$T" reset -q --hard HEAD

printf '// edit gw\n' >>"$T/crates/pelway-gateway/src/lib.rs"
git -C "$T" add crates/pelway-gateway/src/lib.rs
run_fake --staged --run-rust-clippy || fail "staged_clippy_gw exit"
grep -qF 'clippy -p pelway-gateway --all-targets --all-features --locked --quiet -- -D warnings' "$CARGO_LOG" || fail "staged_clippy_gw args: $(cat "$CARGO_LOG")"
run_fake --run-rust-test || fail "run_test_gw exit"
grep -qF 'nextest run -p pelway-gateway --all-features --locked --no-tests=pass' "$CARGO_LOG" || fail "run_test_gw args: $(cat "$CARGO_LOG")"
git -C "$T" reset -q --hard HEAD

printf '# lock\n' >"$T/Cargo.lock"
git -C "$T" add Cargo.lock
run_fake --staged --run-rust-clippy || fail "staged_clippy_lock exit"
grep -qF 'clippy --workspace --all-targets --locked --quiet -- -D warnings' "$CARGO_LOG" || fail "staged_clippy_lock args: $(cat "$CARGO_LOG")"
run_fake --run-rust-test || fail "run_test_lock exit"
grep -qF 'nextest run --workspace --locked' "$CARGO_LOG" || fail "run_test_lock args: $(cat "$CARGO_LOG")"
git -C "$T" reset -q --hard HEAD

# 3. hk.pkl checks
if [[ -z "$HK_BIN" ]]; then
  fail "hk binary not found"
else
  (cd "$REPO" && "$HK_BIN" validate >/dev/null 2>&1) || fail "hk validate failed"
  (cd "$REPO" && "$HK_BIN" check --all --plan 2>&1) | grep -q 'cargo_check' && fail "cargo_check still in hk check --all"
  git -C "$T" checkout -q -b docs-branch main
  mkdir -p "$T/docs/worklogs"
  printf 'note\n' >"$T/docs/worklogs/n.md" && git -C "$T" add docs/worklogs/n.md && git -C "$T" commit -q -m doc
  (cd "$T" && "$HK_BIN" run pre-push --why --from-ref main --to-ref HEAD 2>&1) | grep -q 'no files matched filters' || fail "pre-push did not skip cargo_test on docs-only"
  printf '// rs\n' >>"$T/crates/a/src/lib.rs" && git -C "$T" add crates/a/src/lib.rs && git -C "$T" commit -q -m rs
  (cd "$T" && "$HK_BIN" run pre-push --plan --from-ref main --to-ref HEAD 2>&1) | grep -qE '✓.*cargo_test' || fail "pre-push skipped cargo_test on rust change"
  mkdir -p "$T/scripts" && cp "$PLANNER" "$T/scripts/verify-plan"
  git -C "$T" reset -q --hard HEAD~1 && printf '// staged\n' >>"$T/crates/a/src/lib.rs" && git -C "$T" add crates/a/src/lib.rs
  : >"$CARGO_LOG"
  (cd "$T" && PATH="$ROOT/bin:$PATH" REAL_CARGO="$REAL_CARGO" FAKE_CARGO_LOG="$CARGO_LOG" "$HK_BIN" run pre-commit --staged --step cargo_clippy >/dev/null 2>&1) || fail "pre-commit cargo_clippy exit"
  grep -qF 'clippy -p pkg-a -p pkg-b --all-targets --locked --quiet -- -D warnings' "$CARGO_LOG" || fail "pre-commit missing targeted cargo_clippy override: $(cat "$CARGO_LOG")"
  : >"$CARGO_LOG"
  (cd "$T" && PATH="$ROOT/bin:$PATH" REAL_CARGO="$REAL_CARGO" FAKE_CARGO_LOG="$CARGO_LOG" "$HK_BIN" check --all --step cargo_clippy >/dev/null 2>&1) || fail "hk check --all cargo_clippy exit"
  grep -qF 'clippy --workspace --all-targets --locked --quiet -- -D warnings' "$CARGO_LOG" || fail "hk check --all missing workspace cargo_clippy: $(cat "$CARGO_LOG")"
fi

# 4. --run の引数検証（実行に入る前に止まること。重い検査は走らない）
run_out="$(PELWAY_SCRIPT_TEST_JOBS=abc python3 -I "$PLANNER" --root "$REPO" --run --file "$p_doc" 2>&1)"; rc=$?
[[ $rc -eq 2 ]] || fail "run_bad_jobs_env rc=$rc: $run_out"
python3 -I "$PLANNER" --root "$REPO" --run --jobs 0 --file "$p_doc" >/dev/null 2>&1; rc=$?
[[ $rc -eq 2 ]] || fail "run_jobs_zero rc=$rc"
python3 -I "$PLANNER" --root "$REPO" --run --jobs 2 --help >/dev/null 2>&1; rc=$?
[[ $rc -eq 0 ]] || fail "run_help rc=$rc"
python3 -I "$PLANNER" --root "$REPO" --run --run-rust-clippy --file "$p_doc" >/dev/null 2>&1; rc=$?
[[ $rc -eq 2 ]] || fail "run_rust_mutex rc=$rc"

# 4b. --run と --dry-run/--json の併用: 実行せず計画だけを表示して exit 0（mise run verify -- --dry-run の形）
dry_out="$(python3 -I "$PLANNER" --root "$REPO" --run --dry-run --file "$p_doc" 2>&1)"; rc=$?
[[ $rc -eq 0 ]] && grep -q '^mode: targeted' <<<"$dry_out" || fail "run_dry_run rc=$rc: $dry_out"
dry_all_out="$(python3 -I "$PLANNER" --root "$REPO" --run --all --dry-run --file "$p_doc" 2>&1)"; rc=$?
[[ $rc -eq 0 ]] && grep -q '^mode: full' <<<"$dry_all_out" || fail "run_all_dry_run rc=$rc: $dry_all_out"
json_out="$(python3 -I "$PLANNER" --root "$REPO" --run --json --file "$p_doc" 2>/dev/null)"; rc=$?
[[ $rc -eq 0 ]] && check_py run_json_plan "$json_out" 'd["mode"]=="targeted"' || fail "run_json_plan rc=$rc: $json_out"

# 5. mise run verify の差分ベース実行の end-to-end（一時リポジトリに [tasks.verify] を写し、docs/worklogs のみの変更で確かめる）
TGT="$ROOT/mise-verify-targeted"
mkdir -p "$TGT/scripts" "$TGT/docs/worklogs"
cp "$PLANNER" "$TGT/scripts/"
printf '/.hk-ran\n/.lint-ran\n' >"$TGT/.gitignore"
cat >"$TGT/mise.toml" <<'EOS'
[tasks.verify-lint]
run = "touch .lint-ran"
[tasks.verify-test]
run = "true"
[tasks.verify-static]
run = "true"
[tasks.hk-check]
run = "touch .hk-ran"
EOS
sed -n '/^\[tasks\.verify\]/,/^\[tasks\.verify-lint\]/p' "$REPO/mise.toml" | sed '$d' >>"$TGT/mise.toml"
git -C "$TGT" init -q -b main
git -C "$TGT" config user.name test
git -C "$TGT" config user.email test@example.invalid
git -C "$TGT" add -A && git -C "$TGT" commit -q -m init
git -C "$TGT" update-ref refs/remotes/origin/main HEAD
git -C "$TGT" switch -q -c agent/targeted
printf 'note\n' >"$TGT/docs/worklogs/note.md"
(cd "$TGT" && MISE_TRUSTED_CONFIG_PATHS="$TGT/mise.toml" mise run verify -- --dry-run >"$ROOT/tgt-dry.out" 2>&1); rc=$?
[[ "$rc" == 0 && ! -e "$TGT/.hk-ran" && ! -e "$TGT/.lint-ran" ]] && grep -q '^mode: targeted' "$ROOT/tgt-dry.out" ||
  fail "targeted_dry_run: rc=$rc out=$(cat "$ROOT/tgt-dry.out")"
(cd "$TGT" && MISE_TRUSTED_CONFIG_PATHS="$TGT/mise.toml" mise run verify >"$ROOT/tgt-run.out" 2>&1); rc=$?
[[ "$rc" == 0 && -f "$TGT/.hk-ran" && ! -e "$TGT/.lint-ran" ]] ||
  fail "targeted_run: rc=$rc hk=$(test -e "$TGT/.hk-ran" && echo y || echo n) lint=$(test -e "$TGT/.lint-ran" && echo y || echo n) out=$(cat "$ROOT/tgt-run.out")"
rm -f "$TGT/.hk-ran" "$TGT/.lint-ran"
(cd "$TGT" && MISE_TRUSTED_CONFIG_PATHS="$TGT/mise.toml" mise run verify -- --all >"$ROOT/tgt-all.out" 2>&1); rc=$?
[[ "$rc" == 0 && -f "$TGT/.lint-ran" ]] || fail "targeted_all_override: rc=$rc out=$(cat "$ROOT/tgt-all.out")"

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
