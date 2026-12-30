import { afterEach, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { listShippedPackages, npmLicensesText } from "./licenses";

const root = mkdtempSync(join(tmpdir(), "pelway-licenses-"));
afterEach(() => rmSync(root, { recursive: true, force: true }));

function addPackage(dir: string, manifest: object, license?: string): void {
  mkdirSync(join(root, dir), { recursive: true });
  writeFileSync(join(root, dir, "package.json"), JSON.stringify(manifest));
  if (license !== undefined) writeFileSync(join(root, dir, "LICENSE.md"), license);
}

test("自分の包みを通した先の依存まで、1 回ずつ並べる", () => {
  addPackage(".", { dependencies: { "@pelway/ui": "*", b: "*" }, devDependencies: { tool: "*" } });
  addPackage("node_modules/@pelway/ui", { name: "@pelway/ui", version: "0.0.0", dependencies: { a: "*" } });
  addPackage("node_modules/a", { name: "a", version: "1.0.0", license: "MIT", dependencies: { b: "*" } }, "A の文面");
  addPackage("node_modules/b", { name: "b", version: "2.0.0", license: "ISC" });

  const packages = listShippedPackages(root);
  expect(packages.map((found) => `${found.name}@${found.version}`)).toEqual(["a@1.0.0", "b@2.0.0"]);
  const text = npmLicensesText(packages);
  expect(text).toContain("A の文面");
  // 文面のファイルを同梱しない包みは、宣言したライセンスの名前を出す。
  expect(text).toContain("b@2.0.0\nISC");
});

test("ライセンスの分からない依存と、見つからない依存があると失敗する", () => {
  addPackage(".", { dependencies: { a: "*" } });
  expect(() => listShippedPackages(root)).toThrow("a が見つからない");
  addPackage("node_modules/a", { name: "a", version: "1.0.0" });
  expect(() => npmLicensesText(listShippedPackages(root))).toThrow("a@1.0.0 のライセンスが分からない");
});
