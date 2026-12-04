#!/usr/bin/env bash
# scripts/review-digest のテスト（Issue #986）。固定の抽出 JSON と分類 JSON から、
# 週次コメントの件数・表・詳細リンクが決定的に作られることと、不完全な分類を拒否することを確かめる。
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()
TOOL="$REPO/scripts/review-digest"
python3 - "$ROOT" <<'PY'
import json
import pathlib
import sys
root = pathlib.Path(sys.argv[1])
def write(name, value):
    text = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False, indent=2) + "\n"
    (root / name).write_text(text, encoding="utf-8")
def finding(fid, text, withdrawn=False, rebuttal=False):
    evidence = []
    if withdrawn:
        evidence.append({"type": "withdrawn", "round": 2, "submitted_at": "2026-11-11T10:00:00Z", "review_url": "https://github.com/hatai/Pelway/pull/101#pullrequestreview-12", "line": "撤回"})
    if rebuttal:
        evidence.append({"type": "rebuttal_accepted", "round": 2, "submitted_at": "2026-11-11T10:00:00Z", "review_url": "https://github.com/hatai/Pelway/pull/101#pullrequestreview-13", "line": "反論受入"})
    return {"id": fid, "kind": "must-fix", "location": f"scripts/{fid}.sh:1", "text": text,
            "review_url": f"https://github.com/hatai/Pelway/pull/101#review-{fid}",
            "resolution": {"withdrawn": withdrawn, "rebuttal_accepted": rebuttal, "evidence": evidence}}
def review(rid, agent, model, round_no, findings, in_period=True):
    return {"id": rid, "url": f"https://github.com/hatai/Pelway/pull/101#pullrequestreview-{rid}", "state": "CHANGES_REQUESTED",
            "verdict": "request-changes", "submitted_at": "2026-11-10T10:00:00Z", "head_sha": "a" * 40,
            "in_period": in_period, "reviewer": {"agent": agent, "model": model, "effort": "low"}, "run_id": "1", "round": round_no,
            "round_assignment": "summary-interval", "findings": findings}
