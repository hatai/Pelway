#!/usr/bin/env bash
# high-risk-triggers の単体テスト（mktemp -d で閉じて実行）。
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER="$DIR/high-risk-triggers"
failures=()

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

assert_eq() {
  local name="$1" got="$2" want="$3"
  if [[ "$got" != "$want" ]]; then
    failures+=("$name: got=[$got] want=[$want]")
  fi
}

assert_contains() {
  local name="$1" haystack="$2" needle="$3"
  if ! grep -qF -- "$needle" <<<"$haystack"; then
    failures+=("$name: missing [$needle] in [$haystack]")
  fi
}

# 1. 通常ファイルのみ -> none
printf '%s\n' "crates/pelway-client-ui/src/state.rs" "README.md" >"$tmp/ordinary.txt"
out="$(bash "$HELPER" --files "$tmp/ordinary.txt" 2>&1)"; rc=$?
assert_eq "ordinary_rc" "$rc" "0"
assert_eq "ordinary_out" "$out" "none"

# 2. 運用制御プレーンとセキュリティ領域の検出
printf '%s\n' ".github/workflows/verify.yml" "crates/pelway-auth/src/session.rs" "scripts/agent-gh" >"$tmp/risk.txt"
out="$(bash "$HELPER" --files "$tmp/risk.txt" 2>&1)"; rc=$?
assert_eq "risk_rc" "$rc" "0"
assert_contains "risk_wf" "$out" "trigger=ops-control-plane target=.github/workflows/verify.yml"
assert_contains "risk_gh" "$out" "trigger=ops-control-plane target=scripts/agent-gh"
assert_contains "risk_auth" "$out" "trigger=security-domain target=crates/pelway-auth/src/session.rs"

# 3. 差分中の unsafe 追加検出と forbid(unsafe_code) / コメント除外
cat >"$tmp/unsafe_ok.diff" <<'EOF'
diff --git a/crates/pelway-smoke/src/lib.rs b/crates/pelway-smoke/src/lib.rs
--- a/crates/pelway-smoke/src/lib.rs
+++ b/crates/pelway-smoke/src/lib.rs
@@ -1 +1,3 @@
+#![forbid(unsafe_code)]
+#![deny(unsafe_code)]
+// unsafe is forbidden here
+pub fn ok() {} // unsafe mentioned in trailing comment
EOF
out="$(bash "$HELPER" --diff "$tmp/unsafe_ok.diff" 2>&1)"; rc=$?
assert_eq "unsafe_ok_rc" "$rc" "0"
assert_eq "unsafe_ok_out" "$out" "none"

cat >"$tmp/delete_rename.diff" <<'EOF'
diff --git a/.github/workflows/ci.yml b/.github/workflows/ci.yml
deleted file mode 100644
--- a/.github/workflows/ci.yml
+++ /dev/null
@@ -1 +0,0 @@
-name: ci
diff --git a/AGENTS.md b/AGENTS-old.md
similarity index 100%
rename from AGENTS.md
rename to AGENTS-old.md
EOF
out="$(bash "$HELPER" --diff "$tmp/delete_rename.diff" 2>&1)"; rc=$?
assert_eq "del_ren_rc" "$rc" "0"
assert_contains "del_wf" "$out" "trigger=ops-control-plane target=.github/workflows/ci.yml"
assert_contains "ren_agents" "$out" "trigger=ops-control-plane target=AGENTS.md"

cat >"$tmp/unsafe_bad.diff" <<'EOF'
diff --git a/crates/pelway-smoke/src/lib.rs b/crates/pelway-smoke/src/lib.rs
--- a/crates/pelway-smoke/src/lib.rs
+++ b/crates/pelway-smoke/src/lib.rs
@@ -1 +1,2 @@
+pub fn bad() { unsafe { } }
EOF
out="$(bash "$HELPER" --diff "$tmp/unsafe_bad.diff" 2>&1)"; rc=$?
assert_eq "unsafe_bad_rc" "$rc" "0"
assert_contains "unsafe_bad_hit" "$out" "trigger=unsafe-added target=crates/pelway-smoke/src/lib.rs"

# 4. Assigned の security=yes 検出（stdin 経由）
out="$(printf '%s\n' "README.md" | bash "$HELPER" --assigned "role=review security=yes" 2>&1)"; rc=$?
assert_eq "assigned_rc" "$rc" "0"
assert_eq "assigned_out" "$out" "trigger=assigned-security-yes target=assigned"

# 5. 不正引数は exit 2
bash "$HELPER" --unknown >/dev/null 2>&1; rc=$?
assert_eq "bad_arg_rc" "$rc" "2"

# 6. --tier: 変更の段階を 1 行で返す
expect_tier() { # expect_tier <名前> <段階> <パス...>
  local name="$1" want="$2" got rc
  shift 2
  got="$(printf '%s\n' "$@" | bash "$HELPER" --tier 2>&1)"; rc=$?
  assert_eq "tier_${name}_rc" "$rc" "0"
  assert_eq "tier_$name" "$got" "tier=$want"
}
expect_tier light light "docs/agents/reading.md" ".agents/skills/write-issue/SKILL.md" "scripts/tests/routine-safety-docs.test.sh"
for p in .agents/skills/command-team/SKILL.md .agents/skills/coordinate-review/SKILL.md .agents/skills/review-pr/SKILL.md docs/agents/qa-checklist.md \
  docs/superpowers/specs/agent-team.md scripts/tests/claude-review-gate.test.sh docs/tools/run.sh .agents/skills/x/helper; do
  expect_tier "not_light:$p" standard "docs/prd.md" "$p"
