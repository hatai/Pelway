// 画面の殻を、偽の Pelway サーバーにつないで試す。デモの印、画面の行き来、AI の発言の区別。
import { afterEach, beforeEach, expect, test } from "bun:test";
import { clearElectronBridge, installElectronBridge } from "@octanejs/electron";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@octanejs/testing-library";
import { message } from "@pelway/i18n";
import { createFakePelwayServer, type FakePelwayServer } from "../../../../test/fake-pelway-server";
import { App } from "./App";
import { POLL_INTERVAL_MS } from "./useLiveSession";

const SERVER_CONFIG = { serverUrl: "http://127.0.0.1:8787" };

let server: FakePelwayServer;
let polls: (() => void)[];
const realSetTimeout = globalThis.setTimeout;

beforeEach(() => {
  server = createFakePelwayServer();
  polls = [];
  useServerConfig(SERVER_CONFIG);
  globalThis.setTimeout = ((run: () => void, delay?: number) => {
    if (delay !== POLL_INTERVAL_MS) return realSetTimeout(run, delay);
    polls.push(run);
    return 0;
  }) as typeof setTimeout;
});
afterEach(() => {
  cleanup();
  clearElectronBridge();
  globalThis.setTimeout = realSetTimeout;
});

function useServerConfig(reply: unknown) {
  installElectronBridge({
    invoke: () => Promise.resolve(reply),
    on: () => () => undefined,
  } as unknown as Parameters<typeof installElectronBridge>[0]);
}
async function poll() {
  polls.shift()?.();
  await waitFor(() => expect(polls).toHaveLength(1));
}
const option = (name: string | RegExp) => screen.getByRole("option", { name });

test.each(["ja", "en"] as const)(
  "デモの印は、どの画面でも、切れても 1 つだけ出て、閉じる操作が無い（%s）",
  async (locale) => {
    const expectBanner = () => {
      const banner = screen.getByRole("note");
      expect(banner.textContent).toBe(message(locale, "banner-demo-mock"));
      expect(banner.closest("[hidden]")).toBeNull();
      expect(banner.querySelector("button, [role=button], [tabindex]")).toBeNull();
    };
    render(App, { props: { locale, fetch: server.fetch } });
    expect(screen.getByText(message(locale, "channels.loading"))).toBeTruthy();
    expectBanner();
    await waitFor(() => expect(polls).toHaveLength(1));
    expectBanner();
    fireEvent.click(option(message(locale, "rail-today")));
    expect(screen.getByRole("heading", { level: 1 }).textContent).toBe(message(locale, "today-title"));
    expectBanner();
    server.responder = () => Promise.reject(new Error("refused"));
    await poll();
    expectBanner();
  },
);

test("接続先を受け取れないときも、デモの印を出す", async () => {
  useServerConfig({ error: { kind: "config", messageKey: "error.config", reference: "PW-CONFIG-ERR_SERVER_URL" } });
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  expect(await screen.findByText(message("ja", "connection.offline"))).toBeTruthy();
  expect(screen.getByRole("note").textContent).toBe(message("ja", "banner-demo-mock"));
});

test("矢印と Enter・Space だけで「今日」とチャンネルを行き来でき、フォーカスは一覧に残る", async () => {
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
  const title = () => screen.getByRole("heading", { level: 1 }).textContent;
  expect(option("案件B").tabIndex).toBe(0);
  option("案件B").focus();
  fireEvent.keyDown(option("案件B"), { key: "ArrowUp" });
  expect(document.activeElement).toBe(option("今日"));
  expect(title()).toBe("案件B");
  fireEvent.keyDown(option("今日"), { key: "Enter" });
  expect(title()).toBe("今日");
  expect(document.activeElement).toBe(option("今日"));
  expect(option("今日").getAttribute("aria-selected")).toBe("true");
  fireEvent.keyDown(option("今日"), { key: "ArrowDown" });
  fireEvent.keyDown(option("案件B"), { key: " " });
  expect(title()).toBe("案件B");
  expect(document.activeElement).toBe(option("案件B"));
});

test("AI Bot の発言だけに、見える「AI」と、読み上げの「AI Bot」が付く", async () => {
  server.addMessage("m-hal", "bot", "ハルの発言");
  server.addMessage("m-sato", "human", "佐藤の発言");
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  const item = async (body: string) => within((await screen.findByText(body)).closest("li") as HTMLElement);
  const badge = (await item("ハルの発言")).getByRole("img", { name: message("ja", "ai-bot-label") });
  expect(badge.textContent).toBe("AI");
  expect(badge.closest("[aria-hidden=true]")).toBeNull();
  expect((await item("佐藤の発言")).queryByRole("img")).toBeNull();
});
