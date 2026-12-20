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
    "schema_version": 3,
    "repo": "hatai/Pelway",
    "range": {"start": "2026-11-06", "end": "2026-11-12", "timezone": "UTC"},
    "prs": [{
        "number": 101, "url": "https://github.com/hatai/Pelway/pull/101", "round_count": 2, "in_period_round_count": 2,
        "reviewers": [],
        "rounds": [
            {"round": 0, "reviews": [review(10, "codex", "gpt-6.1-terra", 0, [finding("f6", "前週の指摘", withdrawn=True), finding("f7", "前週の状態メモ", withdrawn=True), finding("f8", "判定を参照できない前週の候補", withdrawn=True)], in_period=False)]},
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
    "outcomes": {
        "rules_version": 2,
        "counting": "llm-judged-remediation-events-in-period",
        "candidate_extraction": "broad-signals-not-counted",
        "fix_forward_window_days": 3,
        "merged_pr_count": 40,
        "candidates": [
            {"id": "outcome-candidate-revert-pr-901", "candidate_type": "revert", "pr": 901, "url": "https://github.com/hatai/Pelway/pull/901", "title": "出力を元に戻す", "body": "#900 より前の版に戻す", "merged_at": "2026-11-10T15:00:00Z", "merge_commit_sha": "9" * 40, "labels": [], "head_ref": "", "candidate_cause_prs": [900], "attribution_hint": "explicit-reference", "signals": [], "shared_files": []},
            {"id": "outcome-candidate-fix-forward-pr-902", "candidate_type": "fix_forward", "pr": 902, "url": "https://github.com/hatai/Pelway/pull/902", "title": "入力の失敗を直す", "body": "PR #903 の修正", "merged_at": "2026-11-11T15:00:00Z", "merge_commit_sha": "8" * 40, "labels": [], "head_ref": "", "candidate_cause_prs": [903], "attribution_hint": "named-reference", "signals": [], "shared_files": []},
            {"id": "outcome-candidate-fix-forward-pr-904", "candidate_type": "fix_forward", "pr": 904, "url": "https://github.com/hatai/Pelway/pull/904", "title": "表示の回帰を修正", "body": "", "merged_at": "2026-11-12T15:00:00Z", "merge_commit_sha": "7" * 40, "labels": [], "head_ref": "", "candidate_cause_prs": [905], "attribution_hint": "same-files-estimate", "signals": [], "shared_files": ["scripts/display.sh"]},
            {"id": "outcome-candidate-fix-forward-pr-906", "candidate_type": "fix_forward", "pr": 906, "url": "https://github.com/hatai/Pelway/pull/906", "title": "依存の yank を解消", "body": "", "merged_at": "2026-11-12T16:00:00Z", "merge_commit_sha": "6" * 40, "labels": [], "head_ref": "", "candidate_cause_prs": [], "attribution_hint": "unattributed", "signals": [], "shared_files": []},
            {"id": "outcome-candidate-revert-pr-907", "candidate_type": "revert", "pr": 907, "url": "https://github.com/hatai/Pelway/pull/907", "title": "Revert かどうか読めない", "body": "", "merged_at": "2026-11-12T17:00:00Z", "merge_commit_sha": "5" * 40, "labels": [], "head_ref": "", "candidate_cause_prs": [], "attribution_hint": "unattributed", "signals": [], "shared_files": []},
        ],
        "replay_case_candidates": [],
    },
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
    "schema_version": 3,
    "outcome_rubric_version": 1,
    "outcome_judgments": [
        {"candidate_id": "outcome-candidate-revert-pr-901", "judgment": "revert", "cause_prs": [900], "basis": "PR #900 への rollback と読める"},
        {"candidate_id": "outcome-candidate-fix-forward-pr-902", "judgment": "fix_forward", "cause_prs": [903], "basis": "PR #903 の修正と書かれている"},
        {"candidate_id": "outcome-candidate-fix-forward-pr-904", "judgment": "fix_forward", "cause_prs": [905], "basis": "同じ表示経路の回帰修正と読める"},
        {"candidate_id": "outcome-candidate-fix-forward-pr-906", "judgment": "not_outcome", "cause_prs": [], "basis": "外部依存の障害で先行 PR の outcome ではない"},
        {"candidate_id": "outcome-candidate-revert-pr-907", "judgment": "cannot_judge", "cause_prs": [], "basis": "判定材料が足りない"},
    ],
    "classifications": [
        {"finding_id": "f1", "class": "テスト不足", "root_cause_pattern": "missing-acceptance-test"},
        {"finding_id": "f2", "class": "設計", "root_cause_pattern": "scanned-responsibilities"},
        {"finding_id": "f3", "class": "テスト不足", "root_cause_pattern": "missing-acceptance-test"},
    ],
    "non_findings": [{"finding_id": "f5", "reason": "status-note", "basis": "指摘ではなく修正済みの報告"}],
    "escapees": [{"report_pr": 301, "report_path": "docs/worklogs/bugs/legacy-assignment-rows/report.md", "cause_pr": 297, "basis": "報告本文が PR #297 の記録方式を原因としている"}, {"report_pr": 301, "report_path": "docs/worklogs/bugs/second-cause/report.md", "cause_pr": 298, "basis": "別報告は PR #298 を原因としている"}],
    "non_escapees": [{"report_pr": 302, "report_path": "docs/worklogs/bugs/external-outage/report.md", "basis": "原因は外部サービスの障害"}],
})
prior_dir = root / "prior" / "2026-10-30-2026-11-05"
prior_dir.mkdir(parents=True)
(prior_dir / "classification.json").write_text(json.dumps({"schema_version": 2,
    "classifications": [{"finding_id": "f6", "class": "テスト不足", "root_cause_pattern": "missing-acceptance-test"}],
    "non_findings": [{"finding_id": "f7", "reason": "status-note", "basis": "前週の候補は状態メモ"}]}, ensure_ascii=False), encoding="utf-8")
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
  python3 -I "$TOOL" --extraction "$ROOT/extract.json" --classification "$1" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$2" 2>"$ROOT/stderr"
  return $?
}
check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
run_digest "$ROOT/classification.json" "$ROOT/out.md"
rc=$?
check "digest exits 0" test "$rc" -eq 0
check "renders the headline counts" bash -c 'grep -q "指摘: 3 件" "$1" && grep -q "誤検知: 3 件" "$1"' _ "$ROOT/out.md"
check "renders unconfirmed false positive count" grep -q '誤検知の未確認候補: 1 件' "$ROOT/out.md"
check "renders excluded candidate count" grep -q '指摘ではない抽出候補: 1 件' "$ROOT/out.md"
check "renders excluded candidate reasons" grep -q '| status-note | 1 |' "$ROOT/out.md"
check "renders QA and escapee counts" bash -c 'grep -q "QA 不合格: 1 件" "$1" && grep -q "すり抜け: 2 件" "$1"' _ "$ROOT/out.md"
check "renders every classification row including zero rows" bash -c 'grep -q "| テスト不足 | 2 |" "$1" && grep -q "| 設計 | 1 |" "$1" && grep -q "| 形式・様式 | 0 |" "$1"' _ "$ROOT/out.md"
check "renders root cause pattern counts with examples" grep -Fq '| テスト不足 | missing-acceptance-test | 2 | [scripts/f1.sh:1](https://github.com/hatai/Pelway/pull/101#review-f1), [scripts/f3.sh:1](https://github.com/hatai/Pelway/pull/101#review-f3) |' "$ROOT/out.md"
check "groups reviewer and model statistics" grep -q '| codex | gpt-6.1-terra | 1 | 2 | 2 | 2 |' "$ROOT/out.md"
check "keeps distinct reviewer rows" grep -q '| claude | claude-opus-5-5 | 1 | 1 | 1 | 1 |' "$ROOT/out.md"
check "links false positive details" bash -c 'grep -q "\[scripts/f6.sh:1\](https://github.com/hatai/Pelway/pull/101#review-f6)" "$1" && ! grep -q "review-f7" "$1" && grep -q "review-f8" "$1"' _ "$ROOT/out.md"
check "links QA failures and escapees" bash -c 'grep -q "PR #101" "$1" && grep -q "run-1" "$1" && grep -q "PR #301" "$1" && grep -q "PR #297" "$1"' _ "$ROOT/out.md"
check "renders outcome headline metrics" bash -c 'grep -Fq "revert 率: 25.0 / 1,000マージ（revert PR 1 件 / マージ 40 件）" "$1" && grep -Fq "fix-forward: 2 件（原因 PR 特定 2 件・未特定 0 件）" "$1" && grep -Fq "outcome 判定不能: 1 件" "$1"' _ "$ROOT/out.md"
check "links outcome details and replay case identifiers" bash -c 'grep -q "PR #901" "$1" && grep -q "PR #900" "$1" && grep -q "outcome-revert-pr-900" "$1" && grep -q "outcome-fix-forward-pr-905" "$1"' _ "$ROOT/out.md"
check "does not present extraction attribution hints as confirmed evidence" bash -c '! grep -q "(named-reference)" "$1" && ! grep -q "(same-files-estimate)" "$1"' _ "$ROOT/out.md"
run_digest "$ROOT/classification.json" "$ROOT/out-second.md"
check "same input produces byte-identical markdown" cmp -s "$ROOT/out.md" "$ROOT/out-second.md"
python3 - "$ROOT" <<'PYFIXTURE'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
base = json.loads((root / "extract.json").read_text(encoding="utf-8"))
zero = json.loads(json.dumps(base))
zero["outcomes"]["merged_pr_count"] = 0
zero["outcomes"]["candidates"] = []
zero["outcomes"]["replay_case_candidates"] = []
(root / "extract-zero-outcome.json").write_text(json.dumps(zero, ensure_ascii=False), encoding="utf-8")
zero_class = json.loads((root / "classification.json").read_text(encoding="utf-8"))
zero_class["outcome_judgments"] = []
(root / "classification-zero-outcome.json").write_text(json.dumps(zero_class, ensure_ascii=False), encoding="utf-8")
legacy = json.loads(json.dumps(base))
legacy["schema_version"] = 2
legacy.pop("outcomes")
(root / "extract-legacy.json").write_text(json.dumps(legacy, ensure_ascii=False), encoding="utf-8")
legacy_class = json.loads((root / "classification.json").read_text(encoding="utf-8"))
legacy_class["schema_version"] = 2
legacy_class.pop("outcome_judgments", None)
(root / "classification-legacy.json").write_text(json.dumps(legacy_class, ensure_ascii=False), encoding="utf-8")
PYFIXTURE
python3 -I "$TOOL" --extraction "$ROOT/extract-zero-outcome.json" --classification "$ROOT/classification-zero-outcome.json" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$ROOT/out-zero.md" 2>"$ROOT/stderr"
check "zero merges render a zero revert rate" grep -Fq 'revert 率: 0.0 / 1,000マージ（revert PR 0 件 / マージ 0 件）' "$ROOT/out-zero.md"
python3 -I "$TOOL" --extraction "$ROOT/extract-legacy.json" --classification "$ROOT/classification-legacy.json" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$ROOT/out-legacy.md" 2>"$ROOT/stderr"
check "legacy extraction without outcomes is explicit" grep -Fq 'outcome: データなし（抽出に outcomes が無い）' "$ROOT/out-legacy.md"
python3 - "$ROOT" <<'PYMERGED'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
base = json.loads((root / "extract.json").read_text(encoding="utf-8"))
for name, value in [("negative-merged-count", -1), ("bool-merged-count", True)]:
    bad = json.loads(json.dumps(base))
    bad["outcomes"]["merged_pr_count"] = value
    (root / f"extract-{name}.json").write_text(json.dumps(bad, ensure_ascii=False), encoding="utf-8")
