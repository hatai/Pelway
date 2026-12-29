import { asReact, type Story, type StoryMeta } from "../../story";
import { ListStatus, type ListStatusProps } from "./ListStatus";

export default {
  component: asReact(ListStatus),
  args: { locale: "ja", list: "messages", connection: "connected" },
} satisfies StoryMeta<ListStatusProps>;

export const Empty: Story<ListStatusProps> = {};
export const Loading: Story<ListStatusProps> = { args: { connection: "connecting" } };
export const Failed: Story<ListStatusProps> = { args: { connection: "offline" } };
export const NoChannels: Story<ListStatusProps> = { args: { list: "channels" } };
