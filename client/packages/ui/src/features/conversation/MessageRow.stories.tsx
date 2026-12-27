import { asReact, type Story, type StoryMeta } from "../../story";
import { MESSAGES } from "../../story-fixtures";
import { MessageRow, type MessageRowProps } from "./MessageRow";

const [human, ai] = MESSAGES;
if (human === undefined || ai === undefined) throw new Error("発言の見本が足りません");

export default {
  component: asReact(MessageRow),
  args: { locale: "ja", message: human },
} satisfies StoryMeta<MessageRowProps>;

export const Human: Story<MessageRowProps> = {};
export const Ai: Story<MessageRowProps> = { args: { message: ai } };
