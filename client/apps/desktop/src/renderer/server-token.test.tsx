import { afterEach, expect, test } from "bun:test";
import { clearElectronBridge, installElectronBridge } from "@octanejs/electron";
import { cleanup, render, screen } from "@octanejs/testing-library";
import { SERVER_TOKEN_CLEAR_CHANNEL, SERVER_TOKEN_LOAD_CHANNEL, SERVER_TOKEN_SAVE_CHANNEL } from "@pelway/contracts";
import { Suspense } from "octane";
import { clearServerToken, saveServerToken, useServerToken } from "./server-token";

afterEach(() => {
  cleanup();
  clearElectronBridge();
});

function TokenProbe() {
  const reply = useServerToken();
  if ("error" in reply) return <output>token-error</output>;
  return <output>{reply.token === null ? "token-empty" : "token-present"}</output>;
}

test("useInvoke で読み出し、installElectronBridge で模擬した橋に保存・読み出し・消去を送る", async () => {
  const secret = "test-token-canary";
  const calls: unknown[][] = [];
  installElectronBridge({
    invoke: async <T,>(channel: string, ...args: unknown[]): Promise<T> => {
      calls.push([channel, ...args]);
      if (channel === SERVER_TOKEN_LOAD_CHANNEL) return { token: secret } as T;
      if (channel === SERVER_TOKEN_SAVE_CHANNEL) return { saved: true } as T;
      if (channel === SERVER_TOKEN_CLEAR_CHANNEL) return { cleared: true } as T;
      throw new Error(`unexpected IPC channel: ${channel}`);
    },
    on: () => () => undefined,
  } as unknown as Parameters<typeof installElectronBridge>[0]);

  render(
    <Suspense fallback={<output>token-loading</output>}>
      <TokenProbe />
    </Suspense>,
  );

  expect(await screen.findByText("token-present")).toBeTruthy();
  expect(screen.queryByText(secret)).toBeNull();

  const saveReply = await saveServerToken(secret);
  const clearReply = await clearServerToken();

  expect(saveReply).toEqual({ saved: true });
  expect(clearReply).toEqual({ cleared: true });
  expect(JSON.stringify(saveReply)).not.toContain(secret);
  expect(calls).toEqual([
    [SERVER_TOKEN_LOAD_CHANNEL],
    [SERVER_TOKEN_SAVE_CHANNEL, { token: secret }],
    [SERVER_TOKEN_CLEAR_CHANNEL],
  ]);
});