write("extract.json", {
    "schema_version": 2,
    "repo": "hatai/Pelway",
    "range": {"start": "2026-11-06", "end": "2026-11-12", "timezone": "UTC"},
    "prs": [{
        "number": 101, "url": "https://github.com/hatai/Pelway/pull/101", "round_count": 2, "in_period_round_count": 2,
        "reviewers": [],
        "rounds": [
            {"round": 0, "reviews": [review(10, "codex", "gpt-6.1-terra", 0, [finding("f6", "前週の指摘", withdrawn=True)], in_period=False)]},
            {"round": 1, "reviews": [review(11, "codex", "gpt-6.1-terra", 1, [finding("f1", "テストが無い", withdrawn=True)])]},
            {"round": 2, "reviews": [
                review(12, "codex", "gpt-6.1-terra", 2, [finding("f2", "責務が散らばっている"), finding("f5", "前回の指摘は修正済みです")]),
                review(13, "claude", "claude-opus-5-5", 2, [finding("f3", "異常系の試験が無い", rebuttal=True)]),
                review(14, "codex", "gpt-6.1-terra", 2, [finding("f4", "期間外の指摘")], in_period=False),
            ]},
        ],
        "qa": {"verdict": "pass", "in_period": True},
        "qa_verdicts": [
            {"verdict": "fail", "sha": "a" * 40, "run": "run-1", "url": "https://github.com/hatai/Pelway/pull/101#issuecomment-1", "commented_at": "2026-11-10T11:00:00Z", "in_period": True},
            {"verdict": "pass", "sha": "b" * 40, "run": "run-2", "url": "https://github.com/hatai/Pelway/pull/101#issuecomment-2", "commented_at": "2026-11-10T12:00:00Z", "in_period": True},
            {"verdict": "fail", "sha": "c" * 40, "run": "run-3", "url": "https://github.com/hatai/Pelway/pull/101#issuecomment-3", "commented_at": "2026-10-01T12:00:00Z", "in_period": False},
        ],
    }],
    "bug_investigations": [
        {
            "number": 301, "url": "https://github.com/hatai/Pelway/pull/301", "title": "調査報告: 旧記録の割り当て行",
            "merged_at": "2026-11-10T13:00:00Z", "report_path": "docs/worklogs/bugs/legacy-assignment-rows/report.md",
            "linked_issue": 710, "body": "原因は PR #297 の記録方式", "report_paths": ["docs/worklogs/bugs/legacy-assignment-rows/report.md", "docs/worklogs/bugs/second-cause/report.md"], "report_bodies": {},
        },
        {
            "number": 302, "url": "https://github.com/hatai/Pelway/pull/302", "title": "調査報告: 外部サービスの障害",
            "merged_at": "2026-11-11T13:00:00Z", "report_path": "docs/worklogs/bugs/external-outage/report.md",
            "linked_issue": 711, "body": "原因は外部サービスの障害で、merge 後の変更ではない",
        },
    ],
})
write("classification.json", {
    "schema_version": 2,
    "classifications": [
        {"finding_id": "f1", "class": "テスト不足", "root_cause_pattern": "missing-acceptance-test"},
        {"finding_id": "f2", "class": "設計", "root_cause_pattern": "scanned-responsibilities"},
        {"finding_id": "f3", "class": "テスト不足", "root_cause_pattern": "missing-acceptance-test"},
    ],
    "non_findings": [{"finding_id": "f5", "reason": "status-note", "basis": "指摘ではなく修正済みの報告"}],
    "escapees": [{"report_pr": 301, "report_path": "docs/worklogs/bugs/legacy-assignment-rows/report.md", "cause_pr": 297, "basis": "報告本文が PR #297 の記録方式を原因としている"}, {"report_pr": 301, "report_path": "docs/worklogs/bugs/second-cause/report.md", "cause_pr": 298, "basis": "別報告は PR #298 を原因としている"}],
    "non_escapees": [{"report_pr": 302, "report_path": "docs/worklogs/bugs/external-outage/report.md", "basis": "原因は外部サービスの障害"}],
})
write("classes.md", """# レビュー指摘の分類表
## 分類
| 分類 | 定義 | 例 |
|---|---|---|
| 形式・様式 | 形式 | 例 |
| テスト不足 | テスト | 例 |
| 設計 | 設計 | 例 |
| 止まる条件系 | 停止 | 例 |
| 事実誤認 | 事実 | 例 |
| 範囲外 | 範囲 | 例 |
| その他 | その他 | 例 |
""")
PY
run_digest() {
  python3 -I "$TOOL" --extraction "$ROOT/extract.json" --classification "$1" --classes "$ROOT/classes.md" >"$2" 2>"$ROOT/stderr"
  return $?
}
check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
run_digest "$ROOT/classification.json" "$ROOT/out.md"
rc=$?
check "digest exits 0" test "$rc" -eq 0
check "renders the headline counts" bash -c 'grep -q "指摘: 3 件" "$1" && grep -q "誤検知: 2 件" "$1"' _ "$ROOT/out.md"
check "renders unconfirmed false positive count" grep -q '誤検知の未確認候補: 1 件' "$ROOT/out.md"
check "renders excluded candidate count" grep -q '指摘ではない抽出候補: 1 件' "$ROOT/out.md"
check "renders excluded candidate reasons" grep -q '| status-note | 1 |' "$ROOT/out.md"
check "renders QA and escapee counts" bash -c 'grep -q "QA 不合格: 1 件" "$1" && grep -q "すり抜け: 2 件" "$1"' _ "$ROOT/out.md"
check "renders every classification row including zero rows" bash -c 'grep -q "| テスト不足 | 2 |" "$1" && grep -q "| 設計 | 1 |" "$1" && grep -q "| 形式・様式 | 0 |" "$1"' _ "$ROOT/out.md"
check "renders root cause pattern counts with examples" grep -Fq '| テスト不足 | missing-acceptance-test | 2 | [scripts/f1.sh:1](https://github.com/hatai/Pelway/pull/101#review-f1), [scripts/f3.sh:1](https://github.com/hatai/Pelway/pull/101#review-f3) |' "$ROOT/out.md"
check "groups reviewer and model statistics" grep -q '| codex | gpt-6.1-terra | 1 | 2 | 2 | 2 |' "$ROOT/out.md"
check "keeps distinct reviewer rows" grep -q '| claude | claude-opus-5-5 | 1 | 1 | 1 | 1 |' "$ROOT/out.md"
check "links false positive details" grep -q '\[scripts/f1.sh:1\](https://github.com/hatai/Pelway/pull/101#review-f1)' "$ROOT/out.md"
check "links QA failures and escapees" bash -c 'grep -q "PR #101" "$1" && grep -q "run-1" "$1" && grep -q "PR #301" "$1" && grep -q "PR #297" "$1"' _ "$ROOT/out.md"
run_digest "$ROOT/classification.json" "$ROOT/out-second.md"
check "same input produces byte-identical markdown" cmp -s "$ROOT/out.md" "$ROOT/out-second.md"
python3 - "$ROOT" <<'PY'
import json
import pathlib
import sys
root = pathlib.Path(sys.argv[1])
base = json.loads((root / "classification.json").read_text(encoding="utf-8"))
missing = dict(base)
missing["classifications"] = base["classifications"][:1] + base["classifications"][2:]
(root / "missing.json").write_text(json.dumps(missing, ensure_ascii=False), encoding="utf-8")
invalid = json.loads(json.dumps(base))
invalid["classifications"][0]["class"] = "不明"
(root / "invalid.json").write_text(json.dumps(invalid, ensure_ascii=False), encoding="utf-8")
missing_root = json.loads(json.dumps(base))
del missing_root["classifications"][0]["root_cause_pattern"]
(root / "missing-root.json").write_text(json.dumps(missing_root, ensure_ascii=False), encoding="utf-8")
bad_root = json.loads(json.dumps(base))
bad_root["classifications"][0]["root_cause_pattern"] = "Missing Test"
(root / "bad-root.json").write_text(json.dumps(bad_root, ensure_ascii=False), encoding="utf-8")
extra = json.loads(json.dumps(base))
extra["classifications"].append({"finding_id": "f404", "class": "設計", "root_cause_pattern": "x"})
(root / "extra.json").write_text(json.dumps(extra, ensure_ascii=False), encoding="utf-8")
bad_escape = json.loads(json.dumps(base))
bad_escape["escapees"] = [{"report_pr": 999, "cause_pr": 297, "basis": "対象外"}]
(root / "bad-escape.json").write_text(json.dumps(bad_escape, ensure_ascii=False), encoding="utf-8")
duplicate_across = json.loads(json.dumps(base))
duplicate_across["non_findings"] = [{"finding_id": "f1", "reason": "status-note", "basis": "重複"}]
(root / "duplicate-across.json").write_text(json.dumps(duplicate_across, ensure_ascii=False), encoding="utf-8")
missing_nonfinding = json.loads(json.dumps(base))
del missing_nonfinding["non_findings"]
(root / "missing-nonfinding.json").write_text(json.dumps(missing_nonfinding, ensure_ascii=False), encoding="utf-8")
bad_reason = json.loads(json.dumps(base))
bad_reason["non_findings"][0]["reason"] = "Status Note"
(root / "bad-reason.json").write_text(json.dumps(bad_reason, ensure_ascii=False), encoding="utf-8")
empty_basis = json.loads(json.dumps(base))
empty_basis["non_findings"][0]["basis"] = ""
(root / "empty-basis.json").write_text(json.dumps(empty_basis, ensure_ascii=False), encoding="utf-8")
old_schema = json.loads(json.dumps(base))
old_schema["schema_version"] = 1
(root / "old-schema.json").write_text(json.dumps(old_schema, ensure_ascii=False), encoding="utf-8")
empty_escape_basis = json.loads(json.dumps(base))
empty_escape_basis["escapees"][0]["basis"] = ""
(root / "empty-escape-basis.json").write_text(json.dumps(empty_escape_basis, ensure_ascii=False), encoding="utf-8")
bad_cause = json.loads(json.dumps(base))
bad_cause["escapees"][0]["cause_pr"] = True
(root / "bad-cause.json").write_text(json.dumps(bad_cause, ensure_ascii=False), encoding="utf-8")
for name, value in [("bad-cause-array", []), ("bad-cause-object", {})]:
    row = json.loads(json.dumps(base)); row["escapees"][0]["cause_pr"] = value
    (root / f"{name}.json").write_text(json.dumps(row, ensure_ascii=False), encoding="utf-8")
