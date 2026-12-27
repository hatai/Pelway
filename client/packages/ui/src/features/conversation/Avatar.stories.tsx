import { asReact, type ComponentProps, type Story, type StoryMeta } from "../../story";
import { Avatar } from "./identity";

type Props = ComponentProps<typeof Avatar>;

export default {
  component: asReact(Avatar),
  args: { name: "田中", isAi: false, locale: "ja" },
} satisfies StoryMeta<Props>;

export const Human: Story<Props> = {};
export const Ai: Story<Props> = { args: { name: "営業アシスタント", isAi: true } };
