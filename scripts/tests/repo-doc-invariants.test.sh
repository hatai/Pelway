#!/usr/bin/env bash
# リポジトリ横断の文書・スキル・ADR・用語集・クライアント制約を機械検査するテスト。
# 位置づけ: 決定的な構造・禁止語・import 制約の検査（scripts/script-test.sh が自動収集）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

run_checks() {
  local target_root="$1"
  local label="$2"
  /usr/bin/python3 -I - "$target_root" <<'PY'
import pathlib, re, sys

root = pathlib.Path(sys.argv[1]).resolve()
errors = []

# 1. Skill tree symlink parity (.agents/skills/<name> <-> .claude/skills/<name>)
agents_skills = root / ".agents" / "skills"
claude_skills = root / ".claude" / "skills"
if agents_skills.is_dir():
    if not claude_skills.is_dir():
        errors.append("skill_parity: .claude/skills が存在しない")
    else:
        expected = sorted(p.name for p in agents_skills.iterdir() if p.is_dir())
        actual_entries = sorted(claude_skills.iterdir(), key=lambda p: p.name)
        actual_names = {p.name for p in actual_entries}
        for name in expected:
            link = claude_skills / name
            if name not in actual_names:
                errors.append(f"skill_parity: .claude/skills/{name} が不足している")
            elif not link.is_symlink():
                errors.append(f"skill_parity: .claude/skills/{name} がシンボリックリンクではない")
            else:
                if not link.exists():
                    errors.append(f"skill_parity: .claude/skills/{name} が壊れたリンク")
                elif link.resolve() != (agents_skills / name).resolve():
                    errors.append(f"skill_parity: .claude/skills/{name} のリンク先が .agents/skills/{name} と一致しない")
        for entry in actual_entries:
            if entry.name not in expected:
                errors.append(f"skill_parity: .claude/skills/{entry.name} が .agents/skills に存在しない")

# 2. ADR numbering uniqueness ratchet
adr_dir = root / "docs" / "adr"
if adr_dir.is_dir():
    legacy_dups = {
        "0015": {
            "0015-board-snapshot-readonly-boundary.md",
            "0015-inspection-gate-fail-closed.md",
        }
    }
    by_num = {}
    for p in sorted(adr_dir.glob("*.md")):
        m = re.match(r"^([0-9]{4})-[a-z0-9-]+\.md$", p.name)
        if not m:
            errors.append(f"adr_name: {p.name} が NNNN-slug.md 形式ではない")
            continue
        by_num.setdefault(m.group(1), set()).add(p.name)
    for num, names in sorted(by_num.items()):
        if len(names) > 1:
            allowed = legacy_dups.get(num)
            if allowed is None or names != allowed:
                errors.append(f"adr_dup: ADR 番号 {num} が重複している: {sorted(names)}")

# 3. GLOSSARY.md forbidden terms in UI catalogs and active docs
forbidden_terms = [
    "AI社員",
    "AI 社員",
    "AIボット",
    "AI ボット",
    "AIbot",
    "AIBot",
    "AI bot",
    "審査ゲート",
    "検査フィルタ",
]
glossary_targets = []
for rel in ("AGENTS.md", "README.md", "client/README.md", "docs/client-ui-testing.md"):
    p = root / rel
    if p.is_file():
        glossary_targets.append(p)
if adr_dir.is_dir():
    glossary_targets.extend(sorted(adr_dir.glob("*.md")))
ftl_dir = root / "crates" / "pelway-client-ui" / "i18n"
if ftl_dir.is_dir():
    glossary_targets.extend(sorted(ftl_dir.rglob("*.ftl")))
i18n_ts = root / "client" / "packages" / "i18n" / "src" / "messages.ts"
if i18n_ts.is_file():
    glossary_targets.append(i18n_ts)

for p in glossary_targets:
    txt = p.read_text(encoding="utf-8", errors="ignore")
    for ln_no, line in enumerate(txt.splitlines(), 1):
        for term in forbidden_terms:
            if term in line:
                errors.append(f"glossary: {p.relative_to(root)}:{ln_no} に禁止表記「{term}」がある")

# 4. @octanejs/electron allowlist and octane:* literal guard in client non-test sources
allowed_octane_imports = {
    "useInvoke",
    "useInvokeState",
    "useIpcEvent",
    "installElectronBridge",
}
import_re = re.compile(
    r"""import\s+(?!type\b)([^;]*?)\s+from\s+["']@octanejs/electron["']""",
    re.DOTALL,
)
octane_channel_re = re.compile(r"""["'`]octane:""")

for sub in ("client/apps", "client/packages"):
    base = root / sub
    if not base.is_dir():
        continue
    for p in sorted(base.rglob("*")):
        if not p.is_file() or p.suffix not in (".ts", ".tsx"):
            continue
        rel = p.relative_to(root).as_posix()
        if ".test." in p.name or "/generated/" in rel or "/node_modules/" in rel:
            continue
        txt = p.read_text(encoding="utf-8", errors="ignore")
        for m in import_re.finditer(txt):
            clause = m.group(1).strip()
            brace = re.search(r"\{([^}]*)\}", clause)
            if not brace:
                errors.append(f"octane_import: {rel} が許可リスト外の import 形式を使用: {clause}")
                continue
            for item in brace.group(1).split(","):
                item = item.strip()
                if not item or item.startswith("type "):
                    continue
                name = item.split(" as ")[0].strip()
                if name not in allowed_octane_imports:
                    errors.append(f"octane_import: {rel} が未許可の export「{name}」を @octanejs/electron から import")
        for ln_no, line in enumerate(txt.splitlines(), 1):
            stripped = line.lstrip()
            if stripped.startswith("//") or stripped.startswith("*"):
                continue
            if octane_channel_re.search(line):
                errors.append(f"octane_channel: {rel}:{ln_no} に禁止された octane:* リテラルがある")

# 5. ipcMain.handle sender validation guard in client/apps/desktop/src/main/
main_dir = root / "client" / "apps" / "desktop" / "src" / "main"
if main_dir.is_dir():
    main_sources = {}
    for p in sorted(main_dir.rglob("*.ts")):
        if ".test." in p.name:
            continue
        main_sources[p.stem] = p.read_text(encoding="utf-8", errors="ignore")
    trusted_modules = {
        stem for stem, src in main_sources.items() if re.search(r"\bisTrustedSender\s*\(", src)
    }
    for stem, src in main_sources.items():
        if not re.search(r"\bipcMain\.handle\s*\(", src):
            continue
        if stem in trusted_modules:
            continue
        uses_trusted_helper = any(
            re.search(rf"""from\s+["']\./{re.escape(h)}(?:\.ts)?["']""", src)
            for h in trusted_modules
        )
        if not uses_trusted_helper:
            errors.append(f"ipc_trusted_sender: client/apps/desktop/src/main/{stem}.ts の ipcMain.handle が isTrustedSender を呼んでいない")

# 6. Prevent hardcoded semver tool pins in docs/dev-environment.md "ツール構成と採否"
dev_env = root / "docs" / "dev-environment.md"
if dev_env.is_file():
    in_sec = False
    for ln_no, line in enumerate(dev_env.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
        if line == "## ツール構成と採否":
            in_sec = True
            continue
        if in_sec and line.startswith("## "):
            break
        if in_sec:
            m = re.search(r"\b[0-9]+\.[0-9]+\.[0-9]+\b", line)
            if m:
                errors.append(f"dev_env_version_drift: docs/dev-environment.md:{ln_no} に版番号 {m.group(0)} が直書きされている（正本は mise.toml）")

if errors:
    for e in errors:
        print(e, file=sys.stderr)
    sys.exit(1)
PY
  local rc=$?
  if ((rc != 0)); then
    failures+=("$label")
  fi
}

# 1) 実リポジトリに対する検査
run_checks "$ROOT" "live_repo"

# 2) mktemp -d での自己テスト（正常系と各異常系を検出できること）
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

make_clean_fixture() {
  local d="$1"
  rm -rf "$d"
  mkdir -p "$d/.agents/skills/demo" "$d/.claude/skills" "$d/docs/adr" \
    "$d/client/apps/desktop/src/renderer" "$d/client/packages/i18n/src"
  ln -s "../../.agents/skills/demo" "$d/.claude/skills/demo"
  echo "# ok" > "$d/docs/adr/0001-first.md"
  echo "# ok" > "$d/AGENTS.md"
  echo "export const msg = 'AI Bot';" > "$d/client/packages/i18n/src/messages.ts"
  echo 'import { useInvoke } from "@octanejs/electron";' > "$d/client/apps/desktop/src/renderer/ok.ts"
}

expect_pass() {
  local name="$1" dir="$2"
  local saved_len="${#failures[@]}"
  run_checks "$dir" "selftest_pass_$name" 2>/dev/null
  if ((${#failures[@]} != saved_len)); then
    failures+=("selftest: $name が本来合格なのに失敗した")
  fi
}

expect_fail() {
  local name="$1" dir="$2"
  local saved_len="${#failures[@]}"
  run_checks "$dir" "selftest_fail_$name" 2>/dev/null
  if ((${#failures[@]} == saved_len)); then
    failures+=("selftest: $name が本来不合格なのに通過した")
  else
    # 期待通りの失敗なので failures から取り除く
    unset 'failures[${#failures[@]}-1]'
    failures=("${failures[@]}")
  fi
}

f="$tmp/case"

make_clean_fixture "$f"
expect_pass "clean_fixture" "$f"

make_clean_fixture "$f"
rm "$f/.claude/skills/demo"
mkdir -p "$f/.claude/skills/demo"
expect_fail "real_dir_in_claude_skills" "$f"

make_clean_fixture "$f"
echo "# dup" > "$f/docs/adr/0001-second.md"
expect_fail "duplicate_adr_number" "$f"

make_clean_fixture "$f"
echo "# bad" > "$f/docs/adr/0002-bad.md"
printf '%s\n' "これは AI社員 の記述" > "$f/docs/adr/0002-bad.md"
expect_fail "glossary_forbidden_term" "$f"

make_clean_fixture "$f"
echo 'import { useShell } from "@octanejs/electron";' > "$f/client/apps/desktop/src/renderer/bad.ts"
expect_fail "octane_disallowed_import" "$f"

make_clean_fixture "$f"
echo 'export const ch = "octane:shell.openExternal";' > "$f/client/apps/desktop/src/renderer/bad.ts"
expect_fail "octane_channel_literal" "$f"

make_clean_fixture "$f"
mkdir -p "$f/client/apps/desktop/src/main"
echo 'export function register(ipcMain: any) { ipcMain.handle("app:x", () => 1); }' > "$f/client/apps/desktop/src/main/bad-ipc.ts"
expect_fail "ipc_missing_trusted_sender" "$f"

make_clean_fixture "$f"
mkdir -p "$f/client/apps/desktop/src/main"
echo 'export function isTrustedSender() { return true; }' > "$f/client/apps/desktop/src/main/security.ts"
printf '%s\n' 'import { isTrustedSender } from "./security";' 'export function register(ipcMain: any) { ipcMain.handle("app:x", (e: any) => { if (!isTrustedSender(e)) throw new Error("no"); return 1; }); }' > "$f/client/apps/desktop/src/main/good-ipc.ts"
expect_pass "ipc_with_trusted_sender" "$f"

make_clean_fixture "$f"
printf '%s\n' '## ツール構成と採否' 'Rust 1.99.1 を固定' '## 次節' > "$f/docs/dev-environment.md"
expect_fail "dev_env_hardcoded_version" "$f"

make_clean_fixture "$f"
printf '%s\n' '## ツール構成と採否' '版は mise.toml で固定' '## 次節' > "$f/docs/dev-environment.md"
expect_pass "dev_env_no_hardcoded_version" "$f"

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "repo-doc-invariants: ok"
