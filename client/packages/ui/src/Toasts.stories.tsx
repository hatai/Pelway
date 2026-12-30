import { fn } from "storybook/test";
import { Toasts, type ToastsProps } from "./Toasts";
import { asReact, type Story, type StoryMeta } from "./story";

// 時間が来ると onDismiss を呼ぶだけで、一覧は args のままなので、消えずに見続けられる。
// isPersistent の項目は時間では onDismiss を呼ばないので、期限付きとの違いは Actions の欄に出る。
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
export const Persistent: Story<ToastsProps> = {
  args: {
    toasts: [
      {
        id: 1,
        tone: "warning",
        text: "前回、Pelway が正しく終了しませんでした。続くときは、メニューの「診断情報」から記録を書き出せます。",
        isPersistent: true,
      },
    ],
  },
};
