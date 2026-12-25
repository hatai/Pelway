#!/usr/bin/env bash
# リポジトリ横断の文書・スキル・ADR・用語集・クライアント制約を機械検査するテスト。
# 位置づけ: 決定的な構造・禁止語・import 制約の検査（scripts/script-test.sh が自動収集）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

run_checks() {
  local target_root="$1"
  /usr/bin/python3 -I - "$target_root" <<'PY'
import pathlib, re, sys

root = pathlib.Path(sys.argv[1]).resolve()
errors = []

# 1. Skill tree symlink parity (.agents/skills/<name> <-> .claude/skills/<name>)
agents_skills, claude_skills = root / ".agents" / "skills", root / ".claude" / "skills"
if agents_skills.is_dir():
    if not claude_skills.is_dir():
        errors.append("skill_parity: .claude/skills が存在しない")
    else:
        expected = sorted(p.name for p in agents_skills.iterdir() if p.is_dir())
        actual_entries = sorted(claude_skills.iterdir(), key=lambda p: p.name)
        actual_names = {p.name for p in actual_entries}
        for name in expected:
            link = claude_skills / name
            if name not in actual_names or not link.is_symlink() or not link.exists() or link.resolve() != (agents_skills / name).resolve():
                errors.append(f"skill_parity: .claude/skills/{name} が .agents/skills/{name} への有効なシンボリックリンクではない")
        for entry in actual_entries:
            if entry.name not in expected:
                errors.append(f"skill_parity: .claude/skills/{entry.name} が .agents/skills に存在しない")

# 2. ADR numbering uniqueness ratchet
adr_dir = root / "docs" / "adr"
if adr_dir.is_dir():
    legacy_dups = {"0015": {"0015-board-snapshot-readonly-boundary.md", "0015-inspection-gate-fail-closed.md"}}
    by_num = {}
    for p in sorted(adr_dir.glob("*.md")):
        m = re.match(r"^([0-9]{4})-[a-z0-9-]+\.md$", p.name)
        if not m:
            errors.append(f"adr_name: {p.name} が NNNN-slug.md 形式ではない")
        else:
            by_num.setdefault(m.group(1), set()).add(p.name)
    for num, names in sorted(by_num.items()):
        if len(names) > 1 and names != legacy_dups.get(num):
            errors.append(f"adr_dup: ADR 番号 {num} が重複している: {sorted(names)}")

# 3. GLOSSARY.md forbidden terms in UI catalogs and active docs
# 正本: GLOSSARY.md の _Avoid_ 行（+ AIBot 追加ガード）。client/packages/i18n/src/index.test.ts と同期する。
forbidden_terms = ["AI社員", "AI 社員", "AIボット", "AI ボット", "AIbot", "AIBot", "AI bot", "審査ゲート", "検査フィルタ"]
glossary_targets = [root / r for r in ("AGENTS.md", "README.md", "client/README.md", "docs/client-ui-testing.md") if (root / r).is_file()]
if adr_dir.is_dir():
    glossary_targets.extend(sorted(adr_dir.glob("*.md")))
if (root / "crates" / "pelway-client-ui" / "i18n").is_dir():
    glossary_targets.extend(sorted((root / "crates" / "pelway-client-ui" / "i18n").rglob("*.ftl")))
if (root / "client" / "packages" / "i18n" / "src" / "messages.ts").is_file():
    glossary_targets.append(root / "client" / "packages" / "i18n" / "src" / "messages.ts")
for p in glossary_targets:
    for ln_no, line in enumerate(p.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
        for term in forbidden_terms:
            if term in line:
                errors.append(f"glossary: {p.relative_to(root)}:{ln_no} に禁止表記「{term}」がある")

# 4. @octanejs/electron allowlist and octane:* literal guard in client non-test sources
allowed_octane_imports = {"useInvoke", "useInvokeState", "useIpcEvent", "installElectronBridge"}
import_re = re.compile(r"""(?:import|export)\s+(?!type\b)([^;]*?)\s+from\s+["']@octanejs/electron["']""", re.DOTALL)
bare_import_re = re.compile(r"""import\s*["']@octanejs/electron["']""")
dyn_import_re = re.compile(r"""import\s*\(\s*["'`]@octanejs/electron["'`]""")
octane_channel_re = re.compile(r"""["'`]octane:""")
for sub in ("client/apps", "client/packages"):
    base = root / sub
    if not base.is_dir():
        continue
    for p in sorted(base.rglob("*")):
        rel = p.relative_to(root).as_posix()
        if not p.is_file() or p.suffix not in (".ts", ".tsx") or ".test." in p.name or "/generated/" in rel or "/node_modules/" in rel:
            continue
        txt = p.read_text(encoding="utf-8", errors="ignore")
        for m in import_re.finditer(txt):
            clause = m.group(1).strip()
            if not (clause.startswith("{") and clause.endswith("}")):
                errors.append(f"octane_import: {rel} が許可リスト外の import/export 形式を使用: {clause}")
                continue
            for item in clause[1:-1].split(","):
                item = item.strip()
                if item and not item.startswith("type "):
                    name = item.split(" as ")[0].strip()
                    if name not in allowed_octane_imports:
                        errors.append(f"octane_import: {rel} が未許可の export「{name}」を @octanejs/electron から import/export")
        if bare_import_re.search(txt) or dyn_import_re.search(txt):
            errors.append(f"octane_import: {rel} が副作用 import または動的 import() で @octanejs/electron を使用")
        for ln_no, line in enumerate(txt.splitlines(), 1):
            if not line.lstrip().startswith(("//", "*")) and octane_channel_re.search(line):
                errors.append(f"octane_channel: {rel}:{ln_no} に禁止された octane:* リテラルがある")

# 5. ipcMain.handle sender validation guard (per handler) in client/apps/desktop/src/main/
TS_NOISE_RE = re.compile(r"//[^\n]*|/\*[\s\S]*?\*/|'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"|`(?:\\.|[^`\\])*`")
def matching_span(s, open_idx, open_ch, close_ch):
    depth, i, n = 1, open_idx + 1, len(s)
    while i < n and depth > 0:
        depth += (s[i] == open_ch) - (s[i] == close_ch)
        i += 1
    return s[open_idx + 1 : i - 1] if depth == 0 else s[open_idx + 1 :]

main_dir = root / "client" / "apps" / "desktop" / "src" / "main"
if main_dir.is_dir():
    raw_srcs = {p.resolve(): p.read_text(encoding="utf-8", errors="ignore") for p in sorted(main_dir.rglob("*.ts")) if ".test." not in p.name}
    clean_srcs = {fp: TS_NOISE_RE.sub(" ", src) for fp, src in raw_srcs.items()}
    def_re = re.compile(r"(?:export\s+)?function\s+([A-Za-z_]\w*)\s*\([^)]*\)[^{;]*\{|(?:export\s+)?const\s+([A-Za-z_]\w*)\s*=\s*(?:async\s*)?\([^)]*\)\s*(?::[^=]+)?=>\s*\{")
    imp_re = re.compile(r"""import\s*\{([^}]+)\}\s*from\s*["'](\.\.?/[^"']+)["']""")
    imports = {fp: {} for fp in raw_srcs}
    for fp, src in raw_srcs.items():
        for m in imp_re.finditer(src):
            base = (fp.parent / m.group(2)).resolve()
            target = base if base in raw_srcs else base.with_suffix(".ts")
            if target not in raw_srcs:
                continue
            for item in m.group(1).split(","):
                item = item.strip()
                if item and not item.startswith("type "):
                    parts = re.split(r"\s+as\s+", item)
                    imports[fp][parts[1].strip() if len(parts) == 2 else parts[0].strip()] = (target, parts[0].strip())
    trusted = {fp: ({"isTrustedSender"} if re.search(r"(?:function|const)\s+isTrustedSender\b", code) else set()) for fp, code in clean_srcs.items()}
    allowed_in = lambda fp: set(trusted[fp]) | {loc for loc, (tgt, orig) in imports[fp].items() if orig in trusted[tgt]}
    for _ in range(3):
        for fp, code in clean_srcs.items():
            allowed = allowed_in(fp)
            if not allowed:
                continue
            call_re = re.compile(r"\b(?:" + "|".join(re.escape(n) for n in allowed) + r")\s*\(")
            for m in def_re.finditer(code):
                fn = m.group(1) or m.group(2)
                if fn and call_re.search(matching_span(code, m.end() - 1, "{", "}")):
                    trusted[fp].add(fn)
    for fp, code in clean_srcs.items():
        allowed = allowed_in(fp)
        call_re = re.compile(r"\b(?:" + "|".join(re.escape(n) for n in allowed) + r")\s*\(") if allowed else None
        for idx, m in enumerate(re.finditer(r"\bipcMain\.handle\s*\(", code), 1):
            if not (call_re and call_re.search(matching_span(code, m.end() - 1, "(", ")"))):
                errors.append(f"ipc_trusted_sender: {fp.relative_to(root).as_posix()} の ipcMain.handle #{idx} が isTrustedSender を呼んでいない")

# 6. Prevent hardcoded semver tool pins in docs/dev-environment.md "ツール構成と採否"
dev_env = root / "docs" / "dev-environment.md"
if dev_env.is_file():
    in_sec = False
    for ln_no, line in enumerate(dev_env.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
        if line == "## ツール構成と採否":
            in_sec = True
        elif in_sec and line.startswith("## "):
            break
        elif in_sec:
            m = re.search(r"\b[0-9]+\.[0-9]+\.[0-9]+\b", line)
            if m:
                errors.append(f"dev_env_version_drift: docs/dev-environment.md:{ln_no} に版番号 {m.group(0)} が直書きされている（正本は mise.toml）")

# 7. Prevent copies of workflow action pins in living docs（正本は .github/workflows の uses:）
wf_dir = root / ".github" / "workflows"
if wf_dir.is_dir():
    uses_re = re.compile(r"^\s*(?:-\s+)?uses:\s*[\"']?([\w.-]+/[\w./-]+)@", re.MULTILINE)
    actions = {a for p in wf_dir.glob("*.y*ml") for a in uses_re.findall(p.read_text(encoding="utf-8", errors="ignore"))}
    # 書いた時点の版が意味を持つ記録・調査・計画・決定は対象外。
    # 新しく書く計画と ADR は照合の対象なので、scripts/doc-claims の除外とは範囲が違う。
    records = ("docs/worklogs/", "docs/research/", "docs/competitors/", "docs/planning/", "docs/superpowers/plans/", "docs/adr/")
    pin_re = re.compile(r"(?:github\.com/)?([\w.-]+/[\w./-]+)@(v?[0-9][\w.-]*|[0-9a-f]{40})\b")
    for p in sorted((root / "docs").rglob("*.md")):
        rel = p.relative_to(root).as_posix()
        if rel.startswith(records):
            continue
        for ln_no, line in enumerate(p.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
            for m in pin_re.finditer(line):
                if m.group(1) in actions:
                    errors.append(f"action_pin_copy: {rel}:{ln_no} に {m.group(0)} が直書きされている（正本は .github/workflows の uses:）")

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
PY
}

# 1) 実リポジトリに対する検査
if ! run_checks "$ROOT"; then
  failures+=("live_repo")
fi

# 2) mktemp -d での自己テスト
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

make_ipc_fixture() {
  local d="$1" name="$2" body="$3"
  make_clean_fixture "$d"
  mkdir -p "$d/client/apps/desktop/src/main"
  echo 'export function isTrustedSender() { return true; } export function originOf() { return ""; }' > "$d/client/apps/desktop/src/main/security.ts"
  printf '%b\n' "$body" > "$d/client/apps/desktop/src/main/$name.ts"
}

expect_pass() {
  local name="$1" dir="$2" out rc
  out="$(run_checks "$dir" 2>&1)"; rc=$?
  ((rc == 0)) || failures+=("selftest: $name が本来合格なのに失敗した: $out")
}

expect_fail() {
  local name="$1" dir="$2" want_tag="$3" out rc
  out="$(run_checks "$dir" 2>&1)"; rc=$?
  if ((rc == 0)); then
    failures+=("selftest: $name が本来不合格なのに通過した")
  elif ! grep -qF -- "$want_tag" <<<"$out"; then
    failures+=("selftest: $name が期待タグ [$want_tag] 以外で失敗した: $out")
  fi
}

f="$tmp/case"
make_clean_fixture "$f"; expect_pass "clean_fixture" "$f"
make_clean_fixture "$f"; rm "$f/.claude/skills/demo"; mkdir -p "$f/.claude/skills/demo"; expect_fail "real_dir_in_claude_skills" "$f" "skill_parity:"
make_clean_fixture "$f"; echo "# dup" > "$f/docs/adr/0001-second.md"; expect_fail "duplicate_adr_number" "$f" "adr_dup:"
make_clean_fixture "$f"; printf '%s\n' "これは AI社員 の記述" > "$f/docs/adr/0002-bad.md"; expect_fail "glossary_forbidden_term" "$f" "glossary:"
make_clean_fixture "$f"; echo 'import { useShell } from "@octanejs/electron";' > "$f/client/apps/desktop/src/renderer/bad.ts"; expect_fail "octane_disallowed_import" "$f" "octane_import:"
make_clean_fixture "$f"; echo 'import octane, { useInvoke } from "@octanejs/electron";' > "$f/client/apps/desktop/src/renderer/bad.ts"; expect_fail "octane_default_mixed_import" "$f" "octane_import:"
make_clean_fixture "$f"; echo 'export { useShell } from "@octanejs/electron";' > "$f/client/apps/desktop/src/renderer/bad.ts"; expect_fail "octane_reexport" "$f" "octane_import:"
make_clean_fixture "$f"; echo 'export const m = import("@octanejs/electron");' > "$f/client/apps/desktop/src/renderer/bad.ts"; expect_fail "octane_dynamic_import" "$f" "octane_import:"
make_clean_fixture "$f"; echo 'export const ch = "octane:shell.openExternal";' > "$f/client/apps/desktop/src/renderer/bad.ts"; expect_fail "octane_channel_literal" "$f" "octane_channel:"

make_ipc_fixture "$f" bad 'export function register(ipcMain: any) { ipcMain.handle("app:x", () => 1); }'; expect_fail "ipc_missing_trusted_sender" "$f" "ipc_trusted_sender:"
make_ipc_fixture "$f" other 'import { originOf } from "./security";\nexport function register(ipcMain: any) { ipcMain.handle("app:x", () => originOf()); }'; expect_fail "ipc_other_symbol_imported" "$f" "ipc_trusted_sender:"
make_ipc_fixture "$f" unused 'import { isTrustedSender } from "./security";\nexport function register(ipcMain: any) { ipcMain.handle("app:x", () => 1); }'; expect_fail "ipc_imported_not_called" "$f" "ipc_trusted_sender:"
make_ipc_fixture "$f" mixed 'import { isTrustedSender } from "./security";\nexport function register(ipcMain: any) { ipcMain.handle("app:ok", (e: any) => { if (!isTrustedSender(e)) throw new Error("no"); return 1; }); ipcMain.handle("app:bad", () => 2); }'; expect_fail "ipc_second_handler_unguarded" "$f" "ipc_trusted_sender:"
make_ipc_fixture "$f" good 'import { isTrustedSender } from "./security";\nexport function register(ipcMain: any) { ipcMain.handle("app:x", (e: any) => { if (!isTrustedSender(e)) throw new Error("no"); return 1; }); }'; expect_pass "ipc_with_trusted_sender" "$f"

make_clean_fixture "$f"; printf '%s\n' '## ツール構成と採否' 'Rust 1.99.1 を固定' '## 次節' > "$f/docs/dev-environment.md"; expect_fail "dev_env_hardcoded_version" "$f" "dev_env_version_drift:"
make_clean_fixture "$f"; printf '%s\n' '## ツール構成と採否' '版は mise.toml で固定' '## 次節' > "$f/docs/dev-environment.md"; expect_pass "dev_env_no_hardcoded_version" "$f"

make_pin_fixture() {
  make_clean_fixture "$1"
  mkdir -p "$1/.github/workflows" "$1/docs/worklogs"
  printf '%s\n' '      - uses: acme/setup@v1.2.3 # pin' > "$1/.github/workflows/ci.yml"
}
make_pin_fixture "$f"; echo '参照は `acme/setup@v1.2.0`' > "$f/docs/guide.md"; expect_fail "action_pin_in_doc" "$f" "action_pin_copy:"
make_pin_fixture "$f"; echo 'https://github.com/acme/setup@v1.2.0' > "$f/docs/guide.md"; expect_fail "action_pin_url_in_doc" "$f" "action_pin_copy:"
make_pin_fixture "$f"; echo '`acme/setup` を使う。別の `acme/other@v1.2.0`' > "$f/docs/guide.md"; echo '`acme/setup@v1.2.0`' > "$f/docs/worklogs/x.md"; expect_pass "action_name_only_or_record" "$f"

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "repo-doc-invariants: ok"
