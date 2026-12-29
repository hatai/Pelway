import { afterEach, expect, test } from "bun:test";
import { cleanup, render, screen } from "@octanejs/testing-library";
import { message, type Locale } from "@pelway/i18n";
import { ChannelView, type ChannelViewProps } from "@pelway/ui";

afterEach(cleanup);

const hello = {
  id: "1",
  authorId: "m-tanaka",
  author: "田中",
  isAi: false,
  body: "おはよう",
  content: [{ kind: "text" as const, text: "おはよう" }],
  createdAt: 0,
  threadRootId: null,
};

function open(props: Partial<ChannelViewProps>, locale: Locale = "ja") {
  const base: ChannelViewProps = {
    locale,
    connection: "connected",
    channelName: "案件B",
    canPost: true,
    viewers: [],
    viewerId: "m-tanaka",
    messages: [],
    members: [],
    decideKey: () => null,
    onSelectViewer: () => {},
    onOpenLink: () => {},
    onCopy: () => {},
    onPost: async () => true,
    approvals: [],
    handovers: [],
    onChangeAssignee: () => undefined,
    decisions: [],
    onDecide: () => {},
    view: "channel",
    onSelectView: () => {},
    today: { status: "ready", decisions: [], mails: [], requests: [] },
    aiStatuses: [],
    isScriptMode: false,
    onApprove: () => {},
    onRevise: async () => true,
    onShowLatest: () => {},
    onConfirmOutcome: async () => "confirmed" as const,
  };
  render(ChannelView, { props: { ...base, ...props } });
}

const KEYS = {
  channels: { connected: "channels.empty", connecting: "channels.loading", offline: "channels.failed" },
  messages: { connected: "messages.empty", connecting: "messages.loading", offline: "messages.failed" },
} as const;
const lists = ["channels", "messages"] as const;
const connections = ["connected", "connecting", "offline"] as const;
const cases = lists.flatMap((list) =>
  connections.flatMap((connection) => (["ja", "en"] as const).map((locale) => [list, connection, locale] as const)),
);

test.each(cases)("%s が 0 件で %s のとき、その状態の文言だけを出す（%s）", (list, connection, locale) => {
  open({ connection, ...(list === "channels" ? { channelName: null } : {}) }, locale);
  const all = lists.flatMap((name) => connections.map((state) => KEYS[name][state]));
  const visible = all.filter((key) => screen.queryByText(message(locale, key)) !== null);
  expect(visible).toEqual([KEYS[list][connection]]);
});

test.each(lists)("失敗には八角形、つながらない注意には三角形を添え、空と読込中には付けない（%s）", (list) => {
  const props = list === "channels" ? { channelName: null } : {};
  open({ ...props, connection: "offline" });
  const failed = screen.getByRole("alert");
  expect(failed.textContent).toBe(message("ja", KEYS[list].offline));
  expect(failed.querySelector(".pw-shape-octagon")).toBeTruthy();
  const offline = screen.getByText(message("ja", "connection.offline")).closest(".pw-banner");
  expect(offline?.querySelector(".pw-shape-triangle")).toBeTruthy();
  for (const connection of ["connected", "connecting"] as const) {
    cleanup();
    open({ ...props, connection });
    expect(document.querySelector(".pw-shape")).toBeNull();
  }
});

test.each(connections)("取得済みのメッセージがあれば、%s でも状態の表示に置き換えない", (connection) => {
  open({ connection, messages: [hello] });
  expect(screen.getByText("おはよう")).toBeTruthy();
  for (const key of Object.values(KEYS.messages)) expect(screen.queryByText(message("ja", key))).toBeNull();
});
