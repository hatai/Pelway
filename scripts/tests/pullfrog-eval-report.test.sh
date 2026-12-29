#!/usr/bin/env bash
# scripts/pullfrog-eval-report のテスト（Issue #1030）。LLM 判定 JSON から、
# 適合率・再現率・版の記録を決定的に検査し、Markdown を生成することを確かめる。
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
TEST_REPO="$ROOT/repo"
for path in \
  scripts/pullfrog-eval-report \
  docs/research/pullfrog-shadow-operations.md \
  docs/research/pullfrog-replay-rubric.md \
  docs/research/pullfrog-replay-rubric-v2.md \
  docs/research/pullfrog-replay-rubric-v3-delta.md; do
  mkdir -p "$TEST_REPO/$(dirname "$path")"
  if ! cp "$REPO/$path" "$TEST_REPO/$path"; then
    echo "FAIL test fixture copy: $path"
    exit 1
  fi
done
failures=()
TOOL="$TEST_REPO/scripts/pullfrog-eval-report"
python3 - "$ROOT" "$TEST_REPO" <<'PY'
import hashlib
import json
import pathlib
import re
import sys
root = pathlib.Path(sys.argv[1])
repo = pathlib.Path(sys.argv[2])
table_re = re.compile(r"^\| #(\d+) \| `([0-9a-f]{40})` \| `([0-9a-f]{40})` \|")
fixed_rows = []
for line in (repo / "docs/research/pullfrog-shadow-operations.md").read_text(encoding="utf-8").splitlines():
    match = table_re.match(line)
    if match:
        source_pr = int(match.group(1))
        fixed_rows.append({"case_id": f"pr{source_pr}", "source_pr": source_pr, "base_sha": match.group(2), "head_sha": match.group(3)})
if len(fixed_rows) != 35:
    raise SystemExit("fixed table parse failed")
def output_hash(case_id):
    return hashlib.sha256(("pullfrog-output:" + case_id).encode()).hexdigest()
def canonical_expected_hash(rows):
    normalized = sorted(rows, key=lambda item: item["id"])
    canonical = json.dumps(normalized, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()
def execution(fixed, index, target_pr=None, repo_name="hatai/pelway-pullfrog-eval", run_id=None, **overrides):
    target_pr = (10 + index) if target_pr is None else target_pr
    run_id = target_pr if run_id is None else run_id
    value = {"target_repo": repo_name, "target_pr": target_pr, "reviewed_base_sha": fixed["base_sha"], "reviewed_head_sha": fixed["head_sha"],
             "output_evidence_sha256": output_hash(fixed["case_id"]), "instructions_sha": "9" * 40, "action_version": "v0.1.166",
             "model_id": "glm-5.4", "taxonomy_version": "1", "run_url": f"https://github.com/{repo_name}/actions/runs/{run_id}", "run_attempt": 1, "started_at": "2026-12-10T12:00:00Z"}
    value.update(overrides)
    return value
def stage(case_id, match=False, input_tokens=250, output_tokens=50):
    value = {"succeeded": True, "calls": 1, "input_tokens": input_tokens, "output_tokens": output_tokens}
    if match:
        value["output_evidence_sha256"] = output_hash(case_id)
    return value
def judge_stages(case_id):
    return {"expected": stage(case_id), "match": stage(case_id, match=True)}
def case(fixed, index, expected=None, findings=None, **overrides):
    expected_rows = expected or []
    execution_value = execution(fixed, index)
    stages = judge_stages(fixed["case_id"])
    stages["match"]["run_url"] = execution_value["run_url"]
    stages["match"]["run_attempt"] = execution_value["run_attempt"]
    stages["match"]["expected_sha256"] = canonical_expected_hash(expected_rows)
    value = {"case_id": fixed["case_id"], "source_pr": fixed["source_pr"], "base_sha": fixed["base_sha"], "head_sha": fixed["head_sha"],
             "execution": execution_value, "judge_stages": stages,
             "expected_findings": expected_rows, "pullfrog_findings": findings or []}
    value.update(overrides)
    return value
def expected(fid, severity="major", cls="テスト不足", scoring="main"):
    return {"id": fid, "class": cls, "severity": severity, "scoring": scoring, "basis": f"basis {fid}"}
def finding(fid, cls="テスト不足", match=None, scoring="main"):
    return {"id": fid, "class": cls, "severity": "major", "scoring": scoring, "match_expected": match, "basis": f"basis {fid}"}
case_rows = []
for index, fixed in enumerate(fixed_rows, 1):
    if fixed["case_id"] == "pr586":
        row = case(fixed, index, [expected("e1"), expected("e2", severity="minor", cls="形式・様式"), expected("eaux", cls="設計", scoring="auxiliary")],
                   [finding("p3", cls="範囲外", match="eaux", scoring="auxiliary"), finding("p1", match="e1"), finding("p2")])
    elif fixed["case_id"] == "pr662":
        row = case(fixed, index, [expected("e3"), expected("e4")], [finding("p4", match="e4"), finding("p5", match="e4")])
    else:
        row = case(fixed, index)
    case_rows.append(row)
valid = {"schema_version": 1, "rubric_version": 1,
         "judge": {"model_id": "judge-model", "calls": 2 * len(case_rows), "input_tokens": 500 * len(case_rows), "output_tokens": 100 * len(case_rows), "cost": "USD 0.01", "errors": []},
         "cases": case_rows}
def write(name, value):
    text = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False, indent=2) + "\n"
    (root / name).write_text(text, encoding="utf-8")
