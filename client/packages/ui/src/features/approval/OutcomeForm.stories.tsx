import { message, type MessageKey } from "@pelway/i18n";
import { expect, fn } from "storybook/test";
import { asReact, localeFromGlobals, type Story, type StoryMeta } from "../../story";
import { APPROVAL_ITEM } from "../../story-fixtures";
import { OutcomeForm, type OutcomeFormProps } from "./OutcomeForm";

const item = { ...APPROVAL_ITEM, status: "unknown" as const, operationId: "op-1", canAct: false };

export default {
  component: asReact(OutcomeForm),
  args: { locale: "ja", item, onConfirmOutcome: fn(async () => "confirmed" as const) },
} satisfies StoryMeta<OutcomeFormProps>;

// 根拠を書いて確定し、断られた後の表示が出るまで進める。
const confirmUntil =
  (shown: MessageKey): NonNullable<Story<OutcomeFormProps>["play"]> =>
  async ({ canvas, userEvent, globals }) => {
    const locale = localeFromGlobals(globals);
    await userEvent.type(canvas.getByRole("textbox"), "送信先に電話で確かめた");
    await userEvent.click(canvas.getByRole("button", { name: message(locale, "approval-confirm-sent") }));
    await canvas.findByText(message(locale, shown));
  };

export const Default: Story<OutcomeFormProps> = {};
export const NoOperationId: Story<OutcomeFormProps> = { args: { item: { ...item, operationId: null } } };
export const OtherDecider: Story<OutcomeFormProps> = { args: { item: { ...item, isDecider: false } } };
/** 返事を待つ間。押したボタンは無効になり、フォーカスは根拠の欄にある。 */
export const Saving: Story<OutcomeFormProps> = {
  args: { onConfirmOutcome: fn(() => new Promise<never>(() => {})) },
  play: async ({ canvas, userEvent, globals }) => {
    await userEvent.type(canvas.getByRole("textbox"), "送信先に電話で確かめた");
    await userEvent.click(
      canvas.getByRole("button", { name: message(localeFromGlobals(globals), "approval-confirm-sent") }),
    );
    await expect(canvas.getByRole("textbox")).toHaveFocus();
  },
};
export const ReplyFailed: Story<OutcomeFormProps> = {
  args: { onConfirmOutcome: fn(async () => "failed" as const) },
  play: confirmUntil("approval-confirm-failed"),
};
export const ReplyRefused: Story<OutcomeFormProps> = {
  args: { onConfirmOutcome: fn(async () => "refused" as const) },
  play: confirmUntil("approval-confirm-refused"),
};
export const ReplyTooLong: Story<OutcomeFormProps> = {
  args: { onConfirmOutcome: fn(async () => "basis_too_long" as const) },
  play: confirmUntil("approval-confirm-too-long"),
};