PYMERGED
for bad in negative-merged-count bool-merged-count; do
  python3 -I "$TOOL" --extraction "$ROOT/extract-$bad.json" --classification "$ROOT/classification.json" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$ROOT/out-$bad.md" 2>"$ROOT/stderr"; rc=$?
  check "invalid merged_pr_count ($bad) is rejected with exit 1 and a named error" bash -c 'test "$1" -eq 1 && grep -q "merged_pr_count" "$2"' _ "$rc" "$ROOT/stderr"
done
python3 - "$ROOT" <<'PYEXTRACTBAD'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
base = json.loads((root / "extract.json").read_text(encoding="utf-8"))
def write_extract(name, edit):
    row = json.loads(json.dumps(base)); edit(row)
    (root / f"extract-{name}.json").write_text(json.dumps(row, ensure_ascii=False), encoding="utf-8")
write_extract("float-schema", lambda row: row.__setitem__("schema_version", 3.0))
write_extract("missing-schema", lambda row: row.pop("schema_version"))
write_extract("schema3-no-outcomes", lambda row: row.pop("outcomes"))
write_extract("schema3-null-outcomes", lambda row: row.__setitem__("outcomes", None))
write_extract("schema2-with-outcomes", lambda row: row.__setitem__("schema_version", 2))
write_extract("schema2-null-outcomes", lambda row: (row.__setitem__("schema_version", 2), row.__setitem__("outcomes", None)))
write_extract("small-merged-count", lambda row: row["outcomes"].__setitem__("merged_pr_count", 2))
PYEXTRACTBAD
while IFS='|' read -r bad message; do
  python3 -I "$TOOL" --extraction "$ROOT/extract-$bad.json" --classification "$ROOT/classification.json" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$ROOT/out-$bad.md" 2>"$ROOT/stderr"; rc=$?
  check "inconsistent extraction ($bad) is rejected with exit 1 and the extraction-side error" bash -c 'test "$1" -eq 1 && grep -qF "$3" "$2" && ! grep -q "outcome judgments require outcome candidates" "$2"' _ "$rc" "$ROOT/stderr" "$message"