def copy_row(row):
    return json.loads(json.dumps(row))
def main_execution(row):
    for item in row["cases"]:
        pr = item["source_pr"]
        run_url = f"https://github.com/hatai/Pelway/actions/runs/{100000 + pr}"
        item["execution"].update(target_repo="hatai/Pelway", target_pr=pr, run_url=run_url)
        item["judge_stages"]["match"]["run_url"] = run_url
    return row
write("valid.json", valid)
valid_v2 = copy_row(valid)
valid_v2["rubric_version"] = 2
for item in valid_v2["cases"]:
    item["execution"]["action_version"] = "v0.1.187"
write("valid-v2.json", valid_v2)
valid_v3 = copy_row(valid)
valid_v3["rubric_version"] = 3
for item in valid_v3["cases"]:
    item["execution"]["action_version"] = "v0.1.189"
write("valid-v3.json", valid_v3)
valid_v4 = copy_row(valid)
valid_v4["rubric_version"] = 4
write("valid-v4.json", valid_v4)
valid_main = main_execution(copy_row(valid))
write("valid-main.json", valid_main)
reordered_expected = copy_row(valid)
reordered_expected["cases"][0]["expected_findings"].reverse()
write("reordered-expected.json", reordered_expected)
def runs_from(row, include_copy=False):
    value = {"schema_version": 1, "runs": [{"case_id": item["case_id"], "execution": copy_row(item["execution"])} for item in row["cases"]]}
    if include_copy:
        value["copy_prs"] = [{"case_id": item["case_id"], "target_pr": item["execution"]["target_pr"]} for item in row["cases"]]
    return value
