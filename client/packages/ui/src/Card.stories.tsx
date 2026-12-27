import { Card, type CardProps } from "./Card";
import { asReact, type Story, type StoryMeta } from "./story";

export default {
  component: asReact(Card),
  args: { title: "週次レポート", children: "今週の売上をまとめました。" },
} satisfies StoryMeta<CardProps>;

export const Default: Story<CardProps> = {};
