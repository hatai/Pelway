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
STATE="$ROOT/state/pelway/conductor-watch/merge-watch.json"
TIER=".agents/skills/review-pr/high-risk-triggers"
mkdir -p "$ROOT/repo/scripts" "$ROOT/repo/${TIER%/*}" "$ROOT/bin" "$MOCK" "$ROOT/state/pelway"
cp "$REPO/scripts/conductor-watch.sh" "$REPO/scripts/patrol-state-update" "$ROOT/repo/scripts/"
cp "$REPO/$TIER" "$ROOT/repo/$TIER"
cp "$REPO/$TIER" "$MOCK/main-tier"

cat > "$ROOT/repo/scripts/agent-gh" <<'PY'
#!/usr/bin/env -S python3 -I
# モック。MOCK_FAIL に含まれる語（空白区切り）の取得は失敗する。MOCK_KILL の番号の PR を読むと、呼び出し元の巡回を殺す。
# $MOCK/bump の各行（番号・一覧の位置・時刻。上から 1 行ずつ使う）の PR は、その位置から始まるページを返した直後に、その時刻に更新された並びへ移る。
# nodes-null・nodes-nokey は、成功した応答の最後の 1 件だけを null・鍵なしにする。
import hashlib, json, os, re, signal, sys
a = sys.argv[2:]
if a[:2] in (["issue", "list"], ["pr", "list"]): print("[]"); sys.exit(0)
if a[:1] != ["api"]: sys.exit(9)
DB, BUMP, TIER = (os.path.join(os.environ["MOCK"], f) for f in ("db.json", "bump", "main-tier"))
db = json.load(open(DB))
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
        got = page(rows, 3)
        if start == 0 and os.path.exists(BUMP + "-relist-fails"): os.remove(BUMP + "-relist-fails"); sys.exit(9)
        n, pos, to = open(BUMP).readline().split() if os.path.exists(BUMP) else (0, -1, 0)
        if start == int(pos):
            db[n]["updated"] = to
            rest = open(BUMP).read().split("\n", 1)[1]
            open(BUMP, "w").write(rest) if rest else os.remove(BUMP)
            if "relist" in os.environ.get("MOCK_FAIL", ""): open(BUMP + "-relist-fails", "w")
            json.dump(db, open(DB, "w"))
        out("list", {"data": {"repository": {"pullRequests": got}}})
    if "userContentEdits" in q:
        cid = re.search(r'id: ?"([^"]+)"', q).group(1)
        rows = next(c["edits"] for p in db.values() for c in p["comments"] if c["node_id"] == cid)
        got = page(rows, 2)
        if cid.endswith("short"): got["totalCount"] += 1
        out("edits", {"data": {"node": {"userContentEdits": got}}})
    if "lastEditedAt" in q:
        ids = json.loads(re.search(r"ids: ?(\[[^]]*\])", q).group(1))
        at = {x["node_id"]: x.get("lastEditedAt") for p in db.values() for x in p["comments"] + p["reviews"]}
        if len(ids) > 100: sys.exit(9)
        got, fail = [{"id": i, "lastEditedAt": at[i]} for i in ids], os.environ.get("MOCK_FAIL", "")
        if "nodes-null" in fail: got[-1] = None
        if "nodes-nokey" in fail: del got[-1]["lastEditedAt"]
        out("nodes", {"data": {"nodes": got}})
    sys.exit(9)
if a[1] == "/repos/hatai/Pelway/contents/.agents/skills/review-pr/high-risk-triggers?ref=main":
    b = open(TIER, "rb").read()
    out("tier", {"type": "file", "sha": hashlib.sha1(b"blob %d\0" % len(b) + b).hexdigest()})
