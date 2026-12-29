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
function expectBodies(expected: readonly string[]) {
  const current = pane();
  expect(current).not.toBeNull();
  const items = within(current as HTMLElement).getAllByRole("listitem");
  expect(items).toHaveLength(expected.length);
  expected.forEach((body, index) => expect(items[index]?.textContent).toContain(body));
}
const row = (body: string) => within(channel().getByText(body).closest("li") as HTMLElement);
const reply = () => inPane().getByRole("textbox", { name: "スレッドに返信" }) as HTMLTextAreaElement;
const write = (value: string) => fireEvent.input(reply(), { target: { value } });
const send = () => fireEvent.click(inPane().getByRole("button", { name: "投稿" }));
const FIRST = "案件B、顧客から納期延長の相談が来ています";
const SECOND = "対応方針を次のミーティングで決めましょう";
const rootId = () => server.messages.find(({ body }) => body === FIRST)?.message_id ?? "";
const THREAD_BUTTON = { name: /スレッドに返信|返信 \d+ 件/ };
const openThread = (body = FIRST) => fireEvent.click(row(body).getByRole("button", THREAD_BUTTON));

test("返信は会話に並べず、返信先に件数を出す。開くと、最初の発言と返信が並ぶ", async () => {
  server.addMessage("m-sato", "human", "佐藤の返信", undefined, rootId());
  await open();
  expect(channel().queryByText("佐藤の返信")).toBeNull();
  expect(row(SECOND).getByRole("button", THREAD_BUTTON).textContent).toBe("スレッドに返信");
  const button = row(FIRST).getByRole("button", { name: "返信 1 件" });
  expect(button.getAttribute("aria-expanded")).toBe("false");
  fireEvent.click(button);
  expect(button.getAttribute("aria-expanded")).toBe("true");
  expect(button.getAttribute("aria-controls")).toBe(pane()?.id ?? "");
  expectBodies([FIRST, "佐藤の返信"]);
  expect(inPane().queryByRole("button", { name: /返信/ })).toBeNull();
  await waitFor(() => expect(document.activeElement).toBe(reply()));
});

test("返信を投稿すると、そのスレッドの返信として保存され、会話には増えない", async () => {
  await open();
  openThread();
  write("宛先を確かめます");
  send();
  await waitFor(() => expectBodies([FIRST, "宛先を確かめます"]));
  expect(server.messages.at(-1)).toMatchObject({
    body: "宛先を確かめます",
    thread_root: rootId(),
    author_id: "m-tanaka",
  });
  expect(channel().queryByText("宛先を確かめます")).toBeNull();
  expect(row(FIRST).getByRole("button", THREAD_BUTTON).textContent).toBe("返信 1 件");
  expect(reply().value).toBe("");
  server.addMessage("m-sato", "human", "お願いします", undefined, rootId());
  await poll();
  expectBodies([FIRST, "宛先を確かめます", "お願いします"]);
});

test("Esc か「閉じる」で閉じるとボタンにフォーカスが戻り、書きかけの返信はスレッドごとに残る", async () => {
  await open();
  openThread();
  write("書きかけ");
  fireEvent.keyDown(reply(), { key: "Escape", isComposing: true });
  expect(pane()).not.toBeNull();
  fireEvent.keyDown(reply(), { key: "Escape" });
  expect(pane()).toBeNull();
  expect(document.activeElement).toBe(row(FIRST).getByRole("button", THREAD_BUTTON));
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
  await waitFor(() => expectBodies([FIRST, "届いたか分からない返信"]));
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

/** 返信の保存を、`release` を呼ぶまで待たせる。 */
function holdPost() {
  let release = () => {};
  const held = new Promise<void>((resolve) => (release = resolve));
  server.responder = async (request, serve) => {
    if (request.method === "POST") await held;
    return serve(request);
  };
  return release;
}
const close = () => fireEvent.keyDown(reply(), { key: "Escape" });
const replies = (body: string) => server.messages.filter((message) => message.body === body);

test("送信中に閉じて開き直しても、同じ返信を二重に投稿しない", async () => {
  await open();
  openThread();
  write("一度だけの返信");
  const release = holdPost();
  send();
  close();
  openThread();
  expect(reply().readOnly).toBe(true);
  expect((inPane().getByRole("button", { name: "投稿中" }) as HTMLButtonElement).disabled).toBe(true);
  release();
  await waitFor(() => expect(reply().value).toBe(""));
  expectBodies([FIRST, "一度だけの返信"]);
  expect(replies("一度だけの返信")).toHaveLength(1);
});

test("送信中に別のスレッドへ移っても、そこで書いた返信は残る", async () => {
  await open();
  openThread();
  write("先の返信");
  const release = holdPost();
  send();
  openThread(SECOND);
  write("次の返信");
  release();
  await waitFor(() => expect(row(FIRST).getByRole("button", THREAD_BUTTON).textContent).toBe("返信 1 件"));
  expect(reply().value).toBe("次の返信");
  expectBodies([SECOND]);
});

test("閉じている間に投稿が失敗すると会話に出て、開き直して送り直すと消える", async () => {
  await open();
  openThread();
  write("失敗する返信");
  let fail = () => {};
  const failure = new Promise<never>((_, reject) => (fail = () => reject(new Error("refused"))));
  server.responder = () => failure;
  send();
  close();
  fail();
  await waitFor(() => expect(row(FIRST).getByText("投稿できなかった返信があります。")).not.toBeNull());
  server.responder = null;
  openThread();
  expect(reply().value).toBe("失敗する返信");
  expect(inPane().getByText(/投稿できませんでした/)).not.toBeNull();
  send();
  await waitFor(() => expect(channel().queryByText("投稿できなかった返信があります。")).toBeNull());
  expect(replies("失敗する返信")).toHaveLength(1);
});

test("投稿できなかった返信を消して閉じると、会話の知らせも消える", async () => {
  await open();
  openThread();
  write("やめる返信");
  server.responder = () => Promise.reject(new Error("refused"));
  send();
  await channel().findByText("投稿できなかった返信があります。");
  server.responder = null;
  write("");
  close();
  expect(channel().queryByText("投稿できなかった返信があります。")).toBeNull();
});

test("サーバーが記録を失い、別の発言に同じ id が付いても、前の書きかけを出さない", async () => {
  await open();
  openThread();
  write("前の書きかけ");
  const first = server.messages[0];
  if (first === undefined) throw new Error("最初の発言が無い");
  server.messages[0] = { ...first, created_at: first.created_at + 1 };
  await poll();
  expect(reply().value).toBe("前の書きかけ");
  server.messages[0] = { ...first, body: "別の発言" };
  await poll();
  expect(pane()).toBeNull();
  openThread("別の発言");
  expect(reply().value).toBe("");
});

test("開いているスレッドのボタンをもう一度押すと閉じる", async () => {
  await open();
  openThread();
  openThread();
  expect(pane()).toBeNull();
});

test("発言の本文を書式どおりに出し、メンションの文字を残す", async () => {
  server.addMessage("m-sato", "human", "**至急** @ハル @だれか");
  await open();
  expect(channel().getByText("至急").tagName).toBe("STRONG");
  expect(channel().getByText("@ハル")).toBeTruthy();
  expect(channel().getByText("@だれか")).toBeTruthy();
});
