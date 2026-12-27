import { Banner, type ToneProps } from "./feedback";
import { asReact, type Story, type StoryMeta } from "./story";

export default {
  component: asReact(Banner),
  args: { children: "サーバーにつないでいます。" },
} satisfies StoryMeta<ToneProps>;

export const Info: Story<ToneProps> = {};
export const Neutral: Story<ToneProps> = { args: { tone: "neutral" } };
export const Success: Story<ToneProps> = { args: { tone: "success", children: "つながりました。" } };
export const Warning: Story<ToneProps> = {
  args: { tone: "warning", toneLabel: "注意", children: "サーバーにつながっていません。" },
};
export const Danger: Story<ToneProps> = {
  args: { tone: "danger", toneLabel: "エラー", children: "発言を読み込めませんでした。" },
};
