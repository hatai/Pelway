import { afterEach, beforeEach, expect, spyOn, test } from "bun:test";
import { clearElectronBridge } from "@octanejs/electron";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@octanejs/testing-library";
import {
  PREVIOUS_EXIT_CHANNEL,
  SERVER_CONFIG_CHANNEL,
  UPDATE_CHANNEL,
  type ServerConfigReply,
  type UpdateReply,
  type UserError,
} from "@pelway/contracts";
import { message, type Locale } from "@pelway/i18n";
import { createFakePelwayServer, type FakePelwayServer } from "../../../../test/fake-pelway-server";
import { App } from "./App";
import { installMockBridge } from "./preview/mock-bridge";
import { POLL_INTERVAL_MS } from "./useLiveSession";

const SERVER_URL = "http://127.0.0.1:8787";
const SEEDED = "案件B、顧客から納期延長の相談が来ています";
const OFFLINE = message("ja", "connection.offline");
const FAILED = message("ja", "channel.post-failed");
const RECONNECTED = message("ja", "connection.restored");

let server: FakePelwayServer;
let calls: unknown[][];
let isPreviousExitUnclean: boolean;
let update: UpdateReply;
/** 予約された次の取り直し。実時間を待たずに、試験が進める。 */
let polls: (() => void)[];
const realSetTimeout = globalThis.setTimeout;

