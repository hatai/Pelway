#!/usr/bin/env bash
# scripts/pullfrog-eval-report のテスト（Issue #1030）。LLM 判定 JSON から、
# 適合率・再現率・版の記録を決定的に検査し、Markdown を生成することを確かめる。
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()
TOOL="$REPO/scripts/pullfrog-eval-report"

python3 - "$ROOT" <<'PY'
import json
import pathlib
import sys
root = pathlib.Path(sys.argv[1])
def execution(**overrides):
    value = {
        "target_repo": "hatai/pelway-pullfrog-eval",
        "target_pr": 11,
        "instructions_sha": "9" * 40,
        "action_version": "v0.1.166",
        "model_id": "glm-5.4",
        "taxonomy_version": "1",
        "run_url": "https://github.com/hatai/Pelway-shadow/actions/runs/1",
        "started_at": "2026-12-10T12:00:00Z",
    }
    value.update(overrides)
    return value
def case(case_id, expected, findings, **overrides):
    value = {
        "case_id": case_id,
        "source_pr": 586,
        "base_sha": "b" * 40,
        "head_sha": "c" * 40,
        "execution": execution(),
        "expected_findings": expected,
        "pullfrog_findings": findings,
    }
    value.update(overrides)
    return value
def expected(fid, severity="major", cls="テスト不足", scoring="main"):
    return {"id": fid, "class": cls, "severity": severity, "scoring": scoring, "basis": f"basis {fid}"}
def finding(fid, cls="テスト不足", match=None, scoring="main"):
    return {"id": fid, "class": cls, "severity": "major", "scoring": scoring, "match_expected": match, "basis": f"basis {fid}"}
valid = {
    "schema_version": 1,
    "rubric_version": 1,
    "judge": {"model_id": "judge-model", "calls": 2, "input_tokens": 1000, "output_tokens": 200, "cost": "USD 0.01", "errors": []},
    "cases": [
        case(
            "pr586-round1",
            [expected("e1"), expected("e2", severity="minor", cls="形式・様式"), expected("eaux", cls="設計", scoring="auxiliary")],
            [finding("p3", cls="範囲外", match="eaux", scoring="auxiliary"), finding("p1", match="e1"), finding("p2")],
            source_pr=586,
        ),
        case(
            "pr662-round1",
            [expected("e3"), expected("e4")],
            [finding("p4", match="e4"), finding("p5", match="e4")],
            execution=execution(target_pr=12),
            source_pr=662,
        ),
    ],
}
def write(name, value):
    if isinstance(value, str):
        text = value
    else:
        text = json.dumps(value, ensure_ascii=False, indent=2) + "\n"
    (root / name).write_text(text, encoding="utf-8")
write("valid.json", valid)
write("cases.json", {
    "schema_version": 1,
    "cases": [
        {"case_id": "pr586-round1", "source_pr": 586, "base_sha": "b" * 40, "head_sha": "c" * 40},
        {"case_id": "pr662-round1", "source_pr": 662, "base_sha": "b" * 40, "head_sha": "c" * 40},
    ],
})
def variant(name, edit):
    row = json.loads(json.dumps(valid))
    edit(row)
    write(name, row)
variant("bad-schema.json", lambda row: row.__setitem__("schema_version", 2))
variant("missing-version.json", lambda row: row["cases"][0]["execution"].pop("action_version"))
variant("missing-target.json", lambda row: row["cases"][0]["execution"].pop("target_pr"))
variant("bad-started-at.json", lambda row: row["cases"][0]["execution"].__setitem__("started_at", "not-a-time"))
variant("bad-target-repo.json", lambda row: row["cases"][0]["execution"].__setitem__("target_repo", "not a repo"))
variant("unknown-match.json", lambda row: row["cases"][0]["pullfrog_findings"][0].__setitem__("match_expected", "missing"))
variant("duplicate-case.json", lambda row: row["cases"][1].__setitem__("case_id", "pr586-round1"))
variant("bad-class.json", lambda row: row["cases"][0]["expected_findings"][0].__setitem__("class", "不明"))
variant("bad-severity.json", lambda row: row["cases"][0]["expected_findings"][0].__setitem__("severity", "critical"))
variant("missing-basis.json", lambda row: row["cases"][0]["pullfrog_findings"][0].__setitem__("basis", ""))
variant("missing-judge.json", lambda row: row.pop("judge"))
variant("judge-error.json", lambda row: row["judge"].__setitem__("errors", ["judge returned invalid JSON"]))
variant("missing-case.json", lambda row: row["cases"].pop(1))
variant("sha-mismatch.json", lambda row: row["cases"][0].__setitem__("head_sha", "d" * 40))
variant("missing-scoring.json", lambda row: row["cases"][0]["expected_findings"][0].pop("scoring"))
variant("main-out-of-scope.json", lambda row: row["cases"][0]["pullfrog_findings"][0].__setitem__("scoring", "main"))
variant("scoring-mismatch.json", lambda row: row["cases"][0]["pullfrog_findings"][1].__setitem__("scoring", "auxiliary"))
PY

