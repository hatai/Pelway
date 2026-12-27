import { fn } from "storybook/test";
import { List, type ListProps } from "./List";
import { asReact, type Story, type StoryMeta } from "./story";

export default {
  component: asReact(List),
  args: {
    label: "チャンネル",
    items: [
      { id: "sales", label: "営業" },
      { id: "support", label: "サポート" },
      { id: "archive", label: "保管庫", disabled: true },
    ],
    selectedId: "sales",
    onSelect: fn(),
  },
} satisfies StoryMeta<ListProps>;

export const Selected: Story<ListProps> = {};
export const NoSelection: Story<ListProps> = { args: { selectedId: "" } };
export const Empty: Story<ListProps> = { args: { items: [] } };
