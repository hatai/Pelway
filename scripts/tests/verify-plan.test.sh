#!/usr/bin/env bash
# scripts/verify-plan.ts と hk.pkl の差分ベース検証のテスト。
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PLANNER="$REPO/scripts/verify-plan.ts"
HK_BIN="$(mise which hk 2>/dev/null || command -v hk || true)"
BUN_BIN="$(mise which bun 2>/dev/null || command -v bun || true)"
BUN_DIR="$(dirname "$BUN_BIN")"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()
fail() { failures+=("$1"); }
[[ -x "$BUN_BIN" ]] || { echo "FAIL bun binary not found" >&2; exit 1; }
check_js() {
  local name="$1" out="$2" expr="$3"
  "$BUN_BIN" -e 'const fs = require("node:fs"); const d = JSON.parse(fs.readFileSync(0, "utf8")); if (!eval(Bun.argv[1])) process.exit(1);' "$expr" <<<"$out" 2>/dev/null || fail "$name: $expr (got: $out)"
}
plan_files() { "$BUN_BIN" "$PLANNER" --root "$REPO" --json "$@"; }

# 1. Live repo --file checks (split example paths so this test doesn't self-match them)
p_doc="docs/worklogs""/issue-1.md"
p_auth="crates/pelway-http""/src/auth.rs"
p_hlib="crates/pelway-http""/src/lib.rs"
p_clib="crates/pelway-contract""/src/lib.rs"
p_glib="crates/pelway-gateway""/src/lib.rs"
p_ipc="client/apps/desktop""/src/main/ipc.ts"
p_alert="scripts/agent-gh""-write-alert.py"
p_wf=".github/workflows""/verify.yml"
check_js docs_only "$(plan_files --file "$p_doc")" \
  'd.mode==="targeted" && d.hk_check && !d.rust_fmt && !d.rust_all && d.rust_crates.length===0 && !d.client_verify && d.script_tests.length===0'
check_js http_auth "$(plan_files --file "$p_auth")" \
  'd.mode==="targeted" && d.rust_fmt && JSON.stringify(d.rust_crates)==="[\"pelway-client-ui\",\"pelway-http\"]" && !d.client_verify && !d.contract_typegen_check && d.script_tests.length===0'
check_js http_lib_codeql "$(plan_files --file "$p_hlib")" \
  'd.script_tests.includes("scripts/tests/codeql-suppressions.test.sh")'
check_js contract_rdeps "$(plan_files --file "$p_clib")" \
  'd.mode==="targeted" && d.contract_typegen_check && d.client_verify && ["pelway-contract","pelway-client-core","pelway-client-ui","pelway-http","pelway-runner","pelway-db"].every((c)=>d.rust_crates.includes(c)) && d.script_tests.includes("scripts/tests/contract-typegen.test.sh")'
check_js gateway_only "$(plan_files --file "$p_glib")" \
  'd.mode==="targeted" && JSON.stringify(d.rust_crates)==="[\"pelway-gateway\"]"'
check_js client_ipc "$(plan_files --file "$p_ipc")" \
  'd.mode==="targeted" && d.client_verify && !d.rust_fmt && d.rust_crates.length===0 && d.script_tests.includes("scripts/tests/repo-doc-invariants.test.sh")'
check_js script_1hop "$(plan_files --file "$p_alert")" \
  'd.mode==="targeted" && d.shellcheck && d.script_tests.includes("scripts/tests/agent-gh-resign.test.sh") && d.script_tests.includes("scripts/tests/conductor-watch-resign-alert.test.sh")'
check_js workflow_verify "$(plan_files --file "$p_wf")" \
  'd.mode==="targeted" && d.actions_lock_check && d.arbitre_check && d.script_tests.includes("scripts/tests/verify-trigger.test.sh") && d.script_tests.includes("scripts/tests/actions-lock-check.test.sh")'
for p in mise.toml scripts/verify-plan.ts scripts/agent-verify-run unexpected.xyz; do
  check_js "full_$p" "$(plan_files --file "$p")" 'd.mode==="full"'
done
check_js explicit_all "$(plan_files --all --file "$p_doc")" 'd.mode==="full"'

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

check_js empty_diff "$("$BUN_BIN" "$PLANNER" --root "$T" --json)" 'd.mode==="full"'
check_js bad_base "$("$BUN_BIN" "$PLANNER" --root "$T" --json --base nonexistent-ref)" 'd.mode==="full"'

git -C "$T" checkout -q -b rename-escape
mkdir -p "$T/docs/worklogs"
git -C "$T" mv crates/a/src/extra.rs docs/worklogs/moved.rs
check_js rename_escape "$("$BUN_BIN" "$PLANNER" --root "$T" --json)" \
  'd.mode==="targeted" && JSON.stringify(d.rust_crates)==="[\"pkg-a\",\"pkg-b\"]"'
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
run_fake() { : >"$CARGO_LOG"; PATH="$ROOT/bin:$PATH" REAL_CARGO="$REAL_CARGO" FAKE_CARGO_LOG="$CARGO_LOG" "$BUN_BIN" "$PLANNER" --root "$T" "$@"; }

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
  mkdir -p "$T/scripts" && cp "$PLANNER" "$T/scripts/verify-plan.ts"
  git -C "$T" reset -q --hard HEAD~1 && printf '// staged\n' >>"$T/crates/a/src/lib.rs" && git -C "$T" add crates/a/src/lib.rs
  : >"$CARGO_LOG"
  (cd "$T" && PATH="$ROOT/bin:$BUN_DIR:$PATH" REAL_CARGO="$REAL_CARGO" FAKE_CARGO_LOG="$CARGO_LOG" "$HK_BIN" run pre-commit --staged --step cargo_clippy >/dev/null 2>&1) || fail "pre-commit cargo_clippy exit"
  grep -qF 'clippy -p pkg-a -p pkg-b --all-targets --locked --quiet -- -D warnings' "$CARGO_LOG" || fail "pre-commit missing targeted cargo_clippy override: $(cat "$CARGO_LOG")"
  : >"$CARGO_LOG"
  (cd "$T" && PATH="$ROOT/bin:$BUN_DIR:$PATH" REAL_CARGO="$REAL_CARGO" FAKE_CARGO_LOG="$CARGO_LOG" "$HK_BIN" check --all --step cargo_clippy >/dev/null 2>&1) || fail "hk check --all cargo_clippy exit"
  grep -qF 'clippy --workspace --all-targets --locked --quiet -- -D warnings' "$CARGO_LOG" || fail "hk check --all missing workspace cargo_clippy: $(cat "$CARGO_LOG")"
fi

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
