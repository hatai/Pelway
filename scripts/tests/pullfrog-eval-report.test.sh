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
def execution(target_pr=11, repo="hatai/pelway-pullfrog-eval", run_id=None, **overrides):
    run_id = target_pr if run_id is None else run_id
    value = {"target_repo": repo, "target_pr": target_pr, "reviewed_base_sha": "b" * 40, "reviewed_head_sha": "c" * 40, "instructions_sha": "9" * 40, "action_version": "v0.1.166",
             "model_id": "glm-5.4", "taxonomy_version": "1", "run_url": f"https://github.com/{repo}/actions/runs/{run_id}", "started_at": "2026-12-10T12:00:00Z"}
    value.update(overrides)
    return value
def stage(input_tokens=250, output_tokens=50):
    return {"succeeded": True, "calls": 1, "input_tokens": input_tokens, "output_tokens": output_tokens}
def judge_stages():
    return {"expected": stage(), "match": stage()}
def case(case_id, expected, findings, **overrides):
    value = {"case_id": case_id, "source_pr": 586, "base_sha": "b" * 40, "head_sha": "c" * 40, "execution": execution(),
             "judge_stages": judge_stages(), "expected_findings": expected, "pullfrog_findings": findings}
    value.update(overrides)
    return value
def expected(fid, severity="major", cls="テスト不足", scoring="main"):
    return {"id": fid, "class": cls, "severity": severity, "scoring": scoring, "basis": f"basis {fid}"}
def finding(fid, cls="テスト不足", match=None, scoring="main"):
    return {"id": fid, "class": cls, "severity": "major", "scoring": scoring, "match_expected": match, "basis": f"basis {fid}"}
valid = {
    "schema_version": 1,
    "rubric_version": 1,
    "judge": {"model_id": "judge-model", "calls": 4, "input_tokens": 1000, "output_tokens": 200, "cost": "USD 0.01", "errors": []},
    "cases": [
        case("pr586-round1",
             [expected("e1"), expected("e2", severity="minor", cls="形式・様式"), expected("eaux", cls="設計", scoring="auxiliary")],
             [finding("p3", cls="範囲外", match="eaux", scoring="auxiliary"), finding("p1", match="e1"), finding("p2")], source_pr=586),
        case("pr662-round1", [expected("e3"), expected("e4")], [finding("p4", match="e4"), finding("p5", match="e4")],
             execution=execution(target_pr=12), source_pr=662),
    ],
}
def write(name, value):
    text = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False, indent=2) + "\n"
    (root / name).write_text(text, encoding="utf-8")
def main_execution(row):
    for item in row["cases"]:
        pr = item["source_pr"]
        item["execution"].update(target_repo="hatai/Pelway", target_pr=pr, run_url=f"https://github.com/hatai/Pelway/actions/runs/{1000 + pr}")
    return row
write("valid.json", valid)
valid_main = main_execution(json.loads(json.dumps(valid)))
write("valid-main.json", valid_main)
def runs_from(row, include_copy=False):
    value = {"schema_version": 1, "runs": [{"case_id": item["case_id"], "execution": json.loads(json.dumps(item["execution"]))} for item in row["cases"]]}
    if include_copy:
        value["copy_prs"] = [{"case_id": item["case_id"], "target_pr": item["execution"]["target_pr"]} for item in row["cases"]]
    return value
