#!/usr/bin/env bun
/** Diff-based local verification planner and targeted Rust runner for Pelway. */
import { spawnSync } from "node:child_process";
import { readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { cpus } from "node:os";
import { basename, dirname, join, relative, sep } from "node:path";

type BoolKey =
  | "hk_check" | "hk_validate" | "toolchain_check" | "fnox_check" | "pitchfork_check"
  | "deny_check" | "actions_lock_check" | "arbitre_check" | "shellcheck"
  | "client_verify" | "contract_typegen_check" | "rust_fmt" | "rust_all" | "script_tests_all"
  | "doc_links_check" | "media_dirs_check" | "ael_check";
type Plan = Record<BoolKey, boolean> & {
  mode: "full" | "targeted"; base: string; changed: string[]; full_reasons: string[];
  rust_crates: string[]; rust_doc_crates: string[]; script_tests: string[];
};
type WsPkg = { dir: string; hasLib: boolean; deps: { name: string; path?: string | null }[] };
type Workspace = { pkgs: Record<string, WsPkg>; dirToPkg: Record<string, string>; rdeps: Record<string, string[]> };

const EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904";
const CHECK_KEYS: BoolKey[] = [
  "hk_check", "hk_validate", "toolchain_check", "fnox_check", "pitchfork_check", "deny_check", "actions_lock_check",
  "arbitre_check", "shellcheck", "client_verify", "contract_typegen_check", "rust_fmt", "rust_all", "script_tests_all",
  "doc_links_check", "media_dirs_check", "ael_check",
];
const ALWAYS_FULL = new Set([
  "mise.toml", "mise.lock", "mise.security.toml", "mise.security.lock", "scripts/verify-plan.ts",
]);
const EXACT_FLAGS: Record<string, BoolKey[]> = {
  "hk.pkl": ["hk_validate"], "fnox.toml": ["fnox_check"], "pitchfork.toml": ["pitchfork_check"],
  "deny.toml": ["deny_check"], "deny-warn.toml": ["deny_check"], "GLOSSARY.md": ["client_verify"],
};
const SCRIPT_EXACT_FLAGS: Record<string, BoolKey[]> = {
  "scripts/script-test.sh": ["script_tests_all"], "scripts/actions-lock-check.ts": ["actions_lock_check"], "scripts/deny-warn-extract.ts": ["deny_check"],
  "scripts/crate-deps-check.ts": ["ael_check"], "scripts/ael-check.ts": ["ael_check"],
  "scripts/pitchfork-check.ts": ["pitchfork_check"], "scripts/deny-check.ts": ["deny_check"], "scripts/toolchain-check.ts": ["toolchain_check"], "scripts/lib/tool-cmd.ts": ["deny_check", "toolchain_check", "actions_lock_check", "shellcheck"],
};
const KNOWN_ROOT_FILES = new Set([
  "AGENTS.md", "CLAUDE.md", "README.md", "agent-team.toml", "agent-team.local.toml.example", "renovate.json", "t3.json",
  ".worktreeinclude", "typos.toml", ".gitleaks.toml", ".semgrepignore", "osv-scanner.toml", ".octocov.yml", "skills-lock.json",
  ".gitignore", ".gitattributes",
]);
const KNOWN_PREFIXES = ["docs/", ".agents/", ".claude/", "evals/", "assets/", ".trunk/", ".devin/", ".opencode/", ".pelway-review/"];
/** client:verify が読む、client/ の外の Slint 側の文言（`client/scripts/i18n-check.ts` と `client/packages/i18n/src/slint-migration.test.ts`）。 */
const CLIENT_CATALOG_INPUTS = ["crates/pelway-client-ui/src/i18n.rs", "crates/pelway-client-ui/i18n/"];
const DIR_RULES: [string, string[]][] = [
  ["docs/adr/", ["scripts/tests/repo-doc-invariants.test.sh", "scripts/tests/routine-safety-docs.test.sh", "scripts/tests/production-topology-docs.test.sh"]],
  ["crates/pelway-client-ui/i18n/", ["scripts/tests/repo-doc-invariants.test.sh"]],
  ["client/apps/", ["scripts/tests/repo-doc-invariants.test.sh"]],
  ["client/packages/", ["scripts/tests/repo-doc-invariants.test.sh"]],
  ["client/packages/contracts/src/generated/", ["scripts/tests/contract-typegen.test.sh"]],
  [".agents/skills/", ["scripts/tests/repo-doc-invariants.test.sh", "scripts/tests/conductor-watch-ensure-docs.test.sh", "scripts/tests/skill-invocation-contract-docs.test.sh", "scripts/tests/skill-self-containment.test.sh"]],
  [".claude/skills/", ["scripts/tests/repo-doc-invariants.test.sh", "scripts/tests/conductor-watch-ensure-docs.test.sh"]],
  [".github/workflows/", ["scripts/tests/actions-lock-check.test.sh", "scripts/tests/mise-pin.test.sh", "scripts/tests/workflow-lock-comments.test.sh", "scripts/tests/pin-inventory.test.sh"]],
  [".ael/", ["scripts/tests/ael-boundaries.test.sh"]],
  ["scripts/demo-check/", ["scripts/demo-check/selftest.sh", "scripts/tests/shellcheck.test.sh"]],
  ["scripts/contract-", ["scripts/tests/contract-typegen.test.sh"]],
  ["evals/agent-team/", ["scripts/tests/agent-team-evals.test.sh"]],
];

const byteCmp = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);
const sortedUnique = (items: Iterable<string>) => [...new Set(items)].sort(byteCmp);
const toPosix = (p: string) => (sep === "/" ? p : p.split(sep).join("/"));
const isFile = (p: string) => { try { return statSync(p).isFile(); } catch { return false; } };
const isDir = (p: string) => { try { return statSync(p).isDirectory(); } catch { return false; } };
const runGit = (root: string, args: string[]) => spawnSync("git", ["-C", root, ...args], { maxBuffer: 64 * 1024 * 1024 });
const WINDOWS = process.platform === "win32";
// Unix 専用の API を使い、Windows ではビルドできない crate（mise.toml の clippy・test の run_windows と同じ除外）。
const UNIX_ONLY_CRATES = ["pelway-agent-watch"];
const buildable = (crates: string[]) => (WINDOWS ? crates.filter((c) => !UNIX_ONLY_CRATES.includes(c)) : crates);
const cargoCmd = () => (Bun.which("cargo") ? ["cargo"] : ["mise", "exec", "--", "cargo"]);
const tokenRx = (tok: string) => new RegExp(`(?<![A-Za-z0-9_.-])${tok.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(?![A-Za-z0-9_.-])`);
const readText = (full: string) => { try { return readFileSync(full, "utf8"); } catch { return ""; } };
const splitNul = (buf: Buffer) => buf.toString("utf8").split("\0").filter((_, i, a) => i < a.length - 1 || a[i] !== "");
const note = (msg: string) => console.error(`verify-plan: ${msg}`);
const die = (msg: string, code = 2): never => { note(msg); process.exit(code); };
const isPosInt = (v: string) => /^[1-9][0-9]*$/.test(v);

