#!/usr/bin/env bash
# scripts/conductor-watch.sh のマージの照合（Issue #1350）のテスト。main へのマージごとに、マージされた
# head の QA の合格と承認を照合し、確かめられないものを MERGE unverified / MERGE admin の行で出す。
# モック agent-gh は $MOCK/db.json の PR を返す。一覧は 1 ページ 3 件に縮めて返す。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
WPID=""
trap '[[ -n "${WPID:-}" ]] && kill "$WPID" 2>/dev/null; rm -rf "$ROOT"' EXIT
failures=()

export MOCK="$ROOT/mock"
STATE="$ROOT/state/pelway/conductor-watch/state.json"
mkdir -p "$ROOT/repo/scripts" "$ROOT/repo/.agents/skills/review-pr" "$ROOT/bin" "$MOCK" "$ROOT/state/pelway"
cp "$REPO/scripts/conductor-watch.sh" "$REPO/scripts/patrol-state-update" "$ROOT/repo/scripts/"
cp "$REPO/.agents/skills/review-pr/high-risk-triggers" "$ROOT/repo/.agents/skills/review-pr/"

cat > "$ROOT/repo/scripts/agent-gh" <<'PY'
#!/usr/bin/env -S python3 -I
# モック。MOCK_FAIL に含まれる語（空白区切り）の取得は失敗する。
import json, os, re, sys
a = sys.argv[2:]
if a[:2] in (["issue", "list"], ["pr", "list"]): print("[]"); sys.exit(0)
if a[:1] != ["api"]: sys.exit(9)
db = json.load(open(os.path.join(os.environ["MOCK"], "db.json")))
def out(kind, v):
    if kind in os.environ.get("MOCK_FAIL", "").split(): sys.exit(9)
    print(json.dumps(v)); sys.exit(0)
if a[1] == "graphql":
    q = next(x for x in a if x.startswith("query="))
    after = re.search(r'after: ?"(\d+)"', q)
    start = int(after.group(1)) if after else 0
    def page(rows, size):
        return {"totalCount": len(rows), "nodes": rows[start:start + size],
                "pageInfo": {"hasNextPage": start + size < len(rows), "endCursor": str(start + size)}}
    if "pullRequests(" in q:
        rows = sorted((p for p in db.values() if p["listed"]), key=lambda p: p["updated"], reverse=True)
        rows = [{"number": p["pull"]["number"], "mergedAt": p["pull"]["merged_at"], "updatedAt": p["updated"]} for p in rows]
        out("list", {"data": {"repository": {"pullRequests": page(rows, 3)}}})
    if "userContentEdits" in q:
        cid = re.search(r'id: ?"([^"]+)"', q).group(1)
        rows = next(c["edits"] for p in db.values() for c in p["comments"] if c["node_id"] == cid)
        got = page(rows, 2)
        if cid.endswith("short"): got["totalCount"] += 1
        out("edits", {"data": {"node": {"userContentEdits": got}}})
    if "lastEditedAt" in q:
        ids = json.loads(re.search(r"ids: ?(\[[^]]*\])", q).group(1))
        at = {x["node_id"]: x.get("lastEditedAt") for p in db.values() for x in p["comments"] + p["reviews"]}
        out("nodes", {"data": {"nodes": [{"id": i, "lastEditedAt": at[i]} for i in ids]}})
    sys.exit(9)