done <<'BADEOF'
float-schema|extraction schema_version must be an integer 2 or 3
missing-schema|extraction schema_version must be an integer 2 or 3
schema3-no-outcomes|extraction outcomes must be an object when schema_version is 3
schema3-null-outcomes|extraction outcomes must be an object when schema_version is 3
schema2-with-outcomes|extraction outcomes must not be present when schema_version is 2
schema2-null-outcomes|extraction outcomes must not be present when schema_version is 2
BADEOF
python3 -I "$TOOL" --extraction "$ROOT/extract-schema2-null-outcomes.json" --classification "$ROOT/classification-legacy.json" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$ROOT/out-schema2-null-legacy.md" 2>"$ROOT/stderr"; rc=$?
check "schema 2 explicit null outcomes are rejected independently of the judgments check" bash -c 'test "$1" -eq 1 && grep -qF "extraction outcomes must not be present when schema_version is 2" "$2"' _ "$rc" "$ROOT/stderr"
python3 -I "$TOOL" --extraction "$ROOT/extract-small-merged-count.json" --classification "$ROOT/classification.json" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$ROOT/out-small-merged.md" 2>"$ROOT/stderr"; rc=$?
check "merged_pr_count below the distinct candidate PR count is rejected with exit 1 and a named error" bash -c 'test "$1" -eq 1 && grep -q "merged_pr_count" "$2"' _ "$rc" "$ROOT/stderr"
python3 - "$ROOT" <<'PYDEDUPE'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
extract = json.loads((root / "extract.json").read_text(encoding="utf-8"))
candidates = extract["outcomes"]["candidates"]
revert901 = next(row for row in candidates if row["id"] == "outcome-candidate-revert-pr-901")
dual = json.loads(json.dumps(revert901))
dual["id"] = "outcome-candidate-fix-forward-pr-901"
dual["candidate_type"] = "fix_forward"
extract["outcomes"]["candidates"].append(dual)
(root / "extract-dual.json").write_text(json.dumps(extract, ensure_ascii=False), encoding="utf-8")
classification = json.loads((root / "classification.json").read_text(encoding="utf-8"))
classification["outcome_judgments"].append({"candidate_id": "outcome-candidate-fix-forward-pr-901", "judgment": "revert", "cause_prs": [900], "basis": "同じ PR を別種別の候補からも revert と判定"})
(root / "classification-dual.json").write_text(json.dumps(classification, ensure_ascii=False), encoding="utf-8")
uncertain = json.loads((root / "classification.json").read_text(encoding="utf-8"))
for row in uncertain["outcome_judgments"]:
    if row["candidate_id"] == "outcome-candidate-fix-forward-pr-904":
        row["cause_prs"] = []
