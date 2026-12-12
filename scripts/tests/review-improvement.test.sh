#!/usr/bin/env bash
# scripts/review-improvement のテスト（Issue #987）。固定の週次抽出・分類 JSON と偽の
# scripts/agent-gh で、閾値超過の候補起票、既存候補への追記、効果測定コメント、
# 再実行時の冪等性を確かめる。
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()
TOOL="$REPO/scripts/review-improvement"
FIXTURE="$ROOT/fixture"
export FIXTURE
DIGEST="$ROOT/digest"
mkdir -p "$FIXTURE" "$DIGEST"
python3 - "$FIXTURE" "$DIGEST" <<'PY'
import hashlib, json, pathlib, sys
from datetime import date, timedelta
fixture, digest = map(pathlib.Path, sys.argv[1:])
def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
def key_hash(label, pattern): return hashlib.sha256(f"{label}\n{pattern}".encode()).hexdigest()
start0 = date(2026, 10, 9)
weeks = [(i, start0 + timedelta(days=7 * i), start0 + timedelta(days=7 * i + 6)) for i in range(9)]
def finding(fid, text):
    n = fid[-1]
    return {"id": fid, "kind": "must-fix", "location": f"scripts/{fid}.sh:1", "text": text, "review_url": f"https://github.com/hatai/Pelway/pull/10{n}#review-{fid}", "resolution": {"withdrawn": False, "rebuttal_accepted": False, "evidence": []}}
def review(fid, day, text, at=None):
    return {"id": int(fid[1:]) + 1000, "url": f"https://github.com/hatai/Pelway/pull/10{fid[-1]}#pullrequestreview-{fid}", "state": "CHANGES_REQUESTED", "verdict": "request-changes", "submitted_at": at or day.isoformat() + "T10:00:00Z", "head_sha": "a" * 40, "in_period": True, "reviewer": {"agent": "codex", "model": "gpt-6.2-sol", "effort": "low"}, "run_id": "1", "round": 1, "round_assignment": "summary-interval", "findings": [finding(fid, text)]}
# 直近4週（W4〜W7）で3件: 新規起票・既存候補への追記・閾値未満の対照。
candidate_rows = {"f101": ("テスト不足", "missing-acceptance-test", "受け入れ条件の確認が無い"), "f102": ("テスト不足", "missing-acceptance-test", "red の確認が無い"), "f103": ("テスト不足", "missing-acceptance-test", "失敗の筋が試されていない")}
update_rows = {"f201": ("設計", "scanned-responsibilities", "責務の走査が散らばっている"), "f202": ("設計", "scanned-responsibilities", "境界の判定が複数箇所にある"), "f203": ("設計", "scanned-responsibilities", "同じ変換が三箇所にある")}
below_rows = {"f301": ("形式・様式", "missing-reviewer-line", "Reviewer 行が無い"), "f302": ("形式・様式", "missing-reviewer-line", "run 番号が無い")}
# 効果測定: マージ時刻を境に前後それぞれ 28×24 時間で数え、両側の外端を境界データで確かめる。
measure_rows = {"f401": ("テスト不足", "missing-negative-test", "異常系の入力が無い"), "f402": ("テスト不足", "missing-negative-test", "失敗する例が無い"), "f403": ("テスト不足", "missing-negative-test", "境界値の試験が無い"), "f404": ("テスト不足", "missing-negative-test", "異常系だけ残った"), "f405": ("テスト不足", "missing-negative-test", "前4週の外側"), "f406": ("テスト不足", "missing-negative-test", "後4週の外端の内側"), "f407": ("テスト不足", "missing-negative-test", "後4週の外端")}
placements = {"f101": 4, "f102": 5, "f103": 7, "f201": 4, "f202": 6, "f203": 7, "f301": 5, "f302": 6, "f401": 0, "f402": 1, "f403": 2, "f404": 5, "f405": 0, "f406": 8, "f407": 8}
timestamps = {"f405": "2026-10-09T09:59:59Z", "f406": "2026-12-04T09:59:59Z", "f407": "2026-12-04T10:00:00Z"}
all_rows = {}
for rows in (candidate_rows, update_rows, below_rows, measure_rows): all_rows.update(rows)
for index, start, end in weeks:
    day = start + timedelta(days=1)
    reviews, classifications = [], []
    for fid, week_index in sorted(placements.items()):
        if week_index != index: continue
        label, pattern, text = all_rows[fid]
        reviews.append(review(fid, day, text, timestamps.get(fid)))
        classifications.append({"finding_id": fid, "class": label, "root_cause_pattern": pattern})
    qa_verdicts = []
    if index in {0, 2, 5}: qa_verdicts.append({"verdict": "fail", "sha": f"{index + 1:040x}", "run": f"run-{index}", "url": f"https://github.com/hatai/Pelway/pull/20#issuecomment-qa-{index}", "commented_at": day.isoformat() + "T12:00:00Z", "in_period": True, "id": 700 + index})
    if index == 4:
        qa_verdicts.append({"verdict": "fail", "sha": "f" * 40, "run": "merge-pre", "url": "https://github.com/hatai/Pelway/pull/20#issuecomment-qa-pre", "commented_at": "2026-11-06T09:00:00Z", "in_period": True, "id": 791})
        qa_verdicts.append({"verdict": "fail", "sha": "e" * 40, "run": "merge-post", "url": "https://github.com/hatai/Pelway/pull/20#issuecomment-qa-post", "commented_at": "2026-11-06T11:00:00Z", "in_period": True, "id": 792})
    if index == 6: qa_verdicts.append({"verdict": "fail", "sha": f"{6:040x}", "run": "run-5", "url": "https://github.com/hatai/Pelway/pull/20#issuecomment-qa-5", "commented_at": (start - timedelta(days=6)).isoformat() + "T12:00:00Z", "in_period": False})
    investigations, escapees, non_findings = [], [], []
    if index == 0: reviews.append(review("f408", day, "指摘ではない候補")); non_findings.append({"finding_id": "f408", "reason": "not-a-finding", "basis": "レビュー本文の候補は指摘ではない"})
    if index == 1:
        body = "原因は PR #49"
        investigations.append({"number": 50, "url": "https://github.com/hatai/Pelway/pull/50", "title": "調査報告: すり抜け", "merged_at": day.isoformat() + "T13:00:00Z", "report_path": "docs/worklogs/bugs/escape/report.md", "linked_issue": 60, "merge_commit_sha": "b" * 40, "report_body": body, "report_paths": ["docs/worklogs/bugs/escape/report.md"], "report_bodies": {"docs/worklogs/bugs/escape/report.md": body}, "body": body})
        escapees.append({"report_pr": 50, "report_path": "docs/worklogs/bugs/escape/report.md", "cause_pr": 49, "basis": "報告本文が PR #49 を原因としている"})
    if index == 5:
        body = "原因は PR #49 の別報告"
        investigations.append({"number": 51, "url": "https://github.com/hatai/Pelway/pull/51", "title": "調査報告: 同じ原因の後の報告", "merged_at": day.isoformat() + "T13:00:00Z", "report_path": "docs/worklogs/bugs/escape-later/report.md", "linked_issue": 61, "merge_commit_sha": "c" * 40, "report_body": body, "report_paths": ["docs/worklogs/bugs/escape-later/report.md"], "report_bodies": {"docs/worklogs/bugs/escape-later/report.md": body}, "body": body})
        escapees.append({"report_pr": 51, "report_path": "docs/worklogs/bugs/escape-later/report.md", "cause_pr": 49, "basis": "後の報告も PR #49 を原因としている"})
    extract = {"schema_version": (3 if index == 1 else 2), "repo": "hatai/Pelway", "range": {"start": start.isoformat(), "end": end.isoformat(), "timezone": "UTC"}, "prs": [{"number": 20, "url": "https://github.com/hatai/Pelway/pull/20", "round_count": 1, "in_period_round_count": 1, "reviewers": [], "rounds": [{"round": 1, "reviews": reviews}], "qa": {"verdict": "none", "in_period": False}, "qa_verdicts": qa_verdicts}], "bug_investigations": investigations}
    if index == 1: extract["outcomes"] = {"rules_version": 2, "counting": "llm-judged-remediation-events-in-period", "candidate_extraction": "broad-signals-not-counted", "fix_forward_window_days": 3, "merged_pr_count": 10, "candidates": [{"id": "outcome-candidate-revert-pr-151", "candidate_type": "revert", "pr": 151, "url": "https://github.com/hatai/Pelway/pull/151", "title": "出力を元に戻す", "body": "#150 より前の版に戻す", "merged_at": day.isoformat() + "T15:00:00Z", "merge_commit_sha": "d" * 40, "labels": [], "head_ref": "", "candidate_cause_prs": [150], "attribution_hint": "explicit-reference", "signals": [], "shared_files": []}], "replay_case_candidates": [{"id": "outcome-revert-pr-150", "type": "revert", "cause_pr": 150, "event_pr": 151, "candidate_id": "outcome-candidate-revert-pr-151"}]}
    write(digest / f"{start.isoformat()}-{end.isoformat()}" / "extract.json", extract)
    write(digest / f"{start.isoformat()}-{end.isoformat()}" / "classification.json", {"schema_version": (3 if index == 1 else 2), **({"outcome_rubric_version": 1} if index == 1 else {}), "classifications": classifications, "non_findings": non_findings, "escapees": escapees, "non_escapees": [], **({"outcome_judgments": [{"candidate_id": "outcome-candidate-revert-pr-151", "judgment": "revert", "cause_prs": [150], "basis": "本文が PR #150 への rollback を示す"}]} if index == 1 else {})})
