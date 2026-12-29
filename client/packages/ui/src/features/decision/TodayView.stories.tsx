import { fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { DECIDED, DECISION_ITEM, MAIL } from "../../story-fixtures";
import { TodayView, type TodayViewProps } from "./TodayView";

export default {
  component: asReact(TodayView),
  args: {
    locale: "ja",
    status: "ready",
    decisions: [DECISION_ITEM],
    mails: [MAIL],
    requests: [
      { ...MAIL, id: "approval-2", decider: "佐藤" },
      { ...MAIL, id: "approval-3", status: "sent" },
      { ...MAIL, id: "approval-4", status: "sent", simulated: true },
    ],
    onDecide: fn(),
    canOpen: () => true,
    onOpen: fn(),
  },
} satisfies StoryMeta<TodayViewProps>;

export const Waiting: Story<TodayViewProps> = {};
export const NotInConversation: Story<TodayViewProps> = { args: { canOpen: () => false } };
/** 表示中でないチャンネルの、送信済みのメール。 */
export const SentUnchecked: Story<TodayViewProps> = {
  args: { decisions: [], mails: [], requests: [{ ...MAIL, status: "sent-unchecked" }], canOpen: () => false },
};
export const SentLoopback: Story<TodayViewProps> = {
  args: { decisions: [], mails: [], requests: [{ ...MAIL, status: "sent", loopback: true }] },
};
export const Decided: Story<TodayViewProps> = {
  args: { decisions: [{ ...DECISION_ITEM, outcome: DECIDED }], mails: [], requests: [] },
};
export const Quiet: Story<TodayViewProps> = { args: { decisions: [], mails: [], requests: [] } };
export const Loading: Story<TodayViewProps> = { args: { status: "loading" } };
export const Failed: Story<TodayViewProps> = { args: { status: "failed" } };
