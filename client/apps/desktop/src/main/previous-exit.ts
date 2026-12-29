import { PREVIOUS_EXIT_CHANNEL, type PreviousExit } from "@pelway/contracts";
import { isTrustedSender, type IpcEventLike } from "./security";
import type { IpcMainLike } from "./server-config";

/** 前回きれいに終わらなかったかを、画面に渡す。 */
export function registerPreviousExitIpc(ipcMain: IpcMainLike, trustedOrigin: string, reply: PreviousExit): void {
  ipcMain.handle(PREVIOUS_EXIT_CHANNEL, (event): PreviousExit => {
    if (!isTrustedSender(event as IpcEventLike, trustedOrigin)) throw new Error("untrusted IPC sender");
    return reply;
  });
}