existing_key = key_hash("設計", "scanned-responsibilities")
existing_body = f"<!-- review-improvement-candidate key={existing_key} -->\n<!-- improvement-target class=設計 pattern=scanned-responsibilities skill=implement-issue -->\n<!-- review-improvement-evidence finding=f201 -->\n### 目的\n\n既存の候補。引用文中の <!-- review-improvement-evidence finding=f202 --> は記録済みの印ではない。\n"
write(fixture / "open-issues.json", [{"number": 150, "state": "open", "title": "スキル改訂候補: implement-issue で scanned-responsibilities を減らす", "body": existing_body, "html_url": "https://github.com/hatai/Pelway/issues/150", "user": {"login": "pelway-dev[bot]", "type": "Bot"}, "labels": []}])
write(fixture / "issue-comments-150.json", [])
issue200 = {"number": 200, "state": "closed", "title": "スキル改訂: review-pr に異常系の見落としを減らす", "body": "<!-- improvement-target class=テスト不足 pattern=missing-negative-test skill=review-pr -->\n### 目的\n\nreview-pr を改訂する。", "html_url": "https://github.com/hatai/Pelway/issues/200", "user": {"login": "hatai", "type": "User"}}
issue201 = {"number": 201, "state": "closed", "title": "引用だけの改訂 Issue", "body": "<!-- improvement-target class=テスト不足 pattern=missing-negative-test skill=review-pr -->\n### 目的\n\n本文に Closes #201 と書いた PR があるだけで、実際のクローズ関係はない。", "html_url": "https://github.com/hatai/Pelway/issues/201", "user": {"login": "hatai", "type": "User"}}
write(fixture / "closed-issues.json", [issue200, issue201])
write(fixture / "issue-200.json", issue200)
write(fixture / "issue-201.json", issue201)
write(fixture / "issue-comments-200.json", [{"id": 1, "body": "引用: <!-- improvement-measurement pr=250 class=テスト不足 pattern=missing-negative-test --> は引用であって測定済みの印ではない", "user": {"login": "pelway-dev[bot]", "type": "Bot"}, "created_at": "2026-12-01T00:00:00Z", "updated_at": "2026-12-01T00:00:00Z"}])
write(fixture / "issue-comments-201.json", [])
write(fixture / "issue-comments-1023.json", [])
write(fixture / "closing-200.json", [{"number": 250, "url": "https://github.com/hatai/Pelway/pull/250", "merged": True, "mergedAt": "2026-11-06T10:00:00Z"}])
write(fixture / "closing-201.json", [])
write(fixture / "milestones.json", [{"number": 8, "title": "D0 開発の土台・見張り", "state": "open"}])
PY
cat > "$FIXTURE/agent-gh" <<'PYGH'
#!/usr/bin/env python3
import json, os, pathlib, re, sys
from urllib.parse import parse_qs, urlparse
fixture = pathlib.Path(os.environ["FIXTURE"])
def load(name, default):
    path = fixture / name
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else default
def write(name, value): (fixture / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
def created(): return load("created-issues.json", [])
def comments(): return load("created-comments.json", [])
def issue_for(number):
    for item in created() + load("open-issues.json", []):
        if item.get("number") == number: return item
    path = fixture / f"issue-{number}.json"
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else None
args = sys.argv[1:]
if args[:2] != ["dev", "api"]:
    sys.stderr.write("unexpected command\n")
    raise SystemExit(9)
endpoint, method, input_path = args[2], "GET", None
rest = args[3:]
for index, value in enumerate(rest):
    if value == "-X" and index + 1 < len(rest): method = rest[index + 1]
    if value == "--input" and index + 1 < len(rest): input_path = pathlib.Path(rest[index + 1])
parsed = urlparse(endpoint)
path, query = parsed.path, parse_qs(parsed.query)
page = int(query.get("page", ["1"])[0])
def paged(items): return items if page == 1 else []
if method == "GET" and path == "repos/hatai/Pelway/milestones": print(json.dumps(load("milestones.json", []), ensure_ascii=False))
elif method == "GET" and path == "repos/hatai/Pelway/issues":
    rows = load("open-issues.json", []) + load("closed-issues.json", []) + created()
    if query.get("state") == ["open"]: rows = [row for row in rows if row.get("state") != "closed"]
    print(json.dumps(paged(rows), ensure_ascii=False))
elif method == "POST" and path == "repos/hatai/Pelway/issues":
    payload = json.loads(input_path.read_text(encoding="utf-8"))
    items = created()
    number = 300 + len(items)
    item = {"number": number, "state": "open", "title": payload["title"], "body": payload["body"], "milestone": {"number": payload.get("milestone")}, "html_url": f"https://github.com/hatai/Pelway/issues/{number}", "user": {"login": "pelway-dev[bot]", "type": "Bot"}, "labels": payload.get("labels", []), "payload": payload}
    items.append(item)
    write("created-issues.json", items)
    print(json.dumps(item, ensure_ascii=False))
elif method == "GET" and path.startswith("repos/hatai/Pelway/issues/") and path.endswith("/comments"):
    number = int(path.split("/")[-2])
    rows = load(f"issue-comments-{number}.json", []) + [row for row in comments() if row.get("issue") == number]
    print(json.dumps(paged(rows), ensure_ascii=False))
elif method == "POST" and path.startswith("repos/hatai/Pelway/issues/") and path.endswith("/comments"):
    number = int(path.split("/")[-2])
    payload = json.loads(input_path.read_text(encoding="utf-8"))
    rows = comments()
    item = {"id": 9000 + len(rows), "issue": number, "body": payload["body"], "html_url": f"https://github.com/hatai/Pelway/issues/{number}#issuecomment-{9000 + len(rows)}", "user": {"login": "pelway-dev[bot]", "type": "Bot"}, "created_at": "2026-12-04T00:00:00Z", "updated_at": "2026-12-04T00:00:00Z"}
    rows.append(item)
    write("created-comments.json", rows)
    print(json.dumps(item, ensure_ascii=False))
elif method == "GET" and path.startswith("repos/hatai/Pelway/issues/"):
    number = int(path.rsplit("/", 1)[1])
    item = issue_for(number)
    if item is None:
        sys.stderr.write(f"unknown issue {number}\n")
        raise SystemExit(9)
    print(json.dumps(item, ensure_ascii=False))
elif method == "POST" and path == "graphql":
    payload = json.loads(input_path.read_text(encoding="utf-8"))
    repository = {}
    for number in sorted({int(value) for value in re.findall(r"issue\((?:number: )?(\d+)\)|issue(\d+): issue", payload.get("query", "")) for value in value if value}): repository[f"i{number}"] = {"closedByPullRequestsReferences": {"nodes": load(f"closing-{number}.json", [])}}
    print(json.dumps({"data": {"repository": repository}}, ensure_ascii=False))
else:
    sys.stderr.write(f"unexpected endpoint: {method} {endpoint}\n")
    raise SystemExit(9)
PYGH
chmod +x "$FIXTURE/agent-gh"
LARGE="$ROOT/large-digest"
mkdir -p "$LARGE"
python3 - "$LARGE" <<'PYGEN'
import json, pathlib, sys
from datetime import date, timedelta
root = pathlib.Path(sys.argv[1])
def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
start0 = date(2027, 1, 1)
for week_index in range(4):
    start = start0 + timedelta(days=7 * week_index)
    end = start + timedelta(days=6)
    reviews, classifications = [], []
    for item in range(120):
        number = week_index * 120 + item
        fid = f"lf{number:04d}"
        text = (f"大規模週の指摘 {number}。" + "長い引用文。" * 40)[:600]
        reviews.append({
            "id": 20000 + number,
            "url": f"https://github.com/hatai/Pelway/pull/30#pullrequestreview-{fid}",
            "state": "CHANGES_REQUESTED",
            "verdict": "request-changes",
            "submitted_at": (start + timedelta(days=1)).isoformat() + "T10:00:00Z",
            "head_sha": "d" * 40,
            "in_period": True,
            "reviewer": {"agent": "codex", "model": "gpt-6.2-sol", "effort": "low"},
            "run_id": "1",
            "round": 1,
            "round_assignment": "summary-interval",
            "findings": [{"id": fid, "kind": "must-fix", "location": f"scripts/large-{number}.sh:1", "text": text, "review_url": f"https://github.com/hatai/Pelway/pull/30#review-{fid}", "resolution": {"withdrawn": False, "rebuttal_accepted": False, "evidence": []}}],
        })
        classifications.append({"finding_id": fid, "class": "テスト不足", "root_cause_pattern": "large-scale-pattern"})
    write(root / f"{start.isoformat()}-{end.isoformat()}" / "extract.json", {"schema_version": 2, "repo": "hatai/Pelway", "range": {"start": start.isoformat(), "end": end.isoformat(), "timezone": "UTC"}, "prs": [{"number": 30, "url": "https://github.com/hatai/Pelway/pull/30", "round_count": 1, "in_period_round_count": 1, "reviewers": [], "rounds": [{"round": 1, "reviews": reviews}], "qa": {"verdict": "none", "in_period": False}, "qa_verdicts": []}], "bug_investigations": []})
    write(root / f"{start.isoformat()}-{end.isoformat()}" / "classification.json", {"schema_version": 2, "classifications": classifications, "non_findings": [], "escapees": [], "non_escapees": []})
PYGEN
run_tool() {
  (cd "$REPO" && python3 -I "$TOOL" "$@" --agent-gh "$FIXTURE/agent-gh") >"$ROOT/out.json" 2>"$ROOT/stderr"
  return $?
}
check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
# 0. 移行期の互換: outcome 候補を持つ extraction schema 3 でも、digest 側の分類契約がまだ schema 2 の週は archive を止めない。
COMPAT="$ROOT/compat-digest"; mkdir -p "$COMPAT/2028-01-01-2028-01-07"
python3 - "$COMPAT/2028-01-01-2028-01-07" <<'PYCOMPAT'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
def write(name, value): (root / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
finding = {"id": "compat-f1", "kind": "must-fix", "location": "scripts/compat.sh:1", "text": "移行期の指摘", "review_url": "https://github.com/hatai/Pelway/pull/40#review-compat-f1", "resolution": {"withdrawn": False, "rebuttal_accepted": False, "evidence": []}}; review = {"id": 4001, "url": "https://github.com/hatai/Pelway/pull/40#pullrequestreview-compat-f1", "state": "CHANGES_REQUESTED", "verdict": "request-changes", "submitted_at": "2028-01-02T10:00:00Z", "head_sha": "c" * 40, "in_period": True, "reviewer": {"agent": "codex", "model": "gpt-6.2-sol", "effort": "low"}, "run_id": "1", "round": 1, "round_assignment": "summary-interval", "findings": [finding]}
write("extract.json", {"schema_version": 3, "repo": "hatai/Pelway", "range": {"start": "2028-01-01", "end": "2028-01-07", "timezone": "UTC"}, "prs": [{"number": 40, "url": "https://github.com/hatai/Pelway/pull/40", "round_count": 1, "in_period_round_count": 1, "reviewers": [], "rounds": [{"round": 1, "reviews": [review]}], "qa": {"verdict": "none", "in_period": False}, "qa_verdicts": []}], "bug_investigations": [], "outcomes": {"rules_version": 2, "counting": "llm-judged-remediation-events-in-period", "candidate_extraction": "broad-signals-not-counted", "fix_forward_window_days": 3, "merged_pr_count": 1, "candidates": [{"id": "outcome-candidate-revert-pr-41", "candidate_type": "revert", "pr": 41}], "replay_case_candidates": []}}); write("classification.json", {"schema_version": 2, "classifications": [{"finding_id": "compat-f1", "class": "テスト不足", "root_cause_pattern": "compat-pattern"}], "non_findings": [], "escapees": [], "non_escapees": []})
PYCOMPAT
run_tool archive --digest-dir "$COMPAT" --apply --state-issue 1999; rc=$?
check "schema 3 extraction with schema 2 classification archives during transition" test "$rc" -eq 0
check "transitional archive stores outcome candidates without requiring judgments" bash -c 'jq -r ".[] | select(.issue == 1999) | .body" "$1" | tail -n +2 | jq -e ".extract.schema_version == 3 and .extract.outcomes.candidates[0].id == \"outcome-candidate-revert-pr-41\" and .classification.schema_version == 2 and (.classification | has(\"outcome_judgments\") | not)" >/dev/null' _ "$FIXTURE/created-comments.json"
# 1. 週次機械記録の保存: ダイジェスト投稿に先立つ archive が履歴と分類 cache を作る。
(umask 077; run_tool archive --digest-dir "$DIGEST" --apply)
rc=$?
check "archive exits 0" test "$rc" -eq 0
check "archive stores all weekly records" bash -c 'test "$(jq "[.[] | select(.issue == 1023)] | length" "$FIXTURE/created-comments.json")" -eq 9'
check "archive materializes prior classifications for a new worktree" test -f "$DIGEST/../review-digest-archive/2026-11-27-2026-12-03/classification.json"
check "archive preserves outcome candidates and replay case identifiers" bash -c 'grep -q "outcome-candidate-revert-pr-151" "$1" && grep -q "outcome-revert-pr-150" "$1" && grep -q "remediation-events-in-period" "$1"' _ "$FIXTURE/created-comments.json"
check "archive preserves outcome judgments and rubric version" jq -e '.[] | select(.issue == 1023) | .body | select(contains("outcome_judgments") and contains("outcome_rubric_version") and contains("本文が PR #150 への rollback を示す") and contains("\"schema_version\":3"))' "$FIXTURE/created-comments.json" >/dev/null
# 2. 候補スキャン: 既存候補には追記し、別パターンは新規起票する。閾値未満は起票しない。
run_tool candidates --digest-dir "$DIGEST" --through 2026-12-03 --apply
rc=$?
check "candidates exits 0" test "$rc" -eq 0
check "creates new candidate issues for qualifying windows" bash -c 'test "$(jq length "$FIXTURE/created-issues.json")" -eq 2'
check "does not create a candidate below the threshold" bash -c '! grep -q missing-reviewer-line "$FIXTURE/created-issues.json"'
check "created issue has evidence links quotes target skill and no ready label" bash -c '
  body=$(jq -r ".[0].body" "$FIXTURE/created-issues.json") &&
  grep -q "受け入れ条件の確認が無い" <<<"$body" &&
  grep -q "https://github.com/hatai/Pelway/pull/101#review-f101" <<<"$body" &&
  grep -q "対象とみられるスキル: \`implement-issue\`" <<<"$body" &&
  grep -q "<!-- improvement-target class=テスト不足 pattern=missing-acceptance-test skill=implement-issue -->" <<<"$body" &&
  test "$(jq -r ".[0].payload | has(\"labels\")" "$FIXTURE/created-issues.json")" = false &&
  test "$(jq -r ".[0].payload.milestone" "$FIXTURE/created-issues.json")" -eq 8
'
check "existing candidate receives one evidence comment" bash -c 'test "$(jq "[.[] | select(.issue == 150)] | length" "$FIXTURE/created-comments.json")" -eq 1'
check "evidence comment contains only unrecorded findings" bash -c '
  body=$(jq -r ".[] | select(.issue == 150) | .body" "$FIXTURE/created-comments.json") &&
  grep -q "f202" <<<"$body" && grep -q "f203" <<<"$body" && ! grep -q "review-improvement-evidence finding=f201" <<<"$body"
'
# 3. 同じ入力の再実行では、作成も追記も増えない。同じ入力の archive 再実行は already-archived で成功する。
run_tool archive --digest-dir "$DIGEST" --apply
check "second archive with identical input exits 0" test "$?" -eq 0
check "archive cache keeps strict file permissions" bash -c 'test "$(stat -c %a "$1")" = 600' _ "$DIGEST/../review-digest-archive/2026-11-27-2026-12-03/classification.json"
run_tool candidates --digest-dir "$DIGEST" --through 2026-12-03 --apply
check "second candidates scan exits 0" test "$?" -eq 0
check "second candidates scan is a no-op" bash -c 'test "$(jq length "$FIXTURE/created-issues.json")" -eq 2 && test "$(jq "[.[] | select(.issue == 150)] | length" "$FIXTURE/created-comments.json")" -eq 1'
# 4. 週次機械記録は Issue #1023 に残り、今週分だけの別作業ツリーでも過去4週を再構成できる。
jq '[.[] | select(.issue == 1023)]' "$FIXTURE/created-comments.json" >"$FIXTURE/issue-comments-1023.json"
jq '[.[] | select(.issue != 1023)]' "$FIXTURE/created-comments.json" >"$FIXTURE/created-comments.next" && mv "$FIXTURE/created-comments.next" "$FIXTURE/created-comments.json"
printf '[]\n' >"$FIXTURE/created-issues.json"
PARTIAL="$ROOT/fresh-input/digest"
mkdir -p "$PARTIAL"
cp -R "$DIGEST/2026-11-27-2026-12-03" "$PARTIAL/"
run_tool archive --digest-dir "$PARTIAL"
rc=$?
check "read-only archive sync exits 0 in a fresh worktree" test "$rc" -eq 0
check "read-only archive sync materializes classification history" test -f "$PARTIAL/../review-digest-archive/2026-11-27-2026-12-03/classification.json"
RESTORE="$ROOT/restore-input/digest"
mkdir -p "$RESTORE/2026-10-09-2026-10-15" "$RESTORE/2026-10-16-2026-10-22" "$RESTORE/2026-11-27-2026-12-03"
cp "$DIGEST/2026-10-09-2026-10-15/extract.json" "$RESTORE/2026-10-09-2026-10-15/"; cp "$DIGEST/2026-10-16-2026-10-22/extract.json" "$RESTORE/2026-10-16-2026-10-22/"; cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$RESTORE/2026-11-27-2026-12-03/"
jq '.outcomes = {"stale": true}' "$RESTORE/2026-10-09-2026-10-15/extract.json" >"$RESTORE/extract.next" && mv "$RESTORE/extract.next" "$RESTORE/2026-10-09-2026-10-15/extract.json" && chmod 600 "$RESTORE/2026-10-09-2026-10-15/extract.json"
jq '.outcomes.merged_pr_count = 999' "$RESTORE/2026-10-16-2026-10-22/extract.json" >"$RESTORE/extract.next" && mv "$RESTORE/extract.next" "$RESTORE/2026-10-16-2026-10-22/extract.json" && ln "$RESTORE/2026-10-16-2026-10-22/extract.json" "$ROOT/external-extract.json"
run_tool archive --digest-dir "$RESTORE"
rc=$?
check "archive-only week is restored in another worktree" bash -c 'test "$1" -eq 0 && jq -e ".actions[] | select(.action == \"restore\")" "$2" >/dev/null && cmp -s "$3/2026-10-16-2026-10-22/classification.json" "$4/2026-10-16-2026-10-22/classification.json"' _ "$rc" "$ROOT/out.json" "$RESTORE" "$RESTORE/../review-digest-archive"
check "archive-only restore uses archived outcomes over a divergent re-extract" bash -c 'test "$(jq -r .outcomes.merged_pr_count "$1/2026-10-16-2026-10-22/extract.json")" = 10 && jq -e ".outcomes.candidates[0].id == \"outcome-candidate-revert-pr-151\"" "$1/2026-10-16-2026-10-22/extract.json" >/dev/null' _ "$RESTORE"
check "archive-only restore keeps the re-extracted extraction shape" jq -e '.range.start == "2026-10-09" and .repo == "hatai/Pelway" and .prs[0].number == 20 and .prs[0].url == "https://github.com/hatai/Pelway/pull/20" and (.outcomes | not)' "$RESTORE/2026-10-09-2026-10-15/extract.json" >/dev/null
check "archive-only restore keeps strict extraction permissions" bash -c 'test "$(stat -c %a "$1")" = 600' _ "$RESTORE/2026-10-09-2026-10-15/extract.json"
check "archive-only restore replaces a hardlink without rewriting its other link" bash -c 'test "$(jq -r .outcomes.merged_pr_count "$1")" = 999 && test "$(jq -r .outcomes.merged_pr_count "$2/2026-10-16-2026-10-22/extract.json")" = 10' _ "$ROOT/external-extract.json" "$RESTORE"
printf '[]\n' >"$FIXTURE/issue-comments-1988.json"; SWITCH="$ROOT/switch-input/digest"; mkdir -p "$SWITCH/2026-10-16-2026-10-22" "$SWITCH/../review-digest-archive"; cp -R "$DIGEST/../review-digest-archive/2026-10-16-2026-10-22" "$SWITCH/../review-digest-archive/"; cp "$DIGEST/2026-10-16-2026-10-22/extract.json" "$SWITCH/2026-10-16-2026-10-22/"; jq '.outcomes.merged_pr_count = 999' "$SWITCH/2026-10-16-2026-10-22/extract.json" >"$SWITCH/extract.next" && mv "$SWITCH/extract.next" "$SWITCH/2026-10-16-2026-10-22/extract.json"; run_tool archive --digest-dir "$SWITCH" --state-issue 1988; rc=$?
check "cache from another state issue is not restored" bash -c 'test "$1" -eq 0 && ! test -e "$2/2026-10-16-2026-10-22/classification.json" && test "$(jq -r .outcomes.merged_pr_count "$2/2026-10-16-2026-10-22/extract.json")" = 999' _ "$rc" "$SWITCH"
python3 -I "$REPO/scripts/review-digest" --extraction "$RESTORE/2026-10-09-2026-10-15/extract.json" --classification "$RESTORE/2026-10-09-2026-10-15/classification.json" --classes "$REPO/docs/agents/review-finding-classes.md" >"$ROOT/restored-digest.md" 2>"$ROOT/restored-digest.err"
rc=$?
check "restored week with non-findings renders a digest" bash -c 'test "$1" -eq 0 && test "$(sed -n "1p" "$2")" = "### 週次ダイジェスト 2026-10-09〜2026-10-15（UTC）"' _ "$rc" "$ROOT/restored-digest.md"
# archived 後の rounds で撤回された指摘があっても、復元した週の分類と指摘 id が同じなら正規履歴を競合扱いしない。
jq '(.prs[0].rounds[0].reviews[] | select(.findings[0].id == "f103") | .findings[0].resolution.evidence) = [{"type": "withdrawn", "url": "https://github.com/hatai/Pelway/pull/103#discussion-withdrawn"}]' "$RESTORE/2026-11-27-2026-12-03/extract.json" >"$RESTORE/extract.next" && mv "$RESTORE/extract.next" "$RESTORE/2026-11-27-2026-12-03/extract.json"
run_tool archive --digest-dir "$RESTORE" --apply
rc=$?
check "post-period withdrawal does not conflict with the archived record" bash -c 'test "$1" -eq 0 && jq -r ".actions[].action" "$2" | grep -qx already-archived && ! jq -r ".actions[].action" "$2" | grep -qx archive-conflict' _ "$rc" "$ROOT/out.json"
OUTCOME_CONFLICT="$ROOT/outcome-conflict/digest"; mkdir -p "$OUTCOME_CONFLICT/2026-10-16-2026-10-22"
cp "$DIGEST/2026-10-16-2026-10-22/extract.json" "$DIGEST/2026-10-16-2026-10-22/classification.json" "$OUTCOME_CONFLICT/2026-10-16-2026-10-22/"; jq '.outcomes.merged_pr_count = 999' "$OUTCOME_CONFLICT/2026-10-16-2026-10-22/extract.json" >"$OUTCOME_CONFLICT/extract.next" && mv "$OUTCOME_CONFLICT/extract.next" "$OUTCOME_CONFLICT/2026-10-16-2026-10-22/extract.json"
run_tool archive --digest-dir "$OUTCOME_CONFLICT" --apply; rc=$?
check "divergent outcomes stop archive as a conflict" bash -c 'test "$1" -eq 1 && jq -e ".actions[] | select(.action == \"archive-conflict\" and (.reason | contains(\"outcomes\")))" "$2" >/dev/null' _ "$rc" "$ROOT/out.json"
SYMLINK_INPUT="$ROOT/symlink-input/digest"
mkdir -p "$SYMLINK_INPUT"
ln -s "$DIGEST/2026-11-27-2026-12-03" "$SYMLINK_INPUT/2026-11-27-2026-12-03"
run_tool archive --digest-dir "$SYMLINK_INPUT"
rc=$?
check "symlinked digest week is rejected" bash -c 'test "$1" -ne 0 && grep -q "must not be a symlink" "$2"' _ "$rc" "$ROOT/stderr"
FIFO_INPUT="$ROOT/fifo-input/digest"; mkdir -p "$FIFO_INPUT/2026-10-16-2026-10-22"; mkfifo "$FIFO_INPUT/2026-10-16-2026-10-22/extract.json"; (cd "$REPO" && timeout 5 python3 -I "$TOOL" archive --digest-dir "$FIFO_INPUT" --agent-gh "$FIXTURE/agent-gh") >"$ROOT/out.json" 2>"$ROOT/stderr"; rc=$?
check "non-regular extraction input is rejected without blocking" bash -c 'test "$1" -ne 0 && test "$1" -ne 124 && grep -q "must be a regular file" "$2"' _ "$rc" "$ROOT/stderr"
jq '.classifications |= map(if .finding_id == "f103" then .root_cause_pattern = "tampered-local-pattern" else . end)' "$PARTIAL/2026-11-27-2026-12-03/classification.json" >"$PARTIAL/classification.next" && mv "$PARTIAL/classification.next" "$PARTIAL/2026-11-27-2026-12-03/classification.json"
run_tool archive --digest-dir "$PARTIAL"
rc=$?
check "conflicting local input does not block read-only archive sync" test "$rc" -eq 0
run_tool archive --digest-dir "$PARTIAL" --apply
rc=$?
check "conflicting local input fails archive" bash -c 'test "$1" -ne 0 && jq -e ".actions[] | select(.action == \"archive-conflict\")" "$2" >/dev/null' _ "$rc" "$ROOT/out.json"
run_tool candidates --digest-dir "$PARTIAL" --through 2026-12-03 --apply
check "partial-worktree candidates scan exits 0" test "$?" -eq 0
check "archived weekly records reconstruct candidates in another worktree" bash -c 'test "$(jq length "$FIXTURE/created-issues.json")" -eq 2 && test "$(jq "[.[] | select(.issue == 1023)] | length" "$FIXTURE/created-comments.json")" -eq 0'
check "archived record wins over conflicting local input" bash -c 'grep -q missing-acceptance-test "$FIXTURE/created-issues.json" && ! grep -q tampered-local-pattern "$FIXTURE/created-issues.json"'
check "weekly records use the first-line machine marker" bash -c 'jq -r ".[0].body" "$FIXTURE/issue-comments-1023.json" | grep -Eq "^<!-- review-improvement-weekly-record version=1 start=2026-10-09 end=2026-10-15 part=1/1 sha256=[0-9a-f]{64} -->"'
# 5. クローズ済み候補に記録済みの証拠では重複起票しない。
jq 'map(.state = "closed")' "$FIXTURE/created-issues.json" >"$FIXTURE/created-issues.next" && mv "$FIXTURE/created-issues.next" "$FIXTURE/created-issues.json"
run_tool candidates --digest-dir "$PARTIAL" --through 2026-12-03 --apply
check "closed-candidate scan exits 0" test "$?" -eq 0
check "closed candidates do not duplicate recorded evidence" bash -c 'test "$(jq length "$FIXTURE/created-issues.json")" -eq 2'
# 6. 効果測定: 改訂 Issue に前後4週の対象頻度とガードレールを記録する。
run_tool measurements --digest-dir "$DIGEST" --today 2026-12-11 --apply
rc=$?
check "measurements exits 0" test "$rc" -eq 0
check "measurement comment is posted once" bash -c 'test "$(jq "[.[] | select(.issue == 200)] | length" "$FIXTURE/created-comments.json")" -eq 1'
check "unclosed target issue receives no measurement" bash -c 'test "$(jq "[.[] | select(.issue == 201)] | length" "$FIXTURE/created-comments.json")" -eq 0'
check "no unexpected measurement comments" bash -c 'test "$(jq "[.[] | select(.body | startswith(\"<!-- improvement-measurement \"))] | length" "$FIXTURE/created-comments.json")" -eq 1'
check "measurement comment contains before and after counts" bash -c '
  body=$(jq -r ".[] | select(.issue == 200) | .body" "$FIXTURE/created-comments.json") &&
  grep -Fq "| 対象パターンの指摘（件/4週） | 3 | 2 | -1 |" <<<"$body" &&
  grep -Fq "| QA 不合格（件/4週） | 3 | 2 | -1 |" <<<"$body" &&
  grep -Fq "| すり抜け（件/4週） | 1 | 1 | 0 |" <<<"$body" &&
  grep -q "結論は出さず" <<<"$body" &&
  grep -q "2026-10-09T10:00:00+00:00" <<<"$body" &&
  grep -q "2026-12-04T10:00:00+00:00" <<<"$body"
'
run_tool measurements --digest-dir "$DIGEST" --today 2026-12-11 --apply
check "second measurements scan exits 0" test "$?" -eq 0
check "second measurements scan is a no-op" bash -c 'test "$(jq "[.[] | select(.issue == 200)] | length" "$FIXTURE/created-comments.json")" -eq 1'
# 7. 文書は週次処理と入口Aから自動化の置き場・形式へたどれる。
check "weekly procedure scan references are present (presence check)" bash -c '
  grep -q "scripts/review-improvement archive" docs/agents/command-team-details.md &&
  grep -q "scripts/review-improvement candidates" docs/agents/command-team-details.md &&
  grep -q "scripts/review-improvement measurements" docs/agents/command-team-details.md &&
  grep -q "候補化と効果測定の記録" docs/agents/command-team-details.md
'
check "improve-skills target marker wording is present (presence check)" bash -c 'grep -q "improvement-target" .agents/skills/improve-skills/SKILL.md'
# 7. 数百件規模でも、週次機械記録・候補本文・証拠コメントは GitHub の本文上限内に分割される。
run_tool archive --digest-dir "$LARGE" --state-issue 2023 --apply
rc=$?
check "large-scale archive exits 0" test "$rc" -eq 0
check "large-scale weekly records are split into numbered parts" bash -c 'test "$(jq "[.[] | select(.issue == 2023)] | length" "$FIXTURE/created-comments.json")" -gt 4 && jq -e ".[] | select(.issue == 2023) | .body | select(contains(\"part=2/\"))" "$FIXTURE/created-comments.json" >/dev/null'
check "large-scale weekly record parts fit the GitHub body limit" bash -c 'test "$(jq "[.[] | select(.issue == 2023) | (.body | length)] | max" "$FIXTURE/created-comments.json")" -le 65536'
EMPTY_LARGE="$ROOT/empty-large/digest"
mkdir -p "$EMPTY_LARGE"
run_tool archive --digest-dir "$EMPTY_LARGE" --state-issue 2023
rc=$?
check "large-scale archived records materialize in a fresh worktree" bash -c 'test "$1" -eq 0 && test "$(jq ".classifications | length" "$2/../review-digest-archive/2027-01-01-2027-01-07/classification.json")" -eq 120' _ "$rc" "$EMPTY_LARGE"
python3 - <<'PY'
import json, pathlib, os
fixture = pathlib.Path(os.environ["FIXTURE"])
rows = json.loads((fixture / "created-comments.json").read_text(encoding="utf-8"))
part1 = [dict(row, issue=2024) for row in rows if row.get("issue") == 2023 and "start=2027-01-01 end=2027-01-07 part=1/" in row.get("body", "")]
if len(part1) != 1: raise SystemExit(1)
(fixture / "issue-comments-2024.json").write_text(json.dumps(part1, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
part1_2025 = [dict(row, issue=2025) for row in part1]
(fixture / "issue-comments-2025.json").write_text(json.dumps(part1_2025, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PY
PARTIAL_ONE="$ROOT/partial-one/digest"
mkdir -p "$PARTIAL_ONE"
cp -R "$LARGE/2027-01-01-2027-01-07" "$PARTIAL_ONE/"
EMPTY_PARTIAL="$ROOT/empty-partial/digest"
mkdir -p "$EMPTY_PARTIAL"
run_tool archive --digest-dir "$EMPTY_PARTIAL" --state-issue 2024
rc=$?
check "incomplete weekly record parts are not used as history" bash -c 'test "$1" -eq 0 && ! test -f "$2/../review-digest-archive/2027-01-01-2027-01-07/classification.json"' _ "$rc" "$EMPTY_PARTIAL"
DIVERGENT="$ROOT/divergent-partial/digest"
mkdir -p "$DIVERGENT"
cp -R "$LARGE/2027-01-01-2027-01-07" "$DIVERGENT/"
jq '(.prs[0].rounds[0].reviews[0].findings[0].resolution.evidence) = [{"type": "withdrawn", "url": "https://github.com/hatai/Pelway/pull/30#discussion-withdrawn"}]' "$DIVERGENT/2027-01-01-2027-01-07/extract.json" >"$DIVERGENT/extract.next" && mv "$DIVERGENT/extract.next" "$DIVERGENT/2027-01-01-2027-01-07/extract.json"
jq '.classifications[0].root_cause_pattern = "tampered-large-pattern"' "$DIVERGENT/2027-01-01-2027-01-07/classification.json" >"$DIVERGENT/classification.next" && mv "$DIVERGENT/classification.next" "$DIVERGENT/2027-01-01-2027-01-07/classification.json"
EMPTY_DIVERGENT="$ROOT/empty-divergent/digest"
mkdir -p "$EMPTY_DIVERGENT"
run_tool archive --digest-dir "$EMPTY_DIVERGENT" --state-issue 2025
rc=$?
check "incomplete legacy partial does not become history for divergent input" bash -c 'test "$1" -eq 0 && ! test -f "$2/../review-digest-archive/2027-01-01-2027-01-07/classification.json"' _ "$rc" "$EMPTY_DIVERGENT"
run_tool archive --digest-dir "$DIVERGENT" --state-issue 2025 --apply
rc=$?
check "divergent partial week archive exits 0" test "$rc" -eq 0
check "divergent partial week is completed as one hashed record" bash -c '
  FIXTURE="$1" python3 - <<'"'"'PY'"'"'
import json, os, pathlib, re, sys
fixture = pathlib.Path(os.environ["FIXTURE"])
rows = json.loads((fixture / "issue-comments-2025.json").read_text(encoding="utf-8"))
rows += [row for row in json.loads((fixture / "created-comments.json").read_text(encoding="utf-8")) if row.get("issue") == 2025]
groups = {}
for row in rows:
    match = re.search(r"start=2027-01-01 end=2027-01-07 part=(\d+)/(\d+) sha256=([0-9a-f]{64})", row.get("body", ""))
    if not match: continue
    part, total, digest = int(match.group(1)), int(match.group(2)), match.group(3)
    group = groups.setdefault(digest, {"total": total, "parts": set()})
    group["parts"].add(part)
complete = [group for group in groups.values() if len(group["parts"]) == group["total"]]
if len(complete) != 1 or len(groups) < 2:
    sys.exit(1)
PY
' _ "$FIXTURE"
check "divergent completed record is the restored history" bash -c 'test -f "$1/../review-digest-archive/2027-01-01-2027-01-07/classification.json" && jq -e ".classifications[0].root_cause_pattern == \"tampered-large-pattern\"" "$1/../review-digest-archive/2027-01-01-2027-01-07/classification.json" >/dev/null' _ "$DIVERGENT"
run_tool archive --digest-dir "$PARTIAL_ONE" --state-issue 2024 --apply
rc=$?
check "missing weekly record parts are completed without duplicating part 1" bash -c '
  test "$1" -eq 0 && FIXTURE="$2" python3 - <<'"'"'PY'"'"'
import json, os, pathlib, re, sys
fixture = pathlib.Path(os.environ["FIXTURE"])
rows = json.loads((fixture / "issue-comments-2024.json").read_text(encoding="utf-8"))
rows += [row for row in json.loads((fixture / "created-comments.json").read_text(encoding="utf-8")) if row.get("issue") == 2024]
parts = {}
total = None
for row in rows:
    match = re.search(r"start=2027-01-01 end=2027-01-07 part=(\d+)/(\d+)", row.get("body", ""))
    if not match: continue
    part, total = int(match.group(1)), int(match.group(2))
    parts[part] = parts.get(part, 0) + 1
if total is None or len(parts) != total or any(count != 1 for count in parts.values()):
    sys.exit(1)
PY
' _ "$rc" "$FIXTURE"
run_tool candidates --digest-dir "$EMPTY_LARGE" --state-issue 2023 --through 2027-01-28 --apply
rc=$?
check "large-scale candidates scan exits 0" test "$rc" -eq 0
check "large-scale candidate and evidence comments are bounded and complete" bash -c '
  FIXTURE="$1" python3 - <<'"'"'PYCHECK'"'"'
import json, os, pathlib, sys
fixture = pathlib.Path(os.environ["FIXTURE"])
issues = json.loads((fixture / "created-issues.json").read_text(encoding="utf-8"))
comments = json.loads((fixture / "created-comments.json").read_text(encoding="utf-8"))
matches = [issue for issue in issues if "large-scale-pattern" in issue.get("body", "")]
if len(matches) != 1:
    sys.exit(1)
issue = matches[0]
number = issue["number"]
bodies = [issue["body"]] + [row["body"] for row in comments if row.get("issue") == number]
if not bodies or max(len(body) for body in bodies) > 65536:
    sys.exit(1)
count = sum(body.count("<!-- review-improvement-evidence finding=lf") for body in bodies)
if count != 480:
    sys.exit(1)
PYCHECK
' _ "$FIXTURE"

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
