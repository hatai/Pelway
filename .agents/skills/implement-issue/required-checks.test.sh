#!/usr/bin/env bash
# .agents/skills/implement-issue/required-checks のテスト。
# agent-gh をモックに置き換え、固定 JSON への応答で出力と終了コードを確かめる。
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER="$HERE/required-checks"
failures=()
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT

# ---- agent-gh のモック -----------------------------------------------------
# `dev <gh の引数...>` を受け、$RC_FIXTURE のファイルから応答する。
#   pr checks   : checks.json（無ければ失敗）。checks.rc / checks.err で gh の終了を再現
#   repo view   : repo-view.json（無ければ失敗）
#   api graphql : graphql.json（無ければ失敗）
# --jq が付いた呼び出しは、その式をモック内で jq に通してから返す（gh と同じ扱い）。
mkdir -p "$ROOT/bin"
cat >"$ROOT/bin/agent-gh" <<'MOCK'
#!/usr/bin/env bash
set -uo pipefail
[ "${1:-}" = dev ] || { echo "mock: role must be dev" >&2; exit 2; }
shift
fix="${RC_FIXTURE:?}"
all="$*"
printf '%s\n' "$all" >>"$fix/.calls"

jq_expr=""
prev=""
for a in "$@"; do
  [ "$prev" = "--jq" ] && jq_expr="$a"
  prev="$a"
done
emit() {
  [ -f "$1" ] || { echo "mock: HTTP 502" >&2; exit 1; }
  if [ -n "$jq_expr" ]; then jq -r "$jq_expr" <"$1" || exit 1
  else cat "$1" || exit 1; fi
}

case "$all" in
  "pr checks 42 "*)
    [ -f "$fix/checks.err" ] && cat "$fix/checks.err" >&2
    [ -f "$fix/checks.json" ] && cat "$fix/checks.json"
    if [ -f "$fix/checks.rc" ]; then exit "$(cat "$fix/checks.rc")"; fi
    [ -f "$fix/checks.json" ] || { echo "mock: HTTP 502" >&2; exit 1; }
    exit 0 ;;
  "repo view "*) emit "$fix/repo-view.json"; exit 0 ;;
  "api graphql "*) emit "$fix/graphql.json"; exit 0 ;;
esac
echo "mock: unhandled: $all" >&2; exit 2
MOCK
chmod +x "$ROOT/bin/agent-gh"

# ---- テストの部品 -----------------------------------------------------------
TREE=0123456789abcdef0123456789abcdef01234567
OTHER=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa

n_fix=0
new_fixture() {
  n_fix=$((n_fix + 1))
  fix="$ROOT/fx/$n_fix"
  mkdir -p "$fix"
  jq -n '{nameWithOwner:"hatai/Pelway"}' >"$fix/repo-view.json"
  graphql_empty "$fix" "$TREE"
}

checks() {
  local fix="$1"; shift
  local pair
  for pair in "$@"; do
    jq -n --arg n "${pair%=*}" --arg b "${pair##*=}" '{name: $n, bucket: $b}'
  done | jq -s . >"$fix/checks.json"
}

graphql_empty() {
  jq -n --arg tree "$2" \
    '{data:{repository:{pullRequest:{headRef:{target:{tree:{oid:$tree}}},comments:{nodes:[],pageInfo:{hasNextPage:false,endCursor:null}}}}}}' \
    >"$1/graphql.json"
}
graphql_comment() { # graphql_comment <fix> <head-tree> <author> <edited:true|false> <body>
  jq -n --arg tree "$2" --arg author "$3" --argjson edited "$4" --arg body "$5" \
    '{data:{repository:{pullRequest:{headRef:{target:{tree:{oid:$tree}}},comments:{nodes:[{author:{login:$author},lastEditedAt:(if $edited then "2026-11-29T00:00:00Z" else null end),body:$body}],pageInfo:{hasNextPage:false,endCursor:null}}}}}}' \
    >"$1/graphql.json"
}
valid_marker() { printf '<!-- pr-size-exception tree=%s -->\nこの tree の超過を認める。' "$1"; }

