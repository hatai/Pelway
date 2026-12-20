#!/usr/bin/env bun
/** Diff-based local verification planner and targeted Rust runner for Pelway. */
import { spawnSync } from "node:child_process";
import { readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { basename, dirname, join, relative, sep } from "node:path";

type BoolKey =
  | "hk_check" | "hk_validate" | "toolchain_check" | "fnox_check" | "pitchfork_check"
  | "deny_check" | "actions_lock_check" | "arbitre_check" | "shellcheck"
  | "client_verify" | "contract_typegen_check" | "rust_fmt" | "rust_all" | "script_tests_all";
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
];
const ALWAYS_FULL = new Set([
  "mise.toml", "mise.lock", "mise.security.toml", "mise.security.lock", "scripts/agent-verify-run",
  "scripts/agent-verify-record", "scripts/agent-verify-marker-read", "scripts/agent-verify-paths.sh", "scripts/verify-plan.ts",
]);
const EXACT_FLAGS: Record<string, BoolKey[]> = {
  "hk.pkl": ["hk_validate"], "fnox.toml": ["fnox_check"], "pitchfork.toml": ["pitchfork_check"],
  "deny.toml": ["deny_check"], "deny-warn.toml": ["deny_check"], "GLOSSARY.md": ["client_verify"],
};
const SCRIPT_EXACT_FLAGS: Record<string, BoolKey[]> = {
  "scripts/script-test.sh": ["script_tests_all"], "scripts/actions-lock-check.sh": ["actions_lock_check"], "scripts/deny-warn-extract.sh": ["deny_check"],
};
const KNOWN_ROOT_FILES = new Set([
  "AGENTS.md", "CLAUDE.md", "README.md", ".env.schema", "agent-team.toml", "agent-team.local.toml.example", "renovate.json", "t3.json",
  ".worktreeinclude", "typos.toml", ".gitleaks.toml", ".semgrepignore", "osv-scanner.toml", ".octocov.yml", ".kodiak.toml", "skills-lock.json",
  "opencode.json", "opencode.jsonc", ".gitignore", ".gitattributes",
]);
const KNOWN_PREFIXES = ["docs/", ".agents/", ".claude/", "evals/", "assets/", ".trunk/", ".devin/", ".opencode/", ".pelway-review/"];
const DIR_RULES: [string, string[]][] = [
  ["docs/adr/", ["scripts/tests/repo-doc-invariants.test.sh", "scripts/tests/routine-safety-docs.test.sh", "scripts/tests/production-topology-docs.test.sh"]],
  ["crates/pelway-client-ui/i18n/", ["scripts/tests/repo-doc-invariants.test.sh"]],
  ["client/apps/", ["scripts/tests/repo-doc-invariants.test.sh"]],
  ["client/packages/", ["scripts/tests/repo-doc-invariants.test.sh"]],
  ["client/packages/contracts/src/generated/", ["scripts/tests/contract-typegen.test.sh"]],
  [".agents/skills/", ["scripts/tests/repo-doc-invariants.test.sh", "scripts/tests/conductor-watch-ensure.test.sh", "scripts/tests/skill-invocation-contract-docs.test.sh", "scripts/tests/skill-self-containment.test.sh"]],
  [".claude/skills/", ["scripts/tests/repo-doc-invariants.test.sh", "scripts/tests/conductor-watch-ensure.test.sh"]],
  [".github/workflows/", ["scripts/tests/actions-lock-check.test.sh", "scripts/tests/mise-pin.test.sh", "scripts/tests/workflow-lock-comments.test.sh", "scripts/tests/pin-inventory.test.sh"]],
  ["scripts/demo-check/", ["scripts/demo-check/selftest.sh", "scripts/tests/shellcheck.test.sh"]],
  ["scripts/agent-sandbox/", ["scripts/tests/agent-sandbox.test.sh", "scripts/tests/agent-sandbox-mise-trust.test.sh"]],
  ["scripts/contract-", ["scripts/tests/contract-typegen.test.sh"]],
  ["evals/agent-team/", ["scripts/tests/agent-team-evals.test.sh"]],
  [".devin/", ["scripts/tests/agent-sandbox.test.sh", "scripts/tests/agent-gh-verify-gate.test.sh"]],
  [".opencode/", ["scripts/tests/agent-sandbox.test.sh", "scripts/tests/review-context-scan.test.sh"]],
  [".pelway-review/", ["scripts/tests/agent-sandbox.test.sh", "scripts/tests/review-context-scan.test.sh"]],
];

