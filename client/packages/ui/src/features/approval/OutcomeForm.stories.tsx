import { fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { APPROVAL_ITEM } from "../../story-fixtures";
import { OutcomeForm, type OutcomeFormProps } from "./OutcomeForm";

const item = { ...APPROVAL_ITEM, status: "unknown" as const, operationId: "op-1", canAct: false };

// 入力欄に根拠を書いて確定すると、onConfirmOutcome の返事ごとの表示を見られる。
export default {
  component: asReact(OutcomeForm),
  args: { locale: "ja", item, onConfirmOutcome: fn(async () => "confirmed" as const) },
} satisfies StoryMeta<OutcomeFormProps>;

export const Default: Story<OutcomeFormProps> = {};
export const NoOperationId: Story<OutcomeFormProps> = { args: { item: { ...item, operationId: null } } };
export const OtherDecider: Story<OutcomeFormProps> = { args: { item: { ...item, isDecider: false } } };
export const ReplyFailed: Story<OutcomeFormProps> = { args: { onConfirmOutcome: fn(async () => "failed" as const) } };
export const ReplyRefused: Story<OutcomeFormProps> = { args: { onConfirmOutcome: fn(async () => "refused" as const) } };
export const ReplyTooLong: Story<OutcomeFormProps> = {
  args: { onConfirmOutcome: fn(async () => "basis_too_long" as const) },
};
