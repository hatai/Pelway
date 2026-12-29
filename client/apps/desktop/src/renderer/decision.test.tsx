// 「今日」の画面と判断カードを、偽の Pelway サーバーにつないで、利用者の操作どおりに試す。
import { afterEach, beforeEach, expect, spyOn, test } from "bun:test";
import { clearElectronBridge, installElectronBridge } from "@octanejs/electron";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@octanejs/testing-library";
import type { Inbox, InboxItem } from "@pelway/contracts";
import { message, type Locale, type MessageKey } from "@pelway/i18n";
import { createFakePelwayServer, type FakePelwayServer } from "../../../../test/fake-pelway-server";
import { App } from "./App";
import { POLL_INTERVAL_MS } from "./useLiveSession";

const QUESTION = "@ハル 納期の案を2つ出して";
const ja = (key: MessageKey, values = {}) => message("ja", key, values);
const CHOOSE_B = ja("decision-choose-option", { label: "B" });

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

async function poll() {
  polls.shift()?.();
  await waitFor(() => expect(polls).toHaveLength(1));
}
const viewAs = (name: string) => fireEvent.click(screen.getByRole("option", { name }));
/** 山本（決定者）として開く。 */
async function open(locale: Locale = "ja") {
  render(App, { props: { locale, fetch: server.fetch } });
  await waitFor(() => expect(polls).toHaveLength(1));
  viewAs("山本");
  await poll();
}
const goToday = () => fireEvent.click(screen.getByRole("option", { name: /^今日/ }));
const goChannel = () => fireEvent.click(screen.getByRole("option", { name: "案件B" }));
const section = (key: MessageKey) => within(screen.getByRole("region", { name: ja(key) }));
const decisionCard = () => screen.getByRole("region", { name: QUESTION });
const chooseB = () => within(decisionCard()).getByRole("button", { name: CHOOSE_B }) as HTMLButtonElement;
const decides = () => server.requests.filter((r) => r.path.endsWith("/decide"));

test("「自分の判断待ち」と「自分の依頼」に、表示ユーザーの分だけを出す", async () => {
  server.addDecision(QUESTION, "延ばす", "分けて納品する");
  server.addCard("card-1", "本文");
  await open();
  expect(screen.getByRole("option", { name: "今日 2" })).toBeTruthy();
  goToday();
  const mail = ja("today-mail", { address: "B社 ご担当者" });
  const mine = section("today-section-mine");
  expect(mine.getByRole("region", { name: QUESTION }).textContent).toContain(
    ja("decision-requested-by", { name: "田中" }),
  );
  expect(mine.getByText(mail).closest("li")?.textContent).toContain(ja("today-mail-awaiting", { name: "山本" }));
  expect(section("today-section-requests").getByText(ja("today-section-empty"))).toBeTruthy();
  viewAs("田中");
  expect(screen.getByText(ja("today-loading"))).toBeTruthy();
  await poll();
  expect(section("today-section-requests").getByText(mail)).toBeTruthy();
  expect(section("today-section-mine").getByText(ja("today-section-empty"))).toBeTruthy();
  expect(screen.queryByRole("region", { name: QUESTION })).toBeNull();
});

test.each([
  { kind: "simulated" as const, notice: "approval-simulated" as const },
  { kind: "loopback" as const, notice: "approval-sent-loopback" as const },
  { kind: "live" as const, notice: null },
])(
  "承認したメールは、依頼した人の一覧で送信済みになり、疑似送信か模擬サーバー行きならそう断る（$kind）",
  async ({ kind, notice }) => {
    if (kind !== "simulated") server.sendRoute = { kind, from: "hal@example.com" };
    server.addCard("card-1", "本文");
    await open();
    fireEvent.click(await screen.findByRole("button", { name: ja("ext-send") }));
    await screen.findByRole("region", {
      name: ja("approval-title", { address: "B社 ご担当者", state: ja("approval-sent") }),
    });
    viewAs("田中");
    // 断りは送ったときの記録で決まり、いまの設定では変わらない。
    if (kind !== "simulated") {
      server.sendRoute = { kind: kind === "live" ? "loopback" : "live", from: "hal@example.com" };
    }
    await poll();
    goToday();
    const requests = section("today-section-requests");
    expect(requests.getByText(ja("approval-sent"))).toBeTruthy();
    for (const key of ["approval-simulated", "approval-sent-loopback"] as const) {
      expect(requests.queryByText(ja(key)) !== null).toBe(key === notice);
    }
  },
);

