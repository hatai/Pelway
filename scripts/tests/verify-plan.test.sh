#!/usr/bin/env bash
# scripts/verify-plan.ts と hk.pkl の差分ベース検証のテスト。
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PLANNER="$REPO/scripts/verify-plan.ts"
HK_BIN="$(mise which hk 2>/dev/null || command -v hk || true)"
BUN_BIN="$(mise which bun 2>/dev/null || command -v bun || true)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()
fail() { failures+=("$1"); }
[[ -x "$BUN_BIN" ]] || { echo "FAIL bun binary not found" >&2; exit 1; }
# mise run は子ディレクトリで有効でない mise/installs 配下の PATH を落とすため、一時ディレクトリ配下の symlink 経由で渡す。
BUN_LINK_DIR="$ROOT/bun-bin"
mkdir -p "$BUN_LINK_DIR"
ln -s "$BUN_BIN" "$BUN_LINK_DIR/bun"
check_js() {
  local name="$1" out="$2" expr="$3"
  "$BUN_BIN" -e 'const fs = require("node:fs"); const d = JSON.parse(fs.readFileSync(0, "utf8")); if (!eval(Bun.argv[1])) process.exit(1);' "$expr" <<<"$out" 2>/dev/null || fail "$name: $expr (got: $out)"
}
plan_files() { "$BUN_BIN" "$PLANNER" --root "$REPO" --json "$@"; }

# 1. Live repo --file checks (split example paths so this test doesn't self-match them)
p_doc="docs/worklogs""/2099-01-01-inventory.md"
p_token="docs/design-system/tokens/pelway"".tokens.json"
p_auth="crates/pelway-http""/src/auth.rs"
p_hlib="crates/pelway-http""/src/lib.rs"
p_clib="crates/pelway-contract""/src/lib.rs"
p_glib="crates/pelway-gateway""/src/lib.rs"
p_ipc="client/apps/desktop""/src/main/ipc.ts"
p_state="scripts/patrol""-state-update"
p_wf=".github/workflows""/verify.yml"
p_skill=".agents/skills/command-team""/SKILL.md"
p_runbook="docs/agents""/grokbot-runbook.md"
p_ensure="scripts/conductor-watch""-ensure.sh"
p_watch="scripts/conductor""-watch.sh"
check_js docs_only "$(plan_files --file "$p_doc")" \
  'd.mode==="targeted" && d.hk_check && d.typos_check && !d.rust_fmt && !d.rust_all && d.rust_crates.length===0 && !d.client_verify && d.script_tests.length===0'
check_js token_canonical_client_verify "$(plan_files --file "$p_token")" \
  'd.mode==="targeted" && d.client_verify && !d.rust_fmt && d.rust_crates.length===0'
check_js typos_toml "$(plan_files --file typos.toml)" 'd.mode==="targeted" && d.typos_check && d.hk_check'
for p in "$p_doc" "$p_auth" "$p_ipc"; do
  check_js "doc_assets_always_$p" "$(plan_files --file "$p")" 'd.doc_links_check && d.media_dirs_check'
done
check_js http_auth "$(plan_files --file "$p_auth")" \
  'd.mode==="targeted" && d.rust_fmt && JSON.stringify(d.rust_crates)==="[\"pelway-http\"]" && !d.client_verify && !d.contract_typegen_check && d.script_tests.length===0'
check_js http_lib_codeql "$(plan_files --file "$p_hlib")" \
  'd.script_tests.includes("scripts/tests/codeql-suppressions.test.sh")'
check_js contract_rdeps "$(plan_files --file "$p_clib")" \
  'd.mode==="targeted" && d.contract_typegen_check && d.client_verify && ["pelway-contract","pelway-http","pelway-runner","pelway-db"].every((c)=>d.rust_crates.includes(c)) && d.script_tests.includes("scripts/tests/contract-typegen.test.sh")'
check_js gateway_only "$(plan_files --file "$p_glib")" \
  'd.mode==="targeted" && JSON.stringify(d.rust_crates)==="[\"pelway-gateway\"]"'
check_js client_ipc "$(plan_files --file "$p_ipc")" \
  'd.mode==="targeted" && d.client_verify && !d.rust_fmt && d.rust_crates.length===0 && d.script_tests.includes("scripts/tests/repo-doc-invariants.test.sh")'