function newPlan(mode: "full" | "targeted", base = "", changed: string[] = [], reasons: string[] = [], fill = false): Plan {
  const p: Record<string, unknown> = { mode, base, changed: sortedUnique(changed), full_reasons: [...new Set(reasons)], rust_crates: [], rust_doc_crates: [], script_tests: [] };
  for (const k of CHECK_KEYS) p[k] = fill;
  return p as Plan;
}

function collectScriptTests(root: string): string[] {
  const out: string[] = [];
  const addDir = (dir: string, pre: string) => {
    if (isDir(dir)) for (const f of readdirSync(dir)) if (f.endsWith(".test.sh") && isFile(join(dir, f))) out.push(`${pre}${f}`);
  };
  addDir(join(root, "scripts/tests"), "scripts/tests/");
  const sd = join(root, ".agents/skills");
  if (isDir(sd)) for (const n of readdirSync(sd)) if (isDir(join(sd, n))) addDir(join(sd, n), `.agents/skills/${n}/`);
  if (isFile(join(root, "scripts/demo-check/selftest.sh"))) out.push("scripts/demo-check/selftest.sh");
  return sortedUnique(out);
}

function parseNameStatusZ(buf: Buffer): [string[] | null, string | null] {
  const parts = splitNul(buf);
  if (parts.length % 2) return [null, "git diff --name-status -z の出力が奇数要素"];
  const out: string[] = [];
  for (let i = 0; i < parts.length; i += 2) {
    if (!"AMD".includes(parts[i]) || parts[i].length !== 1) return [null, `判定対象外の status (${parts[i]})`];
    out.push(parts[i + 1]);
  }
  return [out, null];
}