test("会話の中のカードで B 案に決めると、連打しても 1 回だけ送り、カードと一覧に決定者と時刻が出る", async () => {
  server.addDecision(QUESTION, "延ばす", "分けて納品する");
  await open();
  expect(screen.getByRole("log").contains(decisionCard())).toBe(true);
  const button = chooseB();
  for (let i = 0; i < 5; i++) fireEvent.click(button);
  await waitFor(() => expect(within(decisionCard()).queryAllByRole("button")).toHaveLength(0));
  await poll();
  expect(decides().map((r) => (r.body as { option_id: string }).option_id)).toEqual(["b"]);
  const expectDecided = () => {
    const card = decisionCard();
    expect(card.querySelector("time")?.textContent).toMatch(/^◆ 決定 · 山本 \d{2}:\d{2}$/);
    expect(card.textContent).toContain("分けて納品する");
    expect(card.textContent).not.toContain("延ばす");
  };
  expectDecided();
  goToday();
  expect(section("today-section-mine").getByRole("region", { name: QUESTION })).toBeTruthy();
  expectDecided();
  expect(screen.getByText(ja("today-quiet"))).toBeTruthy();
});

test("「今日」の画面からも決められ、会話に戻ると決定済みになっている", async () => {
  server.addDecision(QUESTION, "延ばす", "分けて納品する");
  await open();
  goToday();
  fireEvent.click(chooseB());
  await waitFor(() => expect(decisionCard().querySelector("time")).not.toBeNull());
  goChannel();
  expect(screen.getByRole("log").contains(decisionCard())).toBe(true);
  expect(decisionCard().querySelector("time")).not.toBeNull();
});

test("「今日」の項目から、会話の中の同じカードへ移れる", async () => {
  server.addDecision(QUESTION, "延ばす", "分けて納品する");
  server.addCard("card-1", "本文");
  await open();
  const openFrom = (item: HTMLElement | null) =>
    fireEvent.click(within(item as HTMLElement).getByRole("button", { name: ja("today-open") }));
  const focused = () => within(document.activeElement as HTMLElement);

  goToday();
  openFrom(decisionCard().closest("li"));
  expect(screen.getByRole("heading", { level: 1 }).textContent).toBe("案件B");
  expect(screen.getByRole("log").contains(document.activeElement)).toBe(true);
  expect(focused().getByRole("region", { name: QUESTION })).toBeTruthy();

  goToday();
  const mail = ja("today-mail", { address: "B社 ご担当者" });
  openFrom(section("today-section-mine").getByText(mail).closest("li"));
  expect(screen.getByRole("log").contains(document.activeElement)).toBe(true);
  expect(focused().getByRole("button", { name: ja("ext-send") })).toBeTruthy();
  expect(server.sends).toEqual([]);
});

test("ダブルクリックの 2 打目では、案を決めない", async () => {
  server.addDecision(QUESTION, "延ばす", "分けて納品する");
  await open();
  fireEvent.click(chooseB(), { detail: 2 });
  await poll();
  expect(decides()).toEqual([]);
  fireEvent.click(chooseB(), { detail: 1 });
  await waitFor(() => expect(decides()).toHaveLength(1));
});

test("「今日」を見て戻っても、書きかけの文が残る", async () => {
  await open();
  const input = () => screen.getByLabelText(ja("channel.compose")) as HTMLTextAreaElement;
  fireEvent.input(input(), { target: { value: "書きかけ" } });
  goToday();
  expect(input().closest("[hidden]")).not.toBeNull();
  goChannel();
  expect(input().value).toBe("書きかけ");
  expect(input().closest("[hidden]")).toBeNull();
});

test("決定が届かなければ、保存されていないことを出して、もう一度選べる", async () => {
  server.addDecision(QUESTION, "延ばす", "分けて納品する");
  await open();
  server.responder = async (request, serve) => {
    if (request.path.endsWith("/decide")) throw new Error("refused");
    return serve(request);
  };
  fireEvent.click(chooseB());
  await waitFor(() => expect(screen.getByText(ja("decision-deciding"))).toBeTruthy());
  expect(chooseB().getAttribute("aria-disabled")).toBe("true");
  await poll();
  expect(within(decisionCard()).getByText(ja("decision-failed"))).toBeTruthy();
  expect(chooseB().getAttribute("aria-disabled")).toBe("false");
  expect(savedNotices()).toEqual([]);
});