(root / "classification-uncaused.json").write_text(json.dumps(uncertain, ensure_ascii=False), encoding="utf-8")
PYDEDUPE
python3 -I "$TOOL" --extraction "$ROOT/extract-dual.json" --classification "$ROOT/classification-dual.json" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$ROOT/out-dual.md" 2>"$ROOT/stderr"; rc=$?
check "same PR confirmed as revert from two candidate types is counted once" bash -c 'test "$1" -eq 0 && grep -Fq "revert 率: 25.0 / 1,000マージ（revert PR 1 件 / マージ 40 件）" "$2"' _ "$rc" "$ROOT/out-dual.md"
python3 -I "$TOOL" --extraction "$ROOT/extract.json" --classification "$ROOT/classification-uncaused.json" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$ROOT/out-uncaused.md" 2>"$ROOT/stderr"; rc=$?
check "empty judge cause_prs renders unattributed count despite extraction hints" bash -c 'test "$1" -eq 0 && grep -Fq "fix-forward: 2 件（原因 PR 特定 1 件・未特定 1 件）" "$2"' _ "$rc" "$ROOT/out-uncaused.md"
check "extraction candidate_cause_prs do not create replay case identifiers" bash -c '! grep -q "outcome-fix-forward-pr-905" "$1" && grep -q "outcome-fix-forward-pr-903" "$1"' _ "$ROOT/out-uncaused.md"
check "unattributed outcome detail line names the missing cause" grep -Fq '[fix-forward PR #904](https://github.com/hatai/Pelway/pull/904) → 原因 PR は未特定' "$ROOT/out-uncaused.md"
python3 - "$ROOT" <<'PYCAUSEMERGE'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
extract = json.loads((root / "extract-dual.json").read_text(encoding="utf-8"))
base = json.loads((root / "classification-dual.json").read_text(encoding="utf-8"))
def rewrite(row, edits):
    for judgment in row["outcome_judgments"]:
        if judgment["candidate_id"] in edits:
            judgment.update(edits[judgment["candidate_id"]])