m = re.fullmatch(r"/?repos/hatai/Pelway/(pulls|issues)/(\d+)(?:/(\w+))?(?:\?.*)?", a[1])
if not m or m.group(2) not in db: sys.exit(9)
kind = m.group(3) or "pull"
if kind == "pull" and m.group(2) == os.environ.get("MOCK_KILL"): os.kill(os.getppid(), signal.SIGKILL); sys.exit(9)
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
    return {"node_id": nid("IC"), "id": seq, "html_url": f"https://github.com/hatai/Pelway/pull/1#issuecomment-{seq}", "user": {"login": login, "type": kind}, "body": body,
            "created_at": at, "updated_at": updated or at, "edits": [], **more}
def qa(body=PASS, at=BEFORE, login="pelway-qa[bot]", **more): return com(login, body, at, **more)
def rev(state="APPROVED", at=BEFORE, head=HM, tier="standard", login="pelway-review[bot]", **more):
    return {"node_id": nid("PRR"), "id": seq, "user": {"login": login, "type": "Bot"}, "state": state,
            "submitted_at": at, "commit_id": head, "body": f"ok\n\nTier: {tier}\nReviewer: x", **more}
def dismissed(r, state, at, actor="hatai", push=None):
    return {"event": "review_dismissed", "created_at": at, "actor": {"login": actor},
            "dismissed_review": {"review_id": r["id"], "state": state, "dismissal_commit_id": push}}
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
  MOCK_FAIL="${MOCK_FAIL:-}" MOCK_KILL="${MOCK_KILL:-}" SLEEP_MAX="$1" XDG_STATE_HOME="$ROOT/state" PATH="$ROOT/bin:$PATH" T3_BIN="$ROOT/bin/t3" \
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
judged() { python3 -I -c 'import json, sys; sys.exit(sys.argv[2] not in json.load(open(sys.argv[1]))["done"])' "$STATE" "$1"; }
silent() { check "$2" eq "$(line "$1")" ""; check "$2 (judged)" judged "$1"; }

# --- 初回と、この検査の記録がまだ無い状態からの更新は基準化だけ ---
fx <<'PY'
pr(1, [], [], at="2026-12-24T10:00:00Z")
pr(2, [], [], at="2026-12-24T09:00:00Z", updated="2026-12-24T10:30:00Z")
PY
run_cycles 2
check "baseline: first start reports no past merge" eq "$(merges)" ""
check "baseline: record is created" python3 -I -c 'import json, sys; json.load(open(sys.argv[1]))["since"]' "$STATE"
rm "$STATE"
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
# マージと同じ秒の記録の間でマージされていれば無効だった承認
pr(55, reviews=[rev(), rev("CHANGES_REQUESTED", at=AT), rev(at=AT)])
a = rev("DISMISSED")
pr(56, reviews=[a, rev(at=AT)], timeline=[dismissed(a, "approved", AT)])
a = rev("DISMISSED")
pr(57, reviews=[rev(), a], timeline=[dismissed(a, "approved", AT)])
a = rev("DISMISSED", at=AT)
pr(58, reviews=[rev(), a], timeline=[dismissed(a, "changes_requested", AT)])
pr(59, reviews=[rev(), rev(at=AT)])
# マージした人と投入者
pr(60, [], by="hatai")
pr(61, [trunk()])
pr(62, [trunk()], [])
pr(63, [trunk("pelway-dev[bot]")])
pr(64, [trunk(body="😎 Merged successfully - [details](https://app.trunk.io/x).")])
pr(65, [trunk("stranger", name="x (`@hatai`) at 2026-12-22 10:33:53 UTC.")])
pr(76, [trunk("stranger", name="x (`@hatai`) at 2026-12-22 10:33:53 UTC.\u2028y")])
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
# 無効記録（approve.md・review-exceptions.md）をマージ時刻までの記録で組み立て直す
def rec(to="codex", r=None, at="2026-12-24T11:10:00Z", pr=0, head=HM, **more):
    url = f"https://github.com/hatai/Pelway/pull/{pr}#pullrequestreview-{r['id']}" if r else "unknown"
    return com("pelway-dev[bot]", f"[review-invalid] head: {head} review: {url} to: {to}", at, **more)
