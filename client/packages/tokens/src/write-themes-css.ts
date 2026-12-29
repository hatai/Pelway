import { realpathSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { writeThemesCssFrom } from "#write-css-from";

/** 正本の tokens JSON から CSS を作り、outputPath に書く。 */
export function writeThemesCss(outputPath: string): void {
  const moduleDir = dirname(fileURLToPath(import.meta.url));
  const tokensPath = join(moduleDir, "../../../../docs/design-system/tokens/pelway.tokens.json");
  writeThemesCssFrom(tokensPath, outputPath);
}

// import.meta.main の無い処理系では下の判定が偽になり、CSS を書かずに exit 0 で終わる。黙って通さずに失敗させる。
// 設定ファイル（electron-vite と Storybook）からの import は main に頼らないので、直接動かしたときだけ失敗させる。
if (
  import.meta.main === undefined &&
  process.argv[1] !== undefined &&
  realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)
) {
  throw new Error(
    `write-themes-css: この処理系（${process.version}）には import.meta.main が無い。mise.toml で固定した Node で動かす。`,
  );
}

if (import.meta.main) {
  const outputPath = process.argv[2];
  if (outputPath === undefined) {
    console.error("usage: bun run packages/tokens/src/write-themes-css.ts <output.css>");
    process.exit(1);
  }
  writeThemesCss(outputPath);
}
