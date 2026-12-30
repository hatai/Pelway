import { afterEach, expect, test } from "bun:test";
import { clearElectronBridge } from "@octanejs/electron";
import {
  BRIDGE_GLOBAL,
  IPC_EVENT_CHANNELS,
  IPC_INVOKE_CHANNELS,
  SERVER_CONFIG_CHANNEL,
  SERVER_TOKEN_CLEAR_CHANNEL,
  SERVER_TOKEN_LOAD_CHANNEL,
  SERVER_TOKEN_SAVE_CHANNEL,
} from "@pelway/contracts";
import { installMockBridge } from "./mock-bridge";

interface Bridge {
  invoke(channel: string, ...args: unknown[]): Promise<unknown>;
  on(channel: string, listener: () => void): () => void;
}
/** 画面が読むのと同じグローバルから橋を取る。 */
const installed = () => (globalThis as unknown as Record<string, Bridge>)[BRIDGE_GLOBAL] as Bridge;

afterEach(() => clearElectronBridge());

test("宣言したすべてのチャンネルに応える", async () => {
  installMockBridge();
  const missing: string[] = [];
  for (const channel of IPC_INVOKE_CHANNELS) {
    // 引数を読むハンドラ（トークンの保存）もあるので、読める形の引数を渡す。
    await installed()
      .invoke(channel, { token: "preview-token" })
      .catch(() => missing.push(channel));
  }
  for (const channel of IPC_EVENT_CHANNELS) {
    try {
      installed().on(channel, () => {});
    } catch {
      missing.push(channel);
    }
  }
  expect(missing).toEqual([]);
});

test("宣言していないチャンネルは、preload の橋と同じように拒む", async () => {
  installMockBridge();
  await expect(installed().invoke("app:undeclared")).rejects.toThrow("app:undeclared");
  await expect(installed().invoke("toString")).rejects.toThrow("toString");
  expect(() => installed().on("app:undeclared", () => {})).toThrow("app:undeclared");
});

test("保存したトークンを読み出しで返し、消去で忘れ、入れ直した橋には残さない", async () => {
  installMockBridge();
  const load = () => installed().invoke(SERVER_TOKEN_LOAD_CHANNEL);
  expect(await load()).toEqual({ token: null });
  expect(await installed().invoke(SERVER_TOKEN_SAVE_CHANNEL, { token: "a" })).toEqual({ saved: true });
  expect(await load()).toEqual({ token: "a" });
  expect(await installed().invoke(SERVER_TOKEN_CLEAR_CHANNEL)).toEqual({ cleared: true });
  expect(await load()).toEqual({ token: null });

  await installed().invoke(SERVER_TOKEN_SAVE_CHANNEL, { token: "b" });
  installMockBridge();
  expect(await load()).toEqual({ token: null });
});

test("渡したハンドラで応答を差し替え、呼ばれた順に引数を記録する", async () => {
  const { calls } = installMockBridge({
    [SERVER_CONFIG_CHANNEL]: () => Promise.resolve({ serverUrl: "http://127.0.0.1:9999" }),
  });
  expect(await installed().invoke(SERVER_CONFIG_CHANNEL)).toEqual({ serverUrl: "http://127.0.0.1:9999" });
  await installed().invoke(SERVER_TOKEN_SAVE_CHANNEL, { token: "a" });
  expect(calls).toEqual([[SERVER_CONFIG_CHANNEL], [SERVER_TOKEN_SAVE_CHANNEL, { token: "a" }]]);
});
