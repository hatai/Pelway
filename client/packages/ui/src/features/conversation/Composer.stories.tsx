import { fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { MEMBERS } from "../../story-fixtures";
import { Composer, type ComposerProps } from "./Composer";

// キーの割り当ては @pelway/core が決める。packages/ui からは読めないので、ここではキーに何も割り当てない。
export default {
  component: asReact(Composer),
  args: {
    locale: "ja",
    channelName: "営業",
    members: MEMBERS,
    decideKey: () => null,
    onPost: fn(async () => true),
  },
} satisfies StoryMeta<ComposerProps>;

export const Default: Story<ComposerProps> = {};
export const PostFails: Story<ComposerProps> = { args: { onPost: fn(async () => false) } };