write("runs.json", runs_from(valid, include_copy=True))
write("runs-main.json", runs_from(valid_main))
write("runs-main-with-copy-map.json", runs_from(valid_main, include_copy=True))
runs_missing = runs_from(valid, include_copy=True)
runs_missing["runs"].pop(1)
write("runs-missing-case.json", runs_missing)
runs_mismatch = runs_from(valid, include_copy=True)
runs_mismatch["runs"][0]["execution"]["run_url"] = "https://github.com/hatai/pelway-pullfrog-eval/actions/runs/99"
write("runs-mismatch.json", runs_mismatch)
write("runs-no-copy-map.json", runs_from(valid))
wrong_reviewed_copy = json.loads(json.dumps(valid))
wrong_reviewed_copy["cases"][0]["execution"]["reviewed_head_sha"] = "d" * 40
write("wrong-reviewed-copy.json", wrong_reviewed_copy)
write("runs-wrong-reviewed-copy.json", runs_from(wrong_reviewed_copy, include_copy=True))
wrong_reviewed_main = main_execution(json.loads(json.dumps(valid)))
wrong_reviewed_main["cases"][0]["execution"]["reviewed_base_sha"] = "d" * 40
write("wrong-reviewed-main.json", wrong_reviewed_main)
write("runs-wrong-reviewed-main.json", runs_from(wrong_reviewed_main))
main_target_mismatch = main_execution(json.loads(json.dumps(valid)))
main_target_mismatch["cases"][0]["execution"]["target_pr"] = 12
write("main-target-mismatch.json", main_target_mismatch)
write("runs-main-target-mismatch.json", runs_from(main_target_mismatch))
swapped_copy = json.loads(json.dumps(valid))
swapped_copy["cases"][0]["execution"]["target_pr"] = 12
swapped_copy["cases"][1]["execution"]["target_pr"] = 11
write("swapped-copy-prs.json", swapped_copy)
runs_swapped_copy = runs_from(swapped_copy, include_copy=True)
runs_swapped_copy["copy_prs"] = [{"case_id": item["case_id"], "target_pr": item["execution"]["target_pr"]} for item in valid["cases"]]
write("runs-swapped-copy-prs.json", runs_swapped_copy)
write("cases.json", {"schema_version": 1, "cases": [
    {"case_id": "pr586-round1", "source_pr": 586, "base_sha": "b" * 40, "head_sha": "c" * 40},
    {"case_id": "pr662-round1", "source_pr": 662, "base_sha": "b" * 40, "head_sha": "c" * 40}]})
def variant(name, edit, start=None):
    row = json.loads(json.dumps(valid if start is None else start))
    edit(row)
    write(name, row)
