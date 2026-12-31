// Linux の AppImage の入れ替え。electron-updater は、今の版を消してから新しい版を移すので、移すのに失敗すると起動できる版が残らない。
import { chmodSync, copyFileSync, mkdtempSync, renameSync, rmSync } from "node:fs";
import { basename, dirname, join } from "node:path";
import electronUpdater from "electron-updater";

/** 今の版と同じフォルダに写し終えてから置き換える。どこで失敗しても、今の版は残る。 */
export function replaceAppImage(current: string, downloaded: string): void {
  const folder = dirname(current);
  // 利用者が版の番号の無い名前に変えていれば、その名前を保つ（electron-updater と同じ決め方）。
  const hasVersion = /\d+\.\d+\.\d+/.test(basename(current));
  const destination = hasVersion ? join(folder, basename(downloaded)) : current;
  // 名前の決まった一時ファイルにすると、同じ名前の利用者のファイルやリンク先を書き換えうる。
  const staging = mkdtempSync(join(folder, ".pelway-update-"));
  try {
    const staged = join(staging, basename(downloaded));
    copyFileSync(downloaded, staged);
    chmodSync(staged, 0o755);
    renameSync(staged, destination);
  } finally {
    rmSync(staging, { recursive: true, force: true });
  }
  if (destination !== current) rmSync(current);
}

/** 入れ替えだけを差し替える。終了のときにだけ呼ばれるので、入れ替えた版の起動はしない。 */
export class SafeAppImageUpdater extends electronUpdater.AppImageUpdater {
  protected override doInstall(): boolean {
    const current = process.env["APPIMAGE"];
    const downloaded = this.installerPath;
    if (current === undefined || downloaded == null) throw new Error("入れ替える AppImage の場所が分からない");
    replaceAppImage(current, downloaded);
    return true;
  }
}
