import { fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { APPROVAL_ITEM, DECISION_ITEM, MAIL, MEMBERS, MESSAGES } from "../../story-fixtures";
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
    decideKey: () => null,
    onPost: fn(async () => true),
    onApprove: fn(),
    onRevise: fn(async () => true),
    onShowLatest: fn(),
    onConfirmOutcome: fn(async () => "confirmed" as const),
  },
} satisfies StoryMeta<ChannelViewProps>;

export const Connected: Story<ChannelViewProps> = {};
export const Today: Story<ChannelViewProps> = { args: { view: "today" } };
export const Connecting: Story<ChannelViewProps> = {
  args: { connection: "connecting", channelName: null, viewers: [], messages: [], approvals: [], canPost: false },
};
export const Offline: Story<ChannelViewProps> = {
  args: { connection: "offline", offlineReason: "サーバーが起動していません。", canPost: false },
};
export const NoMessages: Story<ChannelViewProps> = { args: { messages: [], approvals: [] } };
