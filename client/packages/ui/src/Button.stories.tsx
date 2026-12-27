import { fn } from "storybook/test";
import { Button, type ButtonProps } from "./Button";
import { asReact, type Story, type StoryMeta } from "./story";

export default {
  component: asReact(Button),
  args: { children: "送る", onClick: fn() },
} satisfies StoryMeta<ButtonProps>;

export const Primary: Story<ButtonProps> = {};
export const Secondary: Story<ButtonProps> = { args: { variant: "secondary" } };
export const Danger: Story<ButtonProps> = { args: { variant: "danger", children: "削除する" } };
export const Disabled: Story<ButtonProps> = { args: { disabled: true } };