variants = [
    ("bad-schema.json", "newer schemas are rejected", "schema_version must be integer 1", lambda row: row.__setitem__("schema_version", 2)),
    ("bool-schema.json", "boolean schemas are rejected", "schema_version must be integer 1", lambda row: row.__setitem__("schema_version", True)),
    ("float-rubric.json", "decimal rubric versions are rejected", "rubric_version must be integer 1", lambda row: row.__setitem__("rubric_version", 1.0)),
    ("missing-version.json", "missing action versions are rejected", "execution.action_version must be a non-empty string", lambda row: row["cases"][0]["execution"].pop("action_version")),
    ("wrong-action-version.json", "wrong action versions are rejected", "execution.action_version must be v0.1.166", lambda row: row["cases"][0]["execution"].__setitem__("action_version", "v0.1.165")),
    ("missing-target.json", "missing target PRs are rejected", "execution.target_pr must be a positive integer", lambda row: row["cases"][0]["execution"].pop("target_pr")),
    ("bad-started-at.json", "malformed start times are rejected", "execution.started_at must be ISO-8601", lambda row: row["cases"][0]["execution"].__setitem__("started_at", "not-a-time")),
    ("bad-target-repo.json", "malformed target repositories are rejected", "execution.target_repo must be OWNER/REPO", lambda row: row["cases"][0]["execution"].__setitem__("target_repo", "not a repo")),
    ("unsupported-target-repo.json", "unsupported target repositories are rejected", "execution.target_repo must be hatai/Pelway or hatai/pelway-pullfrog-eval", lambda row: row["cases"][0]["execution"].__setitem__("target_repo", "example/repo")),
    ("missing-instructions.json", "missing instructions SHAs are rejected", "execution.instructions_sha must be a non-empty string", lambda row: row["cases"][0]["execution"].pop("instructions_sha")),
    ("missing-reviewed-base.json", "missing reviewed base SHAs are rejected", "execution.reviewed_base_sha must be a non-empty string", lambda row: row["cases"][0]["execution"].pop("reviewed_base_sha")),
    ("bad-reviewed-head.json", "malformed reviewed head SHAs are rejected", "execution.reviewed_head_sha must be a 40-character lowercase hex SHA", lambda row: row["cases"][0]["execution"].__setitem__("reviewed_head_sha", "C" * 40)),
    ("bad-instructions.json", "malformed instructions SHAs are rejected", "execution.instructions_sha must be a 40-character lowercase hex SHA", lambda row: row["cases"][0]["execution"].__setitem__("instructions_sha", "A" * 40)),
    ("empty-model.json", "empty model ids are rejected", "execution.model_id must be a non-empty string", lambda row: row["cases"][0]["execution"].__setitem__("model_id", "")),
    ("wrong-model.json", "wrong model ids are rejected", "execution.model_id must be glm-5.4", lambda row: row["cases"][0]["execution"].__setitem__("model_id", "glm-5.3")),
    ("bad-taxonomy.json", "nonnumeric taxonomy versions are rejected", "execution.taxonomy_version must be 1", lambda row: row["cases"][0]["execution"].__setitem__("taxonomy_version", "v1")),
    ("wrong-taxonomy.json", "wrong taxonomy versions are rejected", "execution.taxonomy_version must be 1", lambda row: row["cases"][0]["execution"].__setitem__("taxonomy_version", "2")),
    ("http-run-url.json", "non-https run URLs are rejected", "execution.run_url must be a GitHub Actions run URL", lambda row: row["cases"][0]["execution"].__setitem__("run_url", "http://github.com/hatai/pelway-pullfrog-eval/actions/runs/11")),
    ("run-repo-mismatch.json", "run URLs outside the target repository are rejected", "execution.run_url must belong to target_repo", lambda row: row["cases"][0]["execution"].__setitem__("run_url", "https://github.com/hatai/Pelway/actions/runs/11")),
    ("duplicate-run.json", "reused run evidence is rejected", "execution.run_url duplicates the run used by pr586-round1", lambda row: row["cases"][1]["execution"].__setitem__("run_url", row["cases"][0]["execution"]["run_url"])),
    ("duplicate-target-pr.json", "reused target PRs are rejected", "execution.target_pr duplicates pr586-round1", lambda row: row["cases"][1]["execution"].__setitem__("target_pr", 11)),
    ("unknown-match.json", "matches outside expected findings are rejected", "refers to unknown expected finding: missing", lambda row: row["cases"][0]["pullfrog_findings"][0].__setitem__("match_expected", "missing")),
    ("missing-match-key.json", "missing match keys are rejected", "match_expected key is required", lambda row: row["cases"][0]["pullfrog_findings"][0].pop("match_expected")),
    ("duplicate-case.json", "duplicate case ids are rejected", "duplicate case_id: pr586-round1", lambda row: row["cases"][1].__setitem__("case_id", "pr586-round1")),
    ("unknown-case.json", "cases outside the fixed set are rejected", "case_id is not in the fixed evaluation set: pr999-round1", lambda row: row["cases"][1].__setitem__("case_id", "pr999-round1")),
    ("bad-class.json", "unknown finding classes are rejected", "class is unknown: 不明", lambda row: row["cases"][0]["expected_findings"][0].__setitem__("class", "不明")),
    ("bad-severity.json", "unknown severities are rejected", "severity is unknown: critical", lambda row: row["cases"][0]["expected_findings"][0].__setitem__("severity", "critical")),
    ("missing-basis.json", "empty judgment bases are rejected", "basis must be a non-empty string", lambda row: row["cases"][0]["pullfrog_findings"][0].__setitem__("basis", "")),
    ("missing-judge.json", "missing judge metadata is rejected", "judge must be an object", lambda row: row.pop("judge")),
    ("judge-error.json", "judge errors are rejected", "judge errors are cannot-judge results", lambda row: row["judge"].__setitem__("errors", ["judge returned invalid JSON"])),
    ("missing-case.json", "missing evaluation cases are rejected", "judgments are missing fixed evaluation cases: pr662-round1", lambda row: row["cases"].pop(1)),
    ("sha-mismatch.json", "case SHAs that differ from the fixed set are rejected", "does not match the fixed evaluation case: pr586-round1", lambda row: row["cases"][0].__setitem__("head_sha", "d" * 40)),
    ("missing-scoring.json", "missing scoring fields are rejected", "scoring must be main or auxiliary", lambda row: row["cases"][0]["expected_findings"][0].pop("scoring")),
    ("main-out-of-scope.json", "out-of-scope findings in main scoring are rejected", "class 範囲外 must have auxiliary scoring", lambda row: row["cases"][0]["pullfrog_findings"][0].__setitem__("scoring", "main")),
    ("scoring-mismatch.json", "matches with inconsistent scoring are rejected", "scoring does not match its expected finding", lambda row: row["cases"][0]["pullfrog_findings"][1].__setitem__("scoring", "auxiliary")),
    ("missing-judge-stages.json", "missing per-case judge records are rejected", "judge_stages must be an object", lambda row: row["cases"][0].pop("judge_stages")),
    ("missing-match-stage.json", "missing match-stage records are rejected", "judge_stages.match must be an object", lambda row: row["cases"][0]["judge_stages"].pop("match")),
    ("failed-stage.json", "unsuccessful judge stages are rejected", "judge_stages.expected.succeeded must be true", lambda row: row["cases"][0]["judge_stages"]["expected"].__setitem__("succeeded", False)),
    ("judge-calls-mismatch.json", "judge call totals must match case records", "judge.calls must equal the sum of case judge_stages", lambda row: row["judge"].__setitem__("calls", 3)),
    ("judge-tokens-mismatch.json", "judge token totals must match case records", "judge.input_tokens must equal the sum of case judge_stages", lambda row: row["judge"].__setitem__("input_tokens", 999)),
    ("judge-output-tokens-mismatch.json", "judge output token totals must match case records", "judge.output_tokens must equal the sum of case judge_stages", lambda row: row["judge"].__setitem__("output_tokens", 199)),
]
for spec in variants:
    variant(spec[0], spec[3], start=(spec[4] if len(spec) == 5 else None))