same = json.loads(json.dumps(base))
rewrite(same, {
    "outcome-candidate-revert-pr-901": {"judgment": "fix_forward", "cause_prs": [911], "basis": "revert 候補側でも修正と読め原因は PR #911"},
    "outcome-candidate-fix-forward-pr-901": {"judgment": "fix_forward", "cause_prs": [], "basis": "修正だが原因は読めない"},
})
(root / "classification-same-metric-causes.json").write_text(json.dumps(same, ensure_ascii=False), encoding="utf-8")
conflict = json.loads(json.dumps(base))
rewrite(conflict, {
    "outcome-candidate-revert-pr-901": {"judgment": "fix_forward", "cause_prs": [911], "basis": "revert 候補側では原因は PR #911"},
    "outcome-candidate-fix-forward-pr-901": {"judgment": "fix_forward", "cause_prs": [912], "basis": "修正候補側では原因は PR #912"},
})
(root / "classification-conflicting-causes.json").write_text(json.dumps(conflict, ensure_ascii=False), encoding="utf-8")
cross = json.loads(json.dumps(base))
rewrite(cross, {
    "outcome-candidate-revert-pr-901": {"judgment": "revert", "cause_prs": [900], "basis": "PR #900 への rollback と読める"},
    "outcome-candidate-fix-forward-pr-901": {"judgment": "fix_forward", "cause_prs": [911], "basis": "別の指標として PR #911 の修正と読める"},
})
(root / "classification-cross-metric.json").write_text(json.dumps(cross, ensure_ascii=False), encoding="utf-8")
PYCAUSEMERGE
python3 -I "$TOOL" --extraction "$ROOT/extract-dual.json" --classification "$ROOT/classification-same-metric-causes.json" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$ROOT/out-same-metric.md" 2>"$ROOT/stderr"; rc=$?
check "duplicate confirmations in one metric keep judge-confirmed causes" bash -c 'test "$1" -eq 0 && grep -Fq "fix-forward: 3 件（原因 PR 特定 3 件・未特定 0 件）" "$2" && grep -q "outcome-fix-forward-pr-911" "$2"' _ "$rc" "$ROOT/out-same-metric.md"
check "duplicate confirmations in one metric count the PR once" bash -c 'test "$(grep -c "PR #901\]" "$1")" -eq 1' _ "$ROOT/out-same-metric.md"
python3 -I "$TOOL" --extraction "$ROOT/extract-dual.json" --classification "$ROOT/classification-conflicting-causes.json" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$ROOT/out-conflicting.md" 2>"$ROOT/stderr"; rc=$?
check "duplicate confirmations with different causes keep every cause" bash -c 'test "$1" -eq 0 && grep -q "outcome-fix-forward-pr-911" "$2" && grep -q "outcome-fix-forward-pr-912" "$2" && grep -Fq "PR #911" "$2" && grep -Fq "PR #912" "$2"' _ "$rc" "$ROOT/out-conflicting.md"
python3 -I "$TOOL" --extraction "$ROOT/extract-dual.json" --classification "$ROOT/classification-cross-metric.json" --classes "$ROOT/classes.md" --prior-classification-dir "$ROOT/prior" >"$ROOT/out-cross-metric.md" 2>"$ROOT/stderr"; rc=$?
check "same PR confirmed in two metrics counts once in each" bash -c 'test "$1" -eq 0 && grep -Fq "revert 率: 25.0 / 1,000マージ（revert PR 1 件 / マージ 40 件）" "$2" && grep -Fq "fix-forward: 3 件（原因 PR 特定 3 件・未特定 0 件）" "$2" && grep -Fq "[revert PR #901]" "$2" && grep -Fq "[fix-forward PR #901]" "$2"' _ "$rc" "$ROOT/out-cross-metric.md"
python3 - "$ROOT" <<'PY'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
base = json.loads((root / "classification.json").read_text(encoding="utf-8"))
def variant(name, edit):
    row = json.loads(json.dumps(base)); edit(row)
    (root / f"{name}.json").write_text(json.dumps(row, ensure_ascii=False), encoding="utf-8")
