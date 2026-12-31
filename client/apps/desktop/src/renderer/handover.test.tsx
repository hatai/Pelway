// 引き継ぎ欄と担当変更を、偽の Pelway サーバーにつないで、利用者の操作どおりに試す。
import { afterEach, beforeEach, expect, spyOn, test } from "bun:test";
import { clearElectronBridge } from "@octanejs/electron";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@octanejs/testing-library";
import { message, type Locale, type MessageKey } from "@pelway/i18n";
import { createFakePelwayServer, type FakePelwayServer } from "../../../../test/fake-pelway-server";
import { App } from "./App";
import { installMockBridge } from "./preview/mock-bridge";
import { POLL_INTERVAL_MS } from "./useLiveSession";

const CARD = "card-msg-1";
const TO = "B社 ご担当者";
const BODY = "お世話になっております。\n納期を2週間延ばしたいです。";
const ja = (key: MessageKey, values = {}) => message("ja", key, values);
const TO_SATO = ja("handover-change-to", { name: "佐藤" });

let server: FakePelwayServer;
let polls: (() => void)[];
const realSetTimeout = globalThis.setTimeout;

beforeEach(() => {
  server = createFakePelwayServer();
  polls = [];
  installMockBridge();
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
async function viewAs(name: string) {
  fireEvent.click(screen.getByRole("option", { name }));
  await poll();
}
/** 山本が A 案に決めて承認し、疑似送信まで済ませてから、田中（依頼した人）として見る。 */
async function openAfterSend(locale: Locale = "ja") {
  server.addDecision("納期の案を2つ出して", "2週間延ばす", "分けて納品する");
  server.addCard(CARD, BODY);
  render(App, { props: { locale, fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
  await viewAs("山本");
  expect(screen.queryByRole("region", { name: message(locale, "handover-title") })).toBeNull();
  fireEvent.click(screen.getByRole("button", { name: message(locale, "decision-choose-option", { label: "A" }) }));
  fireEvent.click(screen.getByRole("button", { name: message(locale, "ext-send") }));
  await screen.findByRole("region", {
    name: message(locale, "approval-title", { address: TO, state: message(locale, "approval-sent") }),
  });
  await viewAs("田中");
}
const region = () => screen.getByRole("region", { name: ja("handover-title") });
const fact = (key: MessageKey) => within(region()).getByText(ja(key)).nextElementSibling?.textContent;
const changes = () => server.requests.filter((r) => r.path.endsWith("/assignee"));
const confirmChange = () => fireEvent.click(screen.getByRole("button", { name: ja("handover-confirm") }));

test("送信の後、決まったことと決定者、送った内容、今の状態、今の待ち先が出る", async () => {
  await openAfterSend();
  expect(fact("handover-assignee")).toBe("田中");
  expect(fact("handover-decided")).toMatch(/^案A 2週間延ばす◆ 決定 · 山本 \d{2}:\d{2}$/);
  const sent = fact("handover-sent");
  for (const part of [TO, "納期のご相談", BODY, ja("approval-simulated")]) expect(sent).toContain(part);
  expect(fact("handover-state")).toBe("✓ 送信済み・顧客回答待ち");
  expect(fact("handover-waiting")).toBe("B社 ご担当者の回答");
});

test("田中から佐藤へ担当を変えるとサーバーに記録され、待ち先は変わらず、次は佐藤だけが変えられる", async () => {
  await openAfterSend();
  fireEvent.click(within(region()).getByRole("button", { name: TO_SATO }));
  expect(changes()).toEqual([]);
  confirmChange();
  await waitFor(() => expect(fact("handover-assignee")).toMatch(/^佐藤田中 → 佐藤 · \d{2}:\d{2}$/));
  expect(server.assigneeChanges.get(CARD)).toMatchObject([{ from: "m-tanaka", to: "m-sato" }]);
  expect(changes()).toHaveLength(1);
  await waitFor(() => expect(document.activeElement?.textContent).toBe(ja("handover-title")));
  await poll();
  expect(fact("handover-waiting")).toBe("B社 ご担当者の回答");
  expect(fact("handover-state")).toBe("✓ 送信済み・顧客回答待ち");
  expect(within(region()).queryAllByRole("button")).toEqual([]);
  await viewAs("佐藤");
  expect(
    within(region())
      .getAllByRole("button")
      .map((button) => button.textContent),
  ).toEqual([ja("handover-change-to", { name: "田中" }), ja("handover-change-to", { name: "山本" })]);
});

test("確かめる窓で「やめる」を選ぶと、担当は変わらない", async () => {
  await openAfterSend();
  fireEvent.click(within(region()).getByRole("button", { name: TO_SATO }));
  fireEvent.click(screen.getByRole("button", { name: ja("approval-revise-cancel") }));
  expect(screen.queryByRole("dialog")).toBeNull();
  await poll();
  expect(fact("handover-assignee")).toBe("田中");
  expect(changes()).toEqual([]);
});

test("確かめる間に担当が別の人へ変わったら窓を閉じて見出しへフォーカスを移し、表示ユーザーを切り替えても開き直さない", async () => {
  await openAfterSend();
  fireEvent.click(within(region()).getByRole("button", { name: TO_SATO }));
  expect(screen.getByRole("dialog")).toBeTruthy();
  server.assigneeChanges.set(CARD, [{ from: "m-tanaka", to: "m-yamamoto", changed_at: 1 }]);
  const focus = spyOn(HTMLElement.prototype, "focus");
  try {
    await poll();
    expect(screen.queryByRole("dialog")).toBeNull();
    await waitFor(() => expect(document.activeElement?.textContent).toBe(ja("handover-title")));
    // 会話の表示位置を動かさない。
    expect(focus.mock.calls.at(-1)).toEqual([{ preventScroll: true }]);
  } finally {
    focus.mockRestore();
  }
  await viewAs("山本");
  expect(within(region()).getByRole("button", { name: TO_SATO })).toBeTruthy();
  expect(screen.queryByRole("dialog")).toBeNull();
  expect(changes()).toEqual([]);
});

test("担当変更が断られたら、操作した人にだけ知らせる", async () => {
  await openAfterSend();
  server.assigneeChanges.set(CARD, [{ from: "m-tanaka", to: "m-yamamoto", changed_at: 1 }]);
  fireEvent.click(within(region()).getByRole("button", { name: TO_SATO }));
  confirmChange();
  await within(region()).findByText(ja("handover-refused"));
  await poll();
  expect(fact("handover-assignee")).toContain("山本");
  expect(within(region()).getByText(ja("handover-refused"))).toBeTruthy();
  await viewAs("佐藤");
  expect(within(region()).queryByText(ja("handover-refused"))).toBeNull();
});

test("模擬サーバーへ送ったメールは、引き継ぎ欄でも外部には出ていないと出す", async () => {
  const loopback = ja("approval-sent-loopback");
  server.sendRoute = { kind: "loopback", from: "hal@example.com" };
  await openAfterSend();
  expect(fact("handover-sent")).toContain(loopback);
  const saved = server.cards.get(CARD);
  if (saved === undefined) throw new Error("カードが無い");
  for (const route of ["live", null] as const) {
    server.cards.set(CARD, { ...saved, send_attempts: saved.send_attempts.map((a) => ({ ...a, route })) });
    await poll();
    expect(fact("handover-sent"), String(route)).toContain(BODY);
    expect(fact("handover-sent"), String(route)).not.toContain(loopback);
  }
});

test("送信の結果が分からない間は、送ったと言い切らず、承認者の確認を待ち先に出す", async () => {
  server.sendRoute = { kind: "live", from: "hal@example.com" };
  server.mailResult = { kind: "unknown", reason: "timeout" };
  server.addCard(CARD, BODY);
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
  await viewAs("山本");
  fireEvent.click(screen.getByRole("button", { name: ja("ext-send") }));
  await screen.findByRole("region", { name: ja("approval-title", { address: TO, state: ja("approval-unknown") }) });
  await poll();
  expect(fact("handover-decided")).toBe(ja("handover-decided-none"));
  expect(fact("handover-sent")).toBe(ja("handover-sent-none"));
  expect(fact("handover-waiting")).toBe("山本さんの確認");
});

test("英語でも出て、応答が読めないときも本文をログに出さない", async () => {
  const logs = (["log", "info", "warn", "error", "debug"] as const).map((level) => spyOn(console, level));
  try {
    await openAfterSend("en");
    const title = message("en", "handover-title");
    expect(screen.getByRole("region", { name: title }).textContent).toContain("A reply from B社 ご担当者");
    server.responder = async (request, serve) => {
      const reply = await serve(request);
      return request.path.endsWith("/handover") ? new Response(`{"broken":"${BODY}`) : reply;
    };
    await poll();
    const written = logs.flatMap((log) => log.mock.calls.map((call) => Bun.inspect(call))).join("\n");
    for (const secret of [BODY, "納期", "2週間延ばす"]) expect(written).not.toContain(secret);
  } finally {
    for (const log of logs) log.mockRestore();
  }
});
