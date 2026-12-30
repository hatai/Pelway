import { join } from "node:path";

/**
 * 窓のアイコンのパス。mainDir は、ビルドした main（out/main）の場所。
 * 配布版では electron-builder.config.ts が asar の隣に置いた系統ごとのもの、それ以外では開発版のものを使う。
 */
export function windowIcon(mainDir: string, isPackaged: boolean): string {
  return isPackaged
    ? join(mainDir, "../../../icon.png")
    : join(mainDir, "../../../../../assets/logo/png/pelway-appicon-light-512.png");
}