variant("missing", lambda row: row.__setitem__("classifications", row["classifications"][:1] + row["classifications"][2:]))
variant("invalid", lambda row: row["classifications"][0].__setitem__("class", "不明"))
variant("missing-root", lambda row: row["classifications"][0].pop("root_cause_pattern"))
variant("bad-root", lambda row: row["classifications"][0].__setitem__("root_cause_pattern", "Missing Test"))
variant("extra", lambda row: row["classifications"].append({"finding_id": "f404", "class": "設計", "root_cause_pattern": "x"}))
variant("bad-escape", lambda row: row.__setitem__("escapees", [{"report_pr": 999, "cause_pr": 297, "basis": "対象外"}]))
variant("duplicate-across", lambda row: row.__setitem__("non_findings", [{"finding_id": "f1", "reason": "status-note", "basis": "重複"}]))
variant("missing-nonfinding", lambda row: row.pop("non_findings"))
variant("bad-reason", lambda row: row["non_findings"][0].__setitem__("reason", "Status Note"))
variant("empty-basis", lambda row: row["non_findings"][0].__setitem__("basis", ""))
variant("old-schema", lambda row: row.__setitem__("schema_version", 1))
variant("schema2-with-candidates", lambda row: (row.__setitem__("schema_version", 2), row.pop("outcome_judgments")))
variant("missing-outcome-judgments", lambda row: row.pop("outcome_judgments"))
variant("bad-outcome-rubric", lambda row: row.__setitem__("outcome_rubric_version", 0))
variant("skipped-outcome-judgment", lambda row: row.__setitem__("outcome_judgments", row["outcome_judgments"][:-1]))
variant("unknown-outcome-judgment", lambda row: row["outcome_judgments"][0].__setitem__("candidate_id", "outcome-candidate-revert-pr-999"))
variant("bad-outcome-judgment", lambda row: row["outcome_judgments"][0].__setitem__("judgment", "pass"))
variant("duplicate-outcome-judgment", lambda row: row["outcome_judgments"].append(dict(row["outcome_judgments"][0])))
variant("bad-outcome-cause-prs", lambda row: row["outcome_judgments"][0].__setitem__("cause_prs", [True]))
variant("negative-outcome-cause-prs", lambda row: row["outcome_judgments"][0].__setitem__("cause_prs", [-1]))
variant("empty-outcome-basis", lambda row: row["outcome_judgments"][0].__setitem__("basis", "  "))
variant("true-outcome-rubric", lambda row: row.__setitem__("outcome_rubric_version", True))
variant("float-outcome-rubric", lambda row: row.__setitem__("outcome_rubric_version", 1.0))
variant("float-schema", lambda row: row.__setitem__("schema_version", 3.0))
variant("bool-schema", lambda row: row.__setitem__("schema_version", True))
variant("empty-escape-basis", lambda row: row["escapees"][0].__setitem__("basis", ""))
variant("bad-cause", lambda row: row["escapees"][0].__setitem__("cause_pr", True))
for name, value in [("bad-cause-array", []), ("bad-cause-object", {})]:
    variant(name, lambda row, value=value: row["escapees"][0].__setitem__("cause_pr", value))