write("runs.json", runs_from(valid, include_copy=True))
write("runs-v2.json", runs_from(valid_v2, include_copy=True))
write("runs-v3.json", runs_from(valid_v3, include_copy=True))
write("runs-main.json", runs_from(valid_main))
write("runs-main-with-copy-map.json", runs_from(valid_main, include_copy=True))
runs_missing = runs_from(valid, include_copy=True)
runs_missing["runs"].pop(1)
write("runs-missing-case.json", runs_missing)
runs_mismatch = runs_from(valid, include_copy=True)
runs_mismatch["runs"][0]["execution"]["run_url"] = "https://github.com/hatai/pelway-pullfrog-eval/actions/runs/99"
write("runs-mismatch.json", runs_mismatch)
write("runs-no-copy-map.json", runs_from(valid))
wrong_reviewed_copy = copy_row(valid)
wrong_reviewed_copy["cases"][0]["execution"]["reviewed_head_sha"] = "d" * 40
write("wrong-reviewed-copy.json", wrong_reviewed_copy)
write("runs-wrong-reviewed-copy.json", runs_from(wrong_reviewed_copy, include_copy=True))
wrong_reviewed_main = main_execution(copy_row(valid))
wrong_reviewed_main["cases"][0]["execution"]["reviewed_base_sha"] = "d" * 40
write("wrong-reviewed-main.json", wrong_reviewed_main)
write("runs-wrong-reviewed-main.json", runs_from(wrong_reviewed_main))
main_target_mismatch = main_execution(copy_row(valid))
main_target_mismatch["cases"][0]["execution"]["target_pr"] = 12
write("main-target-mismatch.json", main_target_mismatch)
write("runs-main-target-mismatch.json", runs_from(main_target_mismatch))
swapped_copy = copy_row(valid)
swapped_copy["cases"][0]["execution"]["target_pr"] = 12
swapped_copy["cases"][1]["execution"]["target_pr"] = 11
write("swapped-copy-prs.json", swapped_copy)
runs_swapped_copy = runs_from(swapped_copy, include_copy=True)
runs_swapped_copy["copy_prs"] = [{"case_id": item["case_id"], "target_pr": item["execution"]["target_pr"]} for item in valid["cases"]]
write("runs-swapped-copy-prs.json", runs_swapped_copy)
same_output_new_run = copy_row(valid)
same_output_new_run["cases"][0]["execution"]["run_url"] = "https://github.com/hatai/pelway-pullfrog-eval/actions/runs/999"
write("same-output-new-run.json", same_output_new_run)
write("runs-same-output-new-run.json", runs_from(same_output_new_run, include_copy=True))
same_output_new_attempt = copy_row(valid)
same_output_new_attempt["cases"][0]["execution"]["run_attempt"] = 2
write("same-output-new-attempt.json", same_output_new_attempt)
write("runs-same-output-new-attempt.json", runs_from(same_output_new_attempt, include_copy=True))
def same_id_different_expected(row):
    finding = row["cases"][0]["expected_findings"][0]
    finding["class"] = "設計"
    finding["basis"] = "basis for a different defect"
aligned_wrong_fixed = copy_row(valid)
aligned_wrong_fixed["cases"][0]["head_sha"] = "d" * 40
aligned_wrong_fixed["cases"][0]["execution"]["reviewed_head_sha"] = "d" * 40
write("aligned-wrong-fixed-head.json", aligned_wrong_fixed)
write("runs-aligned-wrong-fixed-head.json", runs_from(aligned_wrong_fixed, include_copy=True))
def variant(name, edit, start=None):
    row = copy_row(valid if start is None else start)
    edit(row)
    write(name, row)
