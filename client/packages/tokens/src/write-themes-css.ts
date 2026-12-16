import { existsSync, mkdirSync, readFileSync, realpathSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { generateThemesCss } from "@pelway/tokens/generate";

function sameFile(left: string, right: string): boolean {
  if (resolve(left) === resolve(right)) return true;
  if (!existsSync(right)) return false;
  try {
    if (realpathSync(left) === realpathSync(right)) return true;
    const leftStat = statSync(left);
    const rightStat = statSync(right);
    return leftStat.dev === rightStat.dev && leftStat.ino === rightStat.ino;
  } catch {
    return false;
  }
}

/** 正本の tokens JSON から CSS を作り、outputPath に書く。 */
export function writeThemesCss(outputPath: string): void {
  const moduleDir = dirname(fileURLToPath(import.meta.url));
  const tokensPath = join(moduleDir, "../../../../docs/design-system/tokens/pelway.tokens.json");
  const absoluteOutputPath = resolve(outputPath);
  if (sameFile(tokensPath, absoluteOutputPath)) throw new Error("出力先が正本 JSON と同じ実ファイルです");
  const css = generateThemesCss(readFileSync(tokensPath, "utf8"));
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
