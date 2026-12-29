import { expect, test } from "bun:test";
import { PREVIOUS_EXIT_CHANNEL } from "@pelway/contracts";
import { registerPreviousExitIpc } from "./previous-exit";

test("前回の終わり方を同梱の画面にだけ渡し、画面が聞いてきたことを知らせる", () => {
  let asked = 0;
  const handlers = new Map<string, (event: unknown) => unknown>();
  const ipcMain = { handle: (channel: string, handler: (event: unknown) => unknown) => handlers.set(channel, handler) };
  registerPreviousExitIpc(ipcMain, "pelway://app", { isUnclean: true }, () => void asked++);
  const ask = (url: string) => handlers.get(PREVIOUS_EXIT_CHANNEL)!({ senderFrame: { url } });
  expect(() => ask("https://evil.example/")).toThrow("untrusted");
  expect(asked).toBe(0);
  expect(ask("pelway://app/index.html")).toEqual({ isUnclean: true });
  expect(asked).toBe(1);
});