variants = [
    ("bad-schema.json", "newer schemas are rejected", "schema_version must be integer 1", lambda row: row.__setitem__("schema_version", 2)), ("bool-schema.json", "boolean schemas are rejected", "schema_version must be integer 1", lambda row: row.__setitem__("schema_version", True)),
    ("float-rubric.json", "decimal rubric versions are rejected", "rubric_version must be integer 1", lambda row: row.__setitem__("rubric_version", 1.0)), ("missing-version.json", "missing action versions are rejected", "execution.action_version must be a non-empty string", lambda row: row["cases"][0]["execution"].pop("action_version")),
    ("wrong-action-version.json", "wrong action versions are rejected", "execution.action_version must be v0.1.166", lambda row: row["cases"][0]["execution"].__setitem__("action_version", "v0.1.165")), ("missing-target.json", "missing target PRs are rejected", "execution.target_pr must be a positive integer", lambda row: row["cases"][0]["execution"].pop("target_pr")),
    ("bad-started-at.json", "malformed start times are rejected", "execution.started_at must be ISO-8601", lambda row: row["cases"][0]["execution"].__setitem__("started_at", "not-a-time")), ("missing-run-attempt.json", "missing run attempts are rejected", "execution.run_attempt must be a positive integer", lambda row: row["cases"][0]["execution"].pop("run_attempt")),
    ("bad-target-repo.json", "malformed target repositories are rejected", "execution.target_repo must be OWNER/REPO", lambda row: row["cases"][0]["execution"].__setitem__("target_repo", "not a repo")),
    ("unsupported-target-repo.json", "unsupported target repositories are rejected", "execution.target_repo must be hatai/Pelway or hatai/pelway-pullfrog-eval", lambda row: row["cases"][0]["execution"].__setitem__("target_repo", "example/repo")), ("missing-instructions.json", "missing instructions SHAs are rejected", "execution.instructions_sha must be a non-empty string", lambda row: row["cases"][0]["execution"].pop("instructions_sha")),
    ("missing-reviewed-base.json", "missing reviewed base SHAs are rejected", "execution.reviewed_base_sha must be a non-empty string", lambda row: row["cases"][0]["execution"].pop("reviewed_base_sha")), ("bad-reviewed-head.json", "malformed reviewed head SHAs are rejected", "execution.reviewed_head_sha must be a 40-character lowercase hex SHA", lambda row: row["cases"][0]["execution"].__setitem__("reviewed_head_sha", "C" * 40)),
    ("missing-output-evidence.json", "missing output evidence hashes are rejected", "execution.output_evidence_sha256 must be a non-empty string", lambda row: row["cases"][0]["execution"].pop("output_evidence_sha256")), ("bad-instructions.json", "malformed instructions SHAs are rejected", "execution.instructions_sha must be a 40-character lowercase hex SHA", lambda row: row["cases"][0]["execution"].__setitem__("instructions_sha", "A" * 40)),
    ("empty-model.json", "empty model ids are rejected", "execution.model_id must be a non-empty string", lambda row: row["cases"][0]["execution"].__setitem__("model_id", "")), ("wrong-model.json", "wrong model ids are rejected", "execution.model_id must be glm-5.4", lambda row: row["cases"][0]["execution"].__setitem__("model_id", "glm-5.3")),
    ("bad-taxonomy.json", "nonnumeric taxonomy versions are rejected", "execution.taxonomy_version must be 1", lambda row: row["cases"][0]["execution"].__setitem__("taxonomy_version", "v1")), ("wrong-taxonomy.json", "wrong taxonomy versions are rejected", "execution.taxonomy_version must be 1", lambda row: row["cases"][0]["execution"].__setitem__("taxonomy_version", "2")),
    ("http-run-url.json", "non-https run URLs are rejected", "execution.run_url must be a GitHub Actions run URL", lambda row: row["cases"][0]["execution"].__setitem__("run_url", "http://github.com/hatai/pelway-pullfrog-eval/actions/runs/11")), ("run-repo-mismatch.json", "run URLs outside the target repository are rejected", "execution.run_url must belong to target_repo", lambda row: row["cases"][0]["execution"].__setitem__("run_url", "https://github.com/hatai/Pelway/actions/runs/11")),
    ("duplicate-run.json", "reused run evidence is rejected", "execution.run_url duplicates the run used by pr586", lambda row: row["cases"][1]["execution"].__setitem__("run_url", row["cases"][0]["execution"]["run_url"])), ("duplicate-target-pr.json", "reused target PRs are rejected", "execution.target_pr duplicates pr586", lambda row: row["cases"][1]["execution"].__setitem__("target_pr", 11)),
    ("unknown-match.json", "matches outside expected findings are rejected", "refers to unknown expected finding: missing", lambda row: row["cases"][0]["pullfrog_findings"][0].__setitem__("match_expected", "missing")), ("missing-match-key.json", "missing match keys are rejected", "match_expected key is required", lambda row: row["cases"][0]["pullfrog_findings"][0].pop("match_expected")),
    ("duplicate-case.json", "duplicate case ids are rejected", "duplicate case_id: pr586", lambda row: row["cases"][1].__setitem__("case_id", "pr586")), ("unknown-case.json", "cases outside the fixed set are rejected", "case_id is not in the fixed evaluation set: pr999", lambda row: row["cases"][1].__setitem__("case_id", "pr999")),
    ("bad-class.json", "unknown finding classes are rejected", "class is unknown: 不明", lambda row: row["cases"][0]["expected_findings"][0].__setitem__("class", "不明")), ("bad-severity.json", "unknown severities are rejected", "severity is unknown: critical", lambda row: row["cases"][0]["expected_findings"][0].__setitem__("severity", "critical")),
    ("missing-basis.json", "empty judgment bases are rejected", "basis must be a non-empty string", lambda row: row["cases"][0]["pullfrog_findings"][0].__setitem__("basis", "")), ("missing-judge.json", "missing judge metadata is rejected", "judge must be an object", lambda row: row.pop("judge")),
    ("judge-error.json", "judge errors are rejected", "judge errors are cannot-judge results", lambda row: row["judge"].__setitem__("errors", ["judge returned invalid JSON"])), ("missing-case.json", "missing evaluation cases are rejected", "judgments are missing fixed evaluation cases: pr662", lambda row: row["cases"].pop(1)),
    ("sha-mismatch.json", "case SHAs that differ from the fixed set are rejected", "does not match the fixed evaluation case: pr586", lambda row: row["cases"][0].__setitem__("head_sha", "d" * 40)), ("missing-scoring.json", "missing scoring fields are rejected", "scoring must be main or auxiliary", lambda row: row["cases"][0]["expected_findings"][0].pop("scoring")),
    ("main-out-of-scope.json", "out-of-scope findings in main scoring are rejected", "class 範囲外 must have auxiliary scoring", lambda row: row["cases"][0]["pullfrog_findings"][0].__setitem__("scoring", "main")), ("scoring-mismatch.json", "matches with inconsistent scoring are rejected", "scoring does not match its expected finding", lambda row: row["cases"][0]["pullfrog_findings"][1].__setitem__("scoring", "auxiliary")),
    ("missing-judge-stages.json", "missing per-case judge records are rejected", "judge_stages must be an object", lambda row: row["cases"][0].pop("judge_stages")), ("missing-match-stage.json", "missing match-stage records are rejected", "judge_stages.match must be an object", lambda row: row["cases"][0]["judge_stages"].pop("match")),
    ("missing-match-output.json", "missing match-stage output hashes are rejected", "judge_stages.match.output_evidence_sha256 must be a non-empty string", lambda row: row["cases"][0]["judge_stages"]["match"].pop("output_evidence_sha256")), ("stale-output-judgment.json", "judgments reused across runs are rejected", "judge_stages.match.output_evidence_sha256 must match execution.output_evidence_sha256", lambda row: row["cases"][0]["judge_stages"]["match"].__setitem__("output_evidence_sha256", "0" * 64)),
    ("missing-match-run-url.json", "missing match-stage execution identifiers are rejected", "judge_stages.match.run_url must be a non-empty string", lambda row: row["cases"][0]["judge_stages"]["match"].pop("run_url")), ("missing-match-run-attempt.json", "missing match-stage run attempts are rejected", "judge_stages.match.run_attempt must be a positive integer", lambda row: row["cases"][0]["judge_stages"]["match"].pop("run_attempt")),
    ("missing-expected-hash.json", "missing expected-finding hashes are rejected", "judge_stages.match.expected_sha256 must be a non-empty string", lambda row: row["cases"][0]["judge_stages"]["match"].pop("expected_sha256")),
    ("stale-expected-hash.json", "stale expected-finding hashes are rejected", "judge_stages.match.expected_sha256 must match the canonical expected_findings hash", lambda row: row["cases"][0]["judge_stages"]["match"].__setitem__("expected_sha256", "0" * 64)), ("same-id-different-expected.json", "matches reused after the same id is assigned to a different defect are rejected", "judge_stages.match.expected_sha256 must match the canonical expected_findings hash", same_id_different_expected),
    ("failed-stage.json", "unsuccessful judge stages are rejected", "judge_stages.expected.succeeded must be true", lambda row: row["cases"][0]["judge_stages"]["expected"].__setitem__("succeeded", False)), ("judge-calls-mismatch.json", "judge call totals must match case records", "judge.calls must equal the sum of case judge_stages", lambda row: row["judge"].__setitem__("calls", 3)),
    ("judge-tokens-mismatch.json", "judge token totals must match case records", "judge.input_tokens must equal the sum of case judge_stages", lambda row: row["judge"].__setitem__("input_tokens", 999)), ("judge-output-tokens-mismatch.json", "judge output token totals must match case records", "judge.output_tokens must equal the sum of case judge_stages", lambda row: row["judge"].__setitem__("output_tokens", 199)),
]
for spec in variants:
    variant(spec[0], spec[3])
