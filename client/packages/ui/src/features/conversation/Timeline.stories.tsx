import { fn } from "storybook/test";
import type { Story, StoryMeta } from "../../story";
import { APPROVAL_ITEM, MESSAGES } from "../../story-fixtures";
import { Timeline, type TimelineProps } from "./Timeline";

export default {
  component: Timeline,
  args: {
    locale: "ja",
    label: "営業",
    messages: MESSAGES,
    viewerId: "tanaka",
    approvals: [],
    connection: "connected",
    onApprove: fn(),
    onRevise: fn(async () => true),
    onShowLatest: fn(),
    onConfirmOutcome: fn(async () => "confirmed" as const),
  },
} satisfies StoryMeta<TimelineProps>;

export const Messages: Story<TimelineProps> = {};
export const WithApproval: Story<TimelineProps> = { args: { approvals: [APPROVAL_ITEM] } };
export const Empty: Story<TimelineProps> = { args: { messages: [] } };
