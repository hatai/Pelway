// temp に TypeScript を生成して整形し、committed generated と一致することを確かめる。
// committed generated には書き込まない。
import { mkdtempSync, rmSync } from "node:fs";
import { join } from "node:path";
import { exitStatus } from "./lib/tool-cmd";
import { generate } from "./contract-typegen";

const root = join(import.meta.dir, "..");
const client = join(root, "client");
const generated = join(client, "packages/contracts/src/generated");

function check(): number {
  // client/ の中に作る。target/ 配下は bun fmt が無視するため。
  const tmp = mkdtempSync(join(client, ".contract-typegen-check."));
  try {
    const gen = generate(tmp);
    if (gen !== 0) return gen;
    const compare = Bun.spawnSync(
      [process.execPath, join(import.meta.dir, "contract-generated-diff.ts"), tmp, generated],
      { stdout: "inherit", stderr: "inherit" },
    );
    return exitStatus(compare.exitCode);
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
}

if (import.meta.main) process.exit(check());