const byteCmp = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);
const sortedUnique = (items: Iterable<string>) => [...new Set(items)].sort(byteCmp);
const isVerifyState = (p: string) => p === ".pelway-verify" || p.startsWith(".pelway-verify/");
const toPosix = (p: string) => (sep === "/" ? p : p.split(sep).join("/"));
const isFile = (p: string) => { try { return statSync(p).isFile(); } catch { return false; } };
const isDir = (p: string) => { try { return statSync(p).isDirectory(); } catch { return false; } };
const runGit = (root: string, args: string[]) => spawnSync("git", ["-C", root, ...args], { maxBuffer: 64 * 1024 * 1024 });
const cargoCmd = () => (Bun.which("cargo") ? ["cargo"] : ["mise", "exec", "--", "cargo"]);
const tokenRx = (tok: string) => new RegExp(`(?<![A-Za-z0-9_.-])${tok.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(?![A-Za-z0-9_.-])`);
const readText = (full: string) => { try { return readFileSync(full, "utf8"); } catch { return ""; } };
const splitNul = (buf: Buffer) => buf.toString("utf8").split("\0").filter((_, i, a) => i < a.length - 1 || a[i] !== "");
const die = (msg: string, code = 2): never => { console.error(`verify-plan: ${msg}`); process.exit(code); };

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
    return err || !paths ? ["staged", null, err] : ["staged", sortedUnique(paths.filter((p) => !isVerifyState(p))), null];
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
  const filtered = sortedUnique([...changed].filter((p) => !isVerifyState(p)));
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
    changed = sortedUnique(explicit.map((p) => p.trim().replaceAll("\\", "/")).filter((p) => p && !isVerifyState(p)));
    if (!changed.length) return newPlan("full", baseRef, [], ["指定された差分が空のため全体実行"], true);
  } else {
    const [b, c, err] = resolveChanged(root, baseArg, staged);
    baseRef = b;
    if (err || !c) return newPlan("full", baseRef, c ?? [], [err ?? "判定不能"], true);
    if (!(changed = c).length) return newPlan("targeted", baseRef);
  }
  const plan = newPlan("targeted", baseRef, changed), fullReasons: string[] = [], cratePaths: string[] = [], affected = new Set<string>();
  plan.hk_check = true;
  for (const p of changed) {
    if (ALWAYS_FULL.has(p)) fullReasons.push(`共通設定・検証本体が変更された: ${p}`);
    else if (p === "Cargo.toml" || p === "Cargo.lock" || p.startsWith(".cargo/") || p.startsWith(".config/")) plan.rust_all = plan.rust_fmt = plan.deny_check = plan.contract_typegen_check = true;
    else if (p.startsWith("crates/")) { cratePaths.push(p); plan.rust_fmt = true; if (p.endsWith("/Cargo.toml")) plan.deny_check = true; }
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
  if (plan.mode === "full") return [...lines, "reasons:", ...plan.full_reasons.map((r) => `  - ${r}`), "checks: verify-lint, verify-test, verify-static"].join("\n");
  const checks: string[] = plan.rust_fmt ? ["fmt-check"] : [];
  if (plan.rust_all) checks.push("clippy(all)", "test(all)");
  else if (plan.rust_crates.length) checks.push(`clippy(${plan.rust_crates.join(",")})`, `nextest(${plan.rust_crates.join(",")})`);
  if (plan.contract_typegen_check) checks.push("contract:typegen-check");
  for (const k of ["hk_check", "hk_validate", "toolchain_check", "fnox_check", "pitchfork_check", "deny_check", "actions_lock_check", "arbitre_check", "shellcheck", "client_verify"] as BoolKey[]) if (plan[k]) checks.push(k.replaceAll("_", "-"));
  if (plan.script_tests_all) checks.push("script-test(all)");
  else if (plan.script_tests.length) checks.push(`script-test(${plan.script_tests.length})`);
  lines.push(`checks: ${checks.length ? checks.join(", ") : "none"}`);
  if (plan.script_tests.length && !plan.script_tests_all) lines.push("script_tests:", ...plan.script_tests.map((t) => `  - ${t}`));
  return lines.join("\n");
}