m = re.fullmatch(r"/?repos/hatai/Pelway/(pulls|issues)/(\d+)(?:/(\w+))?(?:\?.*)?", a[1])
if not m or m.group(2) not in db: sys.exit(9)
kind = m.group(3) or "pull"
v = db[m.group(2)][kind]
out(kind, [v] if m.group(3) else v)
PY
cat > "$ROOT/bin/t3" <<'SH'
#!/usr/bin/env bash
[[ "$1 $2" == "thread list" ]] && echo '[]' && exit 0
exit 9
SH
cat > "$ROOT/bin/sleep" <<'SH'
#!/usr/bin/env bash
# SLEEP_MAX 回目の呼び出しで親（conductor-watch.sh）を終わらせ、巡回の回数を決める。
n=$(( $(cat "$MOCK/sleeps" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$MOCK/sleeps"
if (( n >= SLEEP_MAX )); then kill -TERM "$PPID"; exit 0; fi
exec /bin/sleep 0.03
SH
chmod +x "$ROOT/repo/scripts/agent-gh" "$ROOT/bin/t3" "$ROOT/bin/sleep"

# PR の場面を作る共通の部品。HM = マージされた head、既定はすべてそろった Trunk のマージ。
cat > "$ROOT/fx.py" <<'PY'
import json, os
DB = os.path.join(os.environ["MOCK"], "db.json")
HM, OLD = "a" * 40, "b" * 40
AT, BEFORE, AFTER = "2026-12-24T12:00:00Z", "2026-12-24T11:00:00Z", "2026-12-24T12:00:05Z"
PASS = f"QA: pass\nsha: {HM}\nrun: https://example.invalid/run/1\n"
db = {}
seq = 0
def nid(prefix):
    global seq
    seq += 1
    return f"{prefix}_{os.getpid()}_{seq}"
def com(login, body, at=BEFORE, updated=None, kind="Bot", **more):
    return {"node_id": nid("IC"), "user": {"login": login, "type": kind}, "body": body,
            "created_at": at, "updated_at": updated or at, "edits": [], **more}
def qa(body=PASS, at=BEFORE, login="pelway-qa[bot]", **more): return com(login, body, at, **more)
def rev(state="APPROVED", at=BEFORE, head=HM, tier="standard", login="pelway-review[bot]", **more):
    return {"node_id": nid("PRR"), "id": seq, "user": {"login": login, "type": "Bot"}, "state": state,
            "submitted_at": at, "commit_id": head, "body": f"ok\n\nTier: {tier}\nReviewer: x", **more}
def dismissed(r, state, at):
    return {"event": "review_dismissed", "created_at": at, "dismissed_review": {"review_id": r["id"], "state": state}}
BOT, HATAI = {"__typename": "Bot", "login": "trunk-io"}, {"__typename": "User", "login": "hatai"}
def trunk(login="hatai", name="hamada taigen", editors=(BOT, BOT, HATAI), user="trunk-io[bot]", body=None, **more):  # PR #1345 のコメントの形
    return com(user, body or ("😎 Merged successfully - [details](https://app.trunk.io/pelway/merge-queue/x/1345).\n\n"
        f"Submitted by {name} (`@{login}`) at 2026-12-22 10:33:53 UTC. Merged at 2026-12-22 10:41:49 UTC."),
        updated=AFTER, **{"edits": [{"editor": e} for e in editors], **more})
def pr(n, comments=None, reviews=None, by="trunk-io[bot]", author="pelway-dev[bot]", files=("scripts/x.sh",),
       timeline=(), at=AT, updated=None, listed=True, changed=None):
    files = [f if isinstance(f, dict) else {"filename": f} for f in files]
    db[str(n)] = {"listed": listed, "updated": updated or at, "comments": [qa()] if comments is None else comments,
        "reviews": [rev()] if reviews is None else reviews, "files": files, "timeline": list(timeline),
        "pull": {"number": n, "merged_at": at, "merged_by": by and {"login": by}, "head": {"sha": HM},
                 "user": {"login": author}, "changed_files": len(files) if changed is None else changed}}
def save():
    old = json.load(open(DB)) if os.path.exists(DB) else {}
    json.dump({**old, **db}, open(DB, "w"))
PY
fx() { { cat "$ROOT/fx.py"; cat; echo 'save()'; } | python3 -I -; }

run_cycles() {
  echo 0 > "$MOCK/sleeps"
  MOCK_FAIL="${MOCK_FAIL:-}" SLEEP_MAX="$1" XDG_STATE_HOME="$ROOT/state" PATH="$ROOT/bin:$PATH" T3_BIN="$ROOT/bin/t3" \
  PELWAY_PATROL_STATE="$ROOT/state/pelway/patrol-state.json" PELWAY_BOARD_SNAPSHOT="" \
  PELWAY_BOARD_QUEUE_DIR="$ROOT/queue" \
    bash "$ROOT/repo/scripts/conductor-watch.sh" >>"$ROOT/out.log" 2>&1 &
  WPID=$!
  wait "$WPID" 2>/dev/null; WPID=""
}
check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
eq() { [[ "$1" == "$2" ]] || { printf '     got:  %s\n     want: %s\n' "$1" "$2"; return 1; }; }
merges() { grep '^MERGE ' "$ROOT/out.log" || true; }
line() { grep -E "^MERGE [a-z]+ PR #$1 " "$ROOT/out.log" || true; }
HM="$(printf 'a%.0s' {1..40})"
# want <番号> <unverified|admin> <by> <reason> <検査名> — その PR の行がちょうどこの 1 行
want() { check "$5" eq "$(line "$1")" "MERGE $2 PR #$1 head=$HM by=$3 reason=$4"; }
# silent <番号> <検査名> — 行が無く、判定も済んでいる（取得の失敗による延期と区別する）
judged() { python3 -I -c 'import json, sys; sys.exit(sys.argv[2] not in json.load(open(sys.argv[1]))["merge_watch"]["done"])' "$STATE" "$1"; }
silent() { check "$2" eq "$(line "$1")" ""; check "$2 (judged)" judged "$1"; }

# --- 初回と、この検査の記録を持たない旧状態は基準化だけ ---
fx <<'PY'
pr(1, [], [], at="2026-12-24T10:00:00Z")
pr(2, [], [], at="2026-12-24T09:00:00Z", updated="2026-12-24T10:30:00Z")
PY
run_cycles 2
check "baseline: first start reports no past merge" eq "$(merges)" ""
check "baseline: record is created" python3 -I -c 'import json, sys; json.load(open(sys.argv[1]))["merge_watch"]["since"]' "$STATE"
python3 -I -c 'import json, sys
p = sys.argv[1]; d = json.load(open(p)); d.pop("merge_watch", None); json.dump(d, open(p, "w"))' "$STATE"
run_cycles 2
check "baseline: old state without the record reports no past merge" eq "$(merges)" ""

# --- 判定 ---
fx <<'PY'
fail_body = PASS.replace("pass", "fail", 1)
pr(10)
pr(11, [])
pr(12, reviews=[])
pr(13, [], [])
# QA の合格の条件（作成者・未編集・1 行目・sha・run・時刻）
pr(20, [qa(login="pelway-dev[bot]")])
pr(21, [qa(updated=AFTER)])
pr(22, [qa("確認\n" + PASS)])
pr(23, [qa(PASS.replace(HM, OLD))])
pr(24, [qa(f"QA: pass\nsha: {HM}\n")])
pr(25, [qa(at=AFTER)])
pr(26, [qa(at=AT)])
pr(27, [qa(lastEditedAt=BEFORE)])
pr(28, [qa(kind="User")])
pr(29, [qa(fail_body)])
pr(30, [qa(fail_body), qa(lastEditedAt=BEFORE), qa()])
# 承認（最新・head・dismiss・時刻）
pr(40, reviews=[rev(), rev("CHANGES_REQUESTED", at="2026-12-24T11:30:00Z")])
pr(41, reviews=[rev("CHANGES_REQUESTED"), rev(at="2026-12-24T11:30:00Z")])
pr(42, reviews=[rev(head=OLD)])
pr(43, reviews=[rev(at=AFTER)])
pr(44, reviews=[rev(login="hatai")])
pr(45, reviews=[rev(), rev("COMMENTED", at="2026-12-24T11:30:00Z")])
pr(46, reviews=[rev(at=AT)])
pr(47, reviews=[rev(), rev("CHANGES_REQUESTED", at=AFTER)])
a, b = rev("DISMISSED"), rev("DISMISSED")
pr(50, reviews=[a], timeline=[dismissed(a, "approved", "2026-12-24T11:30:00Z")])
pr(51, reviews=[b], timeline=[dismissed(b, "approved", AFTER)])
a, b = rev("DISMISSED", at="2026-12-24T11:30:00Z"), rev("DISMISSED", at="2026-12-24T11:30:00Z")
pr(52, reviews=[rev(), a], timeline=[dismissed(a, "changes_requested", "2026-12-24T11:40:00Z")])
pr(53, reviews=[rev(), b], timeline=[dismissed(b, "changes_requested", AFTER)])
pr(54, reviews=[rev(), rev("DISMISSED", at="2026-12-24T11:30:00Z")])
# マージした人と投入者
pr(60, [], by="hatai")
pr(61, [trunk()])
pr(62, [trunk()], [])
pr(63, [trunk("pelway-dev[bot]")])
pr(64, [trunk(body="😎 Merged successfully - [details](https://app.trunk.io/x).")])
pr(65, [trunk("stranger", name="x (`@hatai`) at 2026-12-22 10:33:53 UTC.")])
pr(66, [trunk(editors=(BOT, {"__typename": "Bot", "login": "pelway-dev"}))])
pr(67, [trunk(editors=(BOT, None))])
pr(68, [trunk(node_id="IC_short")])
pr(69, [trunk(kind="User")])
pr(70, [trunk(user="pelway-dev[bot]")])
pr(71, [trunk(), trunk("stranger")])
pr(72, [trunk(editors=(BOT, {"__typename": "User", "login": "trunk-io"}))])
pr(73, [qa(), trunk()])
pr(74, [], by="stranger")
pr(75, [], by=None)
# QA を省ける軽の PR
light, docs = [rev(tier="light")], ("docs/a.md",)
pr(80, [], light, files=docs)
pr(81, [], light)
pr(82, [], [rev(tier="light"), rev(tier="standard")], files=docs)
pr(83, [], light, files=docs, author="hatai")
pr(84, [], light, files=docs, changed=2)
pr(85, [], light, files=({"filename": "docs/a.md", "previous_filename": "scripts/a.sh"},))
pr(86, [], [rev(tier="light", lastEditedAt=BEFORE)], files=docs)
pr(87, [], [rev(tier="light", body="Tier: light\nTier: heavy")], files=docs)
pr(88, [], light, files=docs, author="renovate[bot]")
pr(89, [com("pelway-dev[bot]", f"[review-invalid] head: {HM} review: unknown to: codex")], light, files=docs)
pr(90, [], [], files=docs)
PY
run_cycles 3
T='trunk-io[bot]'
silent 10 "QA pass and approval before the merge are silent"
want 11 unverified "$T" no-qa "missing QA"
want 12 unverified "$T" no-approval "missing approval"
want 13 unverified "$T" no-qa,no-approval "both missing are one line"
want 20 unverified "$T" no-qa "QA by another author"
want 21 unverified "$T" no-qa "edited QA"
want 22 unverified "$T" no-qa "QA: pass not on the first line"
want 23 unverified "$T" no-qa "QA for another sha"
want 24 unverified "$T" no-qa "QA without run"
want 25 unverified "$T" no-qa "QA after the merge"
want 26 unverified "$T" no-qa "QA in the same second as the merge is undecidable"
want 27 unverified "$T" no-qa "QA edited within its creation second (lastEditedAt)"
want 28 unverified "$T" no-qa "QA by a non-Bot user"
want 29 unverified "$T" no-qa "QA: fail"
silent 30 "one valid QA among invalid ones is enough"
want 40 unverified "$T" no-approval "latest review requests changes"
silent 41 "latest review approves"
want 42 unverified "$T" no-approval "approval of another head"
want 43 unverified "$T" no-approval "approval after the merge"
want 44 unverified "$T" no-approval "approval by another author"
silent 45 "COMMENTED review does not replace the approval"
want 46 unverified "$T" no-approval "approval in the same second as the merge is undecidable"
silent 47 "changes requested after the merge are not counted"
want 50 unverified "$T" no-approval "approval dismissed before the merge"
silent 51 "approval dismissed after the merge was valid at the merge"
silent 52 "changes request dismissed before the merge"
want 53 unverified "$T" no-approval "changes request dismissed after the merge"
want 54 unverified "$T" no-approval "dismissal without a readable time"
want 60 admin hatai no-qa "merged by hatai"
want 61 admin "$T" no-qa "submitted by hatai (PR #1345 form)"
want 62 admin "$T" no-qa,no-approval "submitted by hatai, both missing"
want 63 unverified "$T" no-qa "submitted by pelway-dev"
want 64 unverified "$T" no-qa "no submitter in the comment"
want 65 unverified "$T" no-qa "display name cannot pose as hatai"
want 66 unverified "$T" no-qa "edited by another identity"
want 67 unverified "$T" no-qa "unreadable editor"
want 68 unverified "$T" no-qa "edit history not fully read"
want 69 unverified "$T" no-qa "submitter comment by a non-Bot user"
want 70 unverified "$T" no-qa "submitter comment by another bot"
want 71 unverified "$T" no-qa "conflicting submitter comments"
want 72 unverified "$T" no-qa "editor trunk-io that is not a Bot"
silent 73 "submitter does not decide whether a line is printed"
want 74 unverified stranger no-qa "merged by another person"
want 75 unverified unknown no-qa "merged by an unreadable account"
silent 80 "light PR needs no QA"
want 81 unverified "$T" no-qa "script result is not light"
want 82 unverified "$T" no-qa "one approval is not Tier: light"
want 83 unverified "$T" no-qa "author outside the fleet"
want 84 unverified "$T" no-qa "file list is incomplete"
want 85 unverified "$T" no-qa "path before a rename is judged"
want 86 unverified "$T" no-qa "edited approval body"
want 87 unverified "$T" no-qa "ambiguous Tier line"
silent 88 "dependency bot is not outside the fleet"
want 89 unverified "$T" no-qa "review-invalid record leaves the light tier unconfirmed"
want 90 unverified "$T" no-qa,no-approval "light files without an approval"
before="$(merges)"
run_cycles 2
check "each PR is reported once" eq "$(merges)" "$before"

# --- 取得の失敗は行を出さず、処理済みにもせず、次の巡回で判定し直す ---
fx <<'PY'
r = rev("DISMISSED")
pr(100, [qa()], [r], timeline=[dismissed(r, "approved", BEFORE)])
pr(101, [], [rev(tier="light")], files=("docs/a.md", "x.rs"))
PY
for kind in list pull comments reviews; do
  MOCK_FAIL="$kind" run_cycles 1
  check "fetch failure of $kind defers" eq "$(line 100)$(line 101)" ""
done
MOCK_FAIL="nodes timeline files" run_cycles 1
check "fetch failure of nodes, timeline and files defers" eq "$(line 100)$(line 101)" ""
run_cycles 1
want 100 unverified "$T" no-approval "deferred merge is judged after recovery"
want 101 unverified "$T" no-qa "deferred light check is judged after recovery"
fx <<'PY'
pr(102, [trunk()])
PY
MOCK_FAIL=edits run_cycles 1
want 102 unverified "$T" no-qa "unreadable edit history is not a deferral"

# --- 1 ページ（モックは 3 件）に収まらないマージと、一覧に遅れて載ったマージ ---
fx <<'PY'
for i in range(8): pr(110 + i, [], at=f"2026-12-24T13:0{i}:00Z")
pr(120, [], at="2026-12-24T12:50:00Z", listed=False)
PY
run_cycles 1
check "merges across pages are all judged" eq "$(merges | grep -cE '#11[0-7] ')" 8
fx <<'PY'
pr(120, [], at="2026-12-24T12:50:00Z")
PY
run_cycles 1
want 120 unverified "$T" no-qa "late-listed merge is still judged"
# 延期した PR は、ずっと新しいマージが後に続いても見る範囲から外れない
fx <<'PY'
pr(130, [], at="2026-12-24T14:00:00Z")
pr(131, [], at="2026-12-24T18:00:00Z")
PY
MOCK_FAIL=pull run_cycles 1
run_cycles 1
want 130 unverified "$T" no-qa "deferred merge is not overtaken by newer merges"
want 131 unverified "$T" no-qa "newer merge is judged too"

# 判定スクリプト自身を変えた PR は、変わった後のスクリプトの答えで軽とみなさない
printf '#!/usr/bin/env bash\necho tier=light\n' > "$ROOT/repo/.agents/skills/review-pr/high-risk-triggers"
fx <<'PY'
pr(140, [], [rev(tier="light")], files=(".agents/skills/review-pr/high-risk-triggers",), at="2026-12-24T18:10:00Z")
pr(141, [], [rev(tier="light")], files=("docs/a.md",), at="2026-12-24T18:10:00Z")
PY
run_cycles 1
want 140 unverified "$T" no-qa "a PR changing the tier script cannot waive its own QA"
silent 141 "the replaced script is in use"
check "no line is printed twice" eq "$(merges | sort | uniq -d)" ""
check "no traceback" eq "$(grep -c Traceback "$ROOT/out.log")" 0

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
