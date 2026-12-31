// 自動更新（ADR 0014 の「自動更新」）。取得先は配布物の中の app-update.yml だけにあり、元の値は packaging/channel.ts が持つ。
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { UPDATE_CHANNEL, type UpdateReply } from "@pelway/contracts";
import type { Log } from "@pelway/logging";
import { toUserError } from "@pelway/user-errors";
import type { WebRequest } from "electron";
import type { AppUpdater } from "electron-updater";
import { isTrustedSender, type IpcEventLike } from "./security";
import type { IpcMainLike } from "./server-config";

export interface UpdaterLike extends Pick<
  AppUpdater,
  "logger" | "disableWebInstaller" | "isUpdateSupported" | "checkForUpdates"
> {
  netSession: { webRequest: Pick<WebRequest, "onBeforeRequest"> };
}

export interface LoadedUpdater {
  updater: UpdaterLike;
  /** 取得先のフォルダの URL。 */
  feedUrl: string;
}
type Manifest = Parameters<UpdaterLike["isUpdateSupported"]>[0];

/** `/`・`\`・`:`・`%` を含まない名前だけを許し、取得先のフォルダの外を指せないようにする。 */
const PLAIN_FILE_NAME = /^[A-Za-z0-9][A-Za-z0-9._-]*$/;

/** electron-updater は、manifest に別のオリジンの URL があればそこから取る。取りに行く前に断る。 */
function rejectOutsideFiles({ files, path }: Manifest): void {
  // path は files が無い古い形の manifest で使われる。
  const names = [...(files ?? []).map(({ url }) => url), ...(path === undefined ? [] : [path])];
  if (!names.every((name) => PLAIN_FILE_NAME.test(name))) {
    throw new Error("更新の manifest が、取得先のフォルダの外を指している");
  }
}

/** electron-updater が読むのと同じ、配布物の中の app-update.yml から取得先を読む。 */
export function readFeedUrl(resources: string): string {
  const url = /^url: (\S+)$/m.exec(readFileSync(join(resources, "app-update.yml"), "utf8"))?.[1];
  if (url === undefined || !URL.canParse(url) || !url.endsWith("/")) throw new Error("更新の取得先を読めない");
  return new URL(url).href;
}

/**
 * 新しい版を確かめ、あれば取っておく。入れ替えはアプリの終了のときに electron-updater が行う。
 * macOS は署名が無いと更新できないので、何もしない。失敗しても throw しない。
 */
export async function startUpdate(
  app: { isPackaged: boolean; platform: string },
  loadUpdater: () => LoadedUpdater,
  log: Log,
): Promise<UpdateReply> {
  if (!app.isPackaged || (app.platform !== "win32" && app.platform !== "linux")) return { readyVersion: null };
  try {
    const { updater, feedUrl } = loadUpdater();
    // リダイレクトの先も含めて、更新の通信を取得先のフォルダの中だけに限る。このセッションは更新だけが使う。
    updater.netSession.webRequest.onBeforeRequest(({ url }, respond) => respond({ cancel: !url.startsWith(feedUrl) }));
    updater.logger = {
      info: (text) => log("info", `更新: ${text}`),
      warn: (text) => log("warn", `更新: ${text}`),
      error: (text) => log("error", `更新: ${text}`),
    };
    updater.disableWebInstaller = true;
    const isSupported = updater.isUpdateSupported;
    updater.isUpdateSupported = (manifest) => {
      rejectOutsideFiles(manifest);
      return isSupported(manifest);
    };
    const found = await updater.checkForUpdates();
    if (!found?.downloadPromise) return { readyVersion: null };
    await found.downloadPromise;
    return { readyVersion: found.updateInfo.version };
  } catch (error) {
    log("error", "新しい版を取得できなかった", error);
    return { error: toUserError(error) };
  }
}

/** 更新の結果を画面に渡す。画面が先に聞いたときは、取り終わるか失敗するまで待たせる。 */
export function registerUpdateIpc(ipcMain: IpcMainLike, trustedOrigin: string, update: Promise<UpdateReply>): void {
  ipcMain.handle(UPDATE_CHANNEL, (event): Promise<UpdateReply> => {
    if (!isTrustedSender(event as IpcEventLike, trustedOrigin)) throw new Error("untrusted IPC sender");
    return update;
  });
}
