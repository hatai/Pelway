import { useInvoke } from "@octanejs/electron";
import {
  BRIDGE_GLOBAL,
  SERVER_TOKEN_CLEAR_CHANNEL,
  SERVER_TOKEN_LOAD_CHANNEL,
  SERVER_TOKEN_SAVE_CHANNEL,
  type ServerTokenClearReply,
  type ServerTokenLoadReply,
  type ServerTokenSaveReply,
} from "@pelway/contracts";

type Invoke = (channel: string, ...args: unknown[]) => Promise<unknown>;

/** 保存したトークンを読む。描画の途中で必要になる読み出しなので、結果を返す `useInvoke` を使う。 */
export function useServerToken(deps: readonly unknown[] = []): ServerTokenLoadReply {
  return useInvoke<ServerTokenLoadReply>(SERVER_TOKEN_LOAD_CHANNEL, undefined, { deps });
}

function invoke<T>(channel: string, ...args: unknown[]): Promise<T> {
  const bridge = (globalThis as { [BRIDGE_GLOBAL]?: { invoke: Invoke } })[BRIDGE_GLOBAL];
  if (bridge === undefined) throw new Error("Electron bridge is not available");
  return bridge.invoke(channel, ...args) as Promise<T>;
}

export function saveServerToken(token: string): Promise<ServerTokenSaveReply> {
  return invoke<ServerTokenSaveReply>(SERVER_TOKEN_SAVE_CHANNEL, { token });
}

export function clearServerToken(): Promise<ServerTokenClearReply> {
  return invoke<ServerTokenClearReply>(SERVER_TOKEN_CLEAR_CHANNEL);
}