run() {
  local fix="$1"; shift
  out="$(RC_FIXTURE="$fix" REQUIRED_CHECKS_GH="bash $ROOT/bin/agent-gh dev" bash "$HELPER" "$@" 2>/dev/null)"
  rc=$?
}
expect_rc() { [ "$rc" = "$2" ] || failures+=("$1: exit $rc, want $2 (out: ${out//$'\n'/ | })"); }
expect_has() { grep -qxF -- "$2" <<<"$out" || failures+=("$1: output missing line '$2' (out: ${out//$'\n'/ | })"); }

# ---- 両方 pass → 0、1 チェック 1 行の出力 ------------------------------------
new_fixture
checks "$fix" "mise run verify=pass" "pr-size=pass"
run "$fix" 42
expect_rc both_pass 0
expect_has both_pass "mise run verify: pass"
expect_has both_pass "pr-size: pass"
[ "$(wc -l <<<"$out")" = 2 ] || failures+=("both_pass: want 2 output lines, got: $out")

# ---- どちらかが fail → 1 ---------------------------------------------------
new_fixture
checks "$fix" "mise run verify=fail" "pr-size=pass"
run "$fix" 42
expect_rc verify_fail 1
expect_has verify_fail "mise run verify: fail"

new_fixture
checks "$fix" "mise run verify=pass" "pr-size=fail"
run "$fix" 42
expect_rc size_fail 1
expect_has size_fail "pr-size: fail"

new_fixture
checks "$fix" "mise run verify=pending" "pr-size=fail"
run "$fix" 42
expect_rc fail_over_pending 1

# ---- fail が無く、pending か一覧に無い → 2 ----------------------------------
new_fixture
checks "$fix" "mise run verify=pending" "pr-size=pass"
run "$fix" 42
expect_rc verify_pending 2
expect_has verify_pending "mise run verify: pending"

new_fixture
checks "$fix" "mise run verify=pass"
run "$fix" 42
expect_rc size_missing 2
expect_has size_missing "pr-size: pending"

new_fixture
checks "$fix" "mise run verify=pending" "pr-size=pass"
echo 8 >"$fix/checks.rc"
run "$fix" 42
expect_rc gh_exit8_pending 2

new_fixture
echo "no checks reported on the 'agent/702-x' branch" >"$fix/checks.err"
echo 1 >"$fix/checks.rc"
run "$fix" 42
expect_rc no_checks_reported 2
expect_has no_checks_reported "mise run verify: pending"
expect_has no_checks_reported "pr-size: pending"

# ---- 同じ名前の行が複数 ------------------------------------------------------
new_fixture
checks "$fix" "mise run verify=pass" "mise run verify=pass" "pr-size=pass" "pr-size=pass"
run "$fix" 42
expect_rc dup_all_pass 0

new_fixture
checks "$fix" "mise run verify=pass" "mise run verify=fail" "mise run verify=pending" "pr-size=pass"
run "$fix" 42
expect_rc dup_one_fail 1
expect_has dup_one_fail "mise run verify: fail"

new_fixture
checks "$fix" "mise run verify=pass" "mise run verify=pending" "pr-size=pass"
run "$fix" 42
expect_rc dup_one_pending 2
expect_has dup_one_pending "mise run verify: pending"

# ---- skipping は pass、cancel は fail -----------------------------------------
new_fixture
checks "$fix" "mise run verify=skipping" "pr-size=pass"
run "$fix" 42
expect_rc skipping_is_pass 0
expect_has skipping_is_pass "mise run verify: pass"

new_fixture
checks "$fix" "mise run verify=cancel" "pr-size=pass"
run "$fix" 42
expect_rc cancel_is_fail 1
expect_has cancel_is_fail "mise run verify: fail"

# ---- ほかの名前の行は影響しない ---------------------------------------------
new_fixture
checks "$fix" "mise run verify=pass" "CodeQL=fail" "pr-size=pass" "notify-grokbot=pending" "lint=cancel"
run "$fix" 42
expect_rc others_ignored 0

new_fixture
checks "$fix" "mise run verify (extra)=pass" "pr-size=pass"
run "$fix" 42
expect_rc name_exact_match 2

