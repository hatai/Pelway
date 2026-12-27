import { fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { APPROVAL_ITEM, DECISION_ITEM, MESSAGES } from "../../story-fixtures";
import { Timeline, type TimelineProps } from "./Timeline";

export default {
  component: asReact(Timeline),
  args: {
    locale: "ja",
    label: "営業",
    messages: MESSAGES,
    viewerId: "tanaka",
    approvals: [],
    decisions: [],
    onDecide: fn(),
    connection: "connected",
    onApprove: fn(),
    onRevise: fn(async () => true),
    onShowLatest: fn(),
    onConfirmOutcome: fn(async () => "confirmed" as const),
  },
} satisfies StoryMeta<TimelineProps>;

export const Messages: Story<TimelineProps> = {};
export const WithApproval: Story<TimelineProps> = { args: { approvals: [APPROVAL_ITEM] } };
export const WithDecision: Story<TimelineProps> = { args: { decisions: [DECISION_ITEM] } };
export const Empty: Story<TimelineProps> = { args: { messages: [] } };