check_js script_1hop "$(plan_files --file "$p_state")" \
  'd.mode==="targeted" && d.shellcheck && d.script_tests.includes("scripts/tests/patrol-state-update.test.sh") && d.script_tests.includes("scripts/tests/conductor-watch-patrol-state.test.sh")'
# 文書とスキルだけの変更では、ensure の動作検査（約 1 分）ではなく文書側の検査だけを選ぶ。
for p in "$p_skill" "$p_runbook"; do
  check_js "ensure_docs_$p" "$(plan_files --file "$p")" \
    'd.script_tests.includes("scripts/tests/conductor-watch-ensure-docs.test.sh") && !d.script_tests.includes("scripts/tests/conductor-watch-ensure.test.sh")'
done
for p in "$p_ensure" "$p_watch"; do
  check_js "ensure_behavior_$p" "$(plan_files --file "$p")" \
    'd.script_tests.includes("scripts/tests/conductor-watch-ensure.test.sh")'
done
check_js workflow_verify "$(plan_files --file "$p_wf")" \
  'd.mode==="targeted" && d.actions_lock_check && d.arbitre_check && d.script_tests.includes("scripts/tests/verify-trigger.test.sh") && d.script_tests.includes("scripts/tests/actions-lock-check.test.sh")'
check_js actions_lock_ts "$(plan_files --file scripts/actions-lock-check.ts)" \
  'd.mode==="targeted" && d.actions_lock_check && d.shellcheck'
check_js deny_check_ts "$(plan_files --file scripts/deny-check.ts)" \
  'd.mode==="targeted" && d.deny_check && d.shellcheck'
check_js deny_warn_ts "$(plan_files --file scripts/deny-warn-extract.ts)" \
  'd.mode==="targeted" && d.deny_check && d.shellcheck'
check_js toolchain_ts "$(plan_files --file scripts/toolchain-check.ts)" \
  'd.mode==="targeted" && d.toolchain_check && d.shellcheck'
check_js shellcheck_ts "$(plan_files --file scripts/shellcheck.ts)" \
  'd.mode==="targeted" && d.shellcheck'
check_js tool_cmd_ts "$(plan_files --file scripts/lib/tool-cmd.ts)" \
  'd.mode==="targeted" && d.deny_check && d.toolchain_check && d.actions_lock_check && d.shellcheck'
for p in mise.toml mise.lock scripts/verify-plan.ts unexpected.xyz; do
  check_js "full_$p" "$(plan_files --file "$p")" 'd.mode==="full"'
done
p_ael=".ael""/system.k"
check_js ael_spec "$(plan_files --file "$p_ael")" 'd.mode==="targeted" && d.ael_check && d.script_tests.includes("scripts/tests/ael-boundaries.test.sh")'
check_js ael_crates "$(plan_files --file "$p_auth")" 'd.ael_check'
check_js ael_docs_only "$(plan_files --file "$p_doc")" '!d.ael_check'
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
  (cd "$T" && PATH="$ROOT/bin:$BUN_LINK_DIR:$PATH" REAL_CARGO="$REAL_CARGO" FAKE_CARGO_LOG="$CARGO_LOG" "$HK_BIN" run pre-commit --staged --step cargo_clippy >/dev/null 2>&1) || fail "pre-commit cargo_clippy exit"
  grep -qF 'clippy -p pkg-a -p pkg-b --all-targets --locked --quiet -- -D warnings' "$CARGO_LOG" || fail "pre-commit missing targeted cargo_clippy override: $(cat "$CARGO_LOG")"
  : >"$CARGO_LOG"
  (cd "$T" && PATH="$ROOT/bin:$BUN_LINK_DIR:$PATH" REAL_CARGO="$REAL_CARGO" FAKE_CARGO_LOG="$CARGO_LOG" "$HK_BIN" check --all --step cargo_clippy >/dev/null 2>&1) || fail "hk check --all cargo_clippy exit"
  grep -qF 'clippy --workspace --all-targets --locked --quiet -- -D warnings' "$CARGO_LOG" || fail "hk check --all missing workspace cargo_clippy: $(cat "$CARGO_LOG")"
fi