function resolveChanged(root: string, baseArg: string | null, staged: boolean): [string, string[] | null, string | null] {
  if (staged) {
    const tgt = runGit(root, ["rev-parse", "--verify", "--quiet", "HEAD^{commit}"]).status === 0 ? "HEAD" : EMPTY_TREE;
    const d = runGit(root, ["diff", "--cached", "--name-status", "-z", "--no-renames", tgt]);
    if (d.status !== 0) return ["staged", null, "git diff --cached の実行に失敗"];
    const [paths, err] = parseNameStatusZ(d.stdout);
    return err || !paths ? ["staged", null, err] : ["staged", sortedUnique(paths), null];
  }
  const cands = baseArg ? [baseArg] : ["refs/remotes/origin/main", "refs/heads/main"];
  const baseRef = cands.find((c) => runGit(root, ["rev-parse", "--verify", "--quiet", `${c}^{commit}`]).status === 0) ?? null;
  if (!baseRef) return [baseArg ?? "", null, baseArg ? `ベース ref を解決できません: ${baseArg}` : "ベースブランチ（origin/main または main）を解決できません"];
  const mb = runGit(root, ["merge-base", "HEAD", baseRef]);
  if (mb.status !== 0) return [baseRef, null, `merge-base を解決できません: ${baseRef}`];
  const mergeBase = mb.stdout.toString("utf8").trim(), changed = new Set<string>();
  for (const args of [["diff", "--name-status", "-z", "--no-renames", mergeBase], ["diff", "--cached", "--name-status", "-z", "--no-renames", mergeBase]]) {
    const d = runGit(root, args);
    if (d.status !== 0) return [baseRef, null, `git ${args[0]} の実行に失敗`];
    const [paths, err] = parseNameStatusZ(d.stdout);
    if (err || !paths) return [baseRef, null, err];
    for (const p of paths) changed.add(p);
  }
  const u = runGit(root, ["ls-files", "--others", "--exclude-standard", "-z"]);
  if (u.status !== 0) return [baseRef, null, "git ls-files の実行に失敗"];
  for (const p of splitNul(u.stdout)) if (p) changed.add(p);
  const filtered = sortedUnique(changed);
  return filtered.length ? [baseRef, filtered, null] : [baseRef, [], "ベースとの差分が無いため全体実行"];
}

function loadWorkspace(root: string): Workspace | null {
  const [cmd, ...rest] = cargoCmd();
  const proc = spawnSync(cmd, [...rest, "metadata", "--no-deps", "--format-version", "1"], { cwd: root, maxBuffer: 64 * 1024 * 1024 });
  if (proc.error || proc.status !== 0) return null;
  let meta: { workspace_root: string; workspace_members: string[]; packages: { id: string; name: string; manifest_path: string; targets: { kind: string[] }[]; dependencies: { name: string; path?: string | null }[] }[] };
  try { meta = JSON.parse(proc.stdout.toString("utf8")); } catch { return null; }
  const wsRoot = realpathSync(meta.workspace_root), wsIds = new Set(meta.workspace_members);
  const pkgs: Record<string, WsPkg> = {}, dirToPkg: Record<string, string> = {}, rdeps: Record<string, string[]> = {};
  for (const pkg of meta.packages) {
    if (!wsIds.has(pkg.id)) continue;
    const dir = toPosix(relative(wsRoot, realpathSync(dirname(pkg.manifest_path))));
    pkgs[pkg.name] = { dir, hasLib: pkg.targets.some((t) => t.kind.some((k) => ["lib", "rlib", "dylib", "proc-macro"].includes(k))), deps: pkg.dependencies };
    dirToPkg[dir] = pkg.name;
  }
  for (const [name, info] of Object.entries(pkgs))
    for (const d of info.deps) if ((d.path || d.name in pkgs) && d.name in pkgs && d.name !== name) (rdeps[d.name] ??= []).push(name);
  return { pkgs, dirToPkg, rdeps };
}