const savedNotices = () =>
  screen
    .getAllByRole("status")
    .flatMap(({ textContent }) => (textContent?.includes("に決まりました") ? [textContent] : []));

test.each([{ where: "会話" }, { where: "今日" }])(
  "$whereで決めると、案・決定者・時刻を読み上げの領域に 1 回だけ入れ、フォーカスを同じカードに残す",
  async ({ where }) => {
    server.addDecision(QUESTION, "延ばす", "分けて納品する");
    await open();
    if (where === "今日") goToday();
    expect(savedNotices()).toEqual([]);
    // 結果が入る前からある領域でないと、読み上げソフトが変化に気づかない。
    const [region] = screen.getAllByRole("status").filter(({ textContent }) => textContent === "");
    if (region === undefined) throw new Error("読み上げの領域がありません");
    expect(region.closest("[hidden]")).toBeNull();
    let added = 0;
    const observer = new MutationObserver((records) => {
      added += records.flatMap((record) => [...record.addedNodes]).filter((node) => node.textContent !== "").length;
    });
    observer.observe(region as Element, { childList: true, characterData: true, subtree: true });
    chooseB().focus();
    fireEvent.click(chooseB());
    await waitFor(() => expect(savedNotices()).toHaveLength(1));
    expect(savedNotices()[0]).toMatch(/^案Bに決まりました。分けて納品する 決定者は山本さん、時刻は\d{2}:\d{2}です。$/);
    expect(document.activeElement).toBe(within(decisionCard()).getByRole("heading"));
    // 会話の `role="log"` からは、同じ結果を読ませない。
    expect(decisionCard().querySelector("time")?.closest('[aria-live="off"]')).not.toBeNull();
    goChannel();
    goToday();
    await poll();
    goChannel();
    await waitFor(() => expect(added).toBe(1));
    observer.disconnect();
  },
);

test("前に決まった判断は、画面や表示ユーザーを替えても、もう一度読み上げの領域に入れない", async () => {
  server.addDecision("先の判断", "延ばす", "分けて納品する");
  server.addDecision(QUESTION, "値引きする", "据え置く");
  await open();
  fireEvent.click(chooseB());
  await waitFor(() => expect(savedNotices()).toHaveLength(1));
  fireEvent.click(within(screen.getByRole("region", { name: "先の判断" })).getByRole("button", { name: CHOOSE_B }));
  await waitFor(() => expect(savedNotices()[0]).toContain("分けて納品する"));
  goToday();
  goChannel();
  viewAs("田中");
  await poll();
  viewAs("山本");
  await poll();
  expect(savedNotices()).toHaveLength(1);
  expect(savedNotices()[0]).toContain("分けて納品する");
});

test("決定を待つ間も、保存されなかった後も、フォーカスは押したボタンにあり、待つ間の Enter では送らない", async () => {
  server.addDecision(QUESTION, "延ばす", "分けて納品する");
  await open();
  server.responder = async (request, serve) => {
    if (request.path.endsWith("/decide")) throw new Error("refused");
    return serve(request);
  };
  chooseB().focus();
  fireEvent.click(chooseB());
  await waitFor(() => expect(screen.getByText(ja("decision-deciding"))).toBeTruthy());
  expect(document.activeElement).toBe(chooseB());
  fireEvent.click(chooseB());
  await poll();
  expect(within(decisionCard()).getByText(ja("decision-failed"))).toBeTruthy();
  expect(document.activeElement).toBe(chooseB());
  // 押し続けた Enter では、選び直したことにしない。
  expect(fireEvent.keyDown(chooseB(), { key: "Enter", repeat: true })).toBe(false);
  expect(fireEvent.keyDown(chooseB(), { key: "Enter" })).toBe(true);
  server.responder = null;
  const before = decides().length;
  fireEvent.click(chooseB());
  await waitFor(() => expect(savedNotices()).toHaveLength(1));
  expect(decides()).toHaveLength(before + 1);
});

