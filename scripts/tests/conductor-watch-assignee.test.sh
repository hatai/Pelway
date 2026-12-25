#!/usr/bin/env bash
# scripts/conductor-watch.sh が、担当者が自分 1 人だけの Issue と PR だけを扱うこと（Issue #739）のテスト。
# 割り当ての候補は patrol-state.json の subjects と PATROL の行、知らせは ASSIGNEE の行で見る。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
export MOCK="$ROOT/mock" PELWAY_WATCH_NOW="$ROOT/now"
failures=()
mkdir -p "$ROOT/repo/scripts" "$ROOT/bin" "$MOCK" "$ROOT/repo/.git/pelway" "$ROOT/queue"
cp "$REPO/scripts/"{conductor-watch.sh,patrol-state-update,agent-team-config} "$ROOT/repo/scripts/"
cp "$REPO/agent-team.policy.toml" "$ROOT/repo/"
cp "$REPO/agent-team.toml.example" "$ROOT/repo/agent-team.toml"
git init -q "$ROOT/repo"
STATE="$ROOT/repo/.git/pelway/patrol-state.json"; OUT="$ROOT/out.log"
SLOTS="$ROOT/state/pelway/conductor-watch/slots.json"

cat > "$ROOT/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$MOCK/calls"
case "$1 $2" in
  "api user") [[ -e "$MOCK/user-fail" ]] && exit 1; echo '{"login":"me"}' ;;
  "issue list") cat "$MOCK/issues.json" ;;
  "pr list") cat "$MOCK/prs.json" ;;
  "api /repos/hatai/Pelway/issues/events?per_page=100") echo '[]' ;;
  *"/events?per_page=100")  # needs-decision が付いてから 15 分を過ぎている
    echo '[[{"id":1,"event":"labeled","label":{"name":"needs-decision"},"created_at":"2020-01-01T00:00:00Z"}]]' ;;
  *) exit 9 ;;
esac
EOF
cat > "$ROOT/bin/t3" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2" == "thread list" ]] && echo '[]'
EOF
cat > "$ROOT/bin/sleep" <<'EOF'
#!/usr/bin/env bash
kill -TERM "$PPID"
EOF
chmod +x "$ROOT/bin/"*

check() { local d="$1"; shift; if "$@"; then printf 'ok   %s\n' "$d"; else printf 'FAIL %s\n' "$d"; failures+=("$d"); fi; }
eq() { [[ "$1" == "$2" ]] || { printf '  got: %s\n want: %s\n' "$1" "$2"; return 1; }; }
has() { grep -qE -- "$1" "$OUT"; }
nhas() { ! has "$1"; }
subjects() { python3 -I -c 'import json,sys; print(" ".join(sorted(json.load(open(sys.argv[1]))["subjects"])))' "$STATE"; }
used() { python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["status"], sum(v["used"] for v in d["usage"].values()))' "$SLOTS"; }

# issues <番号:ラベル:担当者,担当者>... — open な Issue の一覧を置く
issues() {
  python3 -I - "$@" > "$MOCK/issues.json" <<'EOF'
import json, sys
def one(a):
    n, lab, who = a.split(":")
    return {"number": int(n), "state": "OPEN", "labels": [{"name": l} for l in lab.split(",") if l],
            "assignees": [{"login": w} for w in who.split(",") if w]}
print(json.dumps([one(a) for a in sys.argv[1:]]))
EOF
}
# prs <番号:ブランチ:Draft か:担当者>... — open な PR の一覧を置く
prs() {
  python3 -I - "$@" > "$MOCK/prs.json" <<'EOF'
import json, sys
def one(a):
    n, br, draft, who = a.split(":")
    return {"number": int(n), "state": "OPEN", "isDraft": draft == "draft", "headRefName": br, "reviewDecision": None,
            "statusCheckRollup": [], "assignees": [{"login": w} for w in who.split(",") if w]}
print(json.dumps([one(a) for a in sys.argv[1:]]))
EOF
}
# cycle <経過秒> — 時計を進めて 1 巡回だけ動かす
T=1800000000
cycle() {
  T=$((T + $1)); echo "$T" > "$PELWAY_WATCH_NOW"; : > "$OUT"
  (cd "$ROOT/repo" && XDG_STATE_HOME="$ROOT/state" PATH="$ROOT/bin:$PATH" T3_BIN="$ROOT/bin/t3" \
    PELWAY_BOARD_SNAPSHOT="" PELWAY_BOARD_QUEUE_DIR="$ROOT/queue" PELWAY_CONDUCTOR_FILE="$ROOT/none" \
    timeout 30 bash scripts/conductor-watch.sh > "$OUT" 2>&1) 2>/dev/null
}

