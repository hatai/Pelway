import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { generateThemesCss } from "@pelway/tokens/generate";

/** 正本の tokens JSON から CSS を作り、outputPath に書く。 */
export function writeThemesCss(outputPath: string): void {
  const moduleDir = dirname(fileURLToPath(import.meta.url));
  const tokensPath = join(moduleDir, "../../../../docs/design-system/tokens/pelway.tokens.json");
  const css = generateThemesCss(readFileSync(tokensPath, "utf8"));
  const absoluteOutputPath = resolve(outputPath);
  mkdirSync(dirname(absoluteOutputPath), { recursive: true });
  writeFileSync(absoluteOutputPath, css);
}

if (import.meta.main) {
  const outputPath = process.argv[2];
  if (outputPath === undefined) {
    console.error("usage: bun run packages/tokens/src/write-themes-css.ts <output.css>");
    process.exit(1);
  }
  writeThemesCss(outputPath);
}
