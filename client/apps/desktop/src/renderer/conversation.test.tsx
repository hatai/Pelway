// 会話の画面（`@pelway/ui` の ChannelView）を、画面が実際に使うキーの判定（`decideComposerKey`）と合わせて試す。
import { afterEach, beforeEach, expect, mock, test } from "bun:test";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@octanejs/testing-library";
import { messageContent } from "@pelway/core";
import { message } from "@pelway/i18n";
import { ChannelView, type ChannelViewProps } from "@pelway/ui";
import { decideComposerKey } from "./composer-keys";

const post = message("ja", "channel.post");
const members = [
  { id: "m-tanaka", name: "田中", isAi: false },
  { id: "m-sato", name: "佐藤", isAi: false },
  { id: "m-hal", name: "ハル", isAi: true },
];
const said = (id: string, authorId: string, body = id): ChannelViewProps["messages"][number] => {
  const { name = authorId, isAi = false } = members.find((m) => m.id === authorId) ?? {};
  return {
    id,
    authorId,
    author: name,
    isAi,
    body,
    content: messageContent(body, new Set(members.map((member) => member.name))),
    createdAt: new Date(2026, 11, 26, 9, 5).getTime(),
    threadRootId: null,
  };
};

let onPost: ReturnType<typeof mock<(body: string) => Promise<boolean>>>;
let rerender: (messages: ChannelViewProps["messages"]) => void;

function open(messages: ChannelViewProps["messages"] = [], overrides: Partial<ChannelViewProps> = {}) {
  const props: ChannelViewProps = {
    locale: "ja",
    connection: "connected",
    aiStatuses: [],
    isScriptMode: false,
    channelName: "案件B",
    canPost: true,
    viewers: [{ id: "m-tanaka", name: "田中" }],
    viewerId: "m-tanaka",
    messages,
    members,
    decideKey: decideComposerKey,
    onSelectViewer: () => {},
    onOpenLink: () => {},
    onCopy: () => {},
    onPost,
    approvals: [],
    handovers: [],
    onChangeAssignee: () => undefined,
    decisions: [],
    onDecide: () => {},
    view: "channel",
    onSelectView: () => {},
    today: { status: "ready", decisions: [], mails: [], requests: [] },
    onApprove: () => {},
    onRevise: async () => true,
    onShowLatest: () => {},
    onConfirmOutcome: async () => "confirmed" as const,
    ...overrides,
  };
  const view = render(ChannelView, { props });
  rerender = (next) => view.rerender({ props: { ...props, messages: next } });
}

beforeEach(() => {
  onPost = mock(async (_body: string) => true);
});
afterEach(cleanup);

const input = () => screen.getByLabelText(message("ja", "channel.compose")) as HTMLTextAreaElement;
const write = (value: string) => {
  fireEvent.input(input(), { target: { value } });
  input().setSelectionRange(value.length, value.length);
  fireEvent.keyUp(input(), { key: value.at(-1) ?? "" });
};
/** キーを押す。画面が既定の動き（改行など）を止めたら true。 */
const press = (key: string, init: KeyboardEventInit = {}) => !fireEvent.keyDown(input(), { key, ...init });
const options = () => {
  const list = screen.queryByRole("listbox", { name: message("ja", "mention-candidates-label") });
  return list === null ? [] : within(list).getAllByRole("option");
};
const names = () => options().map((o) => o.querySelector("span:nth-child(2)")?.textContent);
const active = () => names()[options().findIndex((o) => o.getAttribute("aria-selected") === "true")];

test("Enter で送って入力欄を空にし、Shift+Enter は送らず改行に任せる", async () => {
  open();
  write("1 行目");
  expect(press("Enter", { shiftKey: true })).toBe(false);
  expect(onPost).not.toHaveBeenCalled();
  write("1 行目\n2 行目");
  expect(press("Enter")).toBe(true);
  expect(onPost.mock.calls).toEqual([["1 行目\n2 行目"]]);
  await waitFor(() => expect(input().value).toBe(""));
  expect(press("Enter")).toBe(true);
  write(" \n　");
  press("Enter");
  expect(onPost).toHaveBeenCalledTimes(1);
});

test("IME の変換中の Enter と Esc では送らず、変換が終わった後の Enter で送る", () => {
  open();
  fireEvent.compositionStart(input());
  write("こんにちは");
  // isComposing を持つ Enter（Chromium）と、持たない Enter のどちらも、compositionend までは変換のキー。
  for (const init of [{ isComposing: true }, {}]) {
    expect(press("Enter", init)).toBe(false);
    expect(press("Escape", init)).toBe(false);
  }
  fireEvent.compositionEnd(input());
  // WebKit は、変換を確定した Enter を compositionend の後に keyCode 229 で届ける。
  expect(press("Enter", { keyCode: 229 })).toBe(false);
  expect(press("Enter", { isComposing: true })).toBe(false);
  expect(onPost).not.toHaveBeenCalled();
  expect(press("Enter")).toBe(true);
  expect(onPost.mock.calls).toEqual([["こんにちは"]]);
});

