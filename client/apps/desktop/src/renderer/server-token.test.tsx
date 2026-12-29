import { afterEach, expect, test } from "bun:test";
import { clearElectronBridge, installElectronBridge } from "@octanejs/electron";
import { cleanup, fireEvent, render, screen } from "@octanejs/testing-library";
import { SERVER_TOKEN_CLEAR_CHANNEL, SERVER_TOKEN_LOAD_CHANNEL, SERVER_TOKEN_SAVE_CHANNEL } from "@pelway/contracts";
import { Suspense, useState } from "octane";
import { clearServerToken, saveServerToken, useServerToken } from "./server-token";

const secret = "test-token-canary";

afterEach(() => {
  cleanup();
  clearElectronBridge();
});

function TokenProbe({ version = 0 }: { version?: number }) {
  const reply = useServerToken([version]);
  if ("error" in reply) return <output>token-error</output>;
  return <output>{reply.token === null ? "token-empty" : "token-present"}</output>;
}

function Harness() {
  const [version, setVersion] = useState(0);
  const update = (operation: () => Promise<unknown>) => {
    void operation().then(() => setVersion((current) => current + 1));
  };
  return (
    <div>
      <button type="button" onClick={() => update(() => saveServerToken(secret))}>
        save-token
      </button>
      <button type="button" onClick={() => update(() => clearServerToken())}>
        clear-token
      </button>
      <Suspense fallback={<output>token-loading</output>}>
        <TokenProbe version={version} />
      </Suspense>
    </div>
  );
}

function installBridge(invoke: (channel: string, ...args: unknown[]) => Promise<unknown>) {
  installElectronBridge({
    invoke,
    on: () => () => undefined,
  } as unknown as Parameters<typeof installElectronBridge>[0]);
}

test("useInvoke で読み出し、installElectronBridge で模擬した橋に保存・読み出し・消去を送る", async () => {
  const calls: unknown[][] = [];
  installBridge(async <T,>(channel: string, ...args: unknown[]): Promise<T> => {
    calls.push([channel, ...args]);
    if (channel === SERVER_TOKEN_LOAD_CHANNEL) return { token: secret } as T;
    if (channel === SERVER_TOKEN_SAVE_CHANNEL) return { saved: true } as T;
    if (channel === SERVER_TOKEN_CLEAR_CHANNEL) return { cleared: true } as T;
    throw new Error(`unexpected IPC channel: ${channel}`);
  });

  render(Harness, { props: {} });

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

test("同じマウントのまま保存と消去のあとの読み直しを deps で反映する", async () => {
  const calls: unknown[][] = [];
  let stored: string | null = null;
  installBridge(async <T,>(channel: string, ...args: unknown[]): Promise<T> => {
    calls.push([channel, ...args]);
    if (channel === SERVER_TOKEN_LOAD_CHANNEL) return { token: stored } as T;
    if (channel === SERVER_TOKEN_SAVE_CHANNEL) {
      stored = (args[0] as { token: string }).token;
      return { saved: true } as T;
    }
    if (channel === SERVER_TOKEN_CLEAR_CHANNEL) {
      stored = null;
      return { cleared: true } as T;
    }
    throw new Error(`unexpected IPC channel: ${channel}`);
  });

  render(Harness, { props: {} });
  expect(await screen.findByText("token-empty")).toBeTruthy();

  fireEvent.click(screen.getByRole("button", { name: "save-token" }));
  expect(await screen.findByText("token-present")).toBeTruthy();

  fireEvent.click(screen.getByRole("button", { name: "clear-token" }));
  expect(await screen.findByText("token-empty")).toBeTruthy();

  expect(calls).toEqual([
    [SERVER_TOKEN_LOAD_CHANNEL],
    [SERVER_TOKEN_SAVE_CHANNEL, { token: secret }],
    [SERVER_TOKEN_LOAD_CHANNEL],
    [SERVER_TOKEN_CLEAR_CHANNEL],
    [SERVER_TOKEN_LOAD_CHANNEL],
  ]);
});