# ---- pr-size-exception -----------------------------------------------------
# 承認は PR のコメントだけで判定する。ラベルは条件ではない。
new_fixture
checks "$fix" "mise run verify=pass" "pr-size=fail"
graphql_comment "$fix" "$TREE" hatai false "$(valid_marker "$TREE")"
run "$fix" 42
expect_rc exception_valid 0
expect_has exception_valid "pr-size: fail（pr-size-exception）"
! grep -q 'pr view' "$fix/.calls" || failures+=("exception_valid: pr view was called")
! grep -q 'issue view' "$fix/.calls" || failures+=("exception_valid: issue view was called")

new_fixture
checks "$fix" "mise run verify=pass" "pr-size=fail"
graphql_comment "$fix" "$TREE" hatai false "$(valid_marker "$OTHER")"
run "$fix" 42
expect_rc exception_wrong_tree 1
expect_has exception_wrong_tree "pr-size: fail"

new_fixture
checks "$fix" "mise run verify=pass" "pr-size=fail"
graphql_comment "$fix" "$TREE" hatai true "$(valid_marker "$TREE")"
run "$fix" 42
expect_rc exception_edited 1
expect_has exception_edited "pr-size: fail"

new_fixture
checks "$fix" "mise run verify=pass" "pr-size=fail"
graphql_comment "$fix" "$TREE" "pelway-dev[bot]" false "$(valid_marker "$TREE")"
run "$fix" 42
expect_rc exception_not_hatai 1
expect_has exception_not_hatai "pr-size: fail"

new_fixture
checks "$fix" "mise run verify=pass" "pr-size=fail"
graphql_comment "$fix" "$TREE" hatai false '<!-- pr-size-exception -->
旧形式'
run "$fix" 42
expect_rc exception_old_format 1
expect_has exception_old_format "pr-size: fail"

new_fixture
checks "$fix" "mise run verify=pass" "pr-size=fail"
graphql_comment "$fix" "$TREE" hatai false "x $(valid_marker "$TREE")"
run "$fix" 42
expect_rc exception_not_body_start 1
expect_has exception_not_body_start "pr-size: fail"

new_fixture
checks "$fix" "mise run verify=pass" "pr-size=fail"
graphql_comment "$fix" "$TREE" hatai false "説明
$(valid_marker "$TREE")"
run "$fix" 42
expect_rc exception_second_line 1
expect_has exception_second_line "pr-size: fail"

# ---- 取得の失敗・引数の誤り → 3 -----------------------------------------------
new_fixture
checks "$fix" "mise run verify=pass" "pr-size=pass"
printf '[{"name":"mise run verify","bucket":"pass"},{"name":"pr-size","bucket":"pass"}]\n[{"name":"mise run verify","bucket":"fail"},{"name":"pr-size","bucket":"fail"}]\n' >"$fix/checks.json"
run "$fix" 42
expect_rc checks_multiple_json 3

new_fixture
run "$fix" 42
expect_rc checks_fetch_error 3

new_fixture
echo '<html>bad gateway</html>' >"$fix/checks.json"
run "$fix" 42
expect_rc checks_not_json 3

new_fixture
checks "$fix" "mise run verify=weird" "pr-size=pass"
run "$fix" 42
expect_rc unknown_bucket 3

new_fixture
checks "$fix" "mise run verify=pass" "pr-size=fail"
rm -f "$fix/repo-view.json"
run "$fix" 42
expect_rc repo_view_error 3

new_fixture
checks "$fix" "mise run verify=pass" "pr-size=fail"
rm -f "$fix/graphql.json"
run "$fix" 42
expect_rc graphql_error 3

new_fixture
checks "$fix" "mise run verify=pass" "pr-size=fail"
cat "$fix/graphql.json" "$fix/graphql.json" >"$fix/graphql-multiple.json"
mv "$fix/graphql-multiple.json" "$fix/graphql.json"
run "$fix" 42
expect_rc graphql_multiple_json 3

new_fixture
checks "$fix" "mise run verify=pass" "pr-size=pass"
run "$fix"
expect_rc no_args 3
run "$fix" abc
expect_rc non_numeric 3
run "$fix" 42 43
expect_rc too_many_args 3

# ---- 結果 -------------------------------------------------------------------
if [ "${#failures[@]}" -gt 0 ]; then
  printf 'required-checks.test: %d failure(s)\n' "${#failures[@]}"
  printf '  - %s\n' "${failures[@]}"
  exit 1
fi
echo "required-checks.test: ok"