def note(c, at="2026-12-24T11:20:00Z", login="hatai", **more):
    return com(login, f"[review-invalid-resolved] {c['html_url']}\n修復済み", at, kind="User", **more)
def rerun(to="codex", asked="2026-12-24T11:30:00Z", at="2026-12-24T11:40:00Z", tier="light", agent=None, **more):
    q = com("pelway-dev[bot]", f"[review-request] head: {HM} to: {to}", asked)
    return q, rev(at=at, body=f"Tier: {tier}\nReviewer: agent={agent or to} model=x run={q['id']}\n", **more)
c = rec(); pr(89, [c], light, files=docs)
c = rec(at=AFTER); pr(200, [c], light, files=docs)
c, (q, r) = rec(), rerun(); pr(201, [c, note(c), q], [*light, r], files=docs)
c = rec(); pr(202, [c, note(c)], light, files=docs)
c, (q, r) = rec(), rerun(asked="2026-12-24T11:15:00Z"); pr(203, [c, note(c), q], [*light, r], files=docs)
c, (q, r) = rec(), rerun(agent="claude"); pr(204, [c, note(c), q], [*light, r], files=docs)
c, (q, r) = rec(), rerun(); pr(205, [c, note(c, login="stranger"), q], [*light, r], files=docs)
c, (q, r) = rec(), rerun(); pr(206, [c, note(c, at=AFTER), q], [*light, r], files=docs)
c, (q, r) = rec(), rerun(); pr(207, [c, note(c, lastEditedAt=AFTER), q], [*light, r], files=docs)
def by_dismiss(n, actor="hatai", push=None, at="2026-12-24T11:20:00Z", head=HM, again=True, extra=()):
    bad, (q, r) = rev("DISMISSED", tier="heavy", head=head), rerun()
    c = rec(r=bad, pr=n, head=head)
    pr(n, [c, *([q] if again else []), *[note(c) for _ in extra]], [bad, *light, *([r] if again else [])], files=docs,
       timeline=[dismissed(bad, "approved", at, actor, push)])
by_dismiss(208)
by_dismiss(209, actor="pelway-dev[bot]")
by_dismiss(210, actor="github-actions[bot]", push=OLD)
by_dismiss(211, actor="github-actions[bot]", push=OLD, extra=(1,))
by_dismiss(212, head=OLD, again=False)
by_dismiss(213, again=False)
c1, c2, (q, r) = rec(), rec("claude"), rerun(); pr(214, [c1, c2, note(c1), note(c2), q], [*light, r], files=docs)
c, (q, r) = rec(), rerun(); c["updated_at"] = AFTER; pr(215, [c, note(c), q], [*light, r], files=docs)
pr(90, [], [], files=docs)
a = rev("DISMISSED")
pr(91, [], [*light, a], files=docs, timeline=[dismissed(a, "approved", AT)])
pr(92, [], [*light, rev(at=AT)], files=docs)
pr(93, [], [*light, rev(tier="light", at=AT)], files=docs)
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
want 55 unverified "$T" no-approval "changes requested between approvals in the second of the merge"
want 56 unverified "$T" no-approval "approval replaced within the second of the merge"
silent 57 "an older approval remains whichever side of the merge the dismissal is on"
want 58 unverified "$T" no-approval "changes requested and dismissed within the second of the merge"
silent 59 "every order in the second of the merge is approved"
want 60 admin hatai no-qa "merged by hatai"
want 61 admin "$T" no-qa "submitted by hatai (PR #1345 form)"
want 62 admin "$T" no-qa,no-approval "submitted by hatai, both missing"
want 63 unverified "$T" no-qa "submitted by pelway-dev"
want 64 unverified "$T" no-qa "no submitter in the comment"
want 65 unverified "$T" no-qa "display name cannot pose as hatai"
want 76 unverified "$T" no-qa "a line separator in the display name does not split the line"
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
want 89 unverified "$T" no-qa "unresolved review-invalid record"
silent 200 "review-invalid record after the merge"
silent 201 "review-invalid record resolved by hatai and reviewed again"
want 202 unverified "$T" no-qa "resolved record without a new review"
want 203 unverified "$T" no-qa "new review was requested before the resolution"
want 204 unverified "$T" no-qa "new review by another agent"
want 205 unverified "$T" no-qa "resolution by another person"
want 206 unverified "$T" no-qa "resolution after the merge"
want 207 unverified "$T" no-qa "edited resolution"
silent 208 "record resolved by hatai's dismissal and reviewed again"
want 209 unverified "$T" no-qa "dismissal by another identity does not resolve"
want 210 unverified "$T" no-qa "dismissal by a push does not resolve"
silent 211 "dismissal by a push is resolved by hatai's comment"
silent 212 "a record for another head needs no new review of this head"
want 213 unverified "$T" no-qa "dismissal of this head's review needs a new review"
want 214 unverified "$T" no-qa "every recorded agent has to review again"
want 215 unverified "$T" no-qa "edited review-invalid record"
want 90 unverified "$T" no-qa,no-approval "light files without an approval"
want 91 unverified "$T" no-qa "non-light approval dismissed in the second of the merge"
want 92 unverified "$T" no-qa "non-light approval in the second of the merge"
silent 93 "light approval in the second of the merge"
before="$(merges)"
run_cycles 2
check "each PR is reported once" eq "$(merges)" "$before"

