// 承認カードの画面を、偽の Pelway サーバーにつないで、利用者の操作どおりに試す。
import { afterEach, beforeEach, expect, spyOn, test } from "bun:test";
import { clearElectronBridge, installElectronBridge } from "@octanejs/electron";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@octanejs/testing-library";
import { message, type Locale, type MessageKey } from "@pelway/i18n";
import { createFakePelwayServer, type FakePelwayServer } from "../../../../test/fake-pelway-server";
import { App } from "./App";
import { POLL_INTERVAL_MS } from "./useLiveSession";

const CARD = "card-msg-1";
const TO = "B社 ご担当者";
const BODY = "お世話になっております。\n納期を2週間延ばしたいです。";
const ja = (key: MessageKey, values = {}) => message("ja", key, values);
const QUESTION = ja("ext-card-question", { address: TO });

let server: FakePelwayServer;
let polls: (() => void)[];
const realSetTimeout = globalThis.setTimeout;

beforeEach(() => {
  server = createFakePelwayServer();
  server.addCard(CARD, BODY);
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

async function poll() {
  polls.shift()?.();
  await waitFor(() => expect(polls).toHaveLength(1));
}
/** 山本（承認者）として開く。 */
async function open(locale: Locale = "ja") {
  render(App, { props: { locale, fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
  fireEvent.click(screen.getByRole("option", { name: "山本" }));
  await poll();
}
const card = (name = QUESTION) => within(screen.getByRole("region", { name }));
const button = (key: MessageKey) => card().getByRole("button", { name: ja(key) }) as HTMLButtonElement;
const write = (body: string) =>
  fireEvent.input(card().getByLabelText(ja("approval-revise-label")), { target: { value: body } });
async function revise(body: string) {
  fireEvent.click(button("ext-fix"));
  write(body);
  fireEvent.click(button("approval-revise-save"));
  await waitFor(() => expect(button("ext-send").disabled).toBe(false));
}

test("下書きの宛先・件名・本文を、会話の中の承認カードに出す", async () => {
  await open();
  const shown = screen.getByRole("region", { name: QUESTION });
  expect(screen.getByRole("log").contains(shown)).toBe(true);
  expect(shown.textContent).toContain(`宛先： ${TO}`);
  expect(shown.textContent).toContain("件名： 納期のご相談");
  expect(shown.querySelector(".pw-approval-body")?.textContent).toBe(BODY);
  expect(shown.textContent).toContain("山本さんの確認待ち");
  expect(button("ext-send").disabled).toBe(false);
});

test("承認者でない人には、カードを見せて操作のボタンは出さない", async () => {
  await open();
  fireEvent.click(screen.getByRole("option", { name: "田中" }));
  await poll();
  expect(card().queryAllByRole("button")).toEqual([]);
});

test("直すと版が上がって再承認が要ると出て、承認すると直した本文が送られる", async () => {
  await open();
  expect(card().queryByText(ja("approval-reapproval"))).toBeNull();
  await revise("納期を1週間延ばしたいです。");
  expect(server.cards.get(CARD)?.card_version).toBe(2);
  expect(card().getByText(ja("approval-reapproval"))).toBeTruthy();
  expect(card().getByText(ja("tone-warning"))).toBeTruthy();
  expect(server.sends).toEqual([]);
  fireEvent.click(button("ext-send"));
  const sent = await screen.findByRole("region", { name: ja("approval-sent") });
  expect(sent.textContent).toContain(TO);
  expect(sent.querySelector(".pw-approval-body")?.textContent).toBe("納期を1週間延ばしたいです。");
  expect(sent.textContent).toContain(ja("approval-simulated"));
  expect(within(sent).queryAllByRole("button")).toEqual([]);
  expect(server.sends).toEqual([{ recipient: TO, body: "納期を1週間延ばしたいです。" }]);
});

test("ほかの画面で本文が変わると、旧版の承認ボタンが押せなくなり、再承認が要ると出る", async () => {
  await open();
  const current = server.addCard(CARD, "別の画面で直した本文");
  current.card_version = 2;
  await poll();
  expect(card().getByText(ja("approval-outdated"))).toBeTruthy();
  expect(button("ext-send").disabled).toBe(true);
  expect(button("ext-fix").disabled).toBe(true);
  fireEvent.click(button("ext-send"));
  expect(card().queryByText("別の画面で直した本文")).toBeNull();
  fireEvent.click(button("approval-show-latest"));
  await waitFor(() => expect(card().getByText("別の画面で直した本文")).toBeTruthy());
  expect(card().getByText(ja("approval-reapproval"))).toBeTruthy();
  expect(button("ext-send").disabled).toBe(false);
  expect(server.sends).toEqual([]);
});

test("直している途中で最新の版に替えると編集をやめ、古い版の文で上書きさせない", async () => {
  await open();
  fireEvent.click(button("ext-fix"));
  write("古い版をもとに書いた文");
  server.addCard(CARD, "別の画面で直した本文").card_version = 2;
  await poll();
  fireEvent.click(button("approval-show-latest"));
  await waitFor(() => expect(button("ext-send").disabled).toBe(false));
  expect(card().queryByLabelText(ja("approval-revise-label"))).toBeNull();
  fireEvent.click(button("ext-fix"));
  expect((card().getByLabelText(ja("approval-revise-label")) as HTMLTextAreaElement).value).toBe(
    "別の画面で直した本文",
  );
});

test("承認ボタンを連打しても、承認と送信は 1 回だけ", async () => {
  await open();
  const send = button("ext-send");
  for (let i = 0; i < 5; i++) fireEvent.click(send);
  await screen.findByRole("region", { name: ja("approval-sent") });
  await poll();
  expect(server.requests.filter((r) => r.path.endsWith("/approve"))).toHaveLength(1);
  expect(server.sends).toHaveLength(1);
});

test("本文を直す欄の Enter では、保存も承認もしない。空と変更なしは保存できない", async () => {
  await open();
  fireEvent.click(button("ext-fix"));
  expect(button("approval-revise-save").disabled).toBe(true);
  write(" \n ");
  expect(button("approval-revise-save").disabled).toBe(true);
  write("途中の文");
  expect(button("approval-revise-save").disabled).toBe(false);
  fireEvent.keyDown(card().getByLabelText(ja("approval-revise-label")), { key: "Enter" });
  expect(server.requests.filter((r) => r.method === "POST")).toEqual([]);
  fireEvent.click(button("approval-revise-cancel"));
  expect(card().getByRole("button", { name: ja("ext-send") })).toBeTruthy();
  expect(server.cards.get(CARD)?.card_version).toBe(1);
});

test("本文を保存できなければ、理由を出して書いた文を残す", async () => {
  await open();
  fireEvent.click(button("ext-fix"));
  write("届かない文");
  server.responder = () => Promise.reject(new Error("refused"));
  fireEvent.click(button("approval-revise-save"));
  expect(await screen.findByText(ja("approval-revise-failed"))).toBeTruthy();
  expect((card().getByLabelText(ja("approval-revise-label")) as HTMLTextAreaElement).value).toBe("届かない文");
});

test("英語でも、カードと再承認の知らせを出す", async () => {
  server.addCard(CARD, BODY).card_version = 2;
  await open("en");
  const shown = screen.getByRole("region", { name: message("en", "ext-card-question", { address: TO }) });
  expect(shown.textContent).toContain(message("en", "approval-reapproval"));
  expect(shown.textContent).toContain(message("en", "tone-warning"));
});

test("宛先と本文を console に出さない", async () => {
  const methods = ["log", "info", "warn", "error", "debug"] as const;
  const spies = methods.map((method) => spyOn(console, method).mockImplementation(() => undefined));
  try {
    await open();
    await revise("canary-body");
    server.responder = () => new Response("canary-response", { status: 500 });
    fireEvent.click(button("ext-send"));
    await waitFor(() => expect(card().getByText(ja("approval-checking"))).toBeTruthy());
    const logged = spies.flatMap((spy) => spy.mock.calls).map((call) => Bun.inspect(call));
    expect(logged.filter((line) => /canary|納期|B社/.test(line))).toEqual([]);
  } finally {
    for (const spy of spies) spy.mockRestore();
  }
});