write("negative-cases.tsv", "".join("|".join(spec[:3]) + "\n" for spec in variants))
PY
run_report() {
  local action_version="${4:-v0.1.166}" rubric_version="${5:-1}" model_id="${6:-glm-5.4}" taxonomy_version="${7:-1}"
  python3 -I "$TOOL" --runs "$3" --judgments "$1" \
    --action-version "$action_version" --rubric-version "$rubric_version" \
    --model-id "$model_id" --taxonomy-version "$taxonomy_version" \
    >"$2" 2>"$ROOT/stderr"
  return $?
}
check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
expect_fail() {
  local name="$1" reason="$2" judgments="$3" runs="$4"
  shift 4
  run_report "$ROOT/$judgments" "$ROOT/${judgments%.json}.md" "$ROOT/$runs" "$@"
  check "$name" test "$?" -ne 0
  check "$name reason" grep -qF "$reason" "$ROOT/stderr"
}
run_report "$ROOT/valid.json" "$ROOT/out.md" "$ROOT/runs.json"
rc=$?
check "valid judgments exit 0" test "$rc" -eq 0
run_report "$ROOT/valid-main.json" "$ROOT/out-main.md" "$ROOT/runs-main.json"
check "valid main-repo judgments exit 0" test "$?" -eq 0
run_report "$ROOT/valid-v2.json" "$ROOT/out-v2.md" "$ROOT/runs-v2.json" v0.1.187 2
check "rubric v2 judgments with measured action version exit 0" test "$?" -eq 0
run_report "$ROOT/valid-v3.json" "$ROOT/out-v3.md" "$ROOT/runs-v3.json" v0.1.189 3
check "rubric v3 judgments with measured action version exit 0" test "$?" -eq 0
check "renders explicit measured action version" grep -q "action=v0.1.189" "$ROOT/out-v3.md"
run_report "$ROOT/reordered-expected.json" "$ROOT/out-reordered.md" "$ROOT/runs.json"
check "reordered expected findings keep the canonical hash" test "$?" -eq 0
check "renders precision and recall" bash -c 'grep -q "適合率: 0.500 (2/4)" "$1" && grep -q "再現率: 0.667 (2/3)" "$1"' _ "$ROOT/out.md"
check "renders false positives and misses" bash -c 'grep -q "誤検知: 2 件" "$1" && grep -q "重大な見落とし: 1 件" "$1"' _ "$ROOT/out.md"
check "renders per-case rows" bash -c 'grep -q "| pr586 | 586 | hatai/pelway-pullfrog-eval#11 | 1 | 1 | 0 |" "$1" && grep -q "| pr662 | 662 | hatai/pelway-pullfrog-eval#12 | 1 | 1 | 1 |" "$1"' _ "$ROOT/out.md"
check "renders execution versions" bash -c 'grep -q "instructions=9999999999999999999999999999999999999999" "$1" && grep -q "action=v0.1.166" "$1" && grep -q "model=glm-5.4" "$1" && grep -q "taxonomy=1" "$1"' _ "$ROOT/out.md"
check "renders run attempts" grep -q "| https://github.com/hatai/pelway-pullfrog-eval/actions/runs/11 | 1 | 2026-12-10T12:00:00Z |" "$ROOT/out.md"
check "renders judge cost separately" grep -q 'judge: model=judge-model calls=70 input_tokens=17500 output_tokens=3500 cost=USD 0.01' "$ROOT/out.md"
check "out-of-scope auxiliary findings do not affect precision" grep -q '| p3 | 範囲外 | out-of-scope |' "$ROOT/out.md"
check "renders auxiliary records" bash -c 'grep -q "補助記録: 期待 1 件 / Pullfrog 1 件" "$1" && grep -q "| pr586 | eaux | 設計 | major | basis eaux |" "$1"' _ "$ROOT/out.md"
run_report "$ROOT/valid.json" "$ROOT/out-second.md" "$ROOT/runs.json"
check "same input produces byte-identical markdown" cmp -s "$ROOT/out.md" "$ROOT/out-second.md"
python3 -I "$TOOL" --runs "$ROOT/runs.json" --judgments "$ROOT/valid.json" >"$ROOT/out-noargs.md" 2>"$ROOT/stderr-noargs"
check "execution metadata arguments are required" test "$?" -ne 0
check "missing metadata arguments name the required option" grep -q -- "--action-version" "$ROOT/stderr-noargs"
check "rubric v2 artifact is frozen in the repository" bash -c 'test "$(sha256sum "$1" | cut -d" " -f1)" = 5b1cfca34e0d9fe891442b62dc8c42bcae9931809c4ca88f594260470dfcdeaa' _ "$TEST_REPO/docs/research/pullfrog-replay-rubric-v2.md"
check "rubric v3 addendum is frozen in the repository" bash -c 'test "$(sha256sum "$1" | cut -d" " -f1)" = 3e25d5d8f7e417e22cd20862e96d0c47be892e9ace1b3fa7ea5d6f8c4f13914b' _ "$TEST_REPO/docs/research/pullfrog-replay-rubric-v3-delta.md"
if ! printf '# draft rubric v4\n' >"$TEST_REPO/docs/research/pullfrog-replay-rubric-v4.md"; then
  echo "FAIL test fixture write: docs/research/pullfrog-replay-rubric-v4.md"
  exit 1
