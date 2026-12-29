import {
  closeSync,
  constants,
  fstatSync,
  ftruncateSync,
  mkdirSync,
  openSync,
  readFileSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { dirname, resolve } from "node:path";
import { generateThemesCss } from "@pelway/tokens/generate";

/**
 * tokensPath の JSON から CSS を作り、outputPath に書く。
 * 入力を選べると、正本を出力先に取り違えても見分けられないので、パッケージの外には公開しない。
 * `beforeOutputOpen` は、読んでから書くまでの間に正本が置き換わることを試験で起こすためにある。
 */
export function writeThemesCssFrom(tokensPath: string, outputPath: string, beforeOutputOpen?: () => void): void {
  const absoluteOutputPath = resolve(outputPath);
  if (resolve(tokensPath) === absoluteOutputPath) throw new Error("出力先が正本 JSON と同じ実ファイルです");
  const inputFd = openSync(tokensPath, "r");
  let outputFd: number | undefined;
  try {
    const inputStat = fstatSync(inputFd);
    const css = generateThemesCss(readFileSync(inputFd, "utf8"));
    beforeOutputOpen?.();
    mkdirSync(dirname(absoluteOutputPath), { recursive: true });
    outputFd = openSync(absoluteOutputPath, constants.O_WRONLY | constants.O_CREAT, 0o666);
    const outputStat = fstatSync(outputFd);
    // 読んだ後に、エディターが正本を別のファイルに置き換えて保存することがあるので、今の正本とも比べる。
    for (const tokensStat of [inputStat, statSync(tokensPath)]) {
      if (tokensStat.dev === outputStat.dev && tokensStat.ino === outputStat.ino) {
        throw new Error("出力先が正本 JSON と同じ実ファイルです");
      }
    }
    ftruncateSync(outputFd, 0);
    writeFileSync(outputFd, css);
  } finally {
    if (outputFd !== undefined) closeSync(outputFd);
    closeSync(inputFd);
  }
}
