import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";

test("画面の入口がテーマ用の CSS と既定のテーマ属性を持つ", () => {
  const html = readFileSync(join(import.meta.dir, "index.html"), "utf8");
  expect(html).toContain('data-pw-theme="light"');
  expect(html).toContain('data-pw-platform="desktop"');
  expect(html).toContain('<link rel="stylesheet" href="./generated/tokens.css" />');
  expect(html).toContain('<link rel="stylesheet" href="./app.css" />');
});
