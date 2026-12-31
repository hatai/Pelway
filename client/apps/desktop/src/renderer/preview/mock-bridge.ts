// preload の橋の第 2 の実装。main も preload も無い所（試験やカタログ）で画面を動かす。
// 宣言（packages/contracts/src/ipc.ts）にチャンネルを足したら、同じ変更でここにも足す（mock-bridge.test.ts が確かめる）。
import { installElectronBridge } from "@octanejs/electron";
import {
  OPEN_LINK_CHANNEL,
  PREVIOUS_EXIT_CHANNEL,
  SERVER_CONFIG_CHANNEL,
  SERVER_TOKEN_CLEAR_CHANNEL,
  SERVER_TOKEN_LOAD_CHANNEL,
  SERVER_TOKEN_SAVE_CHANNEL,
  UPDATE_CHANNEL,
  type IpcInvokeChannel,
  type PreviousExit,
  type SaveServerTokenRequest,
  type ServerConfigReply,
  type ServerTokenClearReply,
  type ServerTokenLoadReply,
  type ServerTokenSaveReply,
  type UpdateReply,
} from "@pelway/contracts";

/** 既定の応答。トークンは、本物と違ってこの橋のメモリにだけ持つ。リンクは開かない。 */
function createHandlers() {
  let token: string | null = null;
  return {
    [SERVER_CONFIG_CHANNEL]: async (): Promise<ServerConfigReply> => ({ serverUrl: "http://127.0.0.1:8787" }),
    [OPEN_LINK_CHANNEL]: async (_href: string): Promise<void> => {},
    [PREVIOUS_EXIT_CHANNEL]: async (): Promise<PreviousExit> => ({ isUnclean: false }),
    [UPDATE_CHANNEL]: async (): Promise<UpdateReply> => ({ readyVersion: null }),
    [SERVER_TOKEN_SAVE_CHANNEL]: async (request: SaveServerTokenRequest): Promise<ServerTokenSaveReply> => {
      token = request.token;
      return { saved: true };
    },
    [SERVER_TOKEN_LOAD_CHANNEL]: async (): Promise<ServerTokenLoadReply> => ({ token }),
    [SERVER_TOKEN_CLEAR_CHANNEL]: async (): Promise<ServerTokenClearReply> => {
      token = null;
      return { cleared: true };
    },
  } satisfies Record<IpcInvokeChannel, (...args: never[]) => Promise<unknown>>;
}

type MockHandlers = ReturnType<typeof createHandlers>;

/**
 * 模擬の橋を画面に入れる。`overrides` で応答をチャンネルごとに差し替える。
 * 返す `calls` には、画面が送った要求が `[チャンネル, ...引数]` の形で順に入る。
 */
export function installMockBridge(overrides: Partial<MockHandlers> = {}): { calls: unknown[][] } {
  const handlers = new Map<string, (...args: never[]) => Promise<unknown>>(
    Object.entries({ ...createHandlers(), ...overrides }),
  );
  const calls: unknown[][] = [];
  const bridge = {
    async invoke(channel: string, ...args: unknown[]): Promise<unknown> {
      const handler = handlers.get(channel);
      if (handler === undefined) throw new Error(`IPC channel is not mocked: ${channel}`);
      calls.push([channel, ...args]);
      return handler(...(args as never[]));
    },
    // main から送るチャンネルはまだ宣言に無い。足すときは、ここで listener を受ける。
    on(channel: string): () => void {
      throw new Error(`IPC channel is not mocked: ${channel}`);
    },
  };
  // 型は組み込みの octane:* を含む API を求めるが、Pelway の橋は invoke と on だけを持つ（ADR 0014）。
  installElectronBridge(bridge as unknown as Parameters<typeof installElectronBridge>[0]);
  return { calls };
}
