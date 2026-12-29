import { PREVIOUS_EXIT_CHANNEL, type PreviousExit } from "@pelway/contracts";
import { isTrustedSender, type IpcEventLike } from "./security";
import type { IpcMainLike } from "./server-config";

/** 前回きれいに終わらなかったかを、画面に渡す。画面は最初の描画の後に聞くので、`onAsked` で画面を出せたことが分かる。 */
export function registerPreviousExitIpc(
  ipcMain: IpcMainLike,
  trustedOrigin: string,
  reply: PreviousExit,
  onAsked: () => void,
): void {
  ipcMain.handle(PREVIOUS_EXIT_CHANNEL, (event): PreviousExit => {
    if (!isTrustedSender(event as IpcEventLike, trustedOrigin)) throw new Error("untrusted IPC sender");
    onAsked();
    return reply;
  });
}