test("ほかの画面で決まったことが取り直しで届いても、カードの外のフォーカスは動かず、読み上げもしない", async () => {
  const { decision_id } = server.addDecision(QUESTION, "延ばす", "分けて納品する");
  await open();
  const input = screen.getByLabelText(ja("channel.compose"));
  input.focus();
  await server.fetch(`http://127.0.0.1:8787/v1/decisions/${decision_id}/decide`, {
    method: "POST",
    headers: { "x-pelway-member-id": "m-yamamoto", "x-pelway-member-kind": "human" },
    body: JSON.stringify({ decision_id, version: 1, option_id: "a" }),
  });
  await poll();
  expect(within(decisionCard()).getByText(ja("decision-closed"))).toBeTruthy();
  expect(document.activeElement).toBe(input);
  expect(savedNotices()).toEqual([]);
});

/** 一覧の応答の中身だけを差し替える。 */
const editInbox = (edit: (inbox: Inbox) => Inbox) => {
  server.responder = async (request, serve) => {
    const response = await serve(request);
    if (!request.path.endsWith("/inbox")) return response;
    return new Response(JSON.stringify(edit((await response.json()) as Inbox)), { status: 200 });
  };
};

test("引き継ぎの項目は、「今日」にメールとして出さず、件数にも入れない", async () => {
  server.addCard("card-1", "本文");
  const asHandoff = (items: InboxItem[]) =>
    items.flatMap((item) => [item, { ...item, card_id: "card-handoff", action_kind: "agent_handoff" as const }]);
  editInbox((inbox) => ({
    needs_my_decision: asHandoff(inbox.needs_my_decision),
    my_requests: asHandoff(inbox.my_requests),
  }));
  await open();
  expect(screen.getByRole("option", { name: "今日 1" })).toBeTruthy();
  goToday();
  const mail = ja("today-mail", { address: "B社 ご担当者" });
  expect(section("today-section-mine").getAllByText(mail)).toHaveLength(1);
  viewAs("田中");
  await poll();
  expect(section("today-section-requests").getAllByText(mail)).toHaveLength(1);
});

test("表示中でないチャンネルの送信済みのメールは、承認待ちではないとも、社外へ送ったとも出さない", async () => {
  server.addCard("card-1", "本文");
  editInbox((inbox) => ({
    ...inbox,
    my_requests: inbox.my_requests.map((item) => ({
      ...item,
      card_id: "card-other",
      channel_id: "ch-other",
      state: "sent_awaiting_reply" as const,
    })),
  }));
  await open();
  viewAs("田中");
  await poll();
  goToday();
  const requests = section("today-section-requests");
  expect(requests.getByText(ja("today-mail-sent-unchecked"))).toBeTruthy();
  expect(requests.queryByText(ja("approval-closed"))).toBeNull();
  expect(requests.queryByText(ja("approval-sent"))).toBeNull();
});

test("一覧を取れないまま切れたら、空ではなく読み込めなかったと出す", async () => {
  await open();
  goToday();
  viewAs("田中");
  server.responder = () => Promise.reject(new Error("refused"));
  await poll();
  expect(screen.getByText(ja("today-failed"))).toBeTruthy();
  expect(screen.queryByText(ja("today-quiet"))).toBeNull();
});

test("英語でも、一覧と判断カードを出す", async () => {
  server.addDecision(QUESTION, "extend", "split");
  await open("en");
  fireEvent.click(screen.getByRole("option", { name: "Today 1" }));
  const card = within(screen.getByRole("region", { name: message("en", "today-section-mine") }));
  expect(card.getByRole("button", { name: message("en", "decision-choose-option", { label: "A" }) })).toBeTruthy();
});

test("判断の本文と案を console に出さない", async () => {
  const methods = ["log", "info", "warn", "error", "debug"] as const;
  const spies = methods.map((method) => spyOn(console, method).mockImplementation(() => undefined));
  try {
    server.addDecision("canary-question", "canary-a", "canary-b");
    await open();
    server.responder = () => new Response("canary-response", { status: 500 });
    fireEvent.click(screen.getByRole("button", { name: CHOOSE_B }));
    await waitFor(() => expect(screen.getByText(ja("decision-deciding"))).toBeTruthy());
    await poll();
    const logged = spies.flatMap((spy) => spy.mock.calls).map((call) => Bun.inspect(call));
    expect(logged.filter((line) => line.includes("canary"))).toEqual([]);
  } finally {
    for (const spy of spies) spy.mockRestore();
  }
});