uncovered = json.loads(json.dumps(base))
del uncovered["non_escapees"]
(root / "uncovered.json").write_text(json.dumps(uncovered, ensure_ascii=False), encoding="utf-8")
PY
run_digest "$ROOT/missing.json" "$ROOT/missing.md"
check "missing classifications are rejected" test "$?" -ne 0
run_digest "$ROOT/invalid.json" "$ROOT/invalid.md"
check "unknown classes are rejected" test "$?" -ne 0
run_digest "$ROOT/extra.json" "$ROOT/extra.md"
check "classifications for findings outside the period are rejected" test "$?" -ne 0
run_digest "$ROOT/missing-root.json" "$ROOT/missing-root.md"
check "missing root cause patterns are rejected" test "$?" -ne 0
run_digest "$ROOT/bad-root.json" "$ROOT/bad-root.md"
check "root cause patterns outside slug form are rejected" test "$?" -ne 0
run_digest "$ROOT/duplicate-across.json" "$ROOT/duplicate-across.md"
check "findings classified and excluded are rejected" test "$?" -ne 0
run_digest "$ROOT/missing-nonfinding.json" "$ROOT/missing-nonfinding.md"
check "missing non_findings are rejected" test "$?" -ne 0
run_digest "$ROOT/bad-reason.json" "$ROOT/bad-reason.md"
check "non_finding reasons outside slug form are rejected" test "$?" -ne 0
run_digest "$ROOT/empty-basis.json" "$ROOT/empty-basis.md"
check "empty non_finding bases are rejected" test "$?" -ne 0
run_digest "$ROOT/old-schema.json" "$ROOT/old-schema.md"
check "older classification schemas are rejected" test "$?" -ne 0
run_digest "$ROOT/bad-escape.json" "$ROOT/bad-escape.md"
check "escapees outside the extraction are rejected" test "$?" -ne 0
run_digest "$ROOT/empty-escape-basis.json" "$ROOT/empty-escape-basis.md"; rc=$?
check "empty escape bases are rejected with exit 1 and a named error" bash -c 'test "$1" -eq 1 && grep -q "basis" "$2"' _ "$rc" "$ROOT/stderr"
run_digest "$ROOT/bad-cause.json" "$ROOT/bad-cause.md"; rc=$?
check "boolean cause_pr values are rejected with exit 1 and a named error" bash -c 'test "$1" -eq 1 && grep -q "cause_pr" "$2"' _ "$rc" "$ROOT/stderr"
for bad in array object; do run_digest "$ROOT/bad-cause-$bad.json" "$ROOT/bad-cause-$bad.md"; rc=$?; check "non-scalar cause_pr $bad is rejected" bash -c 'test "$1" -eq 1 && grep -q "cause_pr" "$2"' _ "$rc" "$ROOT/stderr"; done
run_digest "$ROOT/uncovered.json" "$ROOT/uncovered.md"
check "bug investigations without an escape judgment are rejected" test "$?" -ne 0
if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
