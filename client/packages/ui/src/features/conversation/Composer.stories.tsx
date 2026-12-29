import { message } from "@pelway/i18n";
import { fn } from "storybook/test";
import { asReact, localeFromGlobals, type Story, type StoryMeta } from "../../story";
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
export const PostFails: Story<ComposerProps> = {
  args: { onPost: fn(async () => false) },
  // 投稿して、断られた後の表示が出るまで進める。
  play: async ({ canvas, userEvent, globals }) => {
    const locale = localeFromGlobals(globals);
    await userEvent.type(canvas.getByRole("textbox"), "見積もりを送りました");
    await userEvent.click(canvas.getByRole("button", { name: message(locale, "channel.post") }));
    await canvas.findByText(message(locale, "channel.post-failed"));
  },
};
export const Suggestions: Story<ComposerProps> = {
  args: {
    suggestions: ["@営業アシスタント 納期延長の案を2つ作って", "@営業アシスタント 納期の相談への返し方を2案出して"],
  },
};
export const SuggestionChosen: Story<ComposerProps> = {
  ...Suggestions,
  play: async ({ canvas, userEvent }) => {
    await userEvent.click(canvas.getByRole("button", { name: /納期延長/ }));
  },
};