function scriptTokens(path: string): string[] {
  const toks = [path];
  if (path.startsWith("scripts/") && !path.startsWith("scripts/tests/")) {
    const b = basename(path), stem = b.endsWith(".sh") ? b.slice(0, -3) : b;
    toks.push(b); if (stem.length >= 4) toks.push(stem);
  } else if (path.startsWith("scripts/tests/") && !path.endsWith(".test.sh")) toks.push(basename(path));
  return toks;
}

function walkScripts(root: string, dir: string, out: Record<string, string>): void {
  if (!isDir(dir)) return;
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, e.name);
    if (e.isDirectory()) { if (e.name !== "tests") walkScripts(root, full, out); }
    else if (e.isFile()) out[toPosix(relative(root, full))] = readText(full);
  }
}

function matchScriptTests(root: string, tests: string[], changed: string[]): string[] {
  const testSet = new Set(tests), selected = new Set<string>(), allTokens = new Set<string>();
  let siblings: Record<string, string> | null = null;
  for (const p of changed) {
    if (testSet.has(p)) selected.add(p);
    for (const [pre, ex] of DIR_RULES) if (p.startsWith(pre)) for (const e of ex) if (testSet.has(e)) selected.add(e);
    const m = /^\.agents\/skills\/([^/]+)\//.exec(p);
    if (m) for (const t of tests) if (t.startsWith(`.agents/skills/${m[1]}/`)) selected.add(t);
    for (const tok of scriptTokens(p)) allTokens.add(tok);
    if (p.startsWith("scripts/") && !p.startsWith("scripts/tests/")) {
      if (!siblings) { siblings = {}; walkScripts(root, join(root, "scripts"), siblings); }
      const direct = [p, basename(p)].map((t) => [t, tokenRx(t)] as const);
      for (const [rel, st] of Object.entries(siblings))
        if (rel !== p && direct.some(([t, rx]) => st.includes(t) && rx.test(st))) for (const tok of scriptTokens(rel)) allTokens.add(tok);
    }
  }
  if (allTokens.size && tests.length) {
    const compiled = sortedUnique(allTokens).map((t) => [t, tokenRx(t)] as const);
    for (const t of tests) if (!selected.has(t)) { const txt = readText(join(root, t)); if (compiled.some(([tok, rx]) => txt.includes(tok) && rx.test(txt))) selected.add(t); }
  }
  return sortedUnique(selected);
}

