// 試験が、Linux や権限のある環境でしか使えない仕組みに頼るかどうかを、使う前に確かめる。
// 使えない環境では、その仕組みに頼る試験だけを飛ばす。本体の保護（symlink の拒否など）は変えない。
import { mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "bun:test";

function symlinksAllowed(): boolean {
  const dir = mkdtempSync(join(tmpdir(), "pelway-symlink-probe-"));
  try {
    writeFileSync(join(dir, "target"), "");
    symlinkSync(join(dir, "target"), join(dir, "link"));
    return true;
  } catch {
    return false;
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

const canSymlink = symlinksAllowed();
const flockWriteAvailable = process.platform !== "win32" && Bun.which("flock") !== null;

/** symlink を作れる環境でだけ動く試験。Windows では開発者モードか管理者の権限が要る。 */
export const symlinkTest = canSymlink ? test : test.skip;
/** flock を使う書き込み排他が本体と同じように動く環境でだけ動く試験。Windows では本体が書き込み自体を拒否する。 */
export const flockTest = flockWriteAvailable ? test : test.skip;
/** symlink と flock の両方を使う書き込み試験が本体と同じように動く環境でだけ動く試験。 */
export const flockSymlinkTest = canSymlink && flockWriteAvailable ? test : test.skip;
/** 名前付きパイプを作る mkfifo がある環境でだけ動く試験。 */
export const fifoTest = Bun.which("mkfifo") !== null ? test : test.skip;
/** POSIX の sh とプロセスの扱い（シグナル・子の終了）がある環境でだけ動く試験。 */
export const posixTest = process.platform !== "win32" && Bun.which("sh") !== null ? test : test.skip;