test("送信中の Enter とボタンの連打では、もう一度送らない", async () => {
  let finish = (_saved: boolean) => {};
  onPost = mock(() => new Promise<boolean>((resolve) => (finish = resolve)));
  open();
  write("連打");
  const button = screen.getByRole("button", { name: post });
  press("Enter");
  press("Enter");
  fireEvent.click(button);
  expect(onPost).toHaveBeenCalledTimes(1);
  expect(input().readOnly).toBe(true);
  expect(screen.getByRole("button", { name: message("ja", "channel.posting") })).toBeTruthy();
  finish(false);
  await screen.findByText(message("ja", "channel.post-failed"));
  expect(input().value).toBe("連打");
  expect(input().readOnly).toBe(false);
});

test("@ で参加者の候補を出し、矢印で選んで Enter で入れる。候補が出ている間は Enter で送らず、Shift+Enter は改行に任せる", async () => {
  open();
  write("確認お願いします@");
  expect(names()).toEqual(["田中", "佐藤", "ハル"]);
  expect(options()[2]?.textContent).toContain("AI");
  expect(active()).toBe("田中");
  press("ArrowUp");
  expect(active()).toBe("ハル");
  press("ArrowDown");
  press("ArrowDown");
  expect(active()).toBe("佐藤");
  expect(press("Enter", { shiftKey: true })).toBe(false);
  expect(input().getAttribute("aria-activedescendant")).toBe(options()[1]?.id ?? "");
  expect(press("Enter")).toBe(true);
  await waitFor(() => expect(input().value).toBe("確認お願いします@佐藤 "));
  expect(input().selectionStart).toBe(input().value.length);
  expect(options()).toEqual([]);
  expect(onPost).not.toHaveBeenCalled();
  press("Enter");
  expect(onPost.mock.calls).toEqual([["確認お願いします@佐藤 "]]);
});

test("候補は入力で絞り込み、クリックでも入る。参加者に居ない名前では出ない", async () => {
  open();
  write("@山");
  expect(options()).toEqual([]);
  write("@ハ");
  expect(names()).toEqual(["ハル"]);
  fireEvent.click(options()[0] as HTMLElement);
  await waitFor(() => expect(input().value).toBe("@ハル "));
});

test("入れ終えた名前をもう一度確定すると、本文を変えずに名前の後ろへカーソルを動かし、候補を閉じる", async () => {
  open();
  write("@佐藤 お願い");
  input().setSelectionRange(3, 3);
  fireEvent.click(input());
  expect(names()).toEqual(["佐藤"]);
  press("Enter");
  expect(input().selectionStart).toBe(4);
  fireEvent.keyUp(input(), { key: "Enter" });
  await waitFor(() => expect(options()).toEqual([]));
  // 次に本文が変わったとき、前の確定のカーソル位置へ戻らない。
  fireEvent.input(input(), { target: { value: "@佐藤 お願いし" } });
  input().setSelectionRange(8, 8);
  await Bun.sleep(0);
  expect(input().selectionStart).toBe(8);
});

test("変換中に候補を押して compositionend が届かなくても、次の Enter で送る", async () => {
  open();
  write("@");
  fireEvent.compositionStart(input());
  fireEvent.click(options()[1] as HTMLElement);
  await waitFor(() => expect(input().value).toBe("@佐藤 "));
  press("Enter");
  expect(onPost.mock.calls).toEqual([["@佐藤 "]]);
});

test("Esc で候補を閉じて送った後も、次の発言の先頭の @ で候補を出す", async () => {
  open();
  write("@");
  press("Escape");
  write("@佐藤さん");
  press("Enter");
  await waitFor(() => expect(input().value).toBe(""));
  write("@");
  expect(names()).toHaveLength(3);
});

test("Esc は入力を残して候補だけを閉じ、同じ @ では出し直さない。次の @ ではまた出す", () => {
  open();
  write("@");
  expect(press("Escape")).toBe(true);
  expect(options()).toEqual([]);
  write("@佐");
  expect(input().value).toBe("@佐");
  expect(options()).toEqual([]);
  write("@佐 @");
  expect(names()).toHaveLength(3);
});

test("候補が出ていても、変換中の Enter と矢印は IME に任せ、確定した文字で絞り込む", () => {
  open();
  write("@");
  fireEvent.compositionStart(input());
  write("@さとう");
  expect(names()).toHaveLength(3);
  for (const key of ["Enter", "Escape", "ArrowDown"]) expect(press(key, { isComposing: true })).toBe(false);
  expect(active()).toBe("田中");
  write("@佐藤");
  fireEvent.compositionEnd(input());
  expect(names()).toEqual(["佐藤"]);
  expect(onPost).not.toHaveBeenCalled();
});