# 4. --run の引数検証（実行に入る前に止まること。重い検査は走らない）
run_out="$(PELWAY_SCRIPT_TEST_JOBS=abc "$BUN_BIN" "$PLANNER" --root "$REPO" --run --file "$p_doc" 2>&1)"; rc=$?
[[ $rc -eq 2 ]] || fail "run_bad_jobs_env rc=$rc: $run_out"
"$BUN_BIN" "$PLANNER" --root "$REPO" --run --jobs 0 --file "$p_doc" >/dev/null 2>&1; rc=$?
[[ $rc -eq 2 ]] || fail "run_jobs_zero rc=$rc"
"$BUN_BIN" "$PLANNER" --root "$REPO" --run --jobs 2 --help >/dev/null 2>&1; rc=$?
[[ $rc -eq 0 ]] || fail "run_help rc=$rc"
"$BUN_BIN" "$PLANNER" --root "$REPO" --run --run-rust-clippy --file "$p_doc" >/dev/null 2>&1; rc=$?
[[ $rc -eq 2 ]] || fail "run_rust_mutex rc=$rc"

# 4b. --run と --dry-run/--json の併用: 実行せず計画だけを表示して exit 0（mise run verify -- --dry-run の形）
dry_out="$("$BUN_BIN" "$PLANNER" --root "$REPO" --run --dry-run --file "$p_doc" 2>&1)"; rc=$?
[[ $rc -eq 0 ]] && grep -q '^mode: targeted' <<<"$dry_out" && grep -q 'typos-check' <<<"$dry_out" || fail "run_dry_run rc=$rc: $dry_out"
dry_all_out="$("$BUN_BIN" "$PLANNER" --root "$REPO" --run --all --dry-run --file "$p_doc" 2>&1)"; rc=$?
[[ $rc -eq 0 ]] && grep -q '^mode: full' <<<"$dry_all_out" || fail "run_all_dry_run rc=$rc: $dry_all_out"
json_out="$("$BUN_BIN" "$PLANNER" --root "$REPO" --run --json --file "$p_doc" 2>/dev/null)"; rc=$?
[[ $rc -eq 0 ]] && check_js run_json_plan "$json_out" 'd.mode==="targeted"' || fail "run_json_plan rc=$rc: $json_out"

# 5. mise run verify の差分ベース実行の end-to-end（一時リポジトリに [tasks.verify] を写し、docs/worklogs のみの変更で確かめる）
TGT="$ROOT/mise-verify-targeted"
mkdir -p "$TGT/scripts" "$TGT/docs/worklogs"
cp "$PLANNER" "$TGT/scripts/verify-plan.ts"
printf '/.hk-ran\n/.typos-ran\n/.lint-ran\n/.links-ran\n/.media-ran\n/.ael-ran\n' >"$TGT/.gitignore"
cat >"$TGT/mise.toml" <<'EOS'
[tasks.verify-lint]
run = "touch .lint-ran"
[tasks.verify-test]
run = "true"
[tasks.verify-static]
run = "true"
[tasks.hk-check]
run = "touch .hk-ran"
[tasks.typos-check]
run = "touch .typos-ran"
[tasks.doc-links-check]
run = "touch .links-ran"
[tasks.media-dirs-check]
run = "touch .media-ran"
[tasks.ael-check]
run = "touch .ael-ran"
EOS
sed -n '/^\[tasks\.verify\]/,/^\[tasks\.verify-lint\]/p' "$REPO/mise.toml" | sed '$d' >>"$TGT/mise.toml"
git -C "$TGT" init -q -b main
git -C "$TGT" config user.name test
git -C "$TGT" config user.email test@example.invalid
git -C "$TGT" add -A && git -C "$TGT" commit -q -m init
git -C "$TGT" update-ref refs/remotes/origin/main HEAD
git -C "$TGT" switch -q -c agent/targeted
printf 'note\n' >"$TGT/docs/worklogs/note.md"
# fixture 内の mise run が mise の状態を呼び出し元の MISE_STATE_DIR に書き込まないよう、状態ディレクトリを $TGT の外へ向ける (
# $TGT 内だと verify-plan.ts の差分と scripts/doc-claims の対象になる)。CALLER_STATE は呼び出し元の状態ディレクトリの身代わり。
MISE_STATE="$ROOT/mise-state"
CALLER_STATE="$ROOT/caller-state"
mkdir -p "$MISE_STATE" "$CALLER_STATE"
tgt_verify() { (cd "$TGT" && PATH="$BUN_LINK_DIR:$PATH" MISE_TRUSTED_CONFIG_PATHS="$TGT/mise.toml" MISE_STATE_DIR="$ROOT/mise-state" mise run verify "$@"); }
MISE_STATE_DIR="$CALLER_STATE" tgt_verify -- --dry-run >"$ROOT/tgt-dry.out" 2>&1; rc=$?
[[ "$rc" == 0 && ! -e "$TGT/.hk-ran" && ! -e "$TGT/.lint-ran" ]] && grep -q '^mode: targeted' "$ROOT/tgt-dry.out" ||
  fail "targeted_dry_run: rc=$rc out=$(cat "$ROOT/tgt-dry.out")"
