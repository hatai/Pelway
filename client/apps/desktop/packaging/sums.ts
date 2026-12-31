// 最後のビルドが作った配布物の一覧（SHA256SUMS）と、それに詰めた元のフォルダの一覧（APP_DIRS）。
// 前のビルドのものが同じ場所に残っていても、検査するものと取り違えないようにする。
import { createHash } from "node:crypto";
import { existsSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";

const sumsFile = (dir: string) => join(dir, "SHA256SUMS");
const appDirsFile = (dir: string) => join(dir, "APP_DIRS");
const readLines = (file: string) => (existsSync(file) ? readFileSync(file, "utf8").split("\n").filter(Boolean) : []);
const sumLine = (path: string) => `${createHash("sha256").update(readFileSync(path)).digest("hex")}  ${basename(path)}`;

/** 更新の manifest（`latest.yml`・`latest-linux.yml` など）の名前。 */
export const manifestFiles = (dir: string) =>
  existsSync(dir) ? readdirSync(dir).filter((file) => /^latest.*\.yml$/.test(file)) : [];

/** ビルドの始めに呼ぶ。途中で失敗したときに、前の回の一覧を残さない。 */
export function forgetArtifacts(dir: string): void {
  const manifests = manifestFiles(dir).map((file) => join(dir, file));
  for (const file of [sumsFile(dir), appDirsFile(dir), ...manifests]) rmSync(file, { force: true });
}

/** ビルドの終わりに、作ったファイルのうち配布物だけを `sha256sum -c` で読める形で書き、詰めた元のフォルダも書く。 */
export function recordArtifacts(dir: string, paths: string[], appDirs: string[]): void {
  const artifacts = paths.filter((path) => /\.(AppImage|exe|dmg|zip)$/.test(path)).sort();
  writeFileSync(sumsFile(dir), artifacts.map((path) => `${sumLine(path)}\n`).join(""));
  writeFileSync(appDirsFile(dir), appDirs.map((path) => `${basename(path)}\n`).join(""));
}

/** 最後のビルドが配布物に詰めた、元のフォルダの名前を返す。 */
export function recordedAppDirs(dir: string): string[] {
  const names = readLines(appDirsFile(dir));
  if (names.length === 0)
    throw new Error(`${dir} に、詰めたフォルダの記録が無い（先に mise run desktop:package で作る）`);
  return names;
}

/** 一覧の行を返す。一覧が無いか空のときと、ファイルが一覧を書いた後に変わったときは失敗する。 */
export function verifiedChecksums(dir: string): string[] {
  const lines = readLines(sumsFile(dir));
  if (lines.length === 0) throw new Error(`${dir} に配布物が無い（先に mise run desktop:package で作る）`);
  for (const line of lines) {
    const file = line.slice(line.indexOf("  ") + 2);
    if (!existsSync(join(dir, file)) || sumLine(join(dir, file)) !== line) {
      throw new Error(`${file} が、作ったときの sha256 と合わない`);
    }
  }
  return lines;
}
