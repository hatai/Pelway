import { Card, type CardProps } from "./Card";
import type { Story, StoryMeta } from "./story";

export default {
  component: Card,
  args: { title: "週次レポート", children: "今週の売上をまとめました。" },
} satisfies StoryMeta<CardProps>;

export const Default: Story<CardProps> = {};
