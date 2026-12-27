import { fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { DECIDED, DECISION_ITEM } from "../../story-fixtures";
import { DecisionCard, type DecisionCardItem, type DecisionCardProps } from "./DecisionCard";

export default {
  component: asReact(DecisionCard),
  args: { locale: "ja", item: DECISION_ITEM, onDecide: fn() },
} satisfies StoryMeta<DecisionCardProps>;

const withItem = (item: Partial<DecisionCardItem>): Story<DecisionCardProps> => ({
  args: { item: { ...DECISION_ITEM, ...item } },
});

export const Waiting = withItem({});
export const WaitingEnglish: Story<DecisionCardProps> = { args: { locale: "en" } };
export const Deciding = withItem({ deciding: true });
export const Decided = withItem({ outcome: DECIDED });
export const Failed = withItem({ failed: true });
export const Closed = withItem({ closed: true });
