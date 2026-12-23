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

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "high-risk-triggers: ok"