test("発言を渡された順に、名前・時刻・本文で出す。AI の発言には印を付け、本文の HTML は文字のまま出す", () => {
  open([said("a", "m-sato"), said("b", "m-hal", "<img src=x onerror=alert(1)>\n2 行目")]);
  const [first, second] = screen.getAllByRole("listitem");
  expect(first?.textContent).toBe("佐佐藤09:05コピーaスレッドに返信");
  expect(second?.querySelector("p")?.textContent).toBe("<img src=x onerror=alert(1)>\n2 行目");
  expect(second?.querySelector("img")).toBeNull();
  const badges = within(screen.getByRole("log")).getAllByRole("img", { name: message("ja", "ai-bot-label") });
  expect(badges).toHaveLength(1);
  expect(second?.contains(badges[0] as Node)).toBe(true);
});

test("新しい発言が来たら下端に追従する。上を読んでいる間は動かさず、自分が発言したら下端へ戻る", () => {
  const messages = [said("a", "m-sato")];
  open(messages);
  const log = screen.getByRole("log", { name: "案件B" });
  let height = 1000;
  Object.defineProperty(log, "scrollHeight", { get: () => height });
  Object.defineProperty(log, "clientHeight", { value: 300 });
  const add = (id: string, authorId: string) => {
    height += 100;
    messages.push(said(id, authorId));
    rerender([...messages]);
    return log.scrollTop;
  };
  const scrollTo = (top: number) => {
    log.scrollTop = top;
    fireEvent.scroll(log);
  };
  expect(add("b", "m-sato")).toBe(1100);
  scrollTo(200);
  expect(add("c", "m-sato")).toBe(200);
  expect(add("d", "m-tanaka")).toBe(1300);
  scrollTo(200);
  scrollTo(1000);
  expect(add("e", "m-sato")).toBe(1400);
  // 下端にいるとき、伸びた分だけブラウザが下へ動かしても、読み返しとはみなさない。
  scrollTo(1100);
  height += 100;
  scrollTo(1120);
  expect(add("f", "m-sato")).toBe(1600);
});

test("0 件の表示で始まった会話でも、後から出た発言やカードの伸びに下端を合わせる", () => {
  const observed: Element[] = [];
  let notify = () => {};
  const original = globalThis.ResizeObserver;
  globalThis.ResizeObserver = class {
    constructor(callback: ResizeObserverCallback) {
      notify = () => callback([], this);
    }
    observe(target: Element) {
      observed.push(target);
    }
    unobserve() {}
    disconnect() {}
  };
  try {
    open();
    rerender([said("a", "m-sato")]);
    expect(observed).toContain(screen.getByText("a").closest("ol") as Element);
    const log = screen.getByRole("log", { name: "案件B" });
    Object.defineProperty(log, "scrollHeight", { value: 900 });
    notify();
    expect(log.scrollTop).toBe(900);
  } finally {
    globalThis.ResizeObserver = original;
  }
});

const EXTEND = message("ja", "request-suggestion-extend", { mention: "@ハル" });
const suggestion = () => screen.getByRole("button", { name: EXTEND }) as HTMLButtonElement;

test("依頼文の候補を押すと、投稿せずに入力欄へ入り、続けて Enter で投稿できる", async () => {
  open();
  fireEvent.click(suggestion());
  expect(input().value).toBe(EXTEND);
  expect(document.activeElement).toBe(input());
  expect(input().selectionStart).toBe(EXTEND.length);
  expect(onPost).not.toHaveBeenCalled();
  // 候補を押した Enter を離さずにいても、投稿しない。
  press("Enter", { repeat: true });
  expect(onPost).not.toHaveBeenCalled();
  press("Enter");
  expect(onPost.mock.calls).toEqual([[EXTEND]]);
  await waitFor(() => expect(input().value).toBe(""));
  expect(suggestion().getAttribute("aria-disabled")).toBe("false");
});

test("書きかけの文がある間は、依頼文の候補を押しても文が替わらない", () => {
  open();
  write("書きかけ");
  expect(suggestion().getAttribute("aria-disabled")).toBe("true");
  fireEvent.click(suggestion());
  expect(input().value).toBe("書きかけ");
  expect(document.activeElement).toBe(input());
  write("");
  expect(suggestion().getAttribute("aria-disabled")).toBe("false");
});

test("依頼文の候補は、AI Bot が居ないチャンネルでは出さない", () => {
  open([], { members: members.filter(({ isAi }) => !isAi) });
  expect(input()).toBeTruthy();
  expect(screen.queryByRole("group", { name: message("ja", "request-suggestions-label") })).toBeNull();
});
