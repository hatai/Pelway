import { fn } from "storybook/test";
import { Toasts, type ToastsProps } from "./Toasts";
import { asReact, type Story, type StoryMeta } from "./story";

// 時間が来ると onDismiss を呼ぶだけで、一覧は args のままなので、消えずに見続けられる。
export default {
  component: asReact(Toasts),
  args: {
    lang: "ja",
    dismissLabel: "閉じる",
    onDismiss: fn(),
    toasts: [{ id: 1, tone: "success", text: "つながりました" }],
  },
} satisfies StoryMeta<ToastsProps>;

export const Single: Story<ToastsProps> = {};
export const Stacked: Story<ToastsProps> = {
  args: {
    toasts: [
      { id: 1, tone: "success", text: "つながりました" },
      { id: 2, tone: "warning", toneLabel: "注意", text: "サーバーにつながっていません" },
    ],
  },
};
