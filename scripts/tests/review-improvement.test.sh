#!/usr/bin/env bash
# scripts/review-improvement のテスト（Issue #987）。固定の週次抽出・分類 JSON と偽の
# gh で、閾値超過の候補起票、既存候補への追記、効果測定コメント、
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
    investigations, escapees = [], []
    if index == 1:
        body = "原因は PR #49"
        investigations.append({"number": 50, "url": "https://github.com/hatai/Pelway/pull/50", "title": "調査報告: すり抜け", "merged_at": day.isoformat() + "T13:00:00Z", "report_path": "docs/worklogs/bugs/escape/report.md", "linked_issue": 60, "merge_commit_sha": "b" * 40, "report_body": body, "report_paths": ["docs/worklogs/bugs/escape/report.md"], "report_bodies": {"docs/worklogs/bugs/escape/report.md": body}, "body": body})
        escapees.append({"report_pr": 50, "report_path": "docs/worklogs/bugs/escape/report.md", "cause_pr": 49, "basis": "報告本文が PR #49 を原因としている"})
    if index == 5:
        body = "原因は PR #49 の別報告"
        investigations.append({"number": 51, "url": "https://github.com/hatai/Pelway/pull/51", "title": "調査報告: 同じ原因の後の報告", "merged_at": day.isoformat() + "T13:00:00Z", "report_path": "docs/worklogs/bugs/escape-later/report.md", "linked_issue": 61, "merge_commit_sha": "c" * 40, "report_body": body, "report_paths": ["docs/worklogs/bugs/escape-later/report.md"], "report_bodies": {"docs/worklogs/bugs/escape-later/report.md": body}, "body": body})
        escapees.append({"report_pr": 51, "report_path": "docs/worklogs/bugs/escape-later/report.md", "cause_pr": 49, "basis": "後の報告も PR #49 を原因としている"})
    extract = {"schema_version": (3 if index == 1 else 2), "repo": "hatai/Pelway", "range": {"start": start.isoformat(), "end": end.isoformat(), "timezone": "UTC"}, "prs": [{"number": 20, "url": "https://github.com/hatai/Pelway/pull/20", "round_count": 1, "in_period_round_count": 1, "reviewers": [], "rounds": [{"round": 1, "reviews": reviews}], "qa": {"verdict": "none", "in_period": False}, "qa_verdicts": qa_verdicts}], "bug_investigations": investigations}
    if index == 1:
        extract["outcomes"] = {"rules_version": 2, "counting": "llm-judged-remediation-events-in-period", "candidate_extraction": "broad-signals-not-counted", "fix_forward_window_days": 3, "merged_pr_count": 10, "candidates": [{"id": "outcome-candidate-revert-pr-151", "candidate_type": "revert", "pr": 151, "url": "https://github.com/hatai/Pelway/pull/151", "title": "出力を元に戻す", "body": "#150 より前の版に戻す", "merged_at": day.isoformat() + "T15:00:00Z", "merge_commit_sha": "d" * 40, "labels": [], "head_ref": "", "candidate_cause_prs": [150], "attribution_hint": "explicit-reference", "signals": [], "shared_files": []}], "replay_case_candidates": [{"id": "outcome-revert-pr-150", "type": "revert", "cause_pr": 150, "event_pr": 151, "candidate_id": "outcome-candidate-revert-pr-151"}]}
    classification = {"schema_version": (3 if index == 1 else 2), "classifications": classifications, "non_findings": [], "escapees": escapees, "non_escapees": []}
    if index == 1:
        classification["outcome_rubric_version"] = 1
        classification["outcome_judgments"] = [{"candidate_id": "outcome-candidate-revert-pr-151", "judgment": "revert", "cause_prs": [150], "basis": "本文が PR #150 への rollback を示す"}]
    write(digest / f"{start.isoformat()}-{end.isoformat()}" / "extract.json", extract)
    write(digest / f"{start.isoformat()}-{end.isoformat()}" / "classification.json", classification)
existing_key = key_hash("設計", "scanned-responsibilities")
existing_body = f"<!-- review-improvement-candidate key={existing_key} -->\n<!-- improvement-target class=設計 pattern=scanned-responsibilities skill=implement-issue -->\n<!-- review-improvement-evidence finding=f201 -->\n### 目的\n\n既存の候補。引用文中の <!-- review-improvement-evidence finding=f202 --> は記録済みの印ではない。\n"
write(fixture / "open-issues.json", [{"number": 150, "state": "open", "title": "スキル改訂候補: implement-issue で scanned-responsibilities を減らす", "body": existing_body, "html_url": "https://github.com/hatai/Pelway/issues/150", "user": {"login": "pelway-dev[bot]", "type": "Bot"}, "labels": []}])
write(fixture / "issue-comments-150.json", [])
issue200 = {"number": 200, "state": "closed", "title": "スキル改訂: review-pr に異常系の見落としを減らす", "body": "<!-- improvement-target class=テスト不足 pattern=missing-negative-test skill=review-pr -->\n### 目的\n\nreview-pr を改訂する。", "html_url": "https://github.com/hatai/Pelway/issues/200", "user": {"login": "hatai", "type": "User"}}
issue201 = {"number": 201, "state": "closed", "title": "引用だけの改訂 Issue", "body": "<!-- improvement-target class=テスト不足 pattern=missing-negative-test skill=review-pr -->\n### 目的\n\n本文に Closes #201 と書いた PR があるだけで、実際のクローズ関係はない。", "html_url": "https://github.com/hatai/Pelway/issues/201", "user": {"login": "hatai", "type": "User"}}
write(fixture / "closed-issues.json", [issue200, issue201])
write(fixture / "issue-200.json", issue200)
write(fixture / "issue-201.json", issue201)
write(fixture / "issue-comments-200.json", [{"id": 1, "body": "引用: <!-- improvement-measurement pr=250 class=テスト不足 pattern=missing-negative-test --> は引用であって測定済みの印ではない", "user": {"login": "pelway-dev[bot]", "type": "Bot"}, "created_at": "2026-12-01T00:00:00Z", "updated_at": "2026-12-01T00:00:00Z"}, {"id": 2, "body": "<!-- improvement-measurement pr=250 class=テスト不足 pattern=missing-negative-test -->\n書き込み権限の無い人の印は測定済みに数えない", "user": {"login": "stranger", "type": "User"}, "author_association": "NONE", "created_at": "2026-12-01T00:00:00Z", "updated_at": "2026-12-01T00:00:00Z"}])
write(fixture / "issue-comments-201.json", [])
write(fixture / "issue-comments-1023.json", [])
write(fixture / "closing-200.json", [{"number": 250, "url": "https://github.com/hatai/Pelway/pull/250", "merged": True, "mergedAt": "2026-11-06T10:00:00Z"}])
write(fixture / "closing-201.json", [])
write(fixture / "milestones.json", [{"number": 8, "title": "D0 開発の土台・見張り", "state": "open"}])
PY
cat > "$FIXTURE/gh" <<'PYGH'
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
if args[:1] != ["api"]:
    sys.stderr.write("unexpected command\n")
    raise SystemExit(9)
