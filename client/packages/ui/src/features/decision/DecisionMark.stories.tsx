import { asReact, type Story, type StoryMeta } from "../../story";
import { DECIDED } from "../../story-fixtures";
import { DecisionMark, type DecisionMarkProps } from "./DecisionCard";

export default {
  component: asReact(DecisionMark),
  args: { locale: "ja", outcome: DECIDED },
} satisfies StoryMeta<DecisionMarkProps>;

export const Default: Story<DecisionMarkProps> = {};
export const English: Story<DecisionMarkProps> = { args: { locale: "en" } };
