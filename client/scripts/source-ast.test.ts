import { expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { readRegularFile, sourceFilesInRoots } from "./source-ast";
import { symlinkTest } from "../test/platform";

test("走査では dist と node_modules を外し、通常の TypeScript ソースだけを返す", () => {
  const root = mkdtempSync(join(tmpdir(), "pelway-source-scan-"));
  writeFileSync(join(root, "keep.tsx"), "export {};\n");
  writeFileSync(join(root, "skip.test.ts"), "export {};\n");
  writeFileSync(join(root, "skip.stories.tsx"), "export {};\n");
  writeFileSync(join(root, "skip.js"), "export {};\n");
  for (const directory of ["dist", "node_modules"]) {
    mkdirSync(join(root, directory));
    writeFileSync(join(root, directory, "generated.tsx"), "export {};\n");
  }
  expect(sourceFilesInRoots([root]).map((file) => file.split(/[\\/]/).at(-1))).toEqual(["keep.tsx"]);
});

symlinkTest("走査ルートとファイルの symlink を拒否する", () => {
  const root = mkdtempSync(join(tmpdir(), "pelway-source-scan-link-"));
  writeFileSync(join(root, "target.tsx"), "export {};\n");
  symlinkSync(join(root, "target.tsx"), join(root, "linked.tsx"));
  expect(() => sourceFilesInRoots([root])).toThrow("symlink");

  const realRoot = mkdtempSync(join(tmpdir(), "pelway-source-scan-real-"));
  symlinkSync(realRoot, `${realRoot}-link`, "dir");
  expect(() => sourceFilesInRoots([`${realRoot}-link`])).toThrow("symlink");
});

symlinkTest("読み込みは固定ルートの外と symlink を拒否する", () => {
  const root = mkdtempSync(join(tmpdir(), "pelway-source-read-root-"));
  const outside = mkdtempSync(join(tmpdir(), "pelway-source-read-outside-"));
  const outsideFile = join(outside, "outside.ts");
  writeFileSync(outsideFile, "export {};\n");
  expect(() => readRegularFile(outsideFile, root)).toThrow("固定ルートの外");

  const linked = join(root, "linked.ts");
  symlinkSync(outsideFile, linked);
  expect(() => readRegularFile(linked, root)).toThrow("symlink");
});