function buildPlan(root: string, baseArg: string | null, staged: boolean, forceAll: boolean, explicit: string[] | null): Plan {
  if (forceAll) return newPlan("full", "", [], ["--all が指定された"], true);
  let baseRef: string, changed: string[];
  if (explicit !== null) {
    baseRef = "explicit";
    changed = sortedUnique(explicit.map((p) => p.trim().replaceAll("\\", "/")).filter(Boolean));
    if (!changed.length) return newPlan("full", baseRef, [], ["指定された差分が空のため全体実行"], true);
  } else {
    const [b, c, err] = resolveChanged(root, baseArg, staged);
    baseRef = b;
    if (err || !c) return newPlan("full", baseRef, c ?? [], [err ?? "判定不能"], true);
    if (!(changed = c).length) return newPlan("targeted", baseRef);
  }
  const plan = newPlan("targeted", baseRef, changed), fullReasons: string[] = [], cratePaths: string[] = [], affected = new Set<string>();
  // どのファイルの移動や削除でもリンクは切れ、画像はどこにでも置けるので、差分の場所によらず確かめる。
  plan.hk_check = plan.doc_links_check = plan.media_dirs_check = true;
  for (const p of changed) {
    if (ALWAYS_FULL.has(p)) fullReasons.push(`共通設定・検証本体が変更された: ${p}`);
    else if (p === "Cargo.toml" || p === "Cargo.lock" || p.startsWith(".cargo/") || p.startsWith(".config/")) plan.rust_all = plan.rust_fmt = plan.deny_check = plan.contract_typegen_check = true;
    else if (p.startsWith("crates/")) { cratePaths.push(p); plan.rust_fmt = plan.ael_check = true; if (p.endsWith("/Cargo.toml")) plan.deny_check = true; if (CLIENT_CATALOG_INPUTS.some((input) => p.startsWith(input))) plan.client_verify = true; }
    else if (p.startsWith(".ael/")) plan.ael_check = true;
    else if (p.startsWith("client/")) { plan.client_verify = true; if (p.startsWith("client/packages/contracts/src/generated/")) plan.contract_typegen_check = true; }
    else if (p.startsWith("scripts/")) { plan.shellcheck = true; for (const k of SCRIPT_EXACT_FLAGS[p] ?? []) plan[k] = true; if (p.startsWith("scripts/contract-")) plan.contract_typegen_check = true; }
    else if (p.startsWith(".github/")) plan.actions_lock_check = plan.arbitre_check = true;
    else if (p in EXACT_FLAGS) for (const k of EXACT_FLAGS[p]) plan[k] = true;
    else if (!KNOWN_ROOT_FILES.has(p) && !KNOWN_PREFIXES.some((pre) => p.startsWith(pre))) fullReasons.push(`未分類のパス: ${p}`);
  }
  if (fullReasons.length) return newPlan("full", baseRef, changed, fullReasons, true);
  if (cratePaths.length) {
    const ws = loadWorkspace(root), seeds = new Set<string>();
    if (!ws) plan.rust_all = plan.deny_check = plan.contract_typegen_check = true;
    else {
      const items = Object.entries(ws.dirToPkg).sort((a, b) => b[0].length - a[0].length);
      for (const p of cratePaths) {
        const hit = items.find(([d]) => p === d || p.startsWith(`${d}/`));
        if (!hit) { plan.rust_all = plan.deny_check = plan.contract_typegen_check = true; break; }
        seeds.add(hit[1]);
      }
    }
    if (ws && !plan.rust_all) {
      const q = [...seeds]; for (const s of seeds) affected.add(s);
      while (q.length) for (const d of ws.rdeps[q.shift()!] ?? []) if (!affected.has(d)) { affected.add(d); q.push(d); }
      if (affected.size >= Object.keys(ws.pkgs).length) plan.rust_all = true;
      else { plan.rust_crates = sortedUnique(affected); plan.rust_doc_crates = plan.rust_crates.filter((c) => ws.pkgs[c].hasLib); }
    }
  }
  const tests = collectScriptTests(root);
  if (!plan.script_tests_all) {
    const matched = new Set(matchScriptTests(root, tests, changed));
    if (changed.includes("GLOSSARY.md") && tests.includes("scripts/tests/repo-doc-invariants.test.sh")) matched.add("scripts/tests/repo-doc-invariants.test.sh");
    if (changed.includes(".gitattributes")) for (const t of ["scripts/tests/contract-typegen.test.sh", "scripts/tests/pr-size.test.sh"]) if (tests.includes(t)) matched.add(t);
    if (affected.has("pelway-contract") || (plan.rust_all && cratePaths.length)) {
      plan.contract_typegen_check = plan.client_verify = true;
      if (tests.includes("scripts/tests/contract-typegen.test.sh")) matched.add("scripts/tests/contract-typegen.test.sh");
    }
    plan.script_tests = sortedUnique(matched);
  }
  return plan;
}

function formatDryRun(plan: Plan): string {
  const lines = [`mode: ${plan.mode} (base: ${plan.base || "n/a"}, changed: ${plan.changed.length})`];
  if (plan.mode === "full") return [...lines, "reasons:", ...plan.full_reasons.map((r) => `  - ${r}`), "checks: verify-lint, verify-test, verify-static, ael-check"].join("\n");
  const checks: string[] = plan.rust_fmt ? ["fmt-check"] : [];
  if (plan.rust_all) checks.push("clippy(all)", "test(all)");
  else if (plan.rust_crates.length) checks.push(`clippy(${plan.rust_crates.join(",")})`, `nextest(${plan.rust_crates.join(",")})`);
  if (plan.contract_typegen_check) checks.push("contract:typegen-check");
  for (const k of ["hk_check", "hk_validate", "toolchain_check", "fnox_check", "pitchfork_check", "deny_check", "actions_lock_check", "arbitre_check", "shellcheck", "doc_links_check", "media_dirs_check", "ael_check", "client_verify"] as BoolKey[]) if (plan[k]) checks.push(k.replaceAll("_", "-"));
  if (plan.script_tests_all) checks.push("script-test(all)");
  else if (plan.script_tests.length) checks.push(`script-test(${plan.script_tests.length})`);
  lines.push(`checks: ${checks.length ? checks.join(", ") : "none"}`);
  if (plan.script_tests.length && !plan.script_tests_all) lines.push("script_tests:", ...plan.script_tests.map((t) => `  - ${t}`));
  return lines.join("\n");
}