function runRustCommands(root: string, plan: Plan, kind: "clippy" | "test"): number {
  const [cmd, ...pre] = cargoCmd(), crates = plan.rust_crates, pArgs = crates.flatMap((c) => ["-p", c]);
  const isFull = plan.mode === "full" || plan.rust_all || !crates.length;
  const cmds: string[][] = kind === "clippy"
    ? [[...pre, "clippy", ...(isFull ? ["--workspace"] : pArgs), "--all-targets", "--locked", "--quiet", "--", "-D", "warnings"]]
    : [[...pre, "nextest", "run", ...(isFull ? ["--workspace"] : pArgs), "--locked", ...(isFull ? [] : ["--no-tests=pass"])]];
  if (!isFull && crates.includes("pelway-gateway"))
    cmds.push(kind === "clippy" ? [...pre, "clippy", "-p", "pelway-gateway", "--all-targets", "--all-features", "--locked", "--quiet", "--", "-D", "warnings"] : [...pre, "nextest", "run", "-p", "pelway-gateway", "--all-features", "--locked", "--no-tests=pass"]);
  if (!isFull && kind === "clippy" && crates.includes("pelway-contract"))
    cmds.push([...pre, "clippy", "-p", "pelway-contract", "--all-targets", "--features", "ts-rs", "--locked", "--quiet", "--", "-D", "warnings"]);
  for (const args of cmds) { const r = spawnSync(cmd, args, { cwd: root, stdio: "inherit" }); if (r.status !== 0) return r.status ?? 1; }
  return 0;
}

function main(): number {
  const argv = process.argv.slice(2);
  let forceAll = false, staged = false, base: string | null = null, root: string | null = null, filesFrom: string | null = null;
  let files: string[] | null = null, mode: "json" | "dry-run" | "clippy" | "test" | null = null;
  const setMode = (m: "json" | "dry-run" | "clippy" | "test") => { if (mode) die("出力・実行オプションは 1 つだけ指定できます"); mode = m; };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i], [flag, eq] = a.includes("=") ? [a.slice(0, a.indexOf("=")), a.slice(a.indexOf("=") + 1)] : [a, null];
    const val = () => eq ?? (i + 1 < argv.length ? argv[++i] : die(`${flag} には値が必要です`));
    if (flag === "-h" || flag === "--help") { console.log("usage: bun scripts/verify-plan.ts [--all|--full] [--base <ref>|--staged|--file <path>...|--files-from <file>] [--root <dir>] [--json|--dry-run|--run-rust-clippy|--run-rust-test]"); return 0; }
    else if (flag === "--all" || flag === "--full") forceAll = true;
    else if (flag === "--staged") staged = true;
    else if (flag === "--json" || flag === "--dry-run") setMode(flag.slice(2) as "json" | "dry-run");
    else if (flag === "--run-rust-clippy") setMode("clippy");
    else if (flag === "--run-rust-test") setMode("test");
    else if (flag === "--base") base = val();
    else if (flag === "--root") root = val();
    else if (flag === "--file") (files ??= []).push(val());
    else if (flag === "--files-from") filesFrom = val();
    else die(`不明な引数: ${a}`);
  }
  if ((files !== null || filesFrom !== null) && (base !== null || staged)) die("--file/--files-from は --base/--staged と併用できません");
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
  if (mode === "clippy" || mode === "test") return runRustCommands(root, plan, mode);
  console.log(mode === "json" ? JSON.stringify(plan, null, 2) : formatDryRun(plan));
  return 0;
}

process.exit(main());
