import { fn } from "storybook/test";
import { Toast, type ToastProps } from "./feedback";
import { asReact, type Story, type StoryMeta } from "./story";

export default {
  component: asReact(Toast),
  args: { children: "下書きを保存しました。", dismissLabel: "閉じる", onDismiss: fn() },
} satisfies StoryMeta<ToastProps>;

export const Neutral: Story<ToastProps> = {};
export const Info: Story<ToastProps> = { args: { tone: "info" } };
export const Success: Story<ToastProps> = { args: { tone: "success" } };
export const Warning: Story<ToastProps> = {
  args: { tone: "warning", toneLabel: "注意", children: "一部を保存できませんでした。" },
};
export const Danger: Story<ToastProps> = {
  args: { tone: "danger", toneLabel: "エラー", children: "保存できませんでした。" },
};