function runRustCommands(root: string, plan: Plan, kind: "clippy" | "test"): number {
  const [cmd, ...pre] = cargoCmd(), crates = buildable(plan.rust_crates), pArgs = crates.flatMap((c) => ["-p", c]);
  const isFull = plan.mode === "full" || plan.rust_all || !plan.rust_crates.length;
  if (!isFull && !crates.length) return 0;
  const workspace = ["--workspace", ...(WINDOWS ? UNIX_ONLY_CRATES.flatMap((c) => ["--exclude", c]) : [])];
  const cmds: string[][] = kind === "clippy"
    ? [[...pre, "clippy", ...(isFull ? workspace : pArgs), "--all-targets", "--locked", "--quiet", "--", "-D", "warnings"]]
    : [[...pre, "nextest", "run", ...(isFull ? workspace : pArgs), "--locked", ...(isFull ? [] : ["--no-tests=pass"])]];
  if (!isFull && crates.includes("pelway-gateway"))
    cmds.push(kind === "clippy" ? [...pre, "clippy", "-p", "pelway-gateway", "--all-targets", "--all-features", "--locked", "--quiet", "--", "-D", "warnings"] : [...pre, "nextest", "run", "-p", "pelway-gateway", "--all-features", "--locked", "--no-tests=pass"]);
  if (!isFull && kind === "clippy" && crates.includes("pelway-contract"))
    cmds.push([...pre, "clippy", "-p", "pelway-contract", "--all-targets", "--features", "ts-rs", "--locked", "--quiet", "--", "-D", "warnings"]);
  for (const args of cmds) { const r = spawnSync(cmd, args, { cwd: root, stdio: "inherit" }); if (r.status !== 0) return r.status ?? 1; }
  return 0;
}

type LaneItem = [string, string[]];
function buildTargetedLanes(scriptDir: string, plan: Plan, scriptTestJobs: string): Record<string, LaneItem[]> {
  const lanes: Record<string, LaneItem[]> = {}, rust: LaneItem[] = [], stat: LaneItem[] = [];
  const crates = buildable(plan.rust_crates), docCrates = buildable(plan.rust_doc_crates);
  if (plan.rust_fmt) rust.push(["fmt-check", ["mise", "run", "fmt-check"]]);
  if (plan.rust_all) {
    rust.push(["clippy", ["mise", "run", "clippy"]]);
    if (plan.contract_typegen_check) rust.push(["contract:typegen-check", ["mise", "run", "contract:typegen-check"]]);
    rust.push(["test", ["mise", "run", "test"]]);
  } else if (crates.length) {
    const cargo = cargoCmd(), pArgs = crates.flatMap((c) => ["-p", c]);
    rust.push(["clippy", [...cargo, "clippy", ...pArgs, "--all-targets", "--locked", "--", "-D", "warnings"]]);
    if (crates.includes("pelway-gateway")) rust.push(["clippy:gateway-all-features", [...cargo, "clippy", "-p", "pelway-gateway", "--all-targets", "--all-features", "--locked", "--", "-D", "warnings"]]);
    if (crates.includes("pelway-contract")) rust.push(["clippy:contract-ts-rs", [...cargo, "clippy", "-p", "pelway-contract", "--all-targets", "--features", "ts-rs", "--locked", "--", "-D", "warnings"]]);
    if (plan.contract_typegen_check) rust.push(["contract:typegen-check", ["mise", "run", "contract:typegen-check"]]);
    rust.push(["nextest", [...cargo, "nextest", "run", ...pArgs, "--locked", "--profile", "ci", "--no-tests=pass"]]);
    if (crates.includes("pelway-gateway")) rust.push(["nextest:gateway-all-features", [...cargo, "nextest", "run", "-p", "pelway-gateway", "--all-features", "--locked", "--profile", "ci-all-features", "--no-tests=pass"]]);
    if (docCrates.length) rust.push(["doctest", [...cargo, "test", "--doc", ...docCrates.flatMap((c) => ["-p", c]), "--locked"]]);
  } else if (plan.contract_typegen_check) rust.push(["contract:typegen-check", ["mise", "run", "contract:typegen-check"]]);
  if (rust.length) lanes.rust = rust;
  for (const k of ["hk_check", "hk_validate", "toolchain_check", "fnox_check", "pitchfork_check", "deny_check", "actions_lock_check", "shellcheck", "doc_links_check", "media_dirs_check", "ael_check"] as BoolKey[]) {
    if (plan[k]) { const t = k.replaceAll("_", "-"); stat.push([t, ["mise", "run", t]]); }
  }
  if (plan.arbitre_check) stat.push(["arbitre", Bun.which("arbitre") ? ["arbitre"] : ["mise", "exec", "--", "arbitre"]]);
  if (stat.length) lanes.static = stat;
  if (plan.client_verify) lanes.client = [["client:verify", ["mise", "run", "client:verify"]]];
  const stCmd = ["bash", join(scriptDir, "script-test.sh"), "--jobs", scriptTestJobs];
  // Windows では mise のタスク（run_windows）が、実行しないことを表示して終わる。
  if (WINDOWS && (plan.script_tests_all || plan.script_tests.length)) lanes["script-test"] = [["script-test", ["mise", "run", "script-test"]]];
  else if (plan.script_tests_all) lanes["script-test"] = [["script-test", stCmd]];
  else if (plan.script_tests.length) lanes["script-test"] = [["script-test", [...stCmd, ...plan.script_tests.flatMap((t) => ["--only", t])]]];
  return lanes;
}

