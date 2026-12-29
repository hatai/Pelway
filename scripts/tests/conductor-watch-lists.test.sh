#!/usr/bin/env bash
# scripts/conductor-watch-lists（Issue・PR の一覧に更新分だけを重ねる）と、見張りがそれを使う条件のテスト。
# モック gh が GraphQL の応答を返す。本物の GitHub には触れない。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()
export MOCK="$ROOT/mock"
mkdir -p "$ROOT/bin" "$MOCK" "$ROOT/repo/scripts" "$ROOT/queue"

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
eq() { [[ "$1" == "$2" ]] || { printf '  got:  %s\n  want: %s\n' "$1" "$2"; return 1; }; }
q() { python3 -I -c 'import json,sys; d={x["number"]:x for x in json.load(open(sys.argv[2]))}; print(eval(sys.argv[1]))' "$1" "$2"; }

# モック gh: 問い合わせの種類を calls に記録し、$MOCK/<種類>-<ページ>.json を返す（無ければ失敗）。
# issue list・pr list は $MOCK/full-<種類>.json を返す
cat > "$ROOT/bin/gh" <<'EOF2'
#!/usr/bin/env bash
case "$1 $2" in
  "issue list") echo full-issues >> "$MOCK/calls"; cat "$MOCK/full-issues.json" 2>/dev/null; exit ;;
  "pr list") echo full-prs >> "$MOCK/calls"; cat "$MOCK/full-prs.json" 2>/dev/null; exit ;;
  "api graphql") ;;
  *) exit 9 ;;
esac
case "$*" in
  *states:OPEN*) kind=open ;;
  *pullRequests*) kind=prs ;;
  *) kind=issues ;;
esac
args="$*"; page=1
[[ "$args" == *cursor=p* ]] && page="${args##*cursor=p}"
echo "$kind-$page" >> "$MOCK/calls"
if [[ -e "$MOCK/$kind-endless" ]]; then page=1; fi
cat "$MOCK/$kind-$page.json" 2>/dev/null
EOF2
cat > "$ROOT/bin/t3" <<'EOF2'
#!/usr/bin/env bash
[[ "$1 $2" == "thread list" ]] && { echo '[]'; exit 0; }
exit 9
EOF2
cat > "$ROOT/bin/sleep" <<'EOF2'
#!/usr/bin/env bash
n=$(( $(cat "$MOCK/sleeps") + 1 )); echo "$n" > "$MOCK/sleeps"
[[ -x "$MOCK/sleep-hook" ]] && "$MOCK/sleep-hook" "$n"
(( n >= SLEEP_MAX )) && kill -TERM "$PPID"
exit 0
EOF2
chmod +x "$ROOT/bin/"*