done
expect_tier code standard "crates/pelway-client-core/src/lib.rs" "docs/prd.md"
expect_tier script standard "scripts/conductor-watch.sh"
expect_tier empty standard ""
for p in AGENTS.md crates/x/AGENTS.md docs/agents/decisions.md .github/dependabot.yml agent-team.policy.toml \
  scripts/agent-gh-role-qa.sh scripts/tests/agent-gh.test.sh scripts/tests/pr-size.test.sh fnox.toml \
  crates/pelway-auth/README.md .agents/skills/review-pr/high-risk-triggers.test.sh '"docs/\346\227\245.md"'; do
  expect_tier "heavy:$p" heavy "docs/prd.md" "$p"
done
out="$(bash "$HELPER" --tier --diff "$tmp/delete_rename.diff" 2>&1)"
assert_eq "tier_rename_from_heavy" "$out" "tier=heavy"
out="$(bash "$HELPER" --tier --diff "$tmp/unsafe_bad.diff" 2>&1)"
assert_eq "tier_unsafe" "$out" "tier=heavy"

# 7. --qa: 標準の PR で QA を省けるか（文書と *.test.sh だけ・追加と削除の合計 50 行以内）を 1 行で返す
expect_qa() { # expect_qa <名前> <結果> <"追加 TAB 削除 TAB パス" の行...>
  local name="$1" want="$2" got rc
  shift 2
  got="$(printf '%b\n' "$@" | bash "$HELPER" --qa 2>&1)"; rc=$?
  assert_eq "qa_${name}_rc" "$rc" "0"
  assert_eq "qa_$name" "$got" "qa=$want"
}
proc=".agents/skills/command-team/SKILL.md"
expect_qa proc_doc waivable "3\t1\t$proc" "2\t0\tdocs/prd.md"
expect_qa shell_test waivable "7\t1\tscripts/tests/conductor-watch-label-actor.test.sh"
expect_qa skill_test waivable "7\t1\t.agents/skills/pr-watch/pr-digest.test.sh"
expect_qa rename waivable "1\t1\tdocs/agents/qa-checklist.md" "0\t0\tdocs/agents/qa.md"
expect_qa sum_50 waivable "30\t10\t$proc" "5\t5\tdocs/prd.md"
expect_qa sum_51 required "30\t10\t$proc" "6\t5\tdocs/prd.md"
expect_qa leading_zero waivable "08\t09\t$proc"
for p in crates/pelway-client-core/src/lib.rs crates/pelway-client-core/README.md client/apps/desktop/src/main/index.ts client/README.md \
  scripts/conductor-watch.sh .agents/skills/pr-watch/pr-digest Cargo.toml Cargo.lock client/bun.lock mise.toml; do
  expect_qa "not_small:$p" required "1\t1\t$proc" "1\t1\t$p"
done
expect_qa rename_from_code required "1\t1\t$proc" "0\t0\tscripts/x.sh"
for p in AGENTS.md docs/agents/decisions.md .github/dependabot.yml scripts/tests/agent-gh.test.sh .agents/skills/review-pr/high-risk-triggers.test.sh; do
  expect_qa "heavy:$p" required "1\t1\t$proc" "1\t1\t$p"
done
# 軽の PR は --tier の側で決めるので、ここでは省ける結果にしない。
expect_qa light required "1\t1\tdocs/prd.md"
expect_qa empty required ""
expect_qa not_number required "1\t1\t$proc" "-\t-\tdocs/prd.md"
expect_qa negative required "-5\t1\t$proc"
expect_qa overflow required "18446744073709551616\t0\t$proc"
expect_qa no_path required "1\t1\t$proc" "1\t1"
expect_qa path_only required "$proc"
expect_qa quoted required "1\t1\t$proc" '1\t1\t"docs/\\346\\227\\245.md"'
expect_qa duplicate required "1\t1\t$proc" "0\t0\t$proc"
out="$(printf '1\t1\t%s\n' "$proc" | bash "$HELPER" --qa --assigned "role=review security=yes" 2>&1)"
assert_eq "qa_assigned_security" "$out" "qa=required"
printf '1\t1\t%s\n' "$proc" >"$tmp/qa.tsv"
out="$(bash "$HELPER" --qa --files "$tmp/qa.tsv" 2>&1)"
assert_eq "qa_files" "$out" "qa=waivable"
for args in "--qa --tier" "--qa --diff $tmp/unsafe_bad.diff" "--qa --files $tmp/missing.tsv"; do
  # shellcheck disable=SC2086 # 引数の組を分けて渡す
  bash "$HELPER" $args </dev/null >/dev/null 2>&1; rc=$?
  assert_eq "qa_usage:$args" "$rc" "2"
done

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "high-risk-triggers: ok"