endpoint, method, input_path = args[1], "GET", None
rest = args[2:]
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
    item = {"number": number, "state": "open", "title": payload["title"], "body": payload["body"], "milestone": {"number": payload.get("milestone")}, "html_url": f"https://github.com/hatai/Pelway/issues/{number}", "user": {"login": "member", "type": "User"}, "author_association": "COLLABORATOR", "labels": payload.get("labels", []), "payload": payload}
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
    item = {"id": 9000 + len(rows), "issue": number, "body": payload["body"], "html_url": f"https://github.com/hatai/Pelway/issues/{number}#issuecomment-{9000 + len(rows)}", "user": {"login": "member", "type": "User"}, "author_association": "COLLABORATOR", "created_at": "2026-12-04T00:00:00Z", "updated_at": "2026-12-04T00:00:00Z"}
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
chmod +x "$FIXTURE/gh"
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
  (cd "$REPO" && python3 -I "$TOOL" "$@" --gh "$FIXTURE/gh") >"$ROOT/out.json" 2>"$ROOT/stderr"
  return $?
}
check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
# 1. 週次機械記録の保存: ダイジェスト投稿に先立つ archive が履歴と分類 cache を作る。
run_tool archive --digest-dir "$DIGEST" --apply
rc=$?
check "archive exits 0" test "$rc" -eq 0
check "archive stores all weekly records" bash -c 'test "$(jq "[.[] | select(.issue == 1023)] | length" "$FIXTURE/created-comments.json")" -eq 9'
check "archive materializes prior classifications for a new worktree" test -f "$DIGEST/../review-digest-archive/2026-11-27-2026-12-03/classification.json"
check "archive preserves outcome candidates and replay case identifiers" bash -c 'grep -q "outcome-candidate-revert-pr-151" "$1" && grep -q "outcome-revert-pr-150" "$1" && grep -q "remediation-events-in-period" "$1"' _ "$FIXTURE/created-comments.json"
check "archive preserves outcome judgments and rubric version" jq -e 'any(.[]; .issue == 1023 and (.body | contains("outcome_judgments")) and (.body | contains("outcome_rubric_version")) and (.body | contains("本文が PR #150 への rollback を示す")) and (.body | contains("\"schema_version\":3")))' "$FIXTURE/created-comments.json" >/dev/null
check "archive cache preserves outcome extraction and classification" bash -c 'jq -e ".outcomes.candidates[0].id == \"outcome-candidate-revert-pr-151\" and .outcomes.replay_case_candidates[0].id == \"outcome-revert-pr-150\"" "$1/review-digest-archive/2026-10-16-2026-10-22/extract.json" >/dev/null && jq -e ".schema_version == 3 and .outcome_rubric_version == 1 and .outcome_judgments[0].judgment == \"revert\"" "$1/review-digest-archive/2026-10-16-2026-10-22/classification.json" >/dev/null' _ "$DIGEST/.."
python3 - "$FIXTURE/created-comments.json" "$DIGEST/2026-10-16-2026-10-22/extract.json" "$DIGEST/2026-10-16-2026-10-22/classification.json" <<'PYWEEKRECORD'
import json, pathlib, re, sys
comments_path, extract_path, classification_path = [pathlib.Path(x) for x in sys.argv[1:]]
parts = []
for row in json.loads(comments_path.read_text(encoding="utf-8")):
    if row.get("issue") != 1023: continue
    first, sep, payload = (row.get("body") or "").partition("\n")
    if not sep or "start=2026-10-16" not in first or "end=2026-10-22" not in first: continue
    marker = re.search(r"part=(\d+)/(\d+)", first)
    if marker is None: raise SystemExit("weekly record part marker is missing")
    parts.append((int(marker.group(1)), int(marker.group(2)), payload[:-1] if payload.endswith("\n") else payload))
if not parts: raise SystemExit("weekly record for 2026-10-16 is missing")
total = parts[0][1]
if sorted(part for part, _total, _payload in parts) != list(range(1, total + 1)): raise SystemExit("weekly record parts are incomplete")
payload = "".join(payload for _part, _total, payload in sorted(parts))
record = json.loads(payload)
extract = json.loads(extract_path.read_text(encoding="utf-8"))
classification = json.loads(classification_path.read_text(encoding="utf-8"))
def require(condition, message):
    if not condition: raise SystemExit(message)