# --- 1. 候補になるのは、担当者が自分 1 人だけの Issue ---
issues 1:ready-for-agent:me 2:ready-for-agent: 3:ready-for-agent:other 4:ready-for-agent:me,other 6::
prs
cycle 0
check "only the issue assigned to me alone is a candidate" eq "$(subjects)" "1"
check "the candidate is announced" has '^PATROL #1 waiting_on=conductor '
check "unassigned issues are listed in one line" eq "$(grep '^ASSIGNEE' "$OUT")" "ASSIGNEE none #2"
check "issues of others are neither candidates nor announced" nhas '#(3|4)( |$)'
check "an unassigned issue without a work label is not listed" nhas '#6( |$)'
cycle 30
check "the same unassigned list is not repeated" nhas '^ASSIGNEE'
cycle 700
check "the unassigned list is repeated with the heartbeat" has '^ASSIGNEE none #2$'

# --- 2. 担当者が替わったら、次の巡回で記録から外れる・入る ---
issues 1:ready-for-agent:other 2:ready-for-agent:me
cycle 30
check "a reassigned issue leaves and a newly assigned one enters" eq "$(subjects)" "2"

# --- 3. 自分の login を読めない巡回は候補を挙げず、理由を 1 行出す ---
touch "$MOCK/user-fail"
issues 2:ready-for-agent:me 7:ready-for-agent:me 8:ready-for-agent:
cycle 30
check "unreadable login -> the reason in one line" eq "$(grep '^ASSIGNEE' "$OUT")" "ASSIGNEE login-unreadable reason=gh-api-user-failed"
check "unreadable login -> no new candidate" eq "$(subjects)" "2"
check "unreadable login -> no PATROL line" nhas '^PATROL #'
cycle 30
check "unreadable login -> not repeated until the heartbeat" nhas '^ASSIGNEE'
rm "$MOCK/user-fail"
cycle 30
check "login readable again -> recovered" has '^ASSIGNEE login-recovered$'
check "login readable again -> candidates return" eq "$(subjects)" "2 7"

# --- 4. PR の行は、元の Issue の担当者が自分のものだけ。元の Issue が無い PR は PR 自身の担当者で決める ---
issues 11:ready-for-agent:me 12:ready-for-agent:other 13:ready-for-agent:
prs 101:agent/11-a:draft:other 102:agent/12-a:draft:me 103:agent/13-a:draft:me 104:agent/investigate-x:draft:me 105:agent/investigate-y:draft:
cycle 30
prs 101:agent/11-a:ready:other 102:agent/12-a:ready:me 103:agent/13-a:ready:me 104:agent/investigate-x:ready:me 105:agent/investigate-y:ready:
touch "$MOCK/user-fail"; cycle 30
check "unreadable login -> PR changes are held" nhas '^PR #'
rm "$MOCK/user-fail"; cycle 30
check "PR lines follow the source issue's assignee, or the PR's own" \
  eq "$(grep -o '^PR #[0-9]*' "$OUT" | sort | tr '\n' ' ')" "PR #101 PR #104 "

# --- 5. ほかの人が担当の needs-decision は格上げしない ---
issues 21:needs-decision:me 22:needs-decision:other 23:needs-decision:
prs; : > "$MOCK/calls"
touch "$MOCK/user-fail"; cycle 30
check "unreadable login -> only the unassigned needs-decision is overdue" \
  eq "$(grep -o '^DECISION overdue #[0-9]*' "$OUT" | tr '\n' ' ')" "DECISION overdue #23 "
rm "$MOCK/user-fail"; cycle 30
check "login readable again -> mine is overdue, others are not" \
  eq "$(grep -o '^DECISION overdue #[0-9]*' "$OUT" | tr '\n' ' ')" "DECISION overdue #21 "
check "needs-decision of others is not even read" eq "$(grep -c 'issues/22' "$MOCK/calls")" "0"

# --- 6. 枠は、担当者がほかの人だけの Issue を数えない ---
python3 -I - > "$MOCK/issues.json" <<'EOF'
import json
print(json.dumps([{"number": n, "state": "OPEN", "labels": [{"name": "agent:working"}], "assignees": [{"login": w} for w in who]}
                  for n, who in ((31, ["me"]), (32, ["other"]), (33, []))]))
EOF
cycle 30
check "slots do not count issues of others" eq "$(used)" "ok 2"

if ((${#failures[@]})); then printf '\n%d failed\n' "${#failures[@]}"; exit 1; fi
printf '\nall passed\n'
