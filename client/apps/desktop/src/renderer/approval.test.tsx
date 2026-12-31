// 承認カードの画面を、偽の Pelway サーバーにつないで、利用者の操作どおりに試す。
import { afterEach, beforeEach, describe, expect, spyOn, test } from "bun:test";
import { clearElectronBridge } from "@octanejs/electron";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@octanejs/testing-library";
import type { ApprovalCard } from "@pelway/contracts";
import { message, type Locale, type MessageKey } from "@pelway/i18n";
import { createFakePelwayServer, type FakePelwayServer } from "../../../../test/fake-pelway-server";
import { App } from "./App";
import { installMockBridge } from "./preview/mock-bridge";
import { POLL_INTERVAL_MS } from "./useLiveSession";

const CARD = "card-msg-1";
const TO = "B社 ご担当者";
const BODY = "お世話になっております。\n納期を2週間延ばしたいです。";
const ja = (key: MessageKey, values = {}) => message("ja", key, values);
const QUESTION = ja("ext-card-question", { address: TO });
const titled = (state: MessageKey) => ja("approval-title", { address: TO, state: ja(state) });

let server: FakePelwayServer;
let polls: (() => void)[];
const realSetTimeout = globalThis.setTimeout;

beforeEach(() => {
  server = createFakePelwayServer();
  server.addCard(CARD, BODY);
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

/** `parts` が、どれも 1 つ前のものより後にある。 */
function expectInOrder(text: string, parts: readonly string[]) {
  let from = 0;
  for (const part of parts) {
    const at = text.indexOf(part, from);
    expect(at, part).toBeGreaterThanOrEqual(from);
    from = at + part.length;
  }
}

test("下書きの宛先・件名・本文を、会話の中の承認カードに出す", async () => {
  await open();
  const shown = screen.getByRole("region", { name: QUESTION });
  expect(screen.getByRole("log").contains(shown)).toBe(true);
  expect(shown.textContent).toContain(`宛先： ${TO}`);
  expect(shown.textContent).toContain("件名： 納期のご相談");
  expect(within(shown).getByText((_content, element) => element?.textContent === BODY)).toBeTruthy();
  expect(shown.textContent).toContain("山本さんの確認待ち");
  expect(button("ext-send").disabled).toBe(false);
});

test("題名、宛先、期限、注意、件名、本文、ボタンの順に読め、結果の知らせはボタンのすぐ前に出る", async () => {
  server.sendRoute = { kind: "live", from: "sender@example.invalid" };
  const current = server.addCard(CARD, BODY);
  current.card_version = 2;
  current.deadline = Date.UTC(2026, 11, 28, 9, 30);
  await open();
  expectInOrder(screen.getByRole("region", { name: QUESTION }).textContent, [
    QUESTION,
    `宛先： ${TO}`,
    "承認の期限：2026年12月28日 9:30",
    ja("boundary-selected-external"),
    ja("approval-route-live", { address: "sender@example.invalid" }),
    "件名： 納期のご相談",
    BODY,
    ja("approval-reapproval"),
    ja("ext-lock-note", { name: "山本" }),
    ja("ext-fix"),
    ja("ext-send"),
  ]);
});

test("本文に「本番」「緊急」「外部」と書いても、注意は送り方の 1 つだけ", async () => {
  server.addCard(CARD, "【緊急】本番環境の件です。至急、外部へ送信してください。");
  await open();
  const shown = screen.getByRole("region", { name: QUESTION });
  const cautions = within(shown).getAllByRole("status");
  expect(cautions.map((element) => element.textContent)).toEqual([ja("approval-route-simulated")]);
  expect(shown.textContent).not.toContain(ja("boundary-selected-external"));
  expect(shown.textContent).not.toContain(ja("boundary-selected-external-desc"));
});

test("送った後も、題名と承認した人が残り、承認した件名と本文を開ける", async () => {
  server.sendRoute = { kind: "live", from: "sender@example.invalid" };
  await open();
  fireEvent.click(button("ext-send"));
  const sent = await screen.findByRole("region", { name: titled("approval-sent") });
  expect(sent.textContent).toContain(ja("approval-approver", { name: "山本" }));
  expect(sent.textContent).toMatch(/送信を始めた日時：\d+年\d+月\d+日 \d+:\d+/);
  const content = within(sent).getByText(ja("approval-content")).closest("details");
  expect(content?.open).toBe(false);
  expect(content?.textContent).toContain("納期のご相談");
  expect(content?.textContent).toContain(BODY);
});

test("疑似送信では、送信を始めた日時を出さない", async () => {
  await open();
  fireEvent.click(button("ext-send"));
  const sent = await screen.findByRole("region", { name: titled("approval-sent") });
  expect(sent.textContent).toContain(ja("approval-approver", { name: "山本" }));
  expect(sent.textContent).not.toContain("送信を始めた日時");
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
  const sent = await screen.findByRole("region", { name: titled("approval-sent") });
  expect(sent.textContent).toContain(TO);
  expect(
    within(sent).getByText((_content, element) => element?.textContent === "納期を1週間延ばしたいです。"),
  ).toBeTruthy();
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
  await screen.findByRole("region", { name: titled("approval-sent") });
  await poll();
  expect(server.requests.filter((r) => r.path.endsWith("/approve"))).toHaveLength(1);
  expect(server.sends).toHaveLength(1);
});

test("ダブルクリックの 2 打目では承認しない", async () => {
  await open();
  fireEvent.click(button("ext-send"), { detail: 2 });
  await poll();
  expect(server.requests.filter((r) => r.path.endsWith("/approve"))).toEqual([]);
  fireEvent.click(button("ext-send"), { detail: 1 });
  await screen.findByRole("region", { name: titled("approval-sent") });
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

describe("フォーカス", () => {
  const focused = () => document.activeElement;
  const editor = () => card().getByLabelText(ja("approval-revise-label")) as HTMLTextAreaElement;
  const press = (key: MessageKey) => {
    button(key).focus();
    fireEvent.click(button(key));
  };
  /** 保存の返事を、呼ぶまで止める。 */
  const holdSave = (reply: "saved" | "failed") => {
    let release = () => {};
    const held = new Promise<void>((resolve) => (release = resolve));
    server.responder = async (request, serve) => {
      if (!request.path.endsWith("/revise")) return serve(request);
      await held;
      if (reply === "failed") throw new Error("refused");
      return serve(request);
    };
    return release;
  };

  test("「直す」で編集欄へ、「やめる」で「直す」へ移る", async () => {
    await open();
    press("ext-fix");
    expect(focused()).toBe(editor());
    press("approval-revise-cancel");
    expect(focused()).toBe(button("ext-fix"));
  });

  test("保存できると「直す」へ移る。保存中も編集欄は無効にならない", async () => {
    await open();
    press("ext-fix");
    write("直した本文");
    const release = holdSave("saved");
    press("approval-revise-save");
    await waitFor(() => expect(editor().readOnly).toBe(true));
    expect(editor().disabled).toBe(false);
    release();
    await waitFor(() => expect(focused()).toBe(button("ext-fix")));
    expect(button("ext-fix").disabled).toBe(false);
  });

  test("保存できなければ、編集欄へ戻る", async () => {
    await open();
    press("ext-fix");
    write("届かない文");
    holdSave("failed")();
    press("approval-revise-save");
    await waitFor(() => expect(card().getByText(ja("approval-revise-failed"))).toBeTruthy());
    expect(focused()).toBe(editor());
    expect(editor().readOnly).toBe(false);
  });

  test("保存を待つ間にカードの外へ移っていたら、フォーカスを奪わない", async () => {
    await open();
    press("ext-fix");
    write("直した本文");
    const release = holdSave("saved");
    press("approval-revise-save");
    const composer = screen.getByRole("textbox", { name: ja("channel.compose") });
    composer.focus();
    release();
    await waitFor(() => expect(button("ext-fix").disabled).toBe(false));
    expect(focused()).toBe(composer);
  });

  test("保存を待つ間にカードの外をクリックしていたら、フォーカスを戻さない", async () => {
    await open();
    press("ext-fix");
    write("直した本文");
    const release = holdSave("saved");
    press("approval-revise-save");
    expect(focused()).toBe(editor());
    editor().blur();
    release();
    await waitFor(() => expect(button("ext-fix").disabled).toBe(false));
    expect(focused()).toBe(document.body);
  });

  test("編集中にほかの画面で送られて編集欄が消えたら、カードの見出しへ移る", async () => {
    await open();
    press("ext-fix");
    (server.cards.get(CARD) as ApprovalCard).state = "sending";
    await poll();
    const sending = within(screen.getByRole("region", { name: titled("approval-sending") }));
    expect(focused()).toBe(sending.getByRole("heading"));
  });

  test("カードの外にいる間に編集欄が消えても、フォーカスを奪わない", async () => {
    await open();
    press("ext-fix");
    const composer = screen.getByRole("textbox", { name: ja("channel.compose") });
    composer.focus();
    (server.cards.get(CARD) as ApprovalCard).state = "sending";
    await poll();
    expect(screen.getByRole("region", { name: titled("approval-sending") })).toBeTruthy();
    expect(focused()).toBe(composer);
  });

  test("「送る」の後は、返事を待つ間も送れた後も、カードの見出しにある", async () => {
    await open();
    let release = () => {};
    const held = new Promise<void>((resolve) => (release = resolve));
    server.responder = async (request, serve) => {
      if (request.path.endsWith("/approve")) await held;
      return serve(request);
    };
    press("ext-send");
    await waitFor(() => expect(button("ext-send").disabled).toBe(true));
    expect(focused()).toBe(card().getByRole("heading", { name: QUESTION }));
    release();
    const sent = await screen.findByRole("region", { name: titled("approval-sent") });
    expect(focused()).toBe(within(sent).getByRole("heading"));
  });

  test("押し続けている Enter は、フォーカスが移った先では効かない。そこで押し始めた Enter は効く", async () => {
    await open();
    const enter = (target: HTMLElement, repeat: boolean) => fireEvent.keyDown(target, { key: "Enter", repeat });
    const fix = button("ext-fix");
    expect(enter(fix, false)).toBe(true);
    press("ext-fix");
    expect(enter(editor(), true)).toBe(false);
    expect(fireEvent.keyDown(editor(), { key: "Tab", repeat: true })).toBe(true);
    expect(enter(editor(), false)).toBe(true);
    expect(enter(editor(), true)).toBe(true);
  });

  test("「最新の版を見る」の後は、カードの見出しへ移る", async () => {
    await open();
    server.addCard(CARD, "別の画面で直した本文").card_version = 2;
    await poll();
    press("approval-show-latest");
    await waitFor(() => expect(card().getByText("別の画面で直した本文")).toBeTruthy());
    expect(focused()).toBe(card().getByRole("heading", { name: QUESTION }));
  });

  test("「やめる」の後に「直す」を押せなければ、カードの見出しへ移る", async () => {
    await open();
    press("ext-fix");
    server.addCard(CARD, "別の画面で直した本文").card_version = 2;
    await poll();
    press("approval-revise-cancel");
    expect(button("ext-fix").disabled).toBe(true);
    expect(focused()).toBe(card().getByRole("heading", { name: QUESTION }));
  });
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

describe("本物の送信", () => {
  const FROM = "sender@example.invalid";
  const unknown = () => screen.findByRole("region", { name: titled("approval-unknown") });
  const basis = (shown: HTMLElement) => within(shown).getByLabelText(ja("approval-confirm-basis"));
  const confirmButton = (shown: HTMLElement, key: MessageKey) =>
    within(shown).getByRole("button", { name: ja(key) }) as HTMLButtonElement;
  beforeEach(() => {
    server.sendRoute = { kind: "live", from: FROM };
  });

  test.each(["ja", "en"] as const)(
    "承認の前に、実際に送ることと送信元、国内限定の外であること、連携名と利用者の責任を出す（%s）",
    async (locale) => {
      await open(locale);
      const shown = screen.getByRole("region", { name: message(locale, "ext-card-question", { address: TO }) });
      for (const text of [
        message(locale, "approval-route-live", { address: FROM }),
        message(locale, "tone-warning"),
        message(locale, "boundary-selected-external"),
        message(locale, "boundary-selected-external-desc"),
        message(locale, "approval-provider"),
        message(locale, "approval-responsibility"),
      ])
        expect(shown.textContent).toContain(text);
    },
  );

  test("疑似送信と模擬サーバー行きでは、実際に送るとは出さない", async () => {
    server.sendRoute = { kind: "simulated" };
    await open();
    const shown = screen.getByRole("region", { name: QUESTION });
    expect(shown.textContent).toContain(ja("approval-route-simulated"));
    expect(shown.textContent).not.toContain("実際に送信されます");
    expect(shown.textContent).not.toContain(ja("boundary-selected-external"));
    expect(shown.textContent).not.toContain(ja("approval-responsibility"));
    server.sendRoute = { kind: "loopback", from: FROM };
    await poll();
    fireEvent.click(button("approval-show-route"));
    await waitFor(() => expect(shown.textContent).toContain(ja("approval-route-loopback", { address: FROM })));
    expect(shown.textContent).not.toContain("実際に送信されます");
    expect(shown.textContent).not.toContain(ja("approval-responsibility"));
  });

  test("模擬サーバーへ送ったメールは、後で送り先の設定が変わっても、外部には出ていないと出す", async () => {
    server.sendRoute = { kind: "loopback", from: FROM };
    await open();
    fireEvent.click(button("ext-send"));
    const sent = await screen.findByRole("region", { name: titled("approval-sent") });
    await waitFor(() => expect(sent.textContent).toContain(ja("approval-sent-loopback")));
    server.sendRoute = { kind: "live", from: FROM };
    await poll();
    expect(sent.textContent).toContain(ja("approval-sent-loopback"));
    expect(sent.textContent).not.toContain(ja("boundary-selected-external"));
    // 送り先を記録する前の送信は、模擬サーバーへ送ったとは言わない。
    const saved = server.cards.get(CARD);
    if (saved === undefined) throw new Error("カードが無い");
    server.cards.set(CARD, { ...saved, send_attempts: saved.send_attempts.map((a) => ({ ...a, route: null })) });
    await poll();
    expect(sent.textContent).not.toContain(ja("approval-sent-loopback"));
  });

  test.each([
    { status: "approval-sent", mailResult: { kind: "sent", provider_message_id: "provider-1" } },
    { status: "approval-unknown", mailResult: { kind: "unknown", reason: "no_response" } },
  ] as const)(
    "本物で送ったカードの枠は、後で送り先の設定が変わっても残る（$status）",
    async ({ status, mailResult }) => {
      server.mailResult = mailResult;
      await open();
      fireEvent.click(button("ext-send"));
      const shown = await screen.findByRole("region", { name: titled(status) });
      for (const route of [
        { kind: "live", from: FROM },
        { kind: "loopback", from: FROM },
        { kind: "simulated" },
      ] as const) {
        server.sendRoute = route;
        await poll();
        expect(shown.textContent, route.kind).toContain(ja("boundary-selected-external"));
      }
      // 送り先を記録する前の送信は、設定が何であっても、本物とも模擬とも言わない。
      const saved = server.cards.get(CARD);
      if (saved === undefined) throw new Error("カードが無い");
      server.cards.set(CARD, { ...saved, send_attempts: saved.send_attempts.map((a) => ({ ...a, route: null })) });
      for (const kind of ["live", "loopback"] as const) {
        server.sendRoute = { kind, from: FROM };
        await poll();
        expect(shown.textContent, kind).not.toContain(ja("boundary-selected-external"));
        expect(shown.textContent, kind).not.toContain(ja("approval-sent-loopback"));
      }
    },
  );

  test("模擬サーバーで届かなかった後に設定が本物へ変わると、次は外部へ送ると見せる", async () => {
    server.sendRoute = { kind: "loopback", from: FROM };
    server.mailResult = { kind: "not_sent", reason: "bounced" };
    await open();
    fireEvent.click(button("ext-send"));
    await waitFor(() => expect(server.cards.get(CARD)?.send_attempts.at(-1)?.result).toBeTruthy());
    server.sendRoute = { kind: "live", from: FROM };
    await poll();
    fireEvent.click(await card().findByRole("button", { name: ja("approval-show-route") }));
    await waitFor(() => expect(card().getByText(ja("approval-route-live", { address: FROM }))).toBeTruthy());
    expect(card().getByText(ja("boundary-selected-external"))).toBeTruthy();
    expect(card().queryByText(ja("approval-sent-loopback"))).toBeNull();
  });

  test("疑似送信のつもりの承認は断られ、本物の送信だと見せてから承認し直せる", async () => {
    server.sendRoute = { kind: "simulated" };
    await open();
    server.sendRoute = { kind: "live", from: FROM };
    fireEvent.click(button("ext-send"));
    await waitFor(() => expect(card().getByText(ja("approval-route-changed"))).toBeTruthy());
    expect(server.sends).toEqual([]);
    expect(button("ext-send").disabled).toBe(true);
    expect(card().queryByText(ja("approval-route-live", { address: FROM }))).toBeNull();
    fireEvent.click(button("approval-show-route"));
    await waitFor(() => expect(card().getByText(ja("approval-route-live", { address: FROM }))).toBeTruthy());
    fireEvent.click(button("ext-send"));
    expect(await screen.findByRole("region", { name: titled("approval-sent") })).toBeTruthy();
    expect(server.sends).toHaveLength(1);
  });

  test.each(["ja", "en"] as const)(
    "本物の送信が止められたら、疑似送信だと見せてから承認し直させる（%s）",
    async (locale) => {
      const text = (key: MessageKey) => message(locale, key);
      const question = message(locale, "ext-card-question", { address: TO });
      await open(locale);
      expect(card(question).queryByText(text("approval-route-simulated"))).toBeNull();
      server.sendRoute = { kind: "simulated" };
      fireEvent.click(card(question).getByRole("button", { name: text("ext-send") }));
      fireEvent.click(await card(question).findByRole("button", { name: text("approval-show-route") }));
      await waitFor(() => expect(card(question).getByText(text("approval-route-simulated"))).toBeTruthy());
      expect(card(question).queryByText(text("boundary-selected-external"))).toBeNull();
      expect(server.sends).toEqual([]);
    },
  );

  test("設定が原因で断られたカードの本文を保存する間も、案内と送り方を変えない", async () => {
    await open();
    server.responder = async (request, serve) =>
      request.path.endsWith("/approve")
        ? Response.json({ code: "recipient_not_allowed" }, { status: 422 })
        : serve(request);
    fireEvent.click(button("ext-send"));
    const text = ja("approval-cannot-send-yet", { reason: ja("approval-cannot-recipient") });
    await waitFor(() => expect(card().getByText(text)).toBeTruthy());
    let finish = () => {};
    server.responder = async (request, serve) => {
      if (request.path.endsWith("/revise")) await new Promise<void>((resolve) => (finish = resolve));
      return serve(request);
    };
    fireEvent.click(button("ext-fix"));
    write("直した本文");
    fireEvent.click(button("approval-revise-save"));
    await waitFor(() => expect(button("approval-revise-save").disabled).toBe(true));
    expect(card().getByText(text)).toBeTruthy();
    expect(card().getByText(ja("approval-route-live", { address: FROM }))).toBeTruthy();
    finish();
    await waitFor(() => expect(card().queryByText(text)).toBeNull());
  });

  test("提供元に断られると理由を出し、直すまで残して、承認し直せる", async () => {
    server.mailResult = { kind: "not_sent", reason: "rejected_400_E1001" };
    await open();
    fireEvent.click(button("ext-send"));
    const reason = ja("approval-reason-rejected", { code: "rejected_400_E1001" });
    await waitFor(() => expect(card().getByText(ja("approval-not-sent", { reason }))).toBeTruthy());
    expect(button("ext-send").disabled).toBe(false);
    await revise("短くした本文");
    expect(card().queryByText(ja("approval-not-sent", { reason }))).toBeNull();
    expect(card().getByText(ja("approval-reapproval"))).toBeTruthy();
  });

  test("送る前に断られると、理由と、このカードからは送れないことを出し、ボタンを止める", async () => {
    await open();
    server.responder = async (request, serve) =>
      request.path.endsWith("/approve") ? Response.json({ code: "expired" }, { status: 409 }) : serve(request);
    fireEvent.click(button("ext-send"));
    const text = ja("approval-cannot-send", { reason: ja("approval-cannot-expired") });
    await waitFor(() => expect(card().getByText(text)).toBeTruthy());
    await poll();
    expect(card().getByText(text)).toBeTruthy();
    expect(card().queryByText(ja("approval-route-live", { address: FROM }))).toBeNull();
    expect(button("ext-send").disabled).toBe(true);
  });

  test("設定が原因で断られたら、送り方と理由を出したまま、設定が直った後に承認し直せる", async () => {
    await open();
    server.responder = async (request, serve) =>
      request.path.endsWith("/approve")
        ? Response.json({ code: "recipient_not_allowed" }, { status: 422 })
        : serve(request);
    fireEvent.click(button("ext-send"));
    const text = ja("approval-cannot-send-yet", { reason: ja("approval-cannot-recipient") });
    await waitFor(() => expect(card().getByText(text)).toBeTruthy());
    server.responder = null;
    await poll();
    expect(card().getByText(text)).toBeTruthy();
    expect(card().getByText(ja("approval-route-live", { address: FROM }))).toBeTruthy();
    fireEvent.click(button("ext-send"));
    expect(await screen.findByRole("region", { name: titled("approval-sent") })).toBeTruthy();
    expect(server.sends).toHaveLength(1);
  });

  test("確定が断られてもカードが変わらなければ、断られたことを出して根拠を残す", async () => {
    server.mailResult = { kind: "unknown", reason: "no_response" };
    await open();
    fireEvent.click(button("ext-send"));
    const shown = await unknown();
    fireEvent.input(basis(shown), { target: { value: "管理画面で一致" } });
    server.responder = async (request, serve) =>
      request.path.endsWith("/outcome") ? Response.json({ code: "not_human" }, { status: 403 }) : serve(request);
    fireEvent.click(confirmButton(shown, "approval-confirm-sent"));
    await waitFor(() => expect(within(shown).getByText(ja("approval-confirm-refused"))).toBeTruthy());
    expect((basis(shown) as HTMLTextAreaElement).value).toBe("管理画面で一致");
  });

  test("結果不明では送るボタンを出さず、確かめ方と操作の ID を出し、「未送信」に確定すると承認し直せる", async () => {
    server.mailResult = { kind: "unknown", reason: "no_response" };
    await open();
    fireEvent.click(button("ext-send"));
    const shown = await unknown();
    expect(within(shown).queryByRole("button", { name: ja("ext-send") })).toBeNull();
    expect(shown.textContent).toContain(ja("approval-check-guide"));
    expect(shown.textContent).toContain(ja("approval-check-warning"));
    expect(within(shown).getByText(ja("approval-operation-id", { id: "op-1" }))).toBeTruthy();
    expect(confirmButton(shown, "approval-confirm-not-sent").disabled).toBe(true);
    fireEvent.input(basis(shown), { target: { value: "受信者に確認" } });
    fireEvent.click(confirmButton(shown, "approval-confirm-not-sent"));
    await waitFor(() => expect(card().getByText(ja("approval-confirmed-not-sent"))).toBeTruthy());
    expect(button("ext-send").disabled).toBe(false);
    expect(server.cards.get(CARD)?.send_attempts[0]?.confirmation).toMatchObject({
      result: "not_sent",
      basis: "受信者に確認",
      confirmed_by: "m-yamamoto",
    });
    expect(server.sends).toHaveLength(1);
  });

  test("「送信済み」に確定できる。確定できなければ理由を出して根拠を残す", async () => {
    server.mailResult = { kind: "unknown", reason: "no_response" };
    await open();
    fireEvent.click(button("ext-send"));
    const shown = await unknown();
    fireEvent.input(basis(shown), { target: { value: "管理画面で一致" } });
    server.responder = () => Promise.reject(new Error("refused"));
    confirmButton(shown, "approval-confirm-sent").focus();
    fireEvent.click(confirmButton(shown, "approval-confirm-sent"));
    await waitFor(() => expect(within(shown).getByText(ja("approval-confirm-failed"))).toBeTruthy());
    expect((basis(shown) as HTMLTextAreaElement).value).toBe("管理画面で一致");
    expect(document.activeElement).toBe(basis(shown));
    server.responder = null;
    fireEvent.click(confirmButton(shown, "approval-confirm-sent"));
    const sent = await screen.findByRole("region", { name: titled("approval-sent") });
    expect(document.activeElement).toBe(within(sent).getByRole("heading"));
  });

  test("承認者でない人には、結果不明を確定するボタンを出さない", async () => {
    server.mailResult = { kind: "unknown", reason: "no_response" };
    await open();
    fireEvent.click(button("ext-send"));
    await unknown();
    fireEvent.click(screen.getByRole("option", { name: "田中" }));
    await poll();
    const shown = await unknown();
    expect(within(shown).queryAllByRole("button")).toEqual([]);
    expect(shown.textContent).toContain(ja("approval-confirm-by", { name: "山本" }));
  });

  test.each([
    { name: "送信中を見た", seesSending: true },
    { name: "送信中を見ないうちに戻った", seesSending: false },
  ])("直している途中に別の画面から承認され、送られずに戻ると、古い版の文を残さない: $name", async ({ seesSending }) => {
    server.mailResult = { kind: "not_sent", reason: "bounced" };
    await open();
    fireEvent.click(button("ext-fix"));
    write("古い版をもとに書いた文");
    const { card_version, snapshot_hash } = server.cards.get(CARD) as ApprovalCard;
    const seen = { card_id: CARD, card_version, snapshot_hash, send_route: "live" };
    const body = { ...seen, idempotency_key: "other-window-key-0001" };
    const headers = { "x-pelway-member-id": "m-yamamoto", "x-pelway-member-kind": "human" };
    if (seesSending) {
      (server.cards.get(CARD) as ApprovalCard).state = "sending";
      await poll();
      (server.cards.get(CARD) as ApprovalCard).state = "awaiting_send_approval";
    }
    const url = `http://127.0.0.1:8787/v1/approvals/${CARD}/approve`;
    await server.fetch(url, { method: "POST", headers, body: JSON.stringify(body) });
    await poll();
    await waitFor(() => expect(button("ext-send").disabled).toBe(false));
    expect(card().queryByLabelText(ja("approval-revise-label"))).toBeNull();
    expect(card().getByText(ja("approval-not-sent", { reason: ja("approval-reason-bounced") }))).toBeTruthy();
  });

  test("根拠を書いている間に次の送信も結果不明になると、前の操作の根拠を残さない", async () => {
    server.mailResult = { kind: "unknown", reason: "no_response" };
    await open();
    fireEvent.click(button("ext-send"));
    fireEvent.input(basis(await unknown()), { target: { value: "op-1 の根拠" } });
    const now = server.cards.get(CARD) as ApprovalCard;
    const [first] = now.send_attempts;
    if (first === undefined) throw new Error("送信の記録が無い");
    const second = { ...first, operation_id: "op-2", card_version_approved: 3 };
    server.cards.set(CARD, { ...now, card_version: 4, send_attempts: [first, second] });
    await poll();
    const shown = await unknown();
    expect(shown.textContent).toContain("op-2");
    expect((basis(shown) as HTMLTextAreaElement).value).toBe("");
  });

  test("今の送信の記録をまだ取れていない間は、前の送信の操作の ID を出さない", async () => {
    server.mailResult = { kind: "not_sent", reason: "bounced" };
    await open();
    fireEvent.click(button("ext-send"));
    await waitFor(() => expect(server.sends).toHaveLength(1));
    await waitFor(() => expect(button("ext-send").disabled).toBe(false));
    server.mailResult = { kind: "unknown", reason: "no_response" };
    server.responder = async (request, serve) =>
      request.method === "GET" ? new Response("", { status: 500 }) : serve(request);
    fireEvent.click(button("ext-send"));
    expect((await unknown()).textContent).not.toContain("op-1");
    server.responder = null;
    await poll();
    await waitFor(() => expect(screen.getByText(ja("approval-operation-id", { id: "op-2" }))).toBeTruthy());
  });
});
