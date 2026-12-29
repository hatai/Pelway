import { message } from "@pelway/i18n";
import { fn, userEvent, within } from "storybook/test";
import { asReact, localeFromGlobals, type Story, type StoryMeta } from "../../story";
import { APPROVAL_ITEM, DECISION_ITEM, MAIL, MEMBERS, MESSAGES, REPLIES } from "../../story-fixtures";
import { ChannelView, type ChannelViewProps } from "./ChannelView";

export default {
  component: asReact(ChannelView),
  parameters: { layout: "fullscreen" },
  args: {
    locale: "ja",
    onOpenLink: fn(),
    onCopy: fn(),
    connection: "connected",
    channelName: "営業",
    canPost: true,
    viewers: MEMBERS.filter(({ isAi }) => !isAi),
    viewerId: "tanaka",
    onSelectViewer: fn(),
    members: MEMBERS,
    messages: MESSAGES,
    // カードも出すと会話がスクロールし、書体の届く順で位置が 1px ずれて、画像の比較が時々落ちる。カードは Timeline のストーリーで見せる。
    approvals: [],
    handovers: [],
    onChangeAssignee: fn(),
    decisions: [],
    onDecide: fn(),
    view: "channel",
    onSelectView: fn(),
    today: { status: "ready", decisions: [DECISION_ITEM], mails: [MAIL], requests: [] },
    aiStatuses: [{ memberId: "agent", working: 0, waiting: 1 }],
    isScriptMode: false,
    decideKey: () => null,
    onPost: fn(async () => true),
    onApprove: fn(),
    onRevise: fn(async () => true),
    onShowLatest: fn(),
    onConfirmOutcome: fn(async () => "confirmed" as const),
  },
} satisfies StoryMeta<ChannelViewProps>;

export const Connected: Story<ChannelViewProps> = {};
export const ScriptMode: Story<ChannelViewProps> = { args: { isScriptMode: true } };
export const Today: Story<ChannelViewProps> = { args: { view: "today", approvals: [APPROVAL_ITEM] } };
export const Connecting: Story<ChannelViewProps> = {
  args: { connection: "connecting", channelName: null, viewers: [], messages: [], canPost: false },
};
export const Offline: Story<ChannelViewProps> = {
  args: { connection: "offline", offlineReason: "サーバーが起動していません。", canPost: false },
};
export const InfoOpen: Story<ChannelViewProps> = {
  play: async ({ canvasElement, globals }) => {
    // 広い画面では情報パネルが並んで出ていて、ボタンが無い。
    const toggle = within(canvasElement).queryByRole("button", {
      name: message(localeFromGlobals(globals), "info-title"),
    });
    if (toggle !== null) await userEvent.click(toggle);
  },
};
export const ThreadOpen: Story<ChannelViewProps> = {
  args: { messages: [...MESSAGES, ...REPLIES] },
  play: async ({ canvasElement, globals }) => {
    await userEvent.click(
      within(canvasElement).getByRole("button", {
        name: message(localeFromGlobals(globals), "thread-replies", { n: 2 }),
      }),
    );
  },
};
export const NoMessages: Story<ChannelViewProps> = { args: { messages: [] } };
