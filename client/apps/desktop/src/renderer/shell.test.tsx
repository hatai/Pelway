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

test.each(["ja", "en"] as const)(
  "台本モードの間だけ、デモの印に並べて、どの画面でも台本モードと出す（%s）",
  async (locale) => {
    const marks = () => [...screen.getByRole("note").children].map((mark) => mark.textContent);
    const demo = message(locale, "banner-demo-mock");
    const script = message(locale, "banner-script-mode");
    server.llmMode = "script";
    render(App, { props: { locale, fetch: server.fetch } });
    expect(marks()).toEqual([demo]);
    await waitFor(() => expect(polls).toHaveLength(1));
    expect(marks()).toEqual([demo, script]);
    fireEvent.click(option(message(locale, "rail-today")));
    expect(marks()).toEqual([demo, script]);
    server.responder = () => Promise.reject(new Error("refused"));
    await poll();
    expect(marks()).toEqual([demo, script]);
    server.responder = null;
    server.llmMode = "live";
    await poll();
    expect(marks()).toEqual([demo]);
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

const toggle = (name: string) => screen.getByRole("button", { name });
const expanded = (name: string) => toggle(name).getAttribute("aria-expanded");
const side = (name: string) => document.getElementById(toggle(name).getAttribute("aria-controls") ?? "") as HTMLElement;

test.each(["サイドバー", "情報"])("「%s」は、開くとフォーカスが入り、Esc で閉じるとボタンに戻る", async (name) => {
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
  expect(expanded(name)).toBe("false");
  expect(side(name).dataset["open"]).toBe("false");
  fireEvent.click(toggle(name));
  expect(expanded(name)).toBe("true");
  expect(side(name).dataset["open"]).toBe("true");
  expect(side(name).getAttribute("aria-label")).toBe(name);
  expect(document.activeElement).toBe(side(name));
  fireEvent.keyDown(side(name), { key: "Escape" });
  expect(expanded(name)).toBe("false");
  expect(document.activeElement).toBe(toggle(name));
});

test("開いた列は、もう片方を開くか、会話に触れるか、フォーカスが会話へ移ると閉じる", async () => {
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
  fireEvent.click(toggle("サイドバー"));
  fireEvent.click(toggle("情報"));
  expect([expanded("サイドバー"), expanded("情報")]).toEqual(["false", "true"]);
  fireEvent.pointerDown(screen.getByRole("heading", { level: 1 }));
  expect(expanded("情報")).toBe("false");
  fireEvent.click(toggle("情報"));
  screen.getByRole("textbox").focus();
  await waitFor(() => expect(expanded("情報")).toBe("false"));
});

test("開いたサイドバーで選ぶと、閉じてボタンにフォーカスが戻る", async () => {
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
  fireEvent.click(toggle("サイドバー"));
  fireEvent.click(option("今日"));
  expect(screen.getByRole("heading", { level: 1 }).textContent).toBe("今日");
  expect(expanded("サイドバー")).toBe("false");
  expect(document.activeElement).toBe(toggle("サイドバー"));
});

test("情報パネルを重ねて出している間は、どこにフォーカスがあっても Esc で閉じ、左の列で選んでも閉じる", async () => {
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
  fireEvent.click(toggle("情報"));
  option("案件B").focus();
  fireEvent.keyDown(option("案件B"), { key: "Escape" });
  expect(expanded("情報")).toBe("false");
  expect(document.activeElement).toBe(toggle("情報"));
  fireEvent.click(toggle("情報"));
  fireEvent.click(option("今日"));
  expect(expanded("情報")).toBe("false");
  expect(document.activeElement).toBe(option("今日"));
});

test("情報パネルに、参加者が人と AI Bot に分かれて出る", async () => {
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
  const info = within(side("情報"));
  const names = (group: string, expected: readonly string[]) => {
    const list = within(info.getByRole("list", { name: group }));
    expect(list.getAllByRole("listitem")).toHaveLength(expected.length);
    for (const name of expected) expect(list.getByText(name)).toBeTruthy();
  };
  names("人", ["田中", "山本", "佐藤"]);
  names("AI Bot", ["ハル"]);
});

test("情報パネルの AI Bot に、作業中と判断待ちが、どの表示ユーザーでも同じに出る", async () => {
  server.botWorking = 1;
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
  const badges = () => {
    const row = within(side("情報")).getByText("ハル").closest("li") as HTMLElement;
    const statuses = within(row);
    return [
      ...statuses.queryAllByText("作業中").map(() => "作業中"),
      ...statuses.queryAllByText(/^判断待ち/).map((badge) => badge.textContent),
    ];
  };
  const viewAs = async (name: string) => {
    fireEvent.click(option(name));
    await waitFor(() => expect(option(name).getAttribute("aria-selected")).toBe("true"));
    await poll();
  };
  await waitFor(() => expect(badges()).toEqual(["作業中"]));

  server.botWorking = 0;
  server.addDecision("どちらで返しますか", "延ばす", "先に一部を納める");
  await poll();
  // 田中は依頼した人で、決める人ではない。
  await waitFor(() => expect(badges()).toEqual(["判断待ち 1"]));
  server.addCard("card-1", "納期を2週間延ばしたいです。");
  for (const name of ["佐藤", "山本"]) {
    await viewAs(name);
    await waitFor(() => expect(badges()).toEqual(["判断待ち 2"]));
  }
  fireEvent.click(await screen.findByRole("button", { name: "案Bに決める" }));
  await waitFor(() => expect(server.requests.at(-1)?.path).toMatch(/decide$/));
  server.botWorking = 1;
  await poll();
  await waitFor(() => expect(badges()).toEqual(["作業中", "判断待ち 1"]));
});