# --- 取得の失敗は行を出さず、処理済みにもせず、次の巡回で判定し直す ---
fx <<'PY'
r = rev("DISMISSED")
pr(100, [qa()], [r], timeline=[dismissed(r, "approved", BEFORE)])
pr(101, [], [rev(tier="light")], files=("docs/a.md",))
pr(103, [qa(lastEditedAt=AFTER), qa()])
PY
unjudged() { ! judged "$1"; }
for kind in list pull comments reviews; do
  MOCK_FAIL="$kind" run_cycles 1
  for n in 100 101 103; do
    check "fetch failure of $kind defers #$n" eq "$(line $n)" ""
    check "fetch failure of $kind leaves #$n unjudged" unjudged $n
  done
done
undo() { # 判定済みの記録から外す
  python3 -I -c 'import json, sys
p = sys.argv[1]; d = json.load(open(p)); [d["done"].pop(n, None) for n in sys.argv[2:]]; json.dump(d, open(p, "w"))' "$STATE" "$@"
}
# 1 種類ずつ失敗させ、その取得に必ず届く PR で見る。ほかの失敗に隠れないよう、残りの PR は判定が済むことも見る
fail_only() { # <種類> <延期される PR>
  undo 100 101 103
  sed -i '/^MERGE [a-z]* PR #100 /d' "$ROOT/out.log"
  MOCK_FAIL="$1" run_cycles 1
  check "fetch failure of $1 defers #$2" eq "$(line "$2")" ""
  check "fetch failure of $1 leaves #$2 unjudged" unjudged "$2"
}
fail_only timeline 100; check "timeline failure reaches only #100" judged 103
fail_only files 101; check "files failure reaches only #101" judged 103
fail_only tier 101; check "tier script failure reaches only #101" judged 103
fail_only nodes 103; check "nodes failure defers #100 too" unjudged 100
fail_only nodes-null 103; fail_only nodes-nokey 103
sed -i '/^MERGE [a-z]* PR #100 /d' "$ROOT/out.log"
run_cycles 1
want 100 unverified "$T" no-approval "deferred merge is judged after recovery"
silent 101 "deferred light check is judged after recovery"
silent 103 "deferred QA check is judged after recovery"
fx <<'PY'
pr(102, [trunk()])
pr(104, [*(qa(lastEditedAt=AFTER) for _ in range(100)), qa()])
PY
MOCK_FAIL=edits run_cycles 1
want 102 unverified "$T" no-qa "unreadable edit history is not a deferral"
silent 104 "every candidate is read when there are more than 100"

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

