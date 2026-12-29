import { expect, mock, test } from "bun:test";
import { OPEN_LINK_CHANNEL } from "@pelway/contracts";
import { registerOpenLinkIpc } from "./open-link";

const trusted = { senderFrame: { url: "pelway://app/index.html" } };

function register(openExternal: (url: string) => Promise<void>) {
  const handlers = new Map<string, (event: unknown, ...args: unknown[]) => unknown>();
  registerOpenLinkIpc(
    { handle: (channel, listener) => void handlers.set(channel, listener) },
    "pelway://app",
    openExternal,
  );
  return async (event: unknown, value: unknown) => handlers.get(OPEN_LINK_CHANNEL)?.(event, value);
}

test("信頼する画面からの https の URL だけを、OS に開かせる", async () => {
  const opened = mock(async (_url: string) => {});
  const open = register(opened);
  await open(trusted, "https://example.com/a?b=1#c");
  expect(opened.mock.calls).toEqual([["https://example.com/a?b=1#c"]]);

  for (const value of [
    "http://example.com/",
    "file:///etc/passwd",
    "javascript:alert(1)",
    "ms-msdt:/id",
    "https://user@example.com/",
    "https://:secret@example.com/",
    "not a url",
    "",
    undefined,
    { href: "https://example.com/" },
  ]) {
    await expect(open(trusted, value)).rejects.toThrow("link is not allowed");
  }
  await expect(open({ senderFrame: { url: "https://evil.example/" } }, "https://example.com/")).rejects.toThrow();
  await expect(open({ senderFrame: null }, "https://example.com/")).rejects.toThrow();
  expect(opened).toHaveBeenCalledTimes(1);
});

test("OS が開けなければ失敗にし、URL を理由に含めない", async () => {
  const open = register(async (url) => Promise.reject(new Error(`cannot open ${url}`)));
  await expect(open(trusted, "https://example.com/secret")).rejects.toThrow(/^failed to open link$/);
});
