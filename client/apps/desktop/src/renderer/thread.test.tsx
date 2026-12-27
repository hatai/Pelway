// 返信のスレッドを、偽の Pelway サーバーにつないで試す。
import { afterEach, beforeEach, expect, test } from "bun:test";
import { clearElectronBridge, installElectronBridge } from "@octanejs/electron";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@octanejs/testing-library";
import { createFakePelwayServer, type FakePelwayServer } from "../../../../test/fake-pelway-server";
import { App } from "./App";
import { POLL_INTERVAL_MS } from "./useLiveSession";

let server: FakePelwayServer;
let polls: (() => void)[];
const realSetTimeout = globalThis.setTimeout;

beforeEach(() => {
  server = createFakePelwayServer();
  polls = [];
  installElectronBridge({
    invoke: () => Promise.resolve({ serverUrl: "http://127.0.0.1:8787" }),
    on: () => () => undefined,
  } as unknown as Parameters<typeof installElectronBridge>[0]);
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

async function open() {
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
}
async function poll() {
  polls.shift()?.();
  await waitFor(() => expect(polls).toHaveLength(1));
}
const channel = () => within(screen.getByRole("log", { name: "案件B" }));
const pane = () => screen.queryByRole("region", { name: "スレッド" });
const inPane = () => within(pane() as HTMLElement);
const bodies = () => [...(pane()?.querySelectorAll(".pw-message-body") ?? [])].map((body) => body.textContent);
const row = (body: string) => within(channel().getByText(body).closest("li") as HTMLElement);
const reply = () => inPane().getByRole("textbox", { name: "スレッドに返信" }) as HTMLTextAreaElement;
const write = (value: string) => fireEvent.input(reply(), { target: { value } });
const send = () => fireEvent.click(inPane().getByRole("button", { name: "投稿" }));
const FIRST = "案件B、顧客から納期延長の相談が来ています";
const SECOND = "対応方針を次のミーティングで決めましょう";
const rootId = () => server.messages.find(({ body }) => body === FIRST)?.message_id ?? "";
const openThread = (body = FIRST) => fireEvent.click(row(body).getByRole("button"));

test("返信は会話に並べず、返信先に件数を出す。開くと、最初の発言と返信が並ぶ", async () => {
  server.addMessage("m-sato", "human", "佐藤の返信", undefined, rootId());
  await open();
  expect(channel().queryByText("佐藤の返信")).toBeNull();
  expect(row(SECOND).getByRole("button").textContent).toBe("スレッドに返信");
  const button = row(FIRST).getByRole("button", { name: "返信 1 件" });
  expect(button.getAttribute("aria-expanded")).toBe("false");
  fireEvent.click(button);
  expect(button.getAttribute("aria-expanded")).toBe("true");
  expect(button.getAttribute("aria-controls")).toBe(pane()?.id ?? "");
  expect(bodies()).toEqual([FIRST, "佐藤の返信"]);
  expect(inPane().queryByRole("button", { name: /返信/ })).toBeNull();
  await waitFor(() => expect(document.activeElement).toBe(reply()));
});

test("返信を投稿すると、そのスレッドの返信として保存され、会話には増えない", async () => {
  await open();
  openThread();
  write("宛先を確かめます");
  send();
  await waitFor(() => expect(bodies()).toEqual([FIRST, "宛先を確かめます"]));
  expect(server.messages.at(-1)).toMatchObject({
    body: "宛先を確かめます",
    thread_root: rootId(),
    author_id: "m-tanaka",
  });
  expect(channel().queryByText("宛先を確かめます")).toBeNull();
  expect(row(FIRST).getByRole("button").textContent).toBe("返信 1 件");
  expect(reply().value).toBe("");
  server.addMessage("m-sato", "human", "お願いします", undefined, rootId());
  await poll();
  expect(bodies()).toEqual([FIRST, "宛先を確かめます", "お願いします"]);
});

test("Esc か「閉じる」で閉じるとボタンにフォーカスが戻り、書きかけの返信はスレッドごとに残る", async () => {
  await open();
  openThread();
  write("書きかけ");
  fireEvent.keyDown(reply(), { key: "Escape", isComposing: true });
  expect(pane()).not.toBeNull();
  fireEvent.keyDown(reply(), { key: "Escape" });
  expect(pane()).toBeNull();
  expect(document.activeElement).toBe(row(FIRST).getByRole("button"));
  openThread(SECOND);
  expect(reply().value).toBe("");
  openThread(FIRST);
  expect(reply().value).toBe("書きかけ");
  fireEvent.click(inPane().getByRole("button", { name: "閉じる" }));
  expect(pane()).toBeNull();
});

test("メンションの候補を閉じる Esc では、スレッドを閉じない", async () => {
  await open();
  openThread();
  write("@");
  reply().setSelectionRange(1, 1);
  fireEvent.keyUp(reply(), { key: "@" });
  expect(inPane().getAllByRole("option").length).toBeGreaterThan(0);
  fireEvent.keyDown(reply(), { key: "Escape" });
  expect(inPane().queryAllByRole("option")).toEqual([]);
  expect(pane()).not.toBeNull();
});

test("応答の届かなかった返信は、会話に投稿した後に送り直しても、同じ投稿として送る", async () => {
  await open();
  openThread();
  write("届いたか分からない返信");
  server.responder = () => Promise.reject(new Error("refused"));
  send();
  await inPane().findByText(/投稿できませんでした/);
  server.responder = null;
  const compose = screen.getByRole("textbox", { name: "メッセージ" });
  fireEvent.input(compose, { target: { value: "会話への投稿" } });
  fireEvent.click(within(compose.closest("form") as HTMLElement).getByRole("button", { name: "投稿" }));
  await channel().findByText("会話への投稿");
  send();
  await waitFor(() => expect(bodies()).toEqual([FIRST, "届いたか分からない返信"]));
  const ids = server.requests
    .filter(({ method }) => method === "POST")
    .map(({ body }) => body as { body: string; client_msg_id: string })
    .filter(({ body }) => body === "届いたか分からない返信")
    .map(({ client_msg_id }) => client_msg_id);
  expect(ids).toHaveLength(2);
  expect(new Set(ids).size).toBe(1);
});

test("スレッドの返信の後に来た承認カードも、会話の中に出る", async () => {
  await open();
  server.addMessage("m-sato", "human", "最後の返信", undefined, rootId());
  server.addCard("card-1", "納期を2週間延ばしたいです。");
  await poll();
  server.addMessage("m-sato", "human", "カードの後の発言");
  await poll();
  const items = [...screen.getByRole("log", { name: "案件B" }).querySelectorAll("ol > li")];
  const at = (text: string) => items.findIndex((item) => item.textContent?.includes(text));
  expect(at("納期を2週間延ばしたいです。")).toBe(at("カードの後の発言") - 1);
});