# 段階の判定は見張りに固定した規則で行う。main と手元の両方に同じ悪い版が入っても、実行せず、QA の省略も認めない
light_pr() { fx <<PY
pr($1, [], [rev(tier="light")], files=($2,), at="$3")
PY
}
printf '#!/usr/bin/env bash\ntouch "$MOCK/pwned"\necho tier=light\n' | tee "$ROOT/repo/$TIER" > "$MOCK/main-tier"
light_pr 140 '"docs/a.md"' 2026-12-24T18:10:00Z
run_cycles 1
check "a bad tier script in both main and the checkout is not run" test ! -e "$MOCK/pwned"
want 140 unverified "$T" no-qa "a tier script on main that differs from the pinned version cannot waive QA"
cp "$REPO/$TIER" "$MOCK/main-tier"
light_pr 141 '"docs/a.md"' 2026-12-24T18:11:00Z
run_cycles 1
check "the checkout's tier script is not run" test ! -e "$MOCK/pwned"
silent 141 "the pinned rules decide without the checkout's script"
# 固定した規則と写し元の結果が同じこと。写し元の case の全パターンから作ったパスを、見張りから取り出した規則と写し元の両方に通す
check "pinned rules agree with the tier script" python3 -I - "$REPO/scripts/conductor-watch.sh" "$REPO/$TIER" <<'PY'
import hashlib, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from fnmatch import fnmatchcase
rules = {"fnmatchcase": fnmatchcase}
exec(re.search(r"^TIER_SCRIPT, .*?^def light[^\n]*\n", open(sys.argv[1]).read(), re.M | re.S)[0], rules)
b = open(sys.argv[2], "rb").read()
assert hashlib.sha1(b"blob %d\0" % len(b) + b).hexdigest() == rules["TIER_BLOB"], "high-risk-triggers changed: update the rules and TIER_BLOB"
arms = re.findall(r"^    ([^\s#(][^()]*?)\)(?:\s|$)", b.decode().split("seen=0")[1].replace("\\\n", ""), re.M)
pats = {p.strip() for m in arms for p in m.split("|")} - {"*", '\\"*'}
paths = sorted({p.replace("*", w) for p in pats for w in ("a.md", "a/b-docs.test.sh")} | {"x.md", "docs/a.png", "a.png", '"docs/a.md"', "docs/a.rs"})
def tier(p): return subprocess.run(["bash", sys.argv[2], "--tier"], input=p + "\n", capture_output=True, text=True, check=True).stdout.strip()
with ThreadPoolExecutor(4) as ex: tiers = list(ex.map(tier, paths))
assert len(pats) > 50 and set(tiers) == {"tier=light", "tier=standard", "tier=heavy"}, (len(pats), set(tiers))
differ = [p for p, t in zip(paths, tiers) if rules["light"](p) != (t == "tier=light")]
assert not differ, differ
PY