variant("uncovered", lambda row: row.pop("non_escapees"))
PY
while IFS='|' read -r file name; do
  run_digest "$ROOT/$file" "$ROOT/${file%.json}.md"
  check "$name" test "$?" -ne 0
done <<'EOF'
missing.json|missing classifications are rejected
invalid.json|unknown classes are rejected
extra.json|classifications for findings outside the period are rejected
missing-root.json|missing root cause patterns are rejected
bad-root.json|root cause patterns outside slug form are rejected
duplicate-across.json|findings classified and excluded are rejected
missing-nonfinding.json|missing non_findings are rejected
bad-reason.json|non_finding reasons outside slug form are rejected
empty-basis.json|empty non_finding bases are rejected
old-schema.json|older classification schemas are rejected
schema2-with-candidates.json|schema 2 is rejected when outcome candidates exist
missing-outcome-judgments.json|missing outcome judgments key is rejected
bad-outcome-rubric.json|unknown outcome rubric versions are rejected
skipped-outcome-judgment.json|incomplete outcome judgments are rejected
unknown-outcome-judgment.json|outcome judgments outside candidates are rejected
bad-outcome-judgment.json|unknown outcome judgment values are rejected
duplicate-outcome-judgment.json|duplicate outcome judgments are rejected
bad-outcome-cause-prs.json|boolean outcome cause_prs are rejected
negative-outcome-cause-prs.json|negative outcome cause_prs are rejected
empty-outcome-basis.json|blank outcome judgment bases are rejected
true-outcome-rubric.json|boolean outcome rubric versions are rejected
float-outcome-rubric.json|non-integer outcome rubric versions are rejected
float-schema.json|non-integer classification schema versions are rejected
bool-schema.json|boolean classification schema versions are rejected
bad-escape.json|escapees outside the extraction are rejected
EOF
run_digest "$ROOT/empty-escape-basis.json" "$ROOT/empty-escape-basis.md"; rc=$?
check "empty escape bases are rejected with exit 1 and a named error" bash -c 'test "$1" -eq 1 && grep -q "basis" "$2"' _ "$rc" "$ROOT/stderr"
run_digest "$ROOT/bad-cause.json" "$ROOT/bad-cause.md"; rc=$?
check "boolean cause_pr values are rejected with exit 1 and a named error" bash -c 'test "$1" -eq 1 && grep -q "cause_pr" "$2"' _ "$rc" "$ROOT/stderr"
for bad in array object; do run_digest "$ROOT/bad-cause-$bad.json" "$ROOT/bad-cause-$bad.md"; rc=$?; check "non-scalar cause_pr $bad is rejected" bash -c 'test "$1" -eq 1 && grep -q "cause_pr" "$2"' _ "$rc" "$ROOT/stderr"; done
run_digest "$ROOT/uncovered.json" "$ROOT/uncovered.md"
check "bug investigations without an escape judgment are rejected" test "$?" -ne 0
check "outcome calibration examples cover rollback fix-forward negatives and cannot judge" jq -e '.version == 4 and .outcome_rubric_version == 1 and ([.expected.outcomes[].judgment] | sort == ["cannot_judge", "fix_forward", "fix_forward", "fix_forward", "fix_forward", "not_outcome", "not_outcome", "not_outcome", "revert"]) and (.expected.outcomes[] | select(.id == "o1") | .judgment == "revert" and .cause_prs == [1058]) and (.expected.outcomes[] | select(.id == "o6") | .judgment == "fix_forward" and .cause_prs == [140]) and (.expected.outcomes[] | select(.id == "o7") | .judgment == "not_outcome" and .cause_prs == []) and (.expected.outcomes[] | select(.id == "o8") | .judgment == "fix_forward" and .cause_prs == [210]) and (.expected.outcomes[] | select(.id == "o9") | .judgment == "fix_forward" and .cause_prs == [180]) and ((.inputs.outcomes[] | select(.id == "o1") | .body | contains("#1058 より前の版に戻す")) == true) and ((.inputs.outcomes[] | select(.id == "o8") | .body | contains("あわせて")) == true) and ((.inputs.outcomes[] | select(.id == "o9") | .body | contains("10日前")) == true)' docs/agents/review-finding-calibration.json >/dev/null
if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