write("negative-cases.tsv", "".join("|".join(spec[:3]) + "\n" for spec in variants))
PY

run_report() {
  python3 -I "$TOOL" --cases "$ROOT/cases.json" --runs "$3" --judgments "$1" >"$2" 2>"$ROOT/stderr"
  return $?
}

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}

run_report "$ROOT/valid.json" "$ROOT/out.md" "$ROOT/runs.json"
rc=$?
check "valid judgments exit 0" test "$rc" -eq 0
run_report "$ROOT/valid-main.json" "$ROOT/out-main.md" "$ROOT/runs-main.json"
check "valid main-repo judgments exit 0" test "$?" -eq 0
check "renders precision and recall" bash -c 'grep -q "適合率: 0.500 (2/4)" "$1" && grep -q "再現率: 0.667 (2/3)" "$1"' _ "$ROOT/out.md"
check "renders false positives and misses" bash -c 'grep -q "誤検知: 2 件" "$1" && grep -q "重大な見落とし: 1 件" "$1"' _ "$ROOT/out.md"
check "renders per-case rows" bash -c 'grep -q "| pr586-round1 | 586 | hatai/pelway-pullfrog-eval#11 | 1 | 1 | 0 |" "$1" && grep -q "| pr662-round1 | 662 | hatai/pelway-pullfrog-eval#12 | 1 | 1 | 1 |" "$1"' _ "$ROOT/out.md"
check "renders execution versions" bash -c 'grep -q "instructions=9999999999999999999999999999999999999999" "$1" && grep -q "action=v0.1.166" "$1" && grep -q "model=glm-5.4" "$1" && grep -q "taxonomy=1" "$1"' _ "$ROOT/out.md"
check "renders judge cost separately" grep -q 'judge: model=judge-model calls=4 input_tokens=1000 output_tokens=200 cost=USD 0.01' "$ROOT/out.md"
check "out-of-scope auxiliary findings do not affect precision" grep -q '| p3 | 範囲外 | out-of-scope |' "$ROOT/out.md"
check "renders auxiliary records" bash -c 'grep -q "補助記録: 期待 1 件 / Pullfrog 1 件" "$1" && grep -q "| pr586-round1 | eaux | 設計 | major | basis eaux |" "$1"' _ "$ROOT/out.md"
run_report "$ROOT/valid.json" "$ROOT/out-second.md" "$ROOT/runs.json"
check "same input produces byte-identical markdown" cmp -s "$ROOT/out.md" "$ROOT/out-second.md"

