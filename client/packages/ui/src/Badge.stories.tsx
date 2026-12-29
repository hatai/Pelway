import { Badge, type ToneProps } from "./feedback";
import { asReact, type Story, type StoryMeta } from "./story";

export default { component: asReact(Badge), args: { children: "下書き" } } satisfies StoryMeta<ToneProps>;

export const Neutral: Story<ToneProps> = {};
export const Info: Story<ToneProps> = { args: { tone: "info", children: "確認中" } };
export const Success: Story<ToneProps> = { args: { tone: "success", children: "送信済み" } };
export const Warning: Story<ToneProps> = { args: { tone: "warning", toneLabel: "注意", children: "期限が近い" } };
export const Danger: Story<ToneProps> = { args: { tone: "danger", toneLabel: "エラー", children: "失敗" } };
