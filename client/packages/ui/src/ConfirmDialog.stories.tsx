import { fn } from "storybook/test";
import { ConfirmDialog, type ConfirmDialogProps } from "./ConfirmDialog";
import { asReact, type Story, type StoryMeta } from "./story";

export default {
  component: asReact(ConfirmDialog),
  args: {
    open: true,
    title: "下書きを送りますか",
    confirmLabel: "送る",
    cancelLabel: "やめる",
    onConfirm: fn(),
    onCancel: fn(),
  },
} satisfies StoryMeta<ConfirmDialogProps>;

export const Default: Story<ConfirmDialogProps> = {};
export const WithDescription: Story<ConfirmDialogProps> = { args: { description: "送ると取り消せません。" } };
export const Danger: Story<ConfirmDialogProps> = {
  args: { danger: true, title: "下書きを削除しますか", confirmLabel: "削除する" },
};