while IFS='|' read -r file name reason; do
  run_report "$ROOT/$file" "$ROOT/${file%.json}.md" "$ROOT/runs.json"
  check "$name" test "$?" -ne 0
  check "$name reason" grep -qF "$reason" "$ROOT/stderr"
done < "$ROOT/negative-cases.tsv"

run_report "$ROOT/valid.json" "$ROOT/runs-missing.md" "$ROOT/runs-missing-case.json"
check "cases missing from run records are rejected" test "$?" -ne 0
check "cases missing from run records reason" grep -qF "has no execution record in runs: pr662-round1" "$ROOT/stderr"
run_report "$ROOT/valid.json" "$ROOT/runs-mismatch.md" "$ROOT/runs-mismatch.json"
check "execution records that differ from runs are rejected" test "$?" -ne 0
check "execution records that differ from runs reason" grep -qF "execution does not match the recorded run" "$ROOT/stderr"
run_report "$ROOT/valid.json" "$ROOT/no-copy-map.md" "$ROOT/runs-no-copy-map.json"
check "copy mode without a copy PR mapping is rejected" test "$?" -ne 0
check "copy mode without a copy PR mapping reason" grep -qF "runs.copy_prs is required for hatai/pelway-pullfrog-eval" "$ROOT/stderr"
run_report "$ROOT/wrong-reviewed-copy.json" "$ROOT/wrong-reviewed-copy.md" "$ROOT/runs-wrong-reviewed-copy.json"
check "copy runs for the wrong reviewed head are rejected" test "$?" -ne 0
check "copy runs for the wrong reviewed head reason" grep -qF "execution.reviewed_head_sha must match the fixed evaluation case head_sha" "$ROOT/stderr"
run_report "$ROOT/wrong-reviewed-main.json" "$ROOT/wrong-reviewed-main.md" "$ROOT/runs-wrong-reviewed-main.json"
check "main runs for the wrong reviewed base are rejected" test "$?" -ne 0
check "main runs for the wrong reviewed base reason" grep -qF "execution.reviewed_base_sha must match the fixed evaluation case base_sha" "$ROOT/stderr"
run_report "$ROOT/main-target-mismatch.json" "$ROOT/main-target-mismatch.md" "$ROOT/runs-main-target-mismatch.json"
check "main-repo target PR mismatches are rejected" test "$?" -ne 0
check "main-repo target PR mismatches are rejected reason" grep -qF "execution.target_pr must match source_pr for hatai/Pelway" "$ROOT/stderr"
run_report "$ROOT/valid-main.json" "$ROOT/main-with-copy-map.md" "$ROOT/runs-main-with-copy-map.json"
check "main runs with a copy PR mapping are rejected" test "$?" -ne 0
check "main runs with a copy PR mapping reason" grep -qF "runs.copy_prs is only valid for hatai/pelway-pullfrog-eval" "$ROOT/stderr"
run_report "$ROOT/swapped-copy-prs.json" "$ROOT/swapped-copy-prs.md" "$ROOT/runs-swapped-copy-prs.json"
check "swapped copy PR assignments are rejected" test "$?" -ne 0
check "swapped copy PR assignments reason" grep -qF "execution.target_pr does not match the copy PR mapping" "$ROOT/stderr"

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
