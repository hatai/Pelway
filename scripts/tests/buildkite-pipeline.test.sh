#!/usr/bin/env bash
# .buildkite/pipeline.yml が GitHub Actions plugin の explicit workflow 選択で
# notify-grokbot を import 対象から外していることを固定する。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export PIPELINE_PATH="$ROOT/.buildkite/pipeline.yml"

python3 - <<'PY'
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

path = Path(os.environ["PIPELINE_PATH"])
plugin_key = "github-actions#v0.17.0"
expected_workflows = [
    ".github/workflows/security-scan.yml",
    ".github/workflows/verify.yml",
]

if not path.is_file():
    print("FAIL: .buildkite/pipeline.yml is missing", file=sys.stderr)
    sys.exit(1)


def load_yaml(yaml_path):
    result = subprocess.run(
        ["yq", "-o=json", ".", str(yaml_path)],
        check=False,
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        return None, f"YAML must parse: {result.stderr.strip()}"
    try:
        return json.loads(result.stdout), None
    except json.JSONDecodeError as exc:
        return None, f"yq output must be JSON: {exc}"


def validate(yaml_path):
    data, error = load_yaml(yaml_path)
    if error:
        return error
    if not isinstance(data, dict) or set(data) != {"steps"}:
        return "pipeline root must contain only the steps key"

    steps = data["steps"]
    if not isinstance(steps, list) or len(steps) != 1:
        return "pipeline must contain exactly one step"
    step = steps[0]
    if not isinstance(step, dict):
        return "importer step must be a mapping"
    if set(step) != {"label", "key", "plugins"}:
        return "importer step must contain only label, key, and plugins"
    if step["label"] != ":github: GitHub Actions":
        return "importer step label must be ':github: GitHub Actions'"
    if step["key"] != "github-actions":
        return "importer step key must be github-actions"

    plugins = step["plugins"]
    if not isinstance(plugins, list) or len(plugins) != 1:
        return "importer step must contain exactly one plugin"
    plugin = plugins[0]
    if not isinstance(plugin, dict) or set(plugin) != {plugin_key}:
        return f"plugin must be pinned to {plugin_key} exactly once"

    config = plugin[plugin_key]
    if not isinstance(config, dict):
        return "plugin config must be a mapping"
    if set(config) != {"version", "workflows"}:
        return "plugin config must contain only version and workflows"
    if config["version"] != "v0.138.1":
        return "buildkite-gha runtime must be pinned to v0.138.1"
    if config["workflows"] != expected_workflows:
        return f"workflows must be exactly {expected_workflows}, got {config['workflows']!r}"

    serialized = json.dumps(data)
    if "notify-grokbot" in serialized:
        return "notify-grokbot must not be imported"
    return None


error = validate(path)
if error:
    print(f"FAIL: {error}", file=sys.stderr)
    sys.exit(1)

base = path.read_text()
verify_item = "            - .github/workflows/verify.yml\n"
negative_cases = {
    "extra-step": (
        base + "  - label: \":hourglass: Extra wait\"\n    wait: ~\n",
        "exactly one step",
    ),
    "extra-workflow-after-comment": (
        base.replace(
            verify_item,
            verify_item + "            # a comment does not end the YAML list\n            - .github/workflows/nightly.yml\n",
            1,
        ),
        "workflows must be exactly",
    ),
    "notify-workflow-added": (
        base.replace(
            verify_item,
            verify_item + "            - .github/workflows/notify-grokbot.yml\n",
            1,
        ),
        "workflows must be exactly",
    ),
    "steps-key-renamed": (
        base.replace("steps:\n", "pipeline:\n", 1),
        "only the steps key",
    ),
    "plugin-unpinned": (
        base.replace(f"      - {plugin_key}:\n", "      - github-actions:\n", 1),
        "plugin must be pinned",
    ),
    "plugin-wrong-pin": (
        base.replace(f"      - {plugin_key}:\n", "      - github-actions#v0.16.0:\n", 1),
        "plugin must be pinned",
    ),
    "runtime-unpinned": (
        base.replace("          version: v0.138.1\n", "", 1),
        "only version and workflows",
    ),
    "runtime-wrong-pin": (
        base.replace("          version: v0.138.1\n", "          version: v0.137.0\n", 1),
        "pinned to v0.138.1",
    ),
}

failures = []
with tempfile.TemporaryDirectory() as temp_dir:
    for name, (content, expected_error) in negative_cases.items():
        negative_path = Path(temp_dir) / f"{name}.yml"
        negative_path.write_text(content)
        error = validate(negative_path)
        if error is None:
            failures.append(f"negative case was accepted: {name}")
        elif expected_error not in error:
            failures.append(f"negative case failed for the wrong reason: {name}: {error}")

if failures:
    for failure in failures:
        print(f"FAIL: {failure}", file=sys.stderr)
    sys.exit(1)

print("ok: explicit GitHub Actions importer excludes notify-grokbot")
PY