# GraphQL の応答を書く: reply <種類> <ページ> <次のページがあるか True|False> <ノードを作る Python の式>
reply() {
  python3 -I - "$MOCK" "$@" <<'PY'
import json, sys
mock, kind, page, more, expr = sys.argv[1:]
def names(key, values): return {"nodes": [{key: v} for v in values]}
def issue(n, at, state="OPEN", labels=(), assignees=()):
    return {"number": n, "state": state, "updatedAt": at, "labels": names("name", labels), "assignees": names("login", assignees)}
def pr(n, at, state="OPEN", checks=None, author=("User", "hatai"), review=None, closes=()):
    rollup = None if checks is None else {"contexts": {"nodes": checks}}
    return {"number": n, "state": state, "updatedAt": at, "isDraft": False, "headRefName": f"b{n}", "headRefOid": "0" * 40,
            "reviewDecision": review, "isCrossRepository": False, "assignees": names("login", []),
            "author": author and {"__typename": author[0], "login": author[1]},
            "closingIssuesReferences": {"nodes": [{"number": c, "repository": {"name": "Pelway", "owner": {"login": "hatai"}}} for c in closes]},
            "commits": {"nodes": [{"commit": {"statusCheckRollup": rollup}}]}}
conn = {"pageInfo": {"hasNextPage": more == "True", "endCursor": f"p{int(page) + 1}"}, "nodes": eval(expr)}
field = "issues" if kind == "issues" else "pullRequests"
json.dump({"data": {"repository": {field: conn}}}, open(f"{mock}/{kind}-{page}.json", "w"))
PY
}
lists() { PATH="$ROOT/bin:$PATH" python3 -I "$REPO/scripts/conductor-watch-lists" "$@" 2> "$ROOT/err"; }
reset() { rm -f "$MOCK"/*.json "$MOCK"/*-endless "$MOCK/calls" "$MOCK/sleep-hook"; : > "$MOCK/calls"; }
OLD='2026-01-01T00:00:00Z'; BASE='2026-01-02T00:00:00Z'; NEW='2026-01-02T01:00:00Z'
F="$ROOT/list.json"

# 1. Issue: 更新・追加を重ね、触れていないものは残す。前回より古い項目に着いたら次のページを読まない
reset
printf '[{"number":3,"state":"OPEN","updatedAt":"%s","labels":[],"assignees":[]},{"number":1,"state":"OPEN","updatedAt":"%s","labels":[{"name":"keep"}],"assignees":[]}]' "$BASE" "$OLD" > "$F"
reply issues 1 True "[issue(4, '$NEW'), issue(3, '$NEW', 'CLOSED', ['P0'], ['hatai'])]"
reply issues 2 True "[issue(2, '$OLD', labels=['must-not-merge'])]"
check "issues: succeeds" lists issues "$F"
check "issues: order is newest number first" eq "$(q 'list(d)' "$F")" "[4, 3, 1]"
check "issues: updated fields replaced" eq "$(q '(d[3]["state"], d[3]["labels"], d[3]["assignees"])' "$F")" "('CLOSED', [{'name': 'P0'}], [{'login': 'hatai'}])"
check "issues: untouched entry kept" eq "$(q 'd[1]["labels"]' "$F")" "[{'name': 'keep'}]"
check "issues: stops at the cutoff" eq "$(tr '\n' ' ' < "$MOCK/calls")" "issues-1 issues-2 "

# 2. 前回の最も新しい updatedAt と同じ時刻・少し前の更新も拾い直す
reset
printf '[{"number":1,"state":"OPEN","updatedAt":"%s","labels":[],"assignees":[]}]' "$BASE" > "$F"
reply issues 1 False "[issue(1, '$BASE', 'CLOSED'), issue(2, '2026-01-01T23:59:00Z')]"
lists issues "$F"
check "issues: overlap re-reads near the cutoff" eq "$(q '(d[1]["state"], 2 in d)' "$F")" "('CLOSED', True)"

# 3. PR: open は updatedAt が古くてもチェックを読み直し、形を gh pr list にそろえる
reset
printf '[{"number":9,"state":"OPEN","updatedAt":"%s"},{"number":8,"state":"OPEN","updatedAt":"%s"},{"number":7,"state":"MERGED","updatedAt":"%s"}]' "$BASE" "$BASE" "$OLD" > "$F"
reply open 1 True "[pr(9, '$OLD', checks=[{'__typename': 'CheckRun', 'name': 'verify', 'status': 'COMPLETED', 'conclusion': 'FAILURE'}], author=('Bot', 'pelway-dev'), closes=[5])]"
reply open 2 False "[pr(8, '$OLD')]"
# 8 は open の一覧を読んだ後に merge された
reply prs 1 False "[pr(8, '$NEW', 'MERGED', review='APPROVED')]"
check "prs: succeeds" lists prs "$F"
check "prs: checks refreshed although updatedAt is old" eq "$(q '[c["conclusion"] for c in d[9]["statusCheckRollup"]]' "$F")" "['FAILURE']"
check "prs: later update wins over the open list" eq "$(q '(d[8]["state"], d[8]["reviewDecision"], d[8]["statusCheckRollup"])' "$F")" "('MERGED', 'APPROVED', [])"
check "prs: bot login has app/ prefix" eq "$(q 'd[9]["author"]' "$F")" "{'is_bot': True, 'login': 'app/pelway-dev'}"
check "prs: no decision is an empty string" eq "$(q 'repr(d[9]["reviewDecision"])' "$F")" "''"
check "prs: closing references flattened" eq "$(q 'd[9]["closingIssuesReferences"]' "$F")" "[{'number': 5, 'repository': {'name': 'Pelway', 'owner': {'login': 'hatai'}}}]"
check "prs: untouched entry kept" eq "$(q 'd[7]["state"]' "$F")" "MERGED"

# 4. 続けられないときは 0 以外で終わり、ファイルを変えない
unchanged() { # unchanged <名前> <種類>
  local before; before="$(cat "$F" 2>/dev/null)"
  if lists "$2" "$F"; then check "$1: fails" false; else check "$1: fails" true; fi
  check "$1: file unchanged" eq "$(cat "$F" 2>/dev/null)" "$before"
  check "$1: no temp file left" eq "$(find "$ROOT" -maxdepth 1 -name '*.tmp')" ""
}
reset; unchanged "gh failure" prs
echo '{"errors":[{"type":"RATE_LIMIT"}]}' > "$MOCK/issues-1.json"; unchanged "error response" issues
reset; reply issues 1 True "[issue(1, '$NEW')]"; : > "$MOCK/issues-endless"; unchanged "too many pages" issues
check "too many pages: reads are bounded" eq "$(wc -l < "$MOCK/calls" | tr -d ' ')" "10"
reset; reply issues 1 False "[]"
echo '[{"number":1,"state":"OPEN"}]' > "$F"; unchanged "list without updatedAt" issues
echo '[]' > "$F"; unchanged "empty list" issues
rm -f "$F"; unchanged "missing list" issues

# 5. 見張り: 起動時は全件を読み、間隔の内は更新分だけを読む。更新分に失敗したら全件に切り替える
cp "$REPO/scripts/conductor-watch.sh" "$REPO/scripts/conductor-watch-lists" "$REPO/scripts/patrol-state-update" "$ROOT/repo/scripts/"
watch() { # watch <巡回の回数> <全件の間隔> [keep]
  [[ "${3:-}" == keep ]] || rm -rf "$ROOT/state"; : > "$MOCK/calls"; echo 0 > "$MOCK/sleeps"
  SLEEP_MAX="$1" PELWAY_WATCH_FULL_LIST_INTERVAL="$2" PELWAY_BOARD_QUEUE_DIR="$ROOT/queue" PELWAY_BOARD_SNAPSHOT="" \
    XDG_STATE_HOME="$ROOT/state" PELWAY_PATROL_STATE="$ROOT/state/pelway/patrol-state.json" PATH="$ROOT/bin:$PATH" \
    bash "$ROOT/repo/scripts/conductor-watch.sh" > "$ROOT/out.log" 2>&1
  tr '\n' ' ' < "$MOCK/calls"
}
reset
printf '[{"number":1,"state":"OPEN","updatedAt":"%s","labels":[],"assignees":[]}]' "$BASE" > "$MOCK/full-issues.json"
printf '[{"number":2,"state":"MERGED","isDraft":false,"headRefName":"b","headRefOid":"0","reviewDecision":"","statusCheckRollup":[],"author":{"login":"hatai"},"assignees":[],"isCrossRepository":false,"closingIssuesReferences":[],"updatedAt":"%s"}]' "$BASE" > "$MOCK/full-prs.json"
reply issues 1 False "[issue(1, '$NEW', 'CLOSED')]"; reply open 1 False "[]"; reply prs 1 False "[]"
got="$(watch 3 3600)"
check "watch: full once, then updates only" eq "$got" "full-issues full-prs issues-1 open-1 prs-1 issues-1 open-1 prs-1 "
check "watch: merged list is what the patrol reads" eq "$(q 'd[1]["state"]' "$ROOT/state/pelway/conductor-watch/issues.json")" "CLOSED"
got="$(watch 2 0)"
check "watch: interval elapsed reads everything again" eq "$got" "full-issues full-prs full-issues full-prs "
rm "$MOCK/issues-1.json"
got="$(watch 2 3600)"
check "watch: failed update falls back to the full list" eq "$got" "full-issues full-prs issues-1 full-issues open-1 prs-1 "

# 6. 見張り: 更新分の失敗は対象と理由を 1 回だけ出し、成功した巡回で復旧を 1 回出す
reset
printf '[{"number":1,"state":"OPEN","updatedAt":"%s","labels":[],"assignees":[]}]' "$BASE" > "$MOCK/full-issues.json"
printf '[{"number":2,"state":"MERGED","isDraft":false,"headRefName":"b","headRefOid":"0","reviewDecision":"","statusCheckRollup":[],"author":{"login":"hatai"},"assignees":[],"isCrossRepository":false,"closingIssuesReferences":[],"updatedAt":"%s"}]' "$BASE" > "$MOCK/full-prs.json"
reply issues 1 False "[issue(1, '$NEW', 'CLOSED')]"; reply open 1 False "[]"; reply prs 1 False "[]"
mv "$MOCK/issues-1.json" "$MOCK/issues-good.json"
cat > "$MOCK/sleep-hook" <<'EOF2'
#!/usr/bin/env bash
[[ "$1" == 3 ]] && cp "$MOCK/issues-good.json" "$MOCK/issues-1.json"
EOF2
chmod +x "$MOCK/sleep-hook"
got="$(watch 5 3600)"
check "watch: repeated failed updates fall back each time" eq "$got" "full-issues full-prs issues-1 full-issues open-1 prs-1 issues-1 full-issues open-1 prs-1 issues-1 open-1 prs-1 issues-1 open-1 prs-1 "
check "watch: issue update failure names target and reason" grep -Eq '^WATCHER list-update-failed target=issues since=[^ ]+ reason=conductor-watch-lists: CalledProcessError$' "$ROOT/out.log"
check "watch: issue update failure is printed once" eq "$(grep -c '^WATCHER list-update-failed target=issues ' "$ROOT/out.log")" "1"
check "watch: issue update recovery names target" grep -Eq '^WATCHER list-update-recovered target=issues since=[^ ]+ after=[0-9]+s$' "$ROOT/out.log"
check "watch: issue update recovery is printed once" eq "$(grep -c '^WATCHER list-update-recovered target=issues ' "$ROOT/out.log")" "1"

# 7. 見張り: 再起動をまたいでも失敗を繰り返さず、全件取得だけの巡回で失敗状態を消さない
reset
printf '[{"number":1,"state":"OPEN","updatedAt":"%s","labels":[],"assignees":[]}]' "$BASE" > "$MOCK/full-issues.json"
printf '[{"number":2,"state":"MERGED","isDraft":false,"headRefName":"b","headRefOid":"0","reviewDecision":"","statusCheckRollup":[],"author":{"login":"hatai"},"assignees":[],"isCrossRepository":false,"closingIssuesReferences":[],"updatedAt":"%s"}]' "$BASE" > "$MOCK/full-prs.json"
reply issues 1 False "[issue(1, '$NEW', 'CLOSED')]"; reply open 1 False "[]"; reply prs 1 False "[]"
mv "$MOCK/issues-1.json" "$MOCK/issues-good.json"
got="$(watch 3 3600)"
check "watch restart: first run repeats the fallback" eq "$got" "full-issues full-prs issues-1 full-issues open-1 prs-1 issues-1 full-issues open-1 prs-1 "
check "watch restart: first failure is printed once" eq "$(grep -c '^WATCHER list-update-failed target=issues ' "$ROOT/out.log")" "1"
cat > "$MOCK/sleep-hook" <<'EOF2'
#!/usr/bin/env bash
[[ "$1" == 2 ]] && cp "$MOCK/issues-good.json" "$MOCK/issues-1.json"
EOF2
chmod +x "$MOCK/sleep-hook"
got="$(watch 4 3600 keep)"
check "watch restart: full-only first cycle then failure and recovery" eq "$got" "full-issues full-prs issues-1 full-issues open-1 prs-1 issues-1 open-1 prs-1 issues-1 open-1 prs-1 "
check "watch restart: continuing failure is not printed again" eq "$(grep -c '^WATCHER list-update-failed target=issues ' "$ROOT/out.log")" "0"
check "watch restart: recovery is printed after the full-only cycle" eq "$(grep -c '^WATCHER list-update-recovered target=issues ' "$ROOT/out.log")" "1"

# 8. 見張り: PR の更新分だけが失敗したときは target=prs を出す
reset
printf '[{"number":1,"state":"OPEN","updatedAt":"%s","labels":[],"assignees":[]}]' "$BASE" > "$MOCK/full-issues.json"
printf '[{"number":2,"state":"MERGED","isDraft":false,"headRefName":"b","headRefOid":"0","reviewDecision":"","statusCheckRollup":[],"author":{"login":"hatai"},"assignees":[],"isCrossRepository":false,"closingIssuesReferences":[],"updatedAt":"%s"}]' "$BASE" > "$MOCK/full-prs.json"
reply issues 1 False "[issue(1, '$NEW', 'CLOSED')]"; reply open 1 False "[]"; reply prs 1 False "[]"
mv "$MOCK/open-1.json" "$MOCK/open-good.json"
got="$(watch 2 3600)"
check "watch: failed prs update falls back to the full list" eq "$got" "full-issues full-prs issues-1 open-1 full-prs "
check "watch: prs update failure names target=prs" grep -Eq '^WATCHER list-update-failed target=prs since=[^ ]+ reason=conductor-watch-lists: CalledProcessError$' "$ROOT/out.log"
check "watch: prs update failure does not report issues" eq "$(grep -c '^WATCHER list-update-failed target=issues ' "$ROOT/out.log")" "0"

if ((${#failures[@]})); then printf '\n%d failed\n' "${#failures[@]}"; exit 1; fi
printf '\nall passed\n'