beforeEach(() => {
  server = createFakePelwayServer();
  isPreviousExitUnclean = false;
  update = { readyVersion: null };
  polls = [];
  useServerConfig(() => Promise.resolve({ serverUrl: SERVER_URL }));
  // spyOn で差し替えると testing-library が偽のタイマーと見なすので、ただの関数を入れる。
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

function useServerConfig(respond: () => Promise<ServerConfigReply>) {
  ({ calls } = installMockBridge({
    [SERVER_CONFIG_CHANNEL]: respond,
    [PREVIOUS_EXIT_CHANNEL]: async () => ({ isUnclean: isPreviousExitUnclean }),
    [UPDATE_CHANNEL]: async () => update,
  }));
}

async function open(locale: Locale = "ja") {
  render(App, { props: { locale, fetch: server.fetch } });
  await screen.findByText(SEEDED);
  await waitFor(() => expect(polls).toHaveLength(1));
}
async function poll() {
  polls.shift()?.();
  await waitFor(() => expect(polls).toHaveLength(1));
}
const input = () => screen.getByLabelText(message("ja", "channel.compose")) as HTMLTextAreaElement;
const submit = () => fireEvent.click(screen.getByRole("button", { name: message("ja", "channel.post") }));
const write = (body: string) => fireEvent.input(input(), { target: { value: body } });
const saved = (body: string) => server.messages.filter((m) => m.body === body);

test.each(["ja", "en"] as const)("起動時に main から受け取った接続先へ取りに行き、会話を出す（%s）", async (locale) => {
  await open(locale);
  expect(calls).toEqual([[SERVER_CONFIG_CHANNEL], [PREVIOUS_EXIT_CHANNEL], [UPDATE_CHANNEL]]);
  expect(screen.queryByText(message(locale, "previous-exit-unclean"))).toBeNull();
  expect(screen.getByRole("heading", { level: 1 }).textContent).toBe("案件B");
  expect(screen.getByRole("main").getAttribute("lang")).toBe(locale);
  expect(screen.getByRole("listbox", { name: message(locale, "rail-viewing-as", { name: "田中" }) })).toBeTruthy();
  expect(screen.getByRole("button", { name: message(locale, "channel.post") })).toBeTruthy();
  expect(screen.queryByText(message(locale, "connection.connecting"))).toBeNull();
  expect(screen.queryByText(message(locale, "connection.restored"))).toBeNull();
});

test("前回きれいに終わらなかったら、利用者が閉じるまで知らせる", async () => {
  isPreviousExitUnclean = true;
  await open();
  const text = message("ja", "previous-exit-unclean");
  expect(await screen.findByText(text)).toBeTruthy();
  fireEvent.click(screen.getByRole("button", { name: message("ja", "toast.dismiss") }));
  await waitFor(() => expect(screen.queryByText(text)).toBeNull());
});

test("新しい版を取得できなかったら、参照番号と一緒に知らせ、会話はそのまま使える", async () => {
  update = { error: { kind: "network", messageKey: "error.network", reference: "PW-NETWORK" } };
  await open();
  const reason = message("ja", "error.with-reference", {
    message: message("ja", "error.network"),
    reference: "PW-NETWORK",
  });
  expect(await screen.findByText(message("ja", "update-failed", { reason }))).toBeTruthy();
  write("更新に失敗しても送れる");
  submit();
  await waitFor(() => expect(saved("更新に失敗しても送れる")).toHaveLength(1));
});

test("新しい版の準備ができたら、終了すると入れ替わることを知らせる", async () => {
  update = { readyVersion: "0.0.2" };
  await open();
  expect(await screen.findByText(message("ja", "update-ready", { version: "0.0.2" }))).toBeTruthy();
});

test("main.tsx と同じ props なしの呼び方で、OS の言語と画面の fetch を使う", async () => {
  const language = navigator.language;
  Object.defineProperty(navigator, "language", { configurable: true, value: "en-US" });
  const fetch = spyOn(globalThis, "fetch").mockImplementation(server.fetch as typeof globalThis.fetch);
  try {
    render(App);
    expect(await screen.findByText(SEEDED)).toBeTruthy();
    expect(screen.getByRole("main").getAttribute("lang")).toBe("en");
    expect(fetch).toHaveBeenCalled();
  } finally {
    Object.defineProperty(navigator, "language", { configurable: true, value: language });
    fetch.mockRestore();
  }
});

test("入力して投稿するとサーバーに届き、一覧に出て、入力欄が空になる", async () => {
  await open();
  write("画面からの投稿");
  submit();
  expect(await screen.findByText("画面からの投稿")).toBeTruthy();
  expect(saved("画面からの投稿").map((m) => m.author_id)).toEqual(["m-tanaka"]);
  await waitFor(() => expect(input().value).toBe(""));
});

test("Enter の連打は 1 件だけ保存し、入力欄の候補にはチャンネルの参加者だけを出す", async () => {
  await open();
  write("連打の投稿");
  for (let i = 0; i < 3; i++) fireEvent.keyDown(input(), { key: "Enter" });
  await waitFor(() => expect(input().value).toBe(""));
  expect(saved("連打の投稿")).toHaveLength(1);
  write("@");
  const candidates = within(screen.getByRole("listbox", { name: message("ja", "mention-candidates-label") }));
  const options = candidates.getAllByRole("option").map((option) => option.textContent);
  expect(options).toEqual(server.channel.members.map((m) => expect.stringContaining(m.display_name)));
});

test("1〜2 秒ごとに取り直し、ほかのユーザーの投稿を出す。画面を閉じたら止める", async () => {
  expect(POLL_INTERVAL_MS).toBeGreaterThanOrEqual(1000);
  expect(POLL_INTERVAL_MS).toBeLessThanOrEqual(2000);
  await open();
  server.addMessage("m-sato", "human", "佐藤の割り込み");
  await poll();
  expect(await screen.findByText("佐藤の割り込み")).toBeTruthy();
  const inFlight = polls.shift();
  const running = inFlight?.() as unknown as Promise<void> | undefined;
  cleanup();
  await running;
  expect(polls).toEqual([]);
});

test("山本に切り替えると、次の取り直しの actor と投稿のヘッダーが山本になる", async () => {
  await open();
  const viewers = within(screen.getByRole("listbox", { name: "田中として表示" }));
  const names = viewers.getAllByRole("option").map((option) => option.textContent);
  expect(names).toEqual(["田中", "山本", "佐藤"]);
  fireEvent.click(screen.getByRole("option", { name: "山本" }));
  expect(await screen.findByRole("listbox", { name: "山本として表示" })).toBeTruthy();
  server.requests.length = 0;
  await poll();
  expect(server.requests.map((r) => r.query.get("actor"))).toEqual([null, ...Array(6).fill("m-yamamoto")]);
  write("山本の投稿");
  submit();
  await screen.findByText("山本の投稿");
  expect(saved("山本の投稿").map((m) => m.author_id)).toEqual(["m-yamamoto"]);
});

test("サーバーが落ちたら「つながっていません」を出して会話を残し、復帰したら消す", async () => {
  await open();
  server.responder = () => Promise.reject(new Error("refused"));
  await poll();
  expect(await screen.findByText(OFFLINE)).toBeTruthy();
  expect(screen.getByText(SEEDED)).toBeTruthy();
  server.responder = null;
  await poll();
  await waitFor(() => expect(screen.queryByText(OFFLINE)).toBeNull());
  expect((await screen.findByText(RECONNECTED)).closest('[role="status"]')).toBeTruthy();
});

test("復帰してすぐまた切れたら、「つながりました」を消して「つながっていません」だけを出す", async () => {
  await open();
  const refuse = () => Promise.reject(new Error("refused"));
  server.responder = refuse;
  await poll();
  await screen.findByText(OFFLINE);
  server.responder = null;
  await poll();
  await screen.findByText(RECONNECTED);
  server.responder = refuse;
  await poll();
  await screen.findByText(OFFLINE);
  await waitFor(() => expect(screen.queryByText(RECONNECTED)).toBeNull());
});

test("チャンネルが取れてメッセージだけが遅れて失敗したら、メッセージの読込中と失敗を出す", async () => {
  let fail = () => {};
  const failed = new Promise<Response>((resolve) => (fail = () => resolve(new Response(null, { status: 500 }))));
  server.responder = (request, serve) => (request.path.endsWith("/messages") ? failed : serve(request));
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  expect(await screen.findByText(message("ja", "messages.loading"))).toBeTruthy();
  expect(screen.getByRole("heading", { level: 1 }).textContent).toBe("案件B");
  fail();
  expect(await screen.findByText(message("ja", "messages.failed"))).toBeTruthy();
  expect(screen.queryByText(message("ja", "channels.failed"))).toBeNull();
});

test("最初の履歴を取れるまでは投稿欄を出さず、取れた後は切れても書きかけを残す", async () => {
  const failHistory: FakePelwayServer["responder"] = (request, serve) =>
    request.method === "GET" && request.path.endsWith("/messages")
      ? new Response(null, { status: 500 })
      : serve(request);
  const composer = () => screen.queryByLabelText(message("ja", "channel.compose"));
  server.responder = failHistory;
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  expect(await screen.findByText(message("ja", "messages.failed"))).toBeTruthy();
  expect(composer()).toBeNull();
  await waitFor(() => expect(polls).toHaveLength(1));
  server.responder = null;
  await poll();
  await screen.findByText(SEEDED);
  write("書きかけ");
  server.responder = failHistory;
  await poll();
  await screen.findByText(OFFLINE);
  expect(input().value).toBe("書きかけ");
});

test("チャンネルが 1 つも無いサーバーでは、読込中のあとに空の案内を出す", async () => {
  server.responder = (request, serve) => (request.path.endsWith("/channels") ? Response.json([]) : serve(request));
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  expect(screen.getByText(message("ja", "channels.loading"))).toBeTruthy();
  expect(await screen.findByText(message("ja", "channels.empty"))).toBeTruthy();
  expect(screen.queryByText(message("ja", "channels.loading"))).toBeNull();
});

test("応答が届かなかった投稿は入力を残し、もう一度送っても二重にならない", async () => {
  await open();
  server.responder = async (request, serve) => {
    await serve(request);
    throw new Error("connection reset");
  };
  write("届いたか分からない投稿");
  submit();
  expect(await screen.findByText(FAILED)).toBeTruthy();
  expect(input().value).toBe("届いたか分からない投稿");
  server.responder = null;
  submit();
  await waitFor(() => expect(input().value).toBe(""));
  expect(screen.queryByText(FAILED)).toBeNull();
  expect(saved("届いたか分からない投稿")).toHaveLength(1);
  // 送り終えた後の同じ本文は、別の投稿として送る。
  write("届いたか分からない投稿");
  submit();
  await waitFor(() => expect(saved("届いたか分からない投稿")).toHaveLength(2));
});

test("main から接続先を受け取れなければ、何も取りに行かず「つながっていません」を出す", async () => {
  useServerConfig(() => Promise.reject(new Error("PELWAY_SERVER_URL must be http://127.0.0.1:<port>")));
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  expect(await screen.findByText(OFFLINE)).toBeTruthy();
  expect(screen.getByText(/PW-UNKNOWN/).textContent).toContain(message("ja", "error.unknown"));
  expect(screen.queryByText(/PELWAY_SERVER_URL/)).toBeNull();
  expect(server.requests).toEqual([]);
});

test.each(["ja", "en"] as const)("main が種類とキーで送ったエラーを、画面の言語で訳して出す（%s）", async (locale) => {
  const error: UserError = { kind: "config", messageKey: "error.config", reference: "PW-CONFIG-ERR_SERVER_URL" };
  useServerConfig(() => Promise.resolve({ error }));
  render(App, { props: { locale, fetch: server.fetch } });
  const shown = await screen.findByText(new RegExp(error.reference));
  expect(shown.textContent).toContain(message(locale, "error.config"));
  expect(screen.getByText(message(locale, "connection.offline"))).toBeTruthy();
  expect(server.requests).toEqual([]);
});

test("本文を console に出さない", async () => {
  const methods = ["log", "info", "warn", "error", "debug"] as const;
  const spies = methods.map((method) => spyOn(console, method).mockImplementation(() => undefined));
  try {
    await open();
    write("canary-body");
    submit();
    await screen.findByText("canary-body");
    server.responder = () => new Response("canary-response", { status: 500 });
    write("canary-lost");
    submit();
    await screen.findByText(FAILED);
    const logged = spies.flatMap((spy) => spy.mock.calls).map((call) => Bun.inspect(call));
    expect(logged.filter((line) => line.includes("canary") || line.includes(SEEDED))).toEqual([]);
  } finally {
    for (const spy of spies) spy.mockRestore();
  }
});