fi
expect_fail "unregistered rubric versions are rejected even when a local file exists" "rubric version 4 is not registered" "valid-v4.json" "runs.json" v0.1.166 4
while IFS='|' read -r file name reason; do
  run_report "$ROOT/$file" "$ROOT/${file%.json}.md" "$ROOT/runs.json"
  check "$name" test "$?" -ne 0
  check "$name reason" grep -qF "$reason" "$ROOT/stderr"
done < "$ROOT/negative-cases.tsv"
expect_fail "aligned wrong fixed SHAs are rejected against the canonical table" "does not match the fixed evaluation case: pr586" "aligned-wrong-fixed-head.json" "runs-aligned-wrong-fixed-head.json"
expect_fail "cases missing from run records are rejected" "has no execution record in runs: pr662" "valid.json" "runs-missing-case.json"
expect_fail "execution records that differ from runs are rejected" "execution does not match the recorded run" "valid.json" "runs-mismatch.json"
expect_fail "copy mode without a copy PR mapping is rejected" "runs.copy_prs is required for hatai/pelway-pullfrog-eval" "valid.json" "runs-no-copy-map.json"
expect_fail "copy runs for the wrong reviewed head are rejected" "execution.reviewed_head_sha must match the fixed evaluation case head_sha" "wrong-reviewed-copy.json" "runs-wrong-reviewed-copy.json"
expect_fail "main runs for the wrong reviewed base are rejected" "execution.reviewed_base_sha must match the fixed evaluation case base_sha" "wrong-reviewed-main.json" "runs-wrong-reviewed-main.json"
expect_fail "main-repo target PR mismatches are rejected" "execution.target_pr must match source_pr for hatai/Pelway" "main-target-mismatch.json" "runs-main-target-mismatch.json"
expect_fail "main runs with a copy PR mapping are rejected" "runs.copy_prs is only valid for hatai/pelway-pullfrog-eval" "valid-main.json" "runs-main-with-copy-map.json"
expect_fail "swapped copy PR assignments are rejected" "execution.target_pr does not match the copy PR mapping" "swapped-copy-prs.json" "runs-swapped-copy-prs.json"
expect_fail "same output from a different run is rejected" "judge_stages.match.run_url must match execution.run_url" "same-output-new-run.json" "runs-same-output-new-run.json"
expect_fail "same output from a different run attempt is rejected" "judge_stages.match.run_attempt must match execution.run_attempt" "same-output-new-attempt.json" "runs-same-output-new-attempt.json"
expect_fail "recorded runs from a different attempt are rejected" "execution does not match the recorded run" "valid.json" "runs-same-output-new-attempt.json"
if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