run_report() {
  python3 -I "$TOOL" --cases "$ROOT/cases.json" --judgments "$1" >"$2" 2>"$ROOT/stderr"
  return $?
}

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}

run_report "$ROOT/valid.json" "$ROOT/out.md"
rc=$?
check "valid judgments exit 0" test "$rc" -eq 0
check "renders precision and recall" bash -c 'grep -q "適合率: 0.500 (2/4)" "$1" && grep -q "再現率: 0.667 (2/3)" "$1"' _ "$ROOT/out.md"
check "renders false positives and misses" bash -c 'grep -q "誤検知: 2 件" "$1" && grep -q "重大な見落とし: 1 件" "$1"' _ "$ROOT/out.md"
check "renders per-case rows" bash -c 'grep -q "| pr586-round1 | 586 | hatai/pelway-pullfrog-eval#11 | 1 | 1 | 0 |" "$1" && grep -q "| pr662-round1 | 662 | hatai/pelway-pullfrog-eval#12 | 1 | 1 | 1 |" "$1"' _ "$ROOT/out.md"
check "renders execution versions" bash -c 'grep -q "instructions=9999999999999999999999999999999999999999" "$1" && grep -q "action=v0.1.166" "$1" && grep -q "model=glm-5.4" "$1" && grep -q "taxonomy=1" "$1"' _ "$ROOT/out.md"
check "renders judge cost separately" grep -q 'judge: model=judge-model calls=2 input_tokens=1000 output_tokens=200 cost=USD 0.01' "$ROOT/out.md"
check "out-of-scope auxiliary findings do not affect precision" grep -q '| p3 | 範囲外 | out-of-scope |' "$ROOT/out.md"
check "renders auxiliary records" bash -c 'grep -q "補助記録: 期待 1 件 / Pullfrog 1 件" "$1" && grep -q "| pr586-round1 | eaux | 設計 | major | basis eaux |" "$1"' _ "$ROOT/out.md"
run_report "$ROOT/valid.json" "$ROOT/out-second.md"
check "same input produces byte-identical markdown" cmp -s "$ROOT/out.md" "$ROOT/out-second.md"

while IFS='|' read -r file name; do
  run_report "$ROOT/$file" "$ROOT/${file%.json}.md"
  check "$name" test "$?" -ne 0
done <<'CASES'
bad-schema.json|newer schemas are rejected
missing-version.json|missing action versions are rejected
missing-target.json|missing target PRs are rejected
bad-started-at.json|malformed start times are rejected
bad-target-repo.json|malformed target repositories are rejected
unknown-match.json|matches outside expected findings are rejected
duplicate-case.json|duplicate case ids are rejected
bad-class.json|unknown finding classes are rejected
bad-severity.json|unknown severities are rejected
missing-basis.json|empty judgment bases are rejected
missing-judge.json|missing judge metadata is rejected
judge-error.json|judge errors are rejected
missing-case.json|missing evaluation cases are rejected
sha-mismatch.json|case SHAs that differ from the fixed set are rejected
missing-scoring.json|missing scoring fields are rejected
main-out-of-scope.json|out-of-scope findings in main scoring are rejected
scoring-mismatch.json|matches with inconsistent scoring are rejected
CASES

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
