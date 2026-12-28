// committed generated を Rust の契約型から書き直し、bun fmt の整形に合わせる。
import { join } from "node:path";
import { exitStatus, toolCmd } from "./lib/tool-cmd";

const root = join(import.meta.dir, "..");

export function generate(out: string): number {
  const gen = Bun.spawnSync(
    toolCmd("cargo", "run", "--quiet", "-p", "pelway-contract", "--features", "ts-rs", "--bin", "export-contract-types", "--locked", "--", "--out-dir", out),
    { cwd: root, stdout: "inherit", stderr: "inherit" },
  );
  if (gen.exitCode !== 0) return exitStatus(gen.exitCode);
  const fmt = Bun.spawnSync([process.execPath, "fmt", "."], { cwd: out, stdout: "ignore", stderr: "inherit" });
  return fmt.exitCode === 0 ? 0 : exitStatus(fmt.exitCode);
}

if (import.meta.main) {
  const out = join(root, "client/packages/contracts/src/generated");
  const code = generate(out);
  if (code === 0) console.log(`contract-typegen: wrote ${out}`);
  process.exit(code);
}
