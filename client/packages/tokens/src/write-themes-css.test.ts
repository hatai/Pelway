import { describe, expect, test } from "bun:test";
import { spawnSync } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { symlinkTest } from "../../../test/platform";

// 包みを写し、import.meta.main を持たない処理系を本体の先頭で消して再現する（import は巻き上げられるので先頭に足せる）。
// package.json も写すので、`@pelway/tokens/generate` は写した包みの中で解決する。
function withCopiedPackage(run: (root: string, entry: string) => void): void {
  const root = mkdtempSync(join(tmpdir(), "write-themes-css-"));
  try {
    const src = join(root, "tokens", "src");
    mkdirSync(src, { recursive: true });
    copyFileSync(join(import.meta.dirname, "..", "package.json"), join(root, "tokens", "package.json"));
    for (const file of ["generate.ts", "write-css-from.ts"]) {
      copyFileSync(join(import.meta.dirname, file), join(src, file));
    }
    const entry = join(src, "write-themes-css.ts");
    const source = readFileSync(join(import.meta.dirname, "write-themes-css.ts"), "utf8");
    writeFileSync(entry, `delete (import.meta as { main?: boolean }).main;\n${source}`);
    run(root, entry);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

function expectMissingMainFailure(root: string, entry: string): void {
  const result = spawnSync("node", [entry, join(root, "tokens.css")], { encoding: "utf8" });
  expect(result.error).toBeUndefined();
  expect(result.status).toBe(1);
  expect(result.stderr).toContain("には import.meta.main が無い");
}

describe("import.meta.main の無い処理系", () => {
  test("直接動かすと CSS を書かずに成功で終わらず、原因を示して失敗する", () => {
    withCopiedPackage((root, entry) => expectMissingMainFailure(root, entry));
  });

  symlinkTest("シンボリックリンク経由で直接動かしても、原因を示して失敗する", () => {
    withCopiedPackage((root) => {
      const linked = join(root, "linked");
      symlinkSync(join(root, "tokens"), linked, "dir");
      expectMissingMainFailure(root, join(linked, "src", "write-themes-css.ts"));
    });
  });

  test("ほかのファイルから import するだけなら失敗しない", () => {
    withCopiedPackage((root) => {
      const importer = join(root, "importer.mjs");
      writeFileSync(
        importer,
        'import { writeThemesCss } from "./tokens/src/write-themes-css.ts";\nconsole.log(typeof writeThemesCss);\n',
      );
      const result = spawnSync("node", [importer], { encoding: "utf8" });
      expect(result.error).toBeUndefined();
      expect(result.status).toBe(0);
      expect(result.stdout.trim()).toBe("function");
    });
  });
});
