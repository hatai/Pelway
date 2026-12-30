// 最後のビルドが作った配布物の一覧（SHA256SUMS）。前の版の配布物が同じ場所に残っていても、検査したものと取り違えないようにする。
import { createHash } from "node:crypto";
import { existsSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";

const sumsFile = (dir: string) => join(dir, "SHA256SUMS");
const sumLine = (path: string) => `${createHash("sha256").update(readFileSync(path)).digest("hex")}  ${basename(path)}`;

/** ビルドの始めに呼ぶ。途中で失敗したときに、前の回の一覧を残さない。 */
export function forgetArtifacts(dir: string): void {
  rmSync(sumsFile(dir), { force: true });
}

/** ビルドの終わりに、作ったファイルのうち配布物だけを `sha256sum -c` で読める形で書く。 */
export function recordArtifacts(dir: string, paths: string[]): void {
  const artifacts = paths.filter((path) => /\.(AppImage|exe|dmg|zip)$/.test(path)).sort();
  writeFileSync(sumsFile(dir), artifacts.map((path) => `${sumLine(path)}\n`).join(""));
}

/** 一覧の行を返す。一覧が無いか空のときと、ファイルが一覧を書いた後に変わったときは失敗する。 */
export function verifiedChecksums(dir: string): string[] {
  const lines = existsSync(sumsFile(dir)) ? readFileSync(sumsFile(dir), "utf8").split("\n").filter(Boolean) : [];
  if (lines.length === 0) throw new Error(`${dir} に配布物が無い（先に mise run desktop:package で作る）`);
  for (const line of lines) {
    const file = line.slice(line.indexOf("  ") + 2);
    if (!existsSync(join(dir, file)) || sumLine(join(dir, file)) !== line) {
      throw new Error(`${file} が、作ったときの sha256 と合わない`);
    }
  }
  return lines;
}