MISE_STATE_DIR="$CALLER_STATE" tgt_verify >"$ROOT/tgt-run.out" 2>&1; rc=$?
[[ "$rc" == 0 && -f "$TGT/.hk-ran" && -f "$TGT/.typos-ran" && -f "$TGT/.links-ran" && -f "$TGT/.media-ran" && ! -e "$TGT/.lint-ran" ]] ||
  fail "targeted_run: rc=$rc hk=$(test -e "$TGT/.hk-ran" && echo y || echo n) typos=$(test -e "$TGT/.typos-ran" && echo y || echo n) lint=$(test -e "$TGT/.lint-ran" && echo y || echo n) out=$(cat "$ROOT/tgt-run.out")"
grep -q 'doc-claims' "$ROOT/tgt-run.out" && fail "doc_claims_note_without_claims: $(cat "$ROOT/tgt-run.out")"
cp "$REPO/scripts/doc-claims" "$TGT/scripts/doc-claims"
printf 'guide\n' >"$TGT/docs/guide.md"
git -C "$TGT" add scripts/doc-claims && git -C "$TGT" commit -q -m tool && git -C "$TGT" update-ref refs/remotes/origin/main HEAD
MISE_STATE_DIR="$CALLER_STATE" tgt_verify >"$ROOT/tgt-note.out" 2>&1; rc=$?
[[ "$rc" == 0 ]] && grep -q '説明文が 1 件' "$ROOT/tgt-note.out" || fail "doc_claims_note: rc=$rc out=$(cat "$ROOT/tgt-note.out")"
rm -f "$TGT/.hk-ran" "$TGT/.typos-ran" "$TGT/.lint-ran"
MISE_STATE_DIR="$CALLER_STATE" tgt_verify -- --all >"$ROOT/tgt-all.out" 2>&1; rc=$?
[[ "$rc" == 0 && -f "$TGT/.lint-ran" && -f "$TGT/.ael-ran" ]] || fail "targeted_all_override: rc=$rc out=$(cat "$ROOT/tgt-all.out")"
if [[ -n "$(find "$CALLER_STATE" -mindepth 1 -print -quit)" ]]; then
  find "$CALLER_STATE" -mindepth 1 -maxdepth 3 -print >"$ROOT/caller-state.out" 2>&1
  fail "caller_state_empty: mise の状態が呼び出し元の MISE_STATE_DIR に残った: $(tr '\n' ' ' <"$ROOT/caller-state.out")"
fi
[[ -n "$(find "$MISE_STATE" -mindepth 1 -print -quit)" ]] || fail "mise_state_written: fixture 専用の MISE_STATE_DIR に mise の記録が無い"

# 6. Windows 相当では lane のコマンドを直接起動し、失敗した lane の stdout/stderr を残す。
# noteDocClaims は lane ではなく bash を呼ぶので、bash ラッパーは引数の '-c' で見分ける。
FAKEBIN="$ROOT/fakebin"
mkdir -p "$FAKEBIN"
cat >"$FAKEBIN/bash" <<'EOF'
#!/usr/bin/env python3
import os
import sys
with open(os.environ["FAKE_BASH_LOG"], "a", encoding="utf-8") as f:
    f.write(repr(sys.argv[1:]) + "\n")
