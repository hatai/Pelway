// 発言のリンクを OS のブラウザで開く（ADR 0020）。画面の検査を信頼せず、開く直前にもう一度確かめる。
import { OPEN_LINK_CHANNEL } from "@pelway/contracts";
import { isTrustedSender, type IpcEventLike } from "./security";
import type { IpcMainLike } from "./server-config";

/** 開いてよい URL を、OS に渡す形で返す。`https:` で、資格情報の無いものだけを許す。 */
function openableUrl(value: unknown): string | null {
  if (typeof value !== "string" || !URL.canParse(value)) return null;
  const { protocol, username, password, href } = new URL(value);
  return protocol === "https:" && username === "" && password === "" ? href : null;
}

export function registerOpenLinkIpc(
  ipcMain: IpcMainLike,
  trustedOrigin: string,
  openExternal: (url: string) => Promise<void>,
): void {
  ipcMain.handle(OPEN_LINK_CHANNEL, async (event, value) => {
    if (!isTrustedSender(event as IpcEventLike, trustedOrigin)) throw new Error("untrusted IPC sender");
    const url = openableUrl(value);
    if (url === null) throw new Error("link is not allowed");
    try {
      await openExternal(url);
    } catch {
      // OS のエラーの文には URL が入ることがある。画面には送らない。
      throw new Error("failed to open link");
    }
  });
}
