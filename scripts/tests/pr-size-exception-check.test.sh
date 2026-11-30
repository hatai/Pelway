#!/usr/bin/env bash
# scripts/pr-size-exception-check のテスト。GitHub GraphQL の応答をモックに固定する。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER="$ROOT/pr-size-exception-check"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
failures=()
TREE=0123456789abcdef0123456789abcdef01234567
OTHER=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa

mkdir -p "$TMP/bin"
cat >"$TMP/bin/gh" <<'MOCK'
#!/usr/bin/env bash
set -uo pipefail
fix="${PEC_FIXTURE:?}"
printf '%s\n' "$*" >>"$fix/.calls"
[[ "${1:-} ${2:-}" == "api graphql" ]] || { echo "mock: unhandled: $*" >&2; exit 2; }
[[ -z "${PEC_FAIL:-}" ]] || { echo "mock: transport failure" >&2; exit 1; }
cursor=""
prev=""
for a in "$@"; do
  case "$a" in cursor=*) cursor="${a#cursor=}" ;; esac
done
if [[ -n "$cursor" ]]; then
  cat "$fix/next-$cursor.json" 2>/dev/null || { echo "mock: no page for cursor $cursor" >&2; exit 1; }
else
  cat "$fix/first.json" 2>/dev/null || { echo "mock: no first page" >&2; exit 1; }
fi
MOCK
chmod +x "$TMP/bin/gh"