os._exit(99)
EOF
cat >"$FAKEBIN/mise" <<'EOF'
#!/usr/bin/env python3
import os
import sys
with open(os.environ["FAKE_MISE_LOG"], "a", encoding="utf-8") as f:
    f.write(repr(sys.argv[1:]) + "\n")
if sys.argv[1:] == ["run", "typos-check"] and os.environ.get("FAKE_MISE_FAIL_TYPOS") == "1":
    sys.stdout.write("out\n")
    sys.stderr.write("err\n")
    sys.exit(3)
sys.exit(0)
EOF
chmod +x "$FAKEBIN/bash" "$FAKEBIN/mise"
WIN32_PRELOAD="$ROOT/win32-preload.ts"
printf 'Object.defineProperty(process, "platform", { value: "win32" });\n' >"$WIN32_PRELOAD"
run_fake_planner() {
  local mode="$1" fail_typos="$2" out="$3"
  : >"$ROOT/fake-bash.log"
  : >"$ROOT/fake-mise.log"
  if [[ "$mode" == win32 ]]; then
    env FAKE_BASH_LOG="$ROOT/fake-bash.log" FAKE_MISE_LOG="$ROOT/fake-mise.log" FAKE_MISE_FAIL_TYPOS="$fail_typos" \
      PATH="$FAKEBIN:$PATH" "$BUN_BIN" --preload "$WIN32_PRELOAD" "$PLANNER" --root "$TGT" --run --file typos.toml >"$out" 2>&1
  else
    env FAKE_BASH_LOG="$ROOT/fake-bash.log" FAKE_MISE_LOG="$ROOT/fake-mise.log" FAKE_MISE_FAIL_TYPOS="$fail_typos" \
      PATH="$FAKEBIN:$PATH" "$BUN_BIN" "$PLANNER" --root "$TGT" --run --file typos.toml >"$out" 2>&1
  fi
}

run_fake_planner unix 0 "$ROOT/unix-spawn.out"; rc=$?
[[ "$rc" == 1 ]] && grep -qF "'-c'" "$ROOT/fake-bash.log" ||
  fail "unix_targeted_uses_bash_wrapper: rc=$rc bash=$(cat "$ROOT/fake-bash.log") out=$(cat "$ROOT/unix-spawn.out")"

run_fake_planner win32 0 "$ROOT/win32-spawn.out"; rc=$?
if [[ "$rc" != 0 ]] || grep -qF "'-c'" "$ROOT/fake-bash.log"; then
  fail "windows_targeted_direct_spawn: rc=$rc bash=$(cat "$ROOT/fake-bash.log") mise=$(cat "$ROOT/fake-mise.log") out=$(cat "$ROOT/win32-spawn.out")"
fi
grep -qF "['run', 'hk-check']" "$ROOT/fake-mise.log" && grep -qF "['run', 'typos-check']" "$ROOT/fake-mise.log" ||
  fail "windows_targeted_direct_spawn_args: mise=$(cat "$ROOT/fake-mise.log")"

run_fake_planner win32 1 "$ROOT/win32-output.out"; rc=$?
[[ "$rc" == 1 ]] || fail "windows_targeted_output_rc: rc=$rc out=$(cat "$ROOT/win32-output.out")"
grep -qF '=== [verify] typos-check ===' "$ROOT/win32-output.out" ||
  fail "windows_targeted_output_lane: $(cat "$ROOT/win32-output.out")"
lane_section="$(awk 'index($0, "=== [verify] typos-check ===") == 1 { in_lane=1; next } in_lane && index($0, "=== [verify] ") == 1 { exit } index($0, "FAIL: typos-check (exit 3)") == 1 { exit } in_lane' "$ROOT/win32-output.out")"
grep -qxF 'out' <<<"$lane_section" ||
  fail "windows_targeted_output_stdout: section=$lane_section output=$(cat "$ROOT/win32-output.out")"
grep -qxF 'err' <<<"$lane_section" ||
  fail "windows_targeted_output_stderr: section=$lane_section output=$(cat "$ROOT/win32-output.out")"
grep -qF 'FAIL: typos-check (exit 3)' "$ROOT/win32-output.out" ||
  fail "windows_targeted_output_fail: $(cat "$ROOT/win32-output.out")"

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
