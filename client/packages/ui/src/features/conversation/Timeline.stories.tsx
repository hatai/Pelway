import { fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { APPROVAL_ITEM, DECISION_ITEM, HANDOVER_ITEM, MESSAGES, REPLIES } from "../../story-fixtures";
import { Timeline, type TimelineProps } from "./Timeline";

export default {
  component: asReact(Timeline),
  args: {
    locale: "ja",
    onOpenLink: fn(),
    onCopy: fn(),
    label: "営業",
    messages: MESSAGES,
    viewerId: "tanaka",
    approvals: [],
    handovers: [],
    onChangeAssignee: fn(),
    decisions: [],
    onDecide: fn(),
    connection: "connected",
    openThreadId: null,
    failedThreadIds: [],
    onToggleThread: fn(),
    cardToShow: null,
    onCardShown: fn(),
    onApprove: fn(),
    onRevise: fn(async () => true),
    onShowLatest: fn(),
    onConfirmOutcome: fn(async () => "confirmed" as const),
  },
} satisfies StoryMeta<TimelineProps>;

export const Messages: Story<TimelineProps> = {};
export const WithApproval: Story<TimelineProps> = { args: { approvals: [APPROVAL_ITEM] } };
export const WithDecision: Story<TimelineProps> = { args: { decisions: [DECISION_ITEM] } };
export const WithHandover: Story<TimelineProps> = {
  args: {
    approvals: [{ ...APPROVAL_ITEM, status: "sent", sentRoute: "simulated", canAct: false }],
    handovers: [HANDOVER_ITEM],
  },
};
export const WithReplies: Story<TimelineProps> = {
  args: { messages: [...MESSAGES, ...REPLIES], failedThreadIds: ["message-1"] },
};
export const Empty: Story<TimelineProps> = { args: { messages: [] } };
