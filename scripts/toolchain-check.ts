// mise run toolchain-check の本体。bash を介さず Bun から起動する（Windows の bash は WSL に解決されるため）。
// Windows の実行ファイルには .exe が付くので、ホストの target triple から拡張子を決める。
import { existsSync } from "node:fs";
import { join } from "node:path";
import { exitStatus, toolCmd } from "./lib/tool-cmd";

const run = (cmd: string[]): string => {
  const r = Bun.spawnSync(cmd, { stdout: "pipe", stderr: "inherit" });
  if (r.exitCode !== 0) {
    console.error(`${cmd.join(" ")} が失敗（exit ${r.exitCode}）`);
    process.exit(exitStatus(r.exitCode));
  }
  return new TextDecoder().decode(r.stdout);
};
const show = (cmd: string[]) => {
  const r = Bun.spawnSync(cmd, { stdout: "inherit", stderr: "inherit" });
  if (r.exitCode !== 0) process.exit(exitStatus(r.exitCode));
};

show([toolCmd("rustc"), "--version"]);
show([toolCmd("cargo"), "--version"]);
show([toolCmd("rustfmt"), "--version"]);
show([toolCmd("cargo"), "clippy", "--version"]);

const sysroot = run([toolCmd("rustc"), "--print", "sysroot"]).trim();
const host = run([toolCmd("rustc"), "-vV"]).split(/\r?\n/).find((l) => l.startsWith("host:"))?.slice("host:".length).trim() ?? "";
const exe = host.includes("-windows-") ? ".exe" : "";
const profdata = join(sysroot, "lib", "rustlib", host, "bin", `llvm-profdata${exe}`);
const cov = join(sysroot, "lib", "rustlib", host, "bin", `llvm-cov${exe}`);
if (!existsSync(profdata) || !existsSync(cov)) {
  console.error(
    `llvm-tools is missing from the project toolchain (expected ${profdata} and ${cov}). Declare it in mise.toml rust.components and run mise install --locked. Do not rely on implicit rustup auto-download.`,
  );
  process.exit(1);
}
show([profdata, "--version"]);
show([cov, "--version"]);

// components の名前が rustup の導入済み一覧（-<target> を除いた名前）にあるかを照合する。
// 別名（llvm-tools-preview など）で書くと mise が導入済みと判定できず、mise exec のたびに
// rust を入れ直す（#596）。成分の実体は上の検査で揃っていても、名前のずれはここで落とす。
const version = run(["mise", "config", "get", "-f", "mise.toml", "tools.rust.version"]).trim();
const installed = new Set(
  run([toolCmd("rustup"), "component", "list", "--installed", "--toolchain", version])
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter(Boolean)
    .map((l) => (l.endsWith(`-${host}`) ? l.slice(0, -`-${host}`.length) : l)),
);
const components = run(["mise", "config", "get", "-f", "mise.toml", "tools.rust.components"])
  .replace(/[\[\]",]/g, "")
  .split(/\s+/)
  .filter(Boolean);
const missing = components.filter((c) => !installed.has(c));
if (missing.length > 0) {
  console.error(
    `rust.components in mise.toml has name(s) not in 'rustup component list --installed --toolchain ${version}': ${missing.join(" ")}. Use the name rustup lists (without the -${host} suffix).`,
  );
  process.exit(1);
}
console.log(`rust.components match rustup installed components: ${components.join(" ")}`);