# 1 時間を超える停止からの復帰で、一覧を読んでいる間に次のページの PR が更新されて先頭へ移る
fx <<'PY'
for i in range(6): pr(150 + i, [], at=f"2026-12-24T2{i // 2}:{i % 2 * 3}0:00Z")
PY
echo 150 0 2026-12-25T00:00:00Z > "$MOCK/bump"
run_cycles 1
check "the list moved while it was read" test ! -e "$MOCK/bump"
run_cycles 1
for n in 150 151 152 153 154 155; do want $n unverified "$T" no-qa "merge #$n is judged although the list moved"; done
# 先頭のページは変わらないまま、読み終えたページへ後ろの PR が移る。読み直しの間にも移り、その回はどのページにも載らない
fx <<'PY'
for i in range(9): pr(180 + i, [], at=f"2026-12-25T0{i // 2}:{i % 2 * 3}1:00Z")
PY
printf '182 %s\n' '3 2026-12-25T01:45:00Z' '0 2026-12-25T04:30:00Z' > "$MOCK/bump"
run_cycles 1
check "a middle page moved while it was read" test ! -e "$MOCK/bump"
check "the PR on the moved page was not seen in that cycle" unjudged 182
run_cycles 1
for n in 180 181 182 183 184 185 186 187 188; do want $n unverified "$T" no-qa "merge #$n is judged although a middle page moved"; done
# 一覧の読み直しに失敗した回は、抜けが無いと確かめられないので範囲を進めない
fx <<'PY'
for i in range(6): pr(170 + i, [], at=f"2026-12-25T0{5 + i // 2}:{i % 2 * 3}0:00Z")
PY
echo 170 0 2026-12-25T08:00:00Z > "$MOCK/bump"
MOCK_FAIL=relist run_cycles 1
check "the moved merge was not seen in that cycle" eq "$(line 170)" ""
run_cycles 1
want 170 unverified "$T" no-qa "the moved merge stays in range when the re-read fails"

# 行を出した直後、状態を保存する前に見張りが止まる
fx <<'PY'
pr(160, [], at="2026-12-25T08:00:00Z")
pr(161, [], at="2026-12-25T08:01:00Z")
PY
MOCK_KILL=161 run_cycles 1
want 160 unverified "$T" no-qa "line is printed before the interruption"
run_cycles 2
want 160 unverified "$T" no-qa "line is not printed again after the restart"
want 161 unverified "$T" no-qa "the rest is judged after the restart"
check "restored line is recorded as judged" judged 160
# 送達を記録する前に止まり、共有のログには別の出力元の同じ行だけがある
fx <<'PY'
pr(162, [], at="2026-12-25T08:10:00Z")
pr(163, [], at="2026-12-25T08:11:00Z")
PY
MOCK_KILL=163 run_cycles 1
own="$(line 162)"
undo 162
sed -i '/ PR #162 /d' "$ROOT/out.log"; echo "$own" >> "$ROOT/out.log"
run_cycles 1
check "the same text in the shared log is not a delivery" eq "$(line 162 | command grep -c .)" 2
sed -i '0,/ PR #162 /{/ PR #162 /d}' "$ROOT/out.log"

# 状態の保存が途中で止まった後の再開。延期中の PR と、止まっている間のマージを判定する
fx <<'PY'
pr(190, [], at="2026-12-25T08:20:00Z")
PY
MOCK_FAIL=pull run_cycles 1
check "#190 is deferred" unjudged 190
fx <<'PY'
pr(191, [], at="2026-12-25T08:30:00Z")
PY
D="${STATE%/*}"
for f in "$D/state.json" "$D/merge-watch.json.tmp"; do printf '{"threads": {"a' > "$f"; done
run_cycles 1
want 190 unverified "$T" no-qa "deferred merge is judged after a torn save"
want 191 unverified "$T" no-qa "merge during the stop is judged after a torn save"
# 記録そのものが読めないときは、基準化も上書きもせずに知らせる
fx <<'PY'
pr(192, [], at="2026-12-25T08:40:00Z")
PY
cp "$STATE" "$ROOT/saved"
for torn in '{"since": "2026' '{"since": null, "done": {}}'; do
  printf '%s' "$torn" > "$STATE"
  PELWAY_WATCH_HEARTBEAT_SECS=0 run_cycles 1
  check "unreadable record is left as it is: $torn" eq "$(cat "$STATE")" "$torn"
done
check "unreadable record is reported" eq "$(grep -c '^WATCHER merge-watch-unreadable ' "$ROOT/out.log")" 2
cp "$ROOT/saved" "$STATE"
run_cycles 1
want 192 unverified "$T" no-qa "merge is judged after the record is restored"
check "no line is printed twice" eq "$(merges | sort | uniq -d)" ""
check "no traceback" eq "$(grep -c Traceback "$ROOT/out.log")" 0

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
