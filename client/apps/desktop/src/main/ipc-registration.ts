import { IPC_INVOKE_CHANNELS, type IpcInvokeChannel } from "@pelway/contracts";

/** invoke チャンネルごとの登録処理。宣言外のキーは excess property check が、欠けたキーは Record の型が拒否する。 */
export type DeclaredIpcRegistrations = Readonly<Record<IpcInvokeChannel, () => void>>;

/** 宣言した invoke チャンネルの登録を 1 回ずつ実行する。 */
export function registerDeclaredIpcHandlers(registrations: DeclaredIpcRegistrations): void {
  for (const channel of IPC_INVOKE_CHANNELS) registrations[channel]();
}