n=0
new_fx() { n=$((n+1)); fix="$TMP/fx$n"; mkdir -p "$fix"; }
graphql() { # graphql <fix> <head-tree> <has-next> <end-cursor> <comment-json...>
  local fix="$1" head="$2" has="$3" end="$4"
  shift 4
  local nodes='[]'
  (($#)) && nodes="$(printf '%s\n' "$@" | jq -s .)"
  jq -n --arg head "$head" --argjson has "$has" --arg end "$end" --argjson nodes "$nodes" \
    '{data:{repository:{pullRequest:{headRef:{target:{tree:{oid:$head}}},comments:{nodes:$nodes,pageInfo:{hasNextPage:$has,endCursor:(if $end=="" then null else $end end)}}}}}}' \
    >"$fix/first.json"
}
comment() { # comment <author> <edited:true|false> <body>
  jq -n --arg a "$1" --argjson e "$2" --arg b "$3" \
    '{author:{login:$a},lastEditedAt:(if $e then "2026-11-29T00:00:00Z" else null end),body:$b}'
}
page2() { # page2 <fix> <cursor> <comment...>
  local fix="$1" cursor="$2"
  shift 2
  local nodes='[]'
  (($#)) && nodes="$(printf '%s\n' "$@" | jq -s .)"
  jq -n --argjson nodes "$nodes" \
    '{data:{repository:{pullRequest:{headRef:{target:{tree:{oid:"0000000000000000000000000000000000000000"}}},comments:{nodes:$nodes,pageInfo:{hasNextPage:false,endCursor:null}}}}}}' \
    >"$fix/next-$cursor.json"
}
run_check() { # run_check <fix> [tree]
  local f="$1" t="${2:-}"
  if [[ -n "$t" ]]; then
    out="$(PEC_FIXTURE="$f" PR_SIZE_EXCEPTION_GH="bash $TMP/bin/gh" bash "$HELPER" hatai/Pelway 42 "$t" 2>&1)"; rc=$?
  else
    out="$(PEC_FIXTURE="$f" PR_SIZE_EXCEPTION_GH="bash $TMP/bin/gh" bash "$HELPER" hatai/Pelway 42 2>&1)"; rc=$?
  fi
}
expect_rc() { [[ "$rc" == "$2" ]] || failures+=("$1: exit $rc, want $2 ($out)"); }

new_fx
valid="$(comment hatai false "<!-- pr-size-exception tree=$TREE -->
この tree の超過を認める")"
graphql "$fix" "$OTHER" false "" "$valid"
run_check "$fix" "$TREE"
expect_rc valid_marker_explicit 0

new_fx
graphql "$fix" "$OTHER" false "" "$valid"
run_check "$fix" "$OTHER"
expect_rc wrong_tree_rejected 1

new_fx
edited="$(comment hatai true "<!-- pr-size-exception tree=$TREE -->")"
graphql "$fix" "$OTHER" false "" "$edited"
run_check "$fix" "$TREE"
expect_rc edited_marker_rejected 1

new_fx
not_hatai="$(comment pelway-dev false "<!-- pr-size-exception tree=$TREE -->")"
graphql "$fix" "$OTHER" false "" "$not_hatai"
run_check "$fix" "$TREE"
expect_rc not_hatai_rejected 1

new_fx
malformed="$(comment hatai false "<!-- pr-size-exception tree=$TREE extra=x -->")"
graphql "$fix" "$OTHER" false "" "$malformed"
run_check "$fix" "$TREE"
expect_rc malformed_marker_rejected 1

new_fx
inline="$(comment hatai false "x <!-- pr-size-exception tree=$TREE -->")"
graphql "$fix" "$OTHER" false "" "$inline"
run_check "$fix" "$TREE"
expect_rc inline_marker_rejected 1

new_fx
second_line="$(comment hatai false "説明
<!-- pr-size-exception tree=$TREE -->")"
graphql "$fix" "$OTHER" false "" "$second_line"
run_check "$fix" "$TREE"
expect_rc second_line_marker_rejected 1

new_fx
graphql "$fix" "$TREE" false "" "$(comment hatai false 'plain comment')"
run_check "$fix"
expect_rc no_marker_rejected 1

new_fx
graphql "$fix" "$TREE" false "" "$valid"
run_check "$fix"
expect_rc remote_head_tree_used 0

new_fx
graphql "$fix" "$OTHER" true cursor2 "$(comment hatai false "<!-- pr-size-exception tree=$OTHER -->")"
page2 "$fix" cursor2 "$valid"
run_check "$fix" "$TREE"
expect_rc paginated_marker_accepted 0
grep -q 'cursor=cursor2' "$fix/.calls" || failures+=("paginated_marker_accepted: second page not queried")

new_fx
graphql "$fix" "$OTHER" false "" "$valid"
PEC_FAIL=1 run_check "$fix" "$TREE"
expect_rc graphql_failure_closed 2

new_fx
graphql "$fix" "$OTHER" true "" "$(comment hatai false 'plain comment')"
run_check "$fix" "$TREE"
expect_rc null_cursor_closed 2

new_fx
graphql "$fix" "$OTHER" true same "$(comment hatai false 'plain comment')"
jq -n '{data:{repository:{pullRequest:{headRef:{target:{tree:{oid:"0000000000000000000000000000000000000000"}}},comments:{nodes:[],pageInfo:{hasNextPage:true,endCursor:"same"}}}}}}' >"$fix/next-same.json"
run_check "$fix" "$TREE"
expect_rc repeated_cursor_closed 2

new_fx
jq -n --arg tree "$OTHER" '{data:{repository:{pullRequest:{headRef:{target:{tree:{oid:$tree}}},comments:{nodes:[],pageInfo:{hasNextPage:true,endCursor:""}}}}}}' >"$fix/first.json"
run_check "$fix" "$TREE"
expect_rc empty_cursor_closed 2

new_fx
graphql "$fix" "$OTHER" false "" "$valid"
printf '%s
' '{}' >>"$fix/first.json"
run_check "$fix" "$TREE"
expect_rc multiple_json_closed 2

new_fx
printf '%s
' '[]' >"$fix/first.json"
run_check "$fix" "$TREE"
expect_rc non_object_json_closed 2

new_fx
jq -n --arg tree "$OTHER" '{data:{repository:{pullRequest:{headRef:{target:{tree:{oid:$tree}}}}}}}' >"$fix/first.json"
run_check "$fix" "$TREE"
expect_rc malformed_payload_closed 2

new_fx
graphql "$fix" "$OTHER" true c1 "$(comment hatai false 'plain comment')"
for i in $(seq 1 99); do
  next=$((i + 1))
  jq -n --arg end "c$next" '{data:{repository:{pullRequest:{headRef:{target:{tree:{oid:"0000000000000000000000000000000000000000"}}},comments:{nodes:[],pageInfo:{hasNextPage:true,endCursor:$end}}}}}}' >"$fix/next-c$i.json"
done
run_check "$fix" "$TREE"
expect_rc page_limit_closed 2

new_fx
jq -n '{data:{repository:{pullRequest:null}}}' >"$fix/first.json"
run_check "$fix" "$TREE"
expect_rc missing_pr_closed 2

out="$(bash "$HELPER" hatai/Pelway not-a-number "$TREE" 2>&1)"; rc=$?
expect_rc bad_args_closed 2

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "pr-size-exception-check: ok"
