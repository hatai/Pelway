/** @jsxImportSource react */
import { useState } from "react";
import { expect, fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "./story";
import { TextInput, type TextInputProps } from "./TextInput";

const Hosted = asReact(TextInput);

/** 打った文字が残るように、値を持つ親の代わりをする。 */
function WithValue(props: TextInputProps) {
  const [value, setValue] = useState(props.value);
  const onValueChange = (next: string) => {
    setValue(next);
    props.onValueChange(next);
  };
  return <Hosted {...props} value={value} onValueChange={onValueChange} />;
}

export default {
  component: Hosted,
  args: { id: "subject", label: "件名", value: "納期のご相談", onValueChange: fn() },
  // key で、操作パネルで value を変えたときに、その値から始め直す。
  render: (args) => <WithValue key={args.value} {...args} />,
} satisfies StoryMeta<TextInputProps>;

export const SingleLine: Story<TextInputProps> = {};
export const Placeholder: Story<TextInputProps> = { args: { value: "", placeholder: "件名を入力" } };
export const Multiline: Story<TextInputProps> = {
  args: { label: "本文", multiline: true, value: "お世話になっております。\n納期を1週間延ばしたいです。" },
};
export const Invalid: Story<TextInputProps> = { args: { invalid: true } };
/** `disabled` と違い、書けない間もフォーカスを受ける。 */
export const ReadOnly: Story<TextInputProps> = {
  args: { readOnly: true },
  play: async ({ canvas, userEvent }) => {
    await userEvent.tab();
    await expect(canvas.getByRole("textbox")).toHaveFocus();
  },
};
export const Disabled: Story<TextInputProps> = { args: { disabled: true } };
