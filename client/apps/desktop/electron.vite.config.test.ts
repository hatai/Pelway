import { expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { build } from "electron-vite";

// main と preload のビルド出力の検査。electron-vite は既定で dependencies を bundle の外に置く。
// @pelway/contracts の公開先は拡張子の無い相対 import を持つ TypeScript で、Electron（Node）の ESM
// ローダーはそれを読めないため、外に残ると main は app.whenReady() の前に落ちる。bun test は bun 自身が
// 解決して読むので、この経路はビルド出力を見ないと検出できない（Issue 333 PR-2a のレビュー）。
test("main と preload のビルド出力に @pelway/* への import が残らない（bundle に含める）", async () => {
  const outDir = mkdtempSync(join(tmpdir(), "pelway-desktop-build-"));
  // electron-vite は設定ファイルも入力（src/main/index.ts）もカレントディレクトリ基準で解決する。
  const cwd = process.cwd();
  process.chdir(import.meta.dirname);
  try {
    await build({ build: { outDir } });
    const main = readFileSync(join(outDir, "main", "index.js"), "utf8");
    const preload = readFileSync(join(outDir, "preload", "index.cjs"), "utf8");
    // contracts の実体（チャンネルの定数）が出力に含まれ、パッケージへの参照は残らない。
    expect(main).toContain("app:server-config");
    expect(preload).toContain("app:server-config");
    for (const output of [main, preload]) {
      expect(output).not.toMatch(/["']@pelway\/[a-z]+["']/);
    }
  } finally {
    process.chdir(cwd);
    rmSync(outDir, { recursive: true, force: true });
  }
}, 20_000);