async function runFull(root: string, runEnv: Record<string, string | undefined>, reasons: string[]): Promise<number> {
  note(`mode=full (${reasons.length ? reasons.join("; ") : "full"})`);
  return await Bun.spawn(["mise", "run", "verify-lint", ":::", "verify-test", ":::", "verify-static", ":::", "ael-check"], { cwd: root, env: runEnv, stdio: ["inherit", "inherit", "inherit"] }).exited;
}

async function runTargeted(root: string, plan: Plan, lanes: Record<string, LaneItem[]>, runEnv: Record<string, string | undefined>): Promise<[number, string[], number]> {
  const stepNames = Object.values(lanes).flatMap((items) => items.map(([n]) => n));
  note(`mode=targeted (base=${plan.base || "n/a"}, changed=${plan.changed.length}, checks=${stepNames.join(",")})`);
  const failures: [string, number][] = [];
  const startedAt = performance.now();
  await Promise.all(Object.values(lanes).map(async (items) => {
    for (const [name, cmd] of items) {
      // Windows の bash は WSL に解決されるため、直接起動して stdout のあとに stderr をつなぐ。
      const p = Bun.spawn(WINDOWS ? cmd : ["bash", "-c", 'exec "$@" 2>&1', "_", ...cmd], { cwd: root, env: runEnv, stdout: "pipe", stderr: WINDOWS ? "pipe" : "inherit" });
      const [stdout, stderr, rc] = await Promise.all([new Response(p.stdout).text(), p.stderr ? new Response(p.stderr).text() : "", p.exited]);
      const out = stdout + stderr;
      process.stdout.write(`=== [verify] ${name} ===\n${out}${out && !out.endsWith("\n") ? "\n" : ""}`);
      if (rc !== 0) { process.stderr.write(`FAIL: ${name} (exit ${rc})\n`); failures.push([name, rc]); break; }
    }
  }));
  if (failures.length) { note(`失敗: ${failures.map(([n, r]) => `${n}(exit ${r})`).join(", ")}`); return [1, stepNames, startedAt]; }
  return [0, stepNames, startedAt];
}

function noteDocClaims(root: string, base: string): void {
  // 照合の促しだけなので、数えられないとき（共通祖先の無い clone など）は何も出さず、検査の結果も変えない。
  const r = spawnSync("bash", [join(import.meta.dir, "doc-claims"), "--count", ...(base ? ["--base", base] : [])], { cwd: root });
  const n = r.status === 0 ? r.stdout.toString("utf8").trim() : "0";
  if (n !== "0") note(`差分で足した説明文が ${n} 件あります。push の前に mise run doc-claims でコードと照合してください`);
}

