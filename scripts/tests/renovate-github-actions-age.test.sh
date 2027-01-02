#!/usr/bin/env bash
# renovate.json の github-actions の action 参照向けの releaseTimestamp 基準の待機 (minimumReleaseAge) の検査。
# .github/dependabot.yml の github-actions の cooldown と同じ 7 日の待機を Renovate の github-actions 向けに
# 設定し、対象を action 参照に限定すること、また npm 向けの既存の待機と例外が変わっていないことを確かめる。
# 待機の基準の時刻は Renovate の releaseTimestamp に従う (docs/dev-environment.md「GitHub Actions の action の版」)。
# 使い方: bash scripts/tests/renovate-github-actions-age.test.sh [<root>]
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/renovate-github-actions-age.test.sh"

run_check() {
  local target="$1"
  python3 -I - "$target" <<'PY'
import json
import sys

root = sys.argv[1]
failures = []


def fail(msg):
    failures.append(msg)


renovate_path = f"{root}/renovate.json"
try:
    with open(renovate_path, encoding="utf-8") as f:
        cfg = json.load(f)
except Exception as exc:
    print(f"FAIL renovate.json を読めない: {exc}", file=sys.stderr)
    sys.exit(1)

rules = [r for r in cfg.get("packageRules", []) if isinstance(r, dict)]
actions_rules = [r for r in rules if "github-actions" in (r.get("matchManagers") or [])]
age_key_rules = [r for r in rules if "minimumReleaseAge" in r]

# github-actions manager の action 参照に、releaseTimestamp 基準の待機が効くこと。
# uses-with・container・service など action 以外の depType に広げると、jdx/mise の
# with.version と regex manager の同期が崩れ、タグを持たないイメージの digest 更新が
# 年齢を判定できずに止まるため、depType を action に限定する。
if not actions_rules:
    fail('packageRules に matchManagers に "github-actions" を含むルールが無い')
for rule in actions_rules:
    if rule.get("minimumReleaseAge") != "7 days":
        fail(f"github-actions のルールの minimumReleaseAge が 7 days でない: {rule.get('minimumReleaseAge')!r}")
    if rule.get("matchDepTypes") != ["action"]:
        fail(f"github-actions のルールの matchDepTypes が [\"action\"] でない: {rule.get('matchDepTypes')!r}")
    extra = sorted(k for k in rule if k not in ("description", "matchManagers", "matchDepTypes", "minimumReleaseAge"))
    if extra:
        fail(f"github-actions のルールが待機以外の設定を持つ: {extra}")
    if rule.get("enabled") is False:
        fail("github-actions のルールが enabled: false を持つ")
    if len(rule.get("matchManagers") or []) != 1:
        fail(f"github-actions のルールの matchManagers に github-actions 以外が混ざっている: {rule.get('matchManagers')}")
if len(actions_rules) != 1:
    fail(f"github-actions の待機のルールは 1 つであること (件数: {len(actions_rules)})")
if len(age_key_rules) != 3:
    fail(f"minimumReleaseAge を持つルールは npm の 2 つと github-actions の 1 つだけであること (件数: {len(age_key_rules)})")

# npm 向けの既存の待機 (7 日) と、その例外。
npm_rules = [
    r
    for r in rules
    if r.get("matchDatasources") == ["npm"] and "minimumReleaseAge" in r
]
expected_excludes = [
    "octane",
    "@octanejs/electron",
    "@octanejs/testing-library",
    "@tsrx/oxc",
    "bun",
    "/^@oven/bun-/",
]
age_rules = [r for r in npm_rules if r.get("minimumReleaseAge") == "7 days"]
exclude_rules = [r for r in npm_rules if r.get("minimumReleaseAge") is None]
if len(age_rules) != 1:
    fail(f"npm 向けの minimumReleaseAge == 7 days のルールが 1 つ無い (件数: {len(age_rules)})")
if len(exclude_rules) != 1:
    fail(f"npm 向けの minimumReleaseAge == null の例外のルールが 1 つ無い (件数: {len(exclude_rules)})")
if len(npm_rules) != 2:
    fail(f"matchDatasources が npm で minimumReleaseAge を持つルールは 2 つだけであること (件数: {len(npm_rules)})")
allowed = {"description", "matchDatasources", "internalChecksFilter", "minimumReleaseAge"}
for rule in age_rules:
    extra = sorted(k for k in rule if k not in allowed)
    if extra:
        fail(f"npm 向けの待機のルールが npm 全体以外に絞られている: {extra}")
for rule in exclude_rules:
    extra = sorted(k for k in rule if k not in allowed | {"matchPackageNames"})
    if extra:
        fail(f"npm 向けの例外のルールに想定外の設定がある: {extra}")
for rule in exclude_rules:
    names = rule.get("matchPackageNames")
    if names != expected_excludes:
        fail(f"npm 向けの例外の matchPackageNames が変わっている: {names!r}")

if failures:
    for msg in failures:
        print(f"FAIL {msg}", file=sys.stderr)
    sys.exit(1)
PY
}

run_check "$ROOT"

if [[ "${RENOVATE_GITHUB_ACTIONS_AGE_SKIP_SELFTEST:-0}" != "1" ]]; then
  tmp_base="$(mktemp -d)"
  trap 'rm -rf "$tmp_base"' EXIT

  # 陰性 fixture を作り、検査が失敗することを確かめる。引数は fixture の名前と、renovate.json を書き換える python の式。
  expect_fail() {
    local name="$1" mutate="$2"
    local dir="$tmp_base/$name"
    mkdir -p "$dir"
    python3 -I - "$ROOT/renovate.json" "$dir/renovate.json" "$mutate" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    cfg = json.load(f)
rules = cfg.get("packageRules", [])
actions = [r for r in rules if "github-actions" in (r.get("matchManagers") or [])]
exec(sys.argv[3])
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
PY
    if RENOVATE_GITHUB_ACTIONS_AGE_SKIP_SELFTEST=1 bash "$SCRIPT_PATH" "$dir" >/dev/null 2>&1; then
      echo "FAIL $name の fixture が成功した" >&2
      exit 1
    fi
  }

  expect_fail neg-no-rule 'rules[:] = [r for r in rules if r not in actions]'
  expect_fail neg-short-age 'actions[0]["minimumReleaseAge"] = "3 days"'
  expect_fail neg-no-age 'actions[0].pop("minimumReleaseAge")'
  expect_fail neg-npm-manager 'actions[0]["matchManagers"] = ["npm"]'
  expect_fail neg-one-action 'actions[0]["matchPackageNames"] = ["jdx/mise-action"]'
  expect_fail neg-npm-age 'rules[0]["minimumReleaseAge"] = "3 days"'
  expect_fail neg-npm-exclude 'rules[1]["matchPackageNames"] = rules[1]["matchPackageNames"][:-1]'
  expect_fail neg-no-deptype 'actions[0].pop("matchDepTypes")'
  expect_fail neg-deptype-container 'actions[0]["matchDepTypes"] = ["action", "container"]'
  expect_fail neg-action-null-override 'rules.append({"matchPackageNames": ["actions/checkout"], "minimumReleaseAge": None})'
  expect_fail neg-npm-short-override 'rules.append({"matchDatasources": ["npm"], "minimumReleaseAge": "1 day"})'
fi

echo "PASS renovate-github-actions-age"
