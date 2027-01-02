#!/usr/bin/env bash
# renovate.json の jdx/mise 連動更新設定（customManagers と packageRules のグループ化）の検査。
# jdx/mise-action の with.version を正本として、Assert mise version・ワークフローコメント・
# docs/dev-environment.md の固定バージョン表記がすべて renovate.json の規則に一致し、
# 同一 PR（groupName）へ束ねられることを確かめる。
# 使い方: bash scripts/tests/renovate-mise-sync.test.sh [<root>]
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/renovate-mise-sync.test.sh"

run_check() {
  local target="$1"
  python3 -I - "$target" <<'PY'
import glob
import json
import os
import re
import subprocess
import sys

root = sys.argv[1]
failures = []


def fail(msg):
    failures.append(msg)


def to_py_regex(pattern):
    return re.sub(r"\(\?<([A-Za-z_][A-Za-z0-9_]*)>", r"(?P<\1>", pattern)


def strip_slashes(pattern):
    if len(pattern) >= 2 and pattern[0] == "/" and pattern[-1] == "/":
        return pattern[1:-1]
    return pattern


renovate_path = os.path.join(root, "renovate.json")
try:
    with open(renovate_path, encoding="utf-8") as f:
        cfg = json.load(f)
except Exception as exc:
    print(f"FAIL renovate.json を読めない: {exc}", file=sys.stderr)
    sys.exit(1)

managers = [
    m
    for m in cfg.get("customManagers", [])
    if isinstance(m, dict)
    and m.get("customType") == "regex"
    and m.get("depNameTemplate") == "jdx/mise"
]
if not managers:
    fail("customManagers に depNameTemplate == jdx/mise の regex manager が無い")

for idx, mgr in enumerate(managers):
    if mgr.get("datasourceTemplate") != "github-releases":
        fail(f"customManagers[{idx}] の datasourceTemplate が github-releases でない")
    if mgr.get("versioningTemplate") != "semver":
        fail(f"customManagers[{idx}] の versioningTemplate が semver でない")
    if not mgr.get("extractVersionTemplate"):
        fail(f"customManagers[{idx}] に extractVersionTemplate が無い")
    if not mgr.get("managerFilePatterns"):
        fail(f"customManagers[{idx}] に managerFilePatterns が無い")
    if not mgr.get("matchStrings"):
        fail(f"customManagers[{idx}] に matchStrings が無い")

group_rules = [
    r
    for r in cfg.get("packageRules", [])
    if isinstance(r, dict)
    and "jdx/mise" in (r.get("matchPackageNames") or [])
    and isinstance(r.get("groupName"), str)
    and r.get("groupName").strip() != ""
]
if not group_rules:
    fail("packageRules に matchPackageNames: [\"jdx/mise\"] と非空 groupName のルールが無い")

# rig 系 crate は rig-http の版が揃わないと単独でコンパイルできないため、1 つの PR にまとめる。
# 既存の npm の 7 日待ち・除外設定に影響しないよう、規則はグループ化だけを持つ。
rig_rules = [
    r
    for r in cfg.get("packageRules", [])
    if isinstance(r, dict) and r.get("groupName") == "rig"
]
if len(rig_rules) != 1:
    fail(f"packageRules に groupName == rig のルールが 1 つ無い (件数: {len(rig_rules)})")
for rule in rig_rules:
    extra_keys = sorted(set(rule) - {"description", "matchDepNames", "groupName"})
    if extra_keys:
        fail(f"groupName == rig のルールがグループ化以外の設定を持つ: {extra_keys}")
    # Renovate は "/" で囲まない文字列を正規表現ではなく glob として扱うため、
    # 区切りが落ちた指定はここで落とす (strip_slashes に通さない)。
    raw_patterns = [p for p in (rule.get("matchDepNames") or []) if isinstance(p, str)]
    patterns = []
    for raw in raw_patterns:
        if len(raw) >= 2 and raw[0] == "/" and raw[-1] == "/":
            patterns.append(raw[1:-1])
        else:
            fail(f"groupName == rig のルールの matchDepNames {raw!r} が / で囲まれた正規表現でない")
    if not patterns:
        fail("groupName == rig のルールに matchDepNames が無い")
    for dep in ["rig-core", "rig-reqwest", "rig-http", "rig-foo"]:
        if not any(re.search(p, dep) for p in patterns):
            fail(f"groupName == rig のルールの matchDepNames {patterns} が {dep} に一致しない")
    for dep in ["tracing", "right", "@rig/x", "cargo-rig"]:
        if any(re.search(p, dep) for p in patterns):
            fail(f"groupName == rig のルールの matchDepNames {patterns} が {dep} に誤一致した")

wf_files = sorted(
    glob.glob(os.path.join(root, ".github", "workflows", "*.yml"))
    + glob.glob(os.path.join(root, ".github", "workflows", "*.yaml"))
)
canonical_versions = set()
assert_count = 0
yq_expr_versions = (
    'explode(.) | (..) |= (if tag == "!!map" then '
    '(to_entries | map({"key": (.key | downcase), "value": .value}) | from_entries) '
    'else . end) | .jobs[].steps[]? | (., .parallel[]?) | '
    'select((.uses? // "") | downcase | (split("/") | map(select(. != "")) | join("/")) | '
    'test("^jdx/mise-action/*@")) | (.with.version // "")'
)
yq_expr_asserts = (
    'explode(.) | (..) |= (if tag == "!!map" then '
    '(to_entries | map({"key": (.key | downcase), "value": .value}) | from_entries) '
    'else . end) | [.jobs[].steps[]? | (., .parallel[]?) | '
    'select(.name? == "Assert mise version")] | length'
)

for wf in wf_files:
    rel = os.path.relpath(wf, root)
    proc_v = subprocess.run(
        ["yq", "-r", yq_expr_versions, wf],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc_v.returncode != 0:
        fail(f"{rel} の jdx/mise-action version 抽出に失敗: {proc_v.stderr.strip()}")
        continue
    for line in proc_v.stdout.splitlines():
        v = line.strip()
        if not v:
            continue
        canonical_versions.add(v[1:] if v.startswith("v") else v)

    proc_a = subprocess.run(
        ["yq", "-r", yq_expr_asserts, wf],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc_a.returncode != 0:
        fail(f"{rel} の Assert mise version 件数抽出に失敗: {proc_a.stderr.strip()}")
        continue
    assert_count += int(proc_a.stdout.strip() or "0")

if len(canonical_versions) != 1:
    fail(f"正本 mise バージョンが 1 つに定まらない: {sorted(canonical_versions)}")
canonical = next(iter(canonical_versions)) if len(canonical_versions) == 1 else ""

rel_files = []
for dirpath, _dirnames, filenames in os.walk(root):
    rel_dir = os.path.relpath(dirpath, root)
    if rel_dir == ".git" or rel_dir.startswith(".git" + os.sep):
        continue
    for name in filenames:
        rel = os.path.normpath(os.path.join(rel_dir, name)).replace(os.sep, "/")
        if rel.startswith(".github/workflows/") or rel == "docs/dev-environment.md":
            rel_files.append(rel)
rel_files.sort()

matched_asserts = 0
matched_wf_comments = {"mise-bump.yml": 0, "verify.yml": 0}
matched_doc = 0
total_matches = 0
extract_templates = set()

for mgr in managers:
    extract_templates.add(mgr.get("extractVersionTemplate", ""))
    file_regexes = [re.compile(strip_slashes(p)) for p in mgr.get("managerFilePatterns", [])]
    match_regexes = [re.compile(to_py_regex(s)) for s in mgr.get("matchStrings", [])]
    target_files = [rf for rf in rel_files if any(fr.search(rf) for fr in file_regexes)]
    for rf in target_files:
        full = os.path.join(root, rf)
        with open(full, encoding="utf-8") as f:
            content = f.read()
        for ms, rx in zip(mgr.get("matchStrings", []), match_regexes):
            for m in rx.finditer(content):
                total_matches += 1
                val = m.groupdict().get("currentValue", "")
                if canonical and val != canonical:
                    fail(
                        f"{rf} の抽出値が正本 ({canonical}) と不一致: {val!r} (pattern: {ms})"
                    )
                if "assert-mise-version" in ms:
                    matched_asserts += 1
                elif rf == ".github/workflows/mise-bump.yml":
                    matched_wf_comments["mise-bump.yml"] += 1
                elif rf == ".github/workflows/verify.yml":
                    matched_wf_comments["verify.yml"] += 1
                elif rf == "docs/dev-environment.md":
                    matched_doc += 1

if matched_asserts != assert_count:
    fail(
        f"assert-mise-version.sh のマッチ数 ({matched_asserts}) が Assert mise version ステップ総数 ({assert_count}) と不一致"
    )
for wf_name, cnt in matched_wf_comments.items():
    if cnt < 1:
        fail(f".github/workflows/{wf_name} の mise バージョンコメントがマッチしない")
if matched_doc < 1:
    fail("docs/dev-environment.md の mise 固定バージョン表記がマッチしない")

expected_total = assert_count + sum(matched_wf_comments.values()) + matched_doc
if total_matches != expected_total:
    fail(f"総マッチ数 ({total_matches}) が想定内訳合計 ({expected_total}) と不一致")

for tmpl in sorted(extract_templates):
    if not tmpl:
        continue
    rx = re.compile(to_py_regex(tmpl))
    for raw, want in [("v2026.12.14", "2026.12.14"), ("v2027.1.0", "2027.1.0")]:
        m = rx.match(raw)
        if not m or m.group("version") != want:
            fail(f"extractVersionTemplate {tmpl!r} が {raw!r} から {want!r} を抽出できない")
    for bad in ["vfox-v2026.12.14", "mise-cache-core-v2026.12.11"]:
        if rx.match(bad):
            fail(f"extractVersionTemplate {tmpl!r} が対象外タグ {bad!r} に誤マッチした")

if failures:
    for item in failures:
        print(f"FAIL {item}", file=sys.stderr)
    sys.exit(1)
PY
}

run_check "$ROOT"

if [[ "${RENOVATE_MISE_SYNC_SKIP_SELFTEST:-0}" != "1" ]]; then
  tmp_base="$(mktemp -d)"
  trap 'rm -rf "$tmp_base"' EXIT

  # 陰性 1: packageRules から groupName を消したら失敗すること
  neg1="$tmp_base/neg-nogroup"
  mkdir -p "$neg1/.github/workflows" "$neg1/docs"
  cp "$ROOT/.github/workflows/"*.yml "$neg1/.github/workflows/"
  cp "$ROOT/docs/dev-environment.md" "$neg1/docs/dev-environment.md"
  python3 -I - "$ROOT/renovate.json" "$neg1/renovate.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    cfg = json.load(f)
for rule in cfg.get("packageRules", []):
    if "jdx/mise" in (rule.get("matchPackageNames") or []):
        rule.pop("groupName", None)
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
PY
  if RENOVATE_MISE_SYNC_SKIP_SELFTEST=1 bash "$SCRIPT_PATH" "$neg1" >/dev/null 2>&1; then
    echo "FAIL groupName を削除した fixture が成功した" >&2
    exit 1
  fi

  # 陰性 2: docs/dev-environment.md の文言を崩したら失敗すること
  neg2="$tmp_base/neg-doc"
  mkdir -p "$neg2/.github/workflows" "$neg2/docs"
  cp "$ROOT/renovate.json" "$neg2/renovate.json"
  cp "$ROOT/.github/workflows/"*.yml "$neg2/.github/workflows/"
  # 年のリテラルを持たせない。文書の版がどの年でも `` `version: v `` の接頭辞を崩す。
  sed 's/`version: v/`ver: v/' "$ROOT/docs/dev-environment.md" >"$neg2/docs/dev-environment.md"
  if cmp -s "$ROOT/docs/dev-environment.md" "$neg2/docs/dev-environment.md"; then
    echo "FAIL 陰性 2 の置換が docs/dev-environment.md に当たらなかった" >&2
    exit 1
  fi
  if RENOVATE_MISE_SYNC_SKIP_SELFTEST=1 bash "$SCRIPT_PATH" "$neg2" >/dev/null 2>&1; then
    echo "FAIL docs/dev-environment.md を崩した fixture が成功した" >&2
    exit 1
  fi

  # 陰性 3: rig 系のグループ化の規則を消したら失敗すること
  neg3="$tmp_base/neg-norig"
  mkdir -p "$neg3/.github/workflows" "$neg3/docs"
  cp "$ROOT/.github/workflows/"*.yml "$neg3/.github/workflows/"
  cp "$ROOT/docs/dev-environment.md" "$neg3/docs/"
  python3 -I - "$ROOT/renovate.json" "$neg3/renovate.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    cfg = json.load(f)
cfg["packageRules"] = [r for r in cfg.get("packageRules", []) if r.get("groupName") != "rig"]
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
PY
  if RENOVATE_MISE_SYNC_SKIP_SELFTEST=1 bash "$SCRIPT_PATH" "$neg3" >/dev/null 2>&1; then
    echo "FAIL rig の規則を削除した fixture が成功した" >&2
    exit 1
  fi

  # 陰性 4: rig の規則を固定名の列挙に置き換えたら失敗すること
  neg4="$tmp_base/neg-rig-literal"
  mkdir -p "$neg4/.github/workflows" "$neg4/docs"
  cp "$ROOT/.github/workflows/"*.yml "$neg4/.github/workflows/"
  cp "$ROOT/docs/dev-environment.md" "$neg4/docs/"
  python3 -I - "$ROOT/renovate.json" "$neg4/renovate.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    cfg = json.load(f)
for rule in cfg.get("packageRules", []):
    if rule.get("groupName") == "rig":
        rule["matchDepNames"] = ["rig-core", "rig-reqwest"]
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
PY
  if RENOVATE_MISE_SYNC_SKIP_SELFTEST=1 bash "$SCRIPT_PATH" "$neg4" >/dev/null 2>&1; then
    echo "FAIL rig の規則を固定名に置き換えた fixture が成功した" >&2
    exit 1
  fi

  # 陰性 5: rig の規則に年齢制限を足したら失敗すること
  neg5="$tmp_base/neg-rig-age"
  mkdir -p "$neg5/.github/workflows" "$neg5/docs"
  cp "$ROOT/.github/workflows/"*.yml "$neg5/.github/workflows/"
  cp "$ROOT/docs/dev-environment.md" "$neg5/docs/"
  python3 -I - "$ROOT/renovate.json" "$neg5/renovate.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    cfg = json.load(f)
for rule in cfg.get("packageRules", []):
    if rule.get("groupName") == "rig":
        rule["minimumReleaseAge"] = "3 days"
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
PY
  if RENOVATE_MISE_SYNC_SKIP_SELFTEST=1 bash "$SCRIPT_PATH" "$neg5" >/dev/null 2>&1; then
    echo "FAIL rig の規則に年齢制限を足した fixture が成功した" >&2
    exit 1
  fi

  # 陰性 6: rig の規則の正規表現の区切り (/) を落としたら失敗すること
  neg6="$tmp_base/neg-rig-glob"
  mkdir -p "$neg6/.github/workflows" "$neg6/docs"
  cp "$ROOT/.github/workflows/"*.yml "$neg6/.github/workflows/"
  cp "$ROOT/docs/dev-environment.md" "$neg6/docs/"
  python3 -I - "$ROOT/renovate.json" "$neg6/renovate.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    cfg = json.load(f)
for rule in cfg.get("packageRules", []):
    if rule.get("groupName") == "rig":
        rule["matchDepNames"] = [p.strip("/") for p in rule.get("matchDepNames", [])]
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
PY
  if RENOVATE_MISE_SYNC_SKIP_SELFTEST=1 bash "$SCRIPT_PATH" "$neg6" >/dev/null 2>&1; then
    echo "FAIL rig の規則の正規表現の区切りを落とした fixture が成功した" >&2
    exit 1
  fi
fi

echo "PASS renovate-mise-sync"