async function executePlan(root: string, plan: Plan, jobsArg: string | null): Promise<number> {
  const jobs = jobsArg ?? (process.env.PELWAY_SCRIPT_TEST_JOBS || String(Math.max(1, Math.min(cpus().length || 1, 4))));
  if (!isPosInt(jobs)) { note(`PELWAY_SCRIPT_TEST_JOBS が不正なため終了します: ${jobs}`); return 2; }
  const runEnv = { ...process.env, PELWAY_SCRIPT_TEST_JOBS: jobs };
  let verify = 0, stepNames: string[] | null = null, startedAt = performance.now();
  if (plan.mode === "targeted") {
    const lanes = buildTargetedLanes(import.meta.dir, plan, jobs);
    if (!Object.keys(lanes).length) plan = newPlan("full", plan.base, plan.changed, ["対象検査が空のため全体実行"], true);
    else [verify, stepNames, startedAt] = await runTargeted(root, plan, lanes, runEnv);
  }
  if (plan.mode === "full") verify = await runFull(root, runEnv, plan.full_reasons);
  if (verify !== 0) return verify > 0 ? verify : 1;
  noteDocClaims(root, ["explicit", "staged"].includes(plan.base) ? "" : plan.base);
  if (stepNames !== null) console.log(`verify-plan: Finished in ${((performance.now() - startedAt) / 1000).toFixed(2)}s (mode=targeted, checks=${stepNames.join(",")})`);
  return 0;
}

async function main(): Promise<number> {
  const argv = process.argv.slice(2);
  let forceAll = false, staged = false, runFlag = false, base: string | null = null, root: string | null = null, filesFrom: string | null = null, jobs: string | null = null;
  let files: string[] | null = null, mode: "json" | "dry-run" | "clippy" | "test" | null = null;
  const setMode = (m: "json" | "dry-run" | "clippy" | "test") => { if (mode) die("出力・実行オプションは 1 つだけ指定できます"); mode = m; };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i], [flag, eq] = a.includes("=") ? [a.slice(0, a.indexOf("=")), a.slice(a.indexOf("=") + 1)] : [a, null];
    const val = () => eq ?? (i + 1 < argv.length ? argv[++i] : die(`${flag} には値が必要です`));
    if (flag === "-h" || flag === "--help") { console.log("usage: bun scripts/verify-plan.ts [--all|--full] [--base <ref>|--staged|--file <path>...|--files-from <file>] [--root <dir>] [-j|--jobs <n>] [--run] [--json|--dry-run|--run-rust-clippy|--run-rust-test]"); return 0; }
    else if (flag === "--all" || flag === "--full") forceAll = true;
    else if (flag === "--staged") staged = true;
    else if (flag === "--run") runFlag = true;
    else if (flag === "--json" || flag === "--dry-run") setMode(flag.slice(2) as "json" | "dry-run");
    else if (flag === "--run-rust-clippy") setMode("clippy");
    else if (flag === "--run-rust-test") setMode("test");
    else if (flag === "-j" || flag === "--jobs") { const v = val(); if (!isPosInt(v)) die("--jobs には 1 以上の整数が必要です"); jobs = v; }
    else if (flag === "--base") base = val();
    else if (flag === "--root") root = val();
    else if (flag === "--file") (files ??= []).push(val());
    else if (flag === "--files-from") filesFrom = val();
    else die(`不明な引数: ${a}`);
  }
  if ((files !== null || filesFrom !== null) && (base !== null || staged)) die("--file/--files-from は --base/--staged と併用できません");
  if (runFlag && (mode === "clippy" || mode === "test")) die("--run は --run-rust-clippy/--run-rust-test と併用できません");
  if (!root) {
    const r = spawnSync("git", ["rev-parse", "--show-toplevel"]);
    if (r.status !== 0) die("git の作業ツリーを解決できません");
    root = r.stdout.toString("utf8").replace(/\n$/, "");
  }
  let explicit: string[] | null = null;
  if (files !== null || filesFrom !== null) {
    explicit = [...(files ?? [])];
    if (filesFrom !== null) try { explicit.push(...readFileSync(filesFrom === "-" ? 0 : filesFrom, "utf8").split(/\r?\n/)); } catch (e) { die(`--files-from を読めません: ${e}`); }
  }
  const plan = buildPlan(root, base, staged, forceAll, explicit);
  if (mode === "json" || mode === "dry-run") { console.log(mode === "json" ? JSON.stringify(plan, null, 2) : formatDryRun(plan)); return 0; }
  if (mode === "clippy" || mode === "test") return runRustCommands(root, plan, mode);
  if (runFlag) return await executePlan(root, plan, jobs);
  console.log(formatDryRun(plan));
  return 0;
}

process.exit(await main());