require(record["extract"]["outcomes"] == extract["outcomes"], "archived outcomes differ from the extraction")
require(record["classification"]["outcome_rubric_version"] == classification["outcome_rubric_version"], "archived outcome rubric version differs")
require(record["classification"]["outcome_judgments"] == classification["outcome_judgments"], "archived outcome judgments differ")
require(record["classification"]["outcome_judgments"][0]["cause_prs"] == [150], "archived outcome cause PRs differ")
require(record["extract"]["outcomes"]["replay_case_candidates"][0]["id"] == "outcome-revert-pr-150", "archived replay case id differs")
PYWEEKRECORD
rc=$?
check "archive preserves exact outcome extraction judgments causes and replay cases" test "$rc" -eq 0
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
cp "$DIGEST/2026-10-09-2026-10-15/extract.json" "$RESTORE/2026-10-09-2026-10-15/"
cp "$DIGEST/2026-10-16-2026-10-22/extract.json" "$RESTORE/2026-10-16-2026-10-22/"
cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$RESTORE/2026-11-27-2026-12-03/"
jq '.schema_version = 3 | .outcomes = {"rules_version": 2, "counting": "llm-judged-remediation-events-in-period", "candidate_extraction": "broad-signals-not-counted", "fix_forward_window_days": 3, "merged_pr_count": 999, "candidates": [], "replay_case_candidates": []}' "$RESTORE/2026-10-09-2026-10-15/extract.json" >"$RESTORE/extract.next" && mv "$RESTORE/extract.next" "$RESTORE/2026-10-09-2026-10-15/extract.json"
jq '.outcomes.merged_pr_count = 999' "$RESTORE/2026-10-16-2026-10-22/extract.json" >"$RESTORE/extract.next" && mv "$RESTORE/extract.next" "$RESTORE/2026-10-16-2026-10-22/extract.json"
ln "$RESTORE/2026-10-16-2026-10-22/extract.json" "$ROOT/external-extract.json"
run_tool archive --digest-dir "$RESTORE"
rc=$?
check "archive-only week is restored in another worktree" bash -c 'test "$1" -eq 0 && jq -e ".actions[] | select(.action == \"restore\")" "$2" >/dev/null && cmp -s "$3/2026-11-27-2026-12-03/classification.json" "$4/2026-11-27-2026-12-03/classification.json"' _ "$rc" "$ROOT/out.json" "$RESTORE" "$RESTORE/../review-digest-archive"
check "archive-only restore uses archived outcomes over a divergent re-extract" bash -c 'test "$(jq -r .outcomes.merged_pr_count "$1/2026-10-16-2026-10-22/extract.json")" = 10 && jq -e ".outcomes.candidates[0].id == \"outcome-candidate-revert-pr-151\"" "$1/2026-10-16-2026-10-22/extract.json" >/dev/null' _ "$RESTORE"
check "archive-only restore keeps legacy weeks without outcomes" jq -e '.schema_version == 2 and .range.start == "2026-10-09" and .repo == "hatai/Pelway" and .prs[0].number == 20 and (.outcomes | not)' "$RESTORE/2026-10-09-2026-10-15/extract.json" >/dev/null
check "archive-only restore replaces a hardlink without rewriting its other link" bash -c 'test "$(jq -r .outcomes.merged_pr_count "$1")" = 999 && test "$(jq -r .outcomes.merged_pr_count "$2/2026-10-16-2026-10-22/extract.json")" = 10' _ "$ROOT/external-extract.json" "$RESTORE"
python3 -I "$REPO/scripts/review-digest" --extraction "$RESTORE/2026-10-16-2026-10-22/extract.json" --classification "$RESTORE/2026-10-16-2026-10-22/classification.json" --classes "$REPO/docs/agents/review-finding-classes.md" --prior-classification-dir "$RESTORE/../review-digest-archive" >"$ROOT/restored-digest.md" 2>"$ROOT/restored-digest.err"
rc=$?
check "restored schema 3 week renders a digest" bash -c 'test "$1" -eq 0 && test "$(sed -n "1p" "$2")" = "### 週次ダイジェスト 2026-10-16〜2026-10-22（UTC）" && grep -Fq "[revert PR #151](https://github.com/hatai/Pelway/pull/151)" "$2" && grep -Fq "PR #150、case \`outcome-revert-pr-150\`" "$2"' _ "$rc" "$ROOT/restored-digest.md"
OUTCOME_CONFLICT="$ROOT/outcome-conflict/digest"; mkdir -p "$OUTCOME_CONFLICT/2026-10-16-2026-10-22"
cp "$DIGEST/2026-10-16-2026-10-22/extract.json" "$DIGEST/2026-10-16-2026-10-22/classification.json" "$OUTCOME_CONFLICT/2026-10-16-2026-10-22/"
jq '.outcomes.merged_pr_count = 999' "$OUTCOME_CONFLICT/2026-10-16-2026-10-22/extract.json" >"$OUTCOME_CONFLICT/extract.next" && mv "$OUTCOME_CONFLICT/extract.next" "$OUTCOME_CONFLICT/2026-10-16-2026-10-22/extract.json"
run_tool archive --digest-dir "$OUTCOME_CONFLICT" --apply; rc=$?
check "divergent outcomes stop archive as a conflict" bash -c 'test "$1" -eq 1 && jq -e ".actions[] | select(.action == \"archive-conflict\" and (.reason | contains(\"outcomes\")))" "$2" >/dev/null' _ "$rc" "$ROOT/out.json"
JUDGMENT_CONFLICT="$ROOT/judgment-conflict/digest"; mkdir -p "$JUDGMENT_CONFLICT/2026-10-16-2026-10-22"
cp "$DIGEST/2026-10-16-2026-10-22/extract.json" "$DIGEST/2026-10-16-2026-10-22/classification.json" "$JUDGMENT_CONFLICT/2026-10-16-2026-10-22/"
jq '.outcome_judgments[0].judgment = "fix_forward"' "$JUDGMENT_CONFLICT/2026-10-16-2026-10-22/classification.json" >"$JUDGMENT_CONFLICT/classification.next" && mv "$JUDGMENT_CONFLICT/classification.next" "$JUDGMENT_CONFLICT/2026-10-16-2026-10-22/classification.json"
run_tool archive --digest-dir "$JUDGMENT_CONFLICT" --apply; rc=$?
check "divergent outcome judgments stop archive as a conflict" bash -c 'test "$1" -eq 1 && jq -e ".actions[] | select(.action == \"archive-conflict\" and (.reason | contains(\"outcome judgments\")))" "$2" >/dev/null' _ "$rc" "$ROOT/out.json"
LEGACY_COMPAT="$ROOT/legacy-compat/digest"
mkdir -p "$LEGACY_COMPAT/2026-10-09-2026-10-15"
cp "$DIGEST/2026-10-09-2026-10-15/extract.json" "$DIGEST/2026-10-09-2026-10-15/classification.json" "$LEGACY_COMPAT/2026-10-09-2026-10-15/"
python3 - "$LEGACY_COMPAT/2026-10-09-2026-10-15" <<'PYLEGACYCOMPAT'
import json, pathlib, sys
week = pathlib.Path(sys.argv[1])
extract_path = week / "extract.json"
classification_path = week / "classification.json"
extract = json.loads(extract_path.read_text(encoding="utf-8"))
classification = json.loads(classification_path.read_text(encoding="utf-8"))
extract["schema_version"] = 3
extract["outcomes"] = {"rules_version": 2, "counting": "llm-judged-remediation-events-in-period", "candidate_extraction": "broad-signals-not-counted", "fix_forward_window_days": 3, "merged_pr_count": 1, "candidates": [{"id": "outcome-candidate-fix-pr-20", "candidate_type": "fix_forward", "pr": 20, "candidate_cause_prs": [19]}], "replay_case_candidates": [{"id": "outcome-fix-pr-19", "type": "fix_forward", "cause_pr": 19, "event_pr": 20, "candidate_id": "outcome-candidate-fix-pr-20"}]}
classification["schema_version"] = 3
classification["outcome_rubric_version"] = 1
classification["outcome_judgments"] = [{"candidate_id": "outcome-candidate-fix-pr-20", "judgment": "fix_forward", "cause_prs": [19], "basis": "再抽出では PR #20 が PR #19 の修正に見える"}]
extract_path.write_text(json.dumps(extract, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
classification_path.write_text(json.dumps(classification, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PYLEGACYCOMPAT
run_tool archive --digest-dir "$LEGACY_COMPAT" --apply
rc=$?
check "schema 3 re-extract of a legacy archived week stays already archived" bash -c 'test "$1" -eq 0 && jq -e ".actions[] | select(.action == \"already-archived\" and .week == \"2026-10-09..2026-10-15\")" "$2" >/dev/null && ! jq -e ".actions[] | select(.action == \"archive-conflict\")" "$2" >/dev/null' _ "$rc" "$ROOT/out.json"
LEGACY_MIXED="$ROOT/legacy-mixed/digest"
mkdir -p "$LEGACY_MIXED/2026-10-09-2026-10-15"
cp "$DIGEST/2026-10-09-2026-10-15/extract.json" "$DIGEST/2026-10-09-2026-10-15/classification.json" "$LEGACY_MIXED/2026-10-09-2026-10-15/"
jq '.schema_version = 3 | .outcomes = {"rules_version": 2, "counting": "llm-judged-remediation-events-in-period", "candidate_extraction": "broad-signals-not-counted", "fix_forward_window_days": 3, "merged_pr_count": 1, "candidates": [{"id": "outcome-candidate-fix-pr-20", "candidate_type": "fix_forward", "pr": 20, "candidate_cause_prs": [19]}], "replay_case_candidates": [{"id": "outcome-fix-pr-19", "type": "fix_forward", "cause_pr": 19, "event_pr": 20, "candidate_id": "outcome-candidate-fix-pr-20"}]}' "$LEGACY_MIXED/2026-10-09-2026-10-15/extract.json" >"$LEGACY_MIXED/extract.next" && mv "$LEGACY_MIXED/extract.next" "$LEGACY_MIXED/2026-10-09-2026-10-15/extract.json"
run_tool archive --digest-dir "$LEGACY_MIXED" --apply
rc=$?
check "schema 3 extraction with schema 2 classification beside a legacy archived week stays already archived" bash -c 'test "$1" -eq 0 && jq -e ".actions[] | select(.action == \"already-archived\" and .week == \"2026-10-09..2026-10-15\")" "$2" >/dev/null && ! jq -e ".actions[] | select(.action == \"archive-conflict\")" "$2" >/dev/null' _ "$rc" "$ROOT/out.json"
run_tool candidates --digest-dir "$LEGACY_MIXED" --through 2026-10-15 --apply
candidates_rc=$?
run_tool measurements --digest-dir "$LEGACY_MIXED" --today 2026-10-16 --apply
measurements_rc=$?
check "schema 3 extraction with schema 2 classification beside a legacy archived week does not stop apply scans" bash -c 'test "$1" -eq 0 && test "$2" -eq 0' _ "$candidates_rc" "$measurements_rc"
REPO_MISMATCH="$ROOT/repo-mismatch/digest"; mkdir -p "$REPO_MISMATCH/2026-11-27-2026-12-03"
cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$DIGEST/2026-11-27-2026-12-03/classification.json" "$REPO_MISMATCH/2026-11-27-2026-12-03/"
jq '.repo = "hatai/Private"' "$REPO_MISMATCH/2026-11-27-2026-12-03/extract.json" >"$REPO_MISMATCH/extract.next" && mv "$REPO_MISMATCH/extract.next" "$REPO_MISMATCH/2026-11-27-2026-12-03/extract.json"
run_tool archive --digest-dir "$REPO_MISMATCH" --apply --state-issue 1997; rc=$?
check "extraction from another repository is not archived" bash -c 'test "$1" -ne 0 && test "$(jq "[.[] | select(.issue == 1997)] | length" "$2")" -eq 0 && grep -q "repository mismatch" "$3"' _ "$rc" "$FIXTURE/created-comments.json" "$ROOT/stderr"
REPO_RESTORE="$ROOT/repo-restore/digest"; mkdir -p "$REPO_RESTORE/2026-11-27-2026-12-03"
cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$REPO_RESTORE/2026-11-27-2026-12-03/"
cp "$REPO_RESTORE/2026-11-27-2026-12-03/extract.json" "$REPO_RESTORE/original-extract.json"
jq '.repo = "hatai/Private"' "$REPO_RESTORE/2026-11-27-2026-12-03/extract.json" >"$REPO_RESTORE/extract.next" && mv "$REPO_RESTORE/extract.next" "$REPO_RESTORE/2026-11-27-2026-12-03/extract.json"
run_tool archive --digest-dir "$REPO_RESTORE"; rc=$?
check "extraction from another repository is not restored" bash -c 'test "$1" -ne 0 && ! test -e "$2/2026-11-27-2026-12-03/classification.json" && test "$(jq -r .repo "$2/2026-11-27-2026-12-03/extract.json")" = hatai/Private' _ "$rc" "$REPO_RESTORE"
FOREIGN_CACHE="$ROOT/foreign-cache/digest"; mkdir -p "$FOREIGN_CACHE/2026-11-27-2026-12-03" "$FOREIGN_CACHE/../review-digest-archive/2026-11-27-2026-12-03"
cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$FOREIGN_CACHE/2026-11-27-2026-12-03/"
cp "$DIGEST/2026-11-27-2026-12-03/classification.json" "$FOREIGN_CACHE/../review-digest-archive/2026-11-27-2026-12-03/"
cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$FOREIGN_CACHE/../review-digest-archive/2026-11-27-2026-12-03/"
jq '.repo = "hatai/Private"' "$FOREIGN_CACHE/../review-digest-archive/2026-11-27-2026-12-03/extract.json" >"$FOREIGN_CACHE/../review-digest-archive/extract.next" && mv "$FOREIGN_CACHE/../review-digest-archive/extract.next" "$FOREIGN_CACHE/../review-digest-archive/2026-11-27-2026-12-03/extract.json"
run_tool archive --digest-dir "$FOREIGN_CACHE" --state-issue 1998; rc=$?
check "cache from another repository is not restored" bash -c 'test "$1" -eq 0 && ! test -e "$2/2026-11-27-2026-12-03/classification.json" && ! jq -e ".actions[] | select(.action == \"restore\")" "$3" >/dev/null' _ "$rc" "$FOREIGN_CACHE" "$ROOT/out.json"
PARENT_REAL="$ROOT/parent-real"; mkdir -p "$PARENT_REAL/digest/2026-11-27-2026-12-03"
cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$PARENT_REAL/digest/2026-11-27-2026-12-03/"
ln -s "$PARENT_REAL" "$ROOT/parent-link"
run_tool archive --digest-dir "$ROOT/parent-link/digest"; rc=$?
check "restore rejects a symlinked digest parent" bash -c 'test "$1" -ne 0 && ! test -e "$2/digest/2026-11-27-2026-12-03/classification.json" && grep -q "symlink" "$3"' _ "$rc" "$PARENT_REAL" "$ROOT/stderr"
check "digest and cache stay in one parent when the parent is replaced" python3 -I - "$TOOL" "$ROOT" <<'PY'
import importlib.util, os, sys, types
from importlib.machinery import SourceFileLoader
from pathlib import Path

tool, root = sys.argv[1], Path(sys.argv[2])
parent = root / "race-parent"
original_parent = root / "race-parent-original"
replacement_parent = root / "race-parent-replacement"
(parent / "digest" / "2026-11-27-2026-12-03").mkdir(parents=True)
replacement_parent.mkdir()
sys.dont_write_bytecode = True
loader = SourceFileLoader("review_improvement", tool)
spec = importlib.util.spec_from_loader(loader.name, loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)

real_open_dir_components = module.open_dir_components
calls = []
def replacing_open_dir_components(path, label):
    fd = real_open_dir_components(path, label)
    calls.append(fd)
    if len(calls) == 1:
        os.rename(parent, original_parent)
        os.rename(replacement_parent, parent)
    return fd
module.open_dir_components = replacing_open_dir_components

args = types.SimpleNamespace(digest_dir=str(parent / "digest"))
try:
    digest_fd, cache_fd = module.open_digest_and_cache(args)
except SystemExit:
    sys.exit(1)
try:
    digest_parent = os.stat("..", dir_fd=digest_fd)
    cache_parent = os.stat("..", dir_fd=cache_fd)
finally:
    os.close(cache_fd)
    os.close(digest_fd)
same_parent = (digest_parent.st_dev, digest_parent.st_ino) == (cache_parent.st_dev, cache_parent.st_ino)
sys.exit(0 if same_parent else 1)
PY
PARENT_NOWRITE="$ROOT/parent-nowrite"; mkdir -p "$PARENT_NOWRITE/digest" "$PARENT_NOWRITE/review-digest-archive"
chmod 0500 "$PARENT_NOWRITE"
run_tool archive --digest-dir "$PARENT_NOWRITE/digest"; rc=$?
chmod 0700 "$PARENT_NOWRITE"
check "archive rejects a parent without owner write permission" bash -c 'test "$1" -ne 0 && grep -q "owned and writable" "$2"' _ "$rc" "$ROOT/stderr"
DOT_INPUT="$ROOT/dot-input/digest"; mkdir -p "$DOT_INPUT"
cp -R "$DIGEST/2026-11-27-2026-12-03" "$DOT_INPUT/"
(cd "$DOT_INPUT" && python3 -I "$TOOL" candidates --digest-dir . --through 2026-12-03 --state-issue 1998 --gh "$FIXTURE/gh") >"$ROOT/out.json" 2>"$ROOT/stderr"
rc=$?
check "dot digest dir is accepted" bash -c 'test "$1" -eq 0 && jq -e ".actions" "$2" >/dev/null' _ "$rc" "$ROOT/out.json"
# 復元する分類は cache でなく、今回の保存先 Issue から確認した記録に結び付く。並行する別の保存先の
# archive が cache を上書きした状態を、cache 更新の無効化と外部記録の事前投入で再現する。
check "restore uses the verified record when the cache holds another state issue classification" python3 -I - "$TOOL" "$ROOT" "$DIGEST" <<'PY'
import contextlib, importlib.util, io, json, os, sys, types
from datetime import date
from importlib.machinery import SourceFileLoader
from pathlib import Path

tool, root, source_digest = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
week = "2026-11-27-2026-12-03"
base = root / "race-restore"
digest = base / "digest" / week
cache = base / "review-digest-archive" / week
digest.mkdir(parents=True)
cache.mkdir(parents=True)
(digest / "extract.json").write_text((source_digest / week / "extract.json").read_text(encoding="utf-8"), encoding="utf-8")
foreign = {"schema_version": 2, "classifications": [{"finding_id": "f103", "class": "foreign-state-issue-pattern", "root_cause_pattern": "foreign-state-issue-pattern"}], "non_findings": [], "escapees": [], "non_escapees": []}
(cache / "classification.json").write_text(json.dumps(foreign, ensure_ascii=False) + "\n", encoding="utf-8")
(cache / "extract.json").write_text((source_digest / week / "extract.json").read_text(encoding="utf-8"), encoding="utf-8")
current = {"schema_version": 2, "classifications": [{"finding_id": "f103", "class": "current-state-issue-pattern", "root_cause_pattern": "current-state-issue-pattern"}], "non_findings": [], "escapees": [], "non_escapees": []}

sys.dont_write_bytecode = True
loader = SourceFileLoader("review_improvement", tool)
spec = importlib.util.spec_from_loader(loader.name, loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)

key = (date(2026, 11, 27), date(2026, 12, 3))
archived_week = {"start": key[0], "end": key[1], "extract": {"schema_version": 2, "prs": [], "bug_investigations": []}, "classification": current, "name": week, "record": {}}
module.archived_weeks = lambda *a: ({key: archived_week}, {})
# この run の cache 更新は、並行する別の保存先の run に上書きされて残らない（cache は検証済み記録の写しではない）。
module.write_archived_cache = lambda *a, **k: None

args = types.SimpleNamespace(digest_dir=str(base / "digest"), repo="hatai/Pelway", state_issue=1995, apply=False, gh=None)
out = io.StringIO()
with contextlib.redirect_stdout(out):
    rc = module.run_archive(args)
if rc != 0:
    sys.exit(1)
restored = json.loads((digest / "classification.json").read_text(encoding="utf-8"))
if restored == current:
    sys.exit(0)
sys.exit(1)
PY
SAME_AS_CACHE="$ROOT/same-as-cache"; mkdir -p "$SAME_AS_CACHE/review-digest-archive/2026-11-27-2026-12-03"
cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$SAME_AS_CACHE/review-digest-archive/2026-11-27-2026-12-03/"
cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$SAME_AS_CACHE/original-extract.json"
run_tool archive --digest-dir "$SAME_AS_CACHE/review-digest-archive"; rc=$?
check "archive refuses a digest dir that is the cache dir" bash -c 'test "$1" -ne 0 && cmp -s "$2" "$3" && grep -q "same directory" "$4"' _ "$rc" "$SAME_AS_CACHE/original-extract.json" "$SAME_AS_CACHE/review-digest-archive/2026-11-27-2026-12-03/extract.json" "$ROOT/stderr"
JUNK_NAMES="$ROOT/junk-names/digest"; mkdir -p "$JUNK_NAMES/2026-13-01-2026-13-07" "$JUNK_NAMES/2026-11-27-2026-12-03"
cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$JUNK_NAMES/2026-11-27-2026-12-03/"
touch "$JUNK_NAMES/2026-14-01-2026-14-07"
run_tool archive --digest-dir "$JUNK_NAMES"; rc=$?
check "week-shaped names with invalid dates are skipped" bash -c 'test "$1" -eq 0 && jq -e ".actions[] | select(.action == \"restore\")" "$2" >/dev/null && test -f "$3/2026-11-27-2026-12-03/classification.json"' _ "$rc" "$ROOT/out.json" "$JUNK_NAMES"
# 初回の走査では正しいリポジトリの抽出が、復元の読み取りの前に別リポジトリへ差し替わる。復元側の照合が
# 終了コードで失敗を返し、分類を書き込まないことを確かめる。
check "restore rejects an extraction whose repo changes after the initial scan" python3 -I - "$TOOL" "$ROOT" "$DIGEST" <<'PY'
import contextlib, importlib.util, io, json, os, sys, types
from datetime import date
from importlib.machinery import SourceFileLoader
from pathlib import Path

tool, root, source_digest = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
week = "2026-11-27-2026-12-03"
base = root / "swap-repo"
digest = base / "digest" / week
digest.mkdir(parents=True)
original = (source_digest / week / "extract.json").read_text(encoding="utf-8")
(digest / "extract.json").write_text(original, encoding="utf-8")

sys.dont_write_bytecode = True
loader = SourceFileLoader("review_improvement", tool)
spec = importlib.util.spec_from_loader(loader.name, loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)

key = (date(2026, 11, 27), date(2026, 12, 3))
record_classification = {"schema_version": 2, "classifications": [{"finding_id": "f103", "class": "x", "root_cause_pattern": "y"}], "non_findings": [], "escapees": [], "non_escapees": []}
archived_week = {"start": key[0], "end": key[1], "extract": {}, "classification": record_classification, "name": week, "record": {}}
module.archived_weeks = lambda *a: ({key: archived_week}, {})

real_load_weeks = module.load_weeks
def swapping_load_weeks(digest_fd, repo):
    weeks = real_load_weeks(digest_fd, repo)
    # 初回の走査のあと、復元の読み取りの前に抽出元が別リポジトリへ差し替わる。
    foreign = json.loads(original)
    foreign["repo"] = "hatai/Private"
    (digest / "extract.json").write_text(json.dumps(foreign, ensure_ascii=False) + "\n", encoding="utf-8")
    return weeks
module.load_weeks = swapping_load_weeks

args = types.SimpleNamespace(digest_dir=str(base / "digest"), repo="hatai/Pelway", state_issue=1995, apply=False, gh=None)
err = io.StringIO()
try:
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(err):
        rc = module.run_archive(args)
except SystemExit:
    rc = 1
if rc == 0:
    sys.exit(1)
if (digest / "classification.json").exists():
    sys.exit(1)
sys.exit(0 if "repository mismatch" in err.getvalue() else 1)
PY
CACHE_ROOT_LINK="$ROOT/cache-root-link"; mkdir -p "$CACHE_ROOT_LINK/digest/2026-11-27-2026-12-03" "$CACHE_ROOT_LINK/elsewhere"
cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$CACHE_ROOT_LINK/digest/2026-11-27-2026-12-03/"
ln -s "$CACHE_ROOT_LINK/elsewhere" "$CACHE_ROOT_LINK/review-digest-archive"
run_tool archive --digest-dir "$CACHE_ROOT_LINK/digest"; rc=$?
check "archive rejects a symlinked cache root" bash -c 'test "$1" -ne 0 && test -z "$(ls -A "$2")" && grep -q "symlink" "$3"' _ "$rc" "$CACHE_ROOT_LINK/elsewhere" "$ROOT/stderr"
CACHE_WEEK_LINK="$ROOT/cache-week-link"; mkdir -p "$CACHE_WEEK_LINK/digest/2026-11-27-2026-12-03" "$CACHE_WEEK_LINK/review-digest-archive" "$CACHE_WEEK_LINK/elsewhere"
cp "$DIGEST/2026-11-27-2026-12-03/extract.json" "$CACHE_WEEK_LINK/digest/2026-11-27-2026-12-03/"
ln -s "$CACHE_WEEK_LINK/elsewhere" "$CACHE_WEEK_LINK/review-digest-archive/2026-11-27-2026-12-03"
run_tool archive --digest-dir "$CACHE_WEEK_LINK/digest"; rc=$?
check "archive rejects a symlinked cache week" bash -c 'test "$1" -ne 0 && test -z "$(ls -A "$2")" && grep -q "symlink" "$3"' _ "$rc" "$CACHE_WEEK_LINK/elsewhere" "$ROOT/stderr"
# archived 後の rounds で撤回された指摘があっても、復元した週の分類と指摘 id が同じなら正規履歴を競合扱いしない。
jq '(.prs[0].rounds[0].reviews[] | select(.findings[0].id == "f103") | .findings[0].resolution.evidence) = [{"type": "withdrawn", "url": "https://github.com/hatai/Pelway/pull/103#discussion-withdrawn"}]' "$RESTORE/2026-11-27-2026-12-03/extract.json" >"$RESTORE/extract.next" && mv "$RESTORE/extract.next" "$RESTORE/2026-11-27-2026-12-03/extract.json"
run_tool archive --digest-dir "$RESTORE" --apply
rc=$?
check "post-period withdrawal does not conflict with the archived record" bash -c 'test "$1" -eq 0 && jq -r ".actions[].action" "$2" | grep -qx already-archived && ! jq -r ".actions[].action" "$2" | grep -qx archive-conflict' _ "$rc" "$ROOT/out.json"
SYMLINK_INPUT="$ROOT/symlink-input/digest"
mkdir -p "$SYMLINK_INPUT"
ln -s "$DIGEST/2026-11-27-2026-12-03" "$SYMLINK_INPUT/2026-11-27-2026-12-03"
run_tool archive --digest-dir "$SYMLINK_INPUT"
rc=$?
check "symlinked digest week is rejected" bash -c 'test "$1" -ne 0 && grep -q "must not be a symlink" "$2"' _ "$rc" "$ROOT/stderr"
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
check "review-improvement handover-record acceptance wording is present (presence check)" bash -c 'grep -q "PR 本文の引き渡し記録" scripts/review-improvement'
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

# 7. outcome 判定が正本へ入る前に、候補との対応と形を archive が検査する。
OUTCOME_BAD_BASE="$ROOT/outcome-bad-base"
mkdir -p "$OUTCOME_BAD_BASE/2027-03-01-2027-03-07"
python3 - "$OUTCOME_BAD_BASE/2027-03-01-2027-03-07" <<'PYOUTCOMEBASE'
import json, pathlib, sys
week = pathlib.Path(sys.argv[1])
extract = {"schema_version": 3, "repo": "hatai/Pelway", "range": {"start": "2027-03-01", "end": "2027-03-07", "timezone": "UTC"}, "prs": [], "bug_investigations": [], "outcomes": {"rules_version": 2, "counting": "llm-judged-remediation-events-in-period", "candidate_extraction": "broad-signals-not-counted", "fix_forward_window_days": 3, "merged_pr_count": 1, "candidates": [{"id": "outcome-candidate-revert-pr-601", "candidate_type": "revert", "pr": 601, "candidate_cause_prs": [600]}], "replay_case_candidates": [{"id": "outcome-revert-pr-600", "type": "revert", "cause_pr": 600, "event_pr": 601, "candidate_id": "outcome-candidate-revert-pr-601"}]}}
classification = {"schema_version": 3, "outcome_rubric_version": 1, "outcome_judgments": [{"candidate_id": "outcome-candidate-revert-pr-601", "judgment": "revert", "cause_prs": [600], "basis": "本文が rollback を示す"}], "classifications": [], "non_findings": [], "escapees": [], "non_escapees": []}
(week / "extract.json").write_text(json.dumps(extract, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
(week / "classification.json").write_text(json.dumps(classification, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PYOUTCOMEBASE
# 週ディレクトリの extract.json・classification.json が通常ファイルへの symlink なら、archive はリンク先を
# たどらず、終了コード 0 にならず、週次機械記録を保存先に投稿しない（Issue #1146）。
SYMLINK_TARGET="$ROOT/symlink-file-target"
cp -R "$OUTCOME_BAD_BASE/2027-03-01-2027-03-07" "$SYMLINK_TARGET"
for symlinked in extract classification; do
  SYMLINK_FILE="$ROOT/symlink-file-$symlinked/digest"
  mkdir -p "$SYMLINK_FILE/2027-03-01-2027-03-07"
  if [ "$symlinked" = extract ]; then
    ln -s "$SYMLINK_TARGET/extract.json" "$SYMLINK_FILE/2027-03-01-2027-03-07/extract.json"
    label="extraction 2027-03-01-2027-03-07"
  else
    cp "$SYMLINK_TARGET/extract.json" "$SYMLINK_FILE/2027-03-01-2027-03-07/extract.json"
    ln -s "$SYMLINK_TARGET/classification.json" "$SYMLINK_FILE/2027-03-01-2027-03-07/classification.json"
    label="classification 2027-03-01-2027-03-07"
  fi
  run_tool archive --digest-dir "$SYMLINK_FILE" --state-issue 2026 --apply
  rc=$?
  check "symlinked $symlinked.json is rejected by archive" bash -c 'test "$1" -ne 0 && test -L "$2" && grep -q "cannot read $3: " "$4"' _ "$rc" "$SYMLINK_FILE/2027-03-01-2027-03-07/$symlinked.json" "$label" "$ROOT/stderr"
  check "symlinked $symlinked.json posts no weekly record" bash -c 'test "$(jq "[.[] | select(.issue == 2026)] | length" "$1")" -eq 0' _ "$FIXTURE/created-comments.json"
done
for bad_case in missing unknown duplicate bad-cause empty-basis bad-judgment bad-rubric; do
  BAD_OUTCOME="$ROOT/outcome-bad-$bad_case/digest"
  mkdir -p "$BAD_OUTCOME"
  cp -R "$OUTCOME_BAD_BASE/2027-03-01-2027-03-07" "$BAD_OUTCOME/"
  python3 - "$BAD_OUTCOME/2027-03-01-2027-03-07/classification.json" "$bad_case" <<'PYOUTCOMEBAD'
import json, pathlib, sys
path, case = pathlib.Path(sys.argv[1]), sys.argv[2]
row = json.loads(path.read_text(encoding="utf-8"))
if case == "missing": row["outcome_judgments"] = []
elif case == "unknown": row["outcome_judgments"][0]["candidate_id"] = "outcome-candidate-revert-pr-999"
elif case == "duplicate": row["outcome_judgments"].append(dict(row["outcome_judgments"][0]))
elif case == "bad-cause": row["outcome_judgments"][0]["cause_prs"] = [-1]
elif case == "empty-basis": row["outcome_judgments"][0]["basis"] = "  "
elif case == "bad-judgment": row["outcome_judgments"][0]["judgment"] = "maybe"
elif case == "bad-rubric": row["outcome_rubric_version"] = 2
path.write_text(json.dumps(row, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PYOUTCOMEBAD
  run_tool archive --digest-dir "$BAD_OUTCOME" --apply
  rc=$?
  check "invalid outcome judgment $bad_case is rejected by archive" test "$rc" -ne 0
done

for bad_extract_case in missing-metadata bad-merged-count missing-cause-list bad-replay-candidate schema2-outcomes; do
  BAD_EXTRACT="$ROOT/outcome-extract-bad-$bad_extract_case/digest"
  mkdir -p "$BAD_EXTRACT"
  cp -R "$OUTCOME_BAD_BASE/2027-03-01-2027-03-07" "$BAD_EXTRACT/"
  python3 - "$BAD_EXTRACT/2027-03-01-2027-03-07/extract.json" "$bad_extract_case" <<'PYOUTCOMEEXTRACTBAD'
import json, pathlib, sys
path, case = pathlib.Path(sys.argv[1]), sys.argv[2]
row = json.loads(path.read_text(encoding="utf-8"))
outcomes = row["outcomes"]
if case == "missing-metadata": del outcomes["counting"]
elif case == "bad-merged-count": outcomes["merged_pr_count"] = 0
elif case == "missing-cause-list": del outcomes["candidates"][0]["candidate_cause_prs"]
elif case == "bad-replay-candidate": outcomes["replay_case_candidates"][0]["candidate_id"] = "outcome-candidate-revert-pr-999"
elif case == "schema2-outcomes": row["schema_version"] = 2
path.write_text(json.dumps(row, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PYOUTCOMEEXTRACTBAD
  run_tool archive --digest-dir "$BAD_EXTRACT" --apply
  rc=$?
  check "invalid outcome extraction $bad_extract_case is rejected by archive" test "$rc" -ne 0
done

# 8. 未保存の週では extraction schema 3 と classification schema 2 の不整合を archive が拒否し、candidates・measurements は従来どおり読める。
SCHEMA3="$ROOT/schema3/digest"
mkdir -p "$SCHEMA3/2027-02-01-2027-02-07"
python3 - "$SCHEMA3/2027-02-01-2027-02-07" <<'PYSCHEMA3'
import json, pathlib, sys
week = pathlib.Path(sys.argv[1])
(week / "extract.json").write_text(json.dumps({"schema_version": 3, "repo": "hatai/Pelway", "range": {"start": "2027-02-01", "end": "2027-02-07", "timezone": "UTC"}, "prs": [], "bug_investigations": [], "outcomes": {"rules_version": 2, "counting": "llm-judged-remediation-events-in-period", "candidate_extraction": "broad-signals-not-counted", "fix_forward_window_days": 3, "merged_pr_count": 1, "candidates": [{"id": "outcome-candidate-revert-pr-701", "candidate_type": "revert", "pr": 701, "candidate_cause_prs": [700]}], "replay_case_candidates": [{"id": "outcome-revert-pr-700", "type": "revert", "cause_pr": 700, "event_pr": 701, "candidate_id": "outcome-candidate-revert-pr-701"}]}}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
(week / "classification.json").write_text(json.dumps({"schema_version": 2, "classifications": [], "non_findings": [], "escapees": [], "non_escapees": []}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PYSCHEMA3
run_tool archive --digest-dir "$SCHEMA3" --apply
rc=$?
check "schema 3 extraction with schema 2 classification is rejected by archive" bash -c 'test "$1" -ne 0 && grep -q "classification schema_version must be 3 when extraction schema_version is 3" "$2"' _ "$rc" "$ROOT/stderr"
run_tool candidates --digest-dir "$SCHEMA3" --through 2027-02-07
check "schema 3 extraction does not stop candidates" test "$?" -eq 0
run_tool measurements --digest-dir "$SCHEMA3" --today 2027-02-08
check "schema 3 extraction does not stop measurements" test "$?" -eq 0

# 9. classification schema 3 の週も、移行期の archive・candidates・measurements が止まらない。
SCHEMA3C="$ROOT/schema3-classification/digest"
mkdir -p "$SCHEMA3C/2027-02-08-2027-02-14"
python3 - "$SCHEMA3C/2027-02-08-2027-02-14" <<'PYSCHEMA3C'
import json, pathlib, sys
week = pathlib.Path(sys.argv[1])
(week / "extract.json").write_text(json.dumps({"schema_version": 3, "repo": "hatai/Pelway", "range": {"start": "2027-02-08", "end": "2027-02-14", "timezone": "UTC"}, "prs": [], "bug_investigations": [], "outcomes": {"rules_version": 2, "counting": "llm-judged-remediation-events-in-period", "candidate_extraction": "broad-signals-not-counted", "fix_forward_window_days": 3, "merged_pr_count": 0, "candidates": [], "replay_case_candidates": []}}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
(week / "classification.json").write_text(json.dumps({"schema_version": 3, "outcome_rubric_version": 1, "outcome_judgments": [], "classifications": [], "non_findings": [], "escapees": [], "non_escapees": []}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PYSCHEMA3C
run_tool archive --digest-dir "$SCHEMA3C" --apply
rc=$?
check "schema 3 classification does not stop archive" test "$rc" -eq 0
run_tool candidates --digest-dir "$SCHEMA3C" --through 2027-02-14
check "schema 3 classification does not stop candidates" test "$?" -eq 0
run_tool measurements --digest-dir "$SCHEMA3C" --today 2027-02-15
check "schema 3 classification does not stop measurements" test "$?" -eq 0
run_tool archive --digest-dir "$SCHEMA3C"
rc=$?
check "schema 3 classification read-only archive stays consistent" test "$rc" -eq 0

# 10. 小数・bool の schema は archive が拒否する。
FLOATV="$ROOT/float-schema/digest"
mkdir -p "$FLOATV/2027-02-01-2027-02-07"
python3 - "$FLOATV/2027-02-01-2027-02-07" <<'PYFLOATV'
import json, pathlib, sys
week = pathlib.Path(sys.argv[1])
(week / "extract.json").write_text(json.dumps({"schema_version": 3, "repo": "hatai/Pelway", "range": {"start": "2027-02-01", "end": "2027-02-07", "timezone": "UTC"}, "prs": [], "bug_investigations": [], "outcomes": {"rules_version": 2, "counting": "llm-judged-remediation-events-in-period", "candidate_extraction": "broad-signals-not-counted", "fix_forward_window_days": 3, "merged_pr_count": 0, "candidates": [], "replay_case_candidates": []}}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
(week / "classification.json").write_text(json.dumps({"schema_version": 3.0, "classifications": [], "non_findings": [], "escapees": [], "non_escapees": []}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PYFLOATV
run_tool archive --digest-dir "$FLOATV" --apply 2>/dev/null
rc=$?
check "float classification schema is rejected by archive" test "$rc" -ne 0
python3 - "$FLOATV/2027-02-01-2027-02-07" <<'PYFLOATE'
import json, pathlib, sys
week = pathlib.Path(sys.argv[1])
(week / "classification.json").write_text(json.dumps({"schema_version": 3, "outcome_rubric_version": 1, "outcome_judgments": [], "classifications": [], "non_findings": [], "escapees": [], "non_escapees": []}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
(week / "extract.json").write_text(json.dumps({"schema_version": 3.0, "repo": "hatai/Pelway", "range": {"start": "2027-02-01", "end": "2027-02-07", "timezone": "UTC"}, "prs": [], "bug_investigations": [], "outcomes": {"rules_version": 2, "counting": "llm-judged-remediation-events-in-period", "candidate_extraction": "broad-signals-not-counted", "fix_forward_window_days": 3, "merged_pr_count": 0, "candidates": [], "replay_case_candidates": []}}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PYFLOATE
run_tool archive --digest-dir "$FLOATV" --apply 2>/dev/null
rc=$?
check "float extraction schema is rejected by archive" test "$rc" -ne 0

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
