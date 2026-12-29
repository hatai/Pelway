import { expect, test } from "bun:test";
import { PREVIOUS_EXIT_CHANNEL } from "@pelway/contracts";
import { registerPreviousExitIpc } from "./previous-exit";

test("前回の終わり方を、同梱の画面にだけ渡す", () => {
  const handlers = new Map<string, (event: unknown) => unknown>();
  const ipcMain = { handle: (channel: string, handler: (event: unknown) => unknown) => handlers.set(channel, handler) };
  registerPreviousExitIpc(ipcMain, "pelway://app", { isUnclean: true });
  const ask = (url: string) => handlers.get(PREVIOUS_EXIT_CHANNEL)!({ senderFrame: { url } });
  expect(ask("pelway://app/index.html")).toEqual({ isUnclean: true });
  expect(() => ask("https://evil.example/")).toThrow("untrusted");
});
