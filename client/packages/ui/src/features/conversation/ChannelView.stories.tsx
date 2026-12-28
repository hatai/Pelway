import { fn, userEvent, within } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { APPROVAL_ITEM, DECISION_ITEM, MAIL, MEMBERS, MESSAGES, REPLIES } from "../../story-fixtures";
import { ChannelView, type ChannelViewProps } from "./ChannelView";

export default {
  component: asReact(ChannelView),
  parameters: { layout: "fullscreen" },
  args: {
    locale: "ja",
    connection: "connected",
    channelName: "営業",
    canPost: true,
    viewers: MEMBERS.filter(({ isAi }) => !isAi),
    viewerId: "tanaka",
    onSelectViewer: fn(),
    members: MEMBERS,
    messages: MESSAGES,
    approvals: [APPROVAL_ITEM],
    handovers: [],
    onChangeAssignee: fn(),
    decisions: [],
    onDecide: fn(),
    view: "channel",
    onSelectView: fn(),
    today: { status: "ready", decisions: [DECISION_ITEM], mails: [MAIL], requests: [] },
    aiWaiting: 1,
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
// 会話をスクロールさせない理由は Offline と同じ。
export const ScriptMode: Story<ChannelViewProps> = { args: { isScriptMode: true, approvals: [] } };
export const Today: Story<ChannelViewProps> = { args: { view: "today" } };
export const Connecting: Story<ChannelViewProps> = {
  args: { connection: "connecting", channelName: null, viewers: [], messages: [], approvals: [], canPost: false },
};
export const Offline: Story<ChannelViewProps> = {
  // カードも出すと会話がスクロールし、書体の届く順で位置が 1px ずれて、画像の比較が時々落ちる。
  args: { connection: "offline", offlineReason: "サーバーが起動していません。", canPost: false, approvals: [] },
};
export const InfoOpen: Story<ChannelViewProps> = {
  play: async ({ canvasElement }) => {
    // 広い画面では情報パネルが並んで出ていて、ボタンが無い。
    const toggle = within(canvasElement).queryByRole("button", { name: "情報" });
    if (toggle !== null) await userEvent.click(toggle);
  },
};
export const ThreadOpen: Story<ChannelViewProps> = {
  args: { messages: [...MESSAGES, ...REPLIES] },
  play: async ({ canvasElement }) => {
    await userEvent.click(within(canvasElement).getByRole("button", { name: "返信 2 件" }));
  },
};
export const NoMessages: Story<ChannelViewProps> = { args: { messages: [], approvals: [] } };
