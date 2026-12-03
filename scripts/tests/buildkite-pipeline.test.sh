#!/usr/bin/env bash
# .buildkite/pipeline.yml が GitHub Actions plugin の explicit workflow 選択で
# notify-grokbot を import 対象から外していることを固定する。
set -euo pipefail

python3 - <<'PY'
import sys
from pathlib import Path

path = Path(".buildkite/pipeline.yml")
if not path.is_file():
    print("FAIL: .buildkite/pipeline.yml is missing", file=sys.stderr)
    sys.exit(1)

lines = path.read_text().splitlines()
text = "\n".join(lines)

def fail(message):
    print(f"FAIL: {message}", file=sys.stderr)
    sys.exit(1)

step_labels = [line for line in lines if line.startswith("  - label: ")]
if len(step_labels) != 1:
    fail("pipeline must contain exactly one step")
step_keys = [line for line in lines if line == "    key: github-actions"]
if len(step_keys) != 1:
    fail("pipeline must contain exactly one importer step with key github-actions")
if lines.count('      - github-actions#v0.17.0:') != 1:
    fail("plugin must be pinned to github-actions#v0.17.0 exactly once")
if lines.count("          version: v0.138.1") != 1:
    fail("buildkite-gha runtime must be pinned to v0.138.1")
if "          workflow:" in text:
    fail("use workflows, not the singular workflow selector")

try:
    start = lines.index("          workflows:") + 1
except ValueError:
    fail("plugin config must contain a workflows list")

workflows = []
for line in lines[start:]:
    if line.startswith("            - "):
        workflows.append(line.removeprefix("            - "))
        continue
    if line.strip() and not line.startswith("            "):
        break
    if line.startswith("            ") and line.strip():
        break

expected = [
    ".github/workflows/security-scan.yml",
    ".github/workflows/verify.yml",
]
if workflows != expected:
    fail(f"workflows must be exactly {expected}, got {workflows}")
if any("notify-grokbot" in item for item in workflows) or "notify-grokbot" in text:
    fail("notify-grokbot must not be imported")

print("ok: explicit GitHub Actions importer excludes notify-grokbot")
PY
