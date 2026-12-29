import { fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { MEMBERS, MESSAGES, REPLIES } from "../../story-fixtures";
import { ThreadPane, type ThreadPaneProps } from "./ThreadPane";

const [root] = MESSAGES;
if (root === undefined) throw new Error("発言の見本が足りません");

export default {
  component: asReact(ThreadPane),
  args: {
    locale: "ja",
    onOpenLink: fn(),
    onCopy: fn(),
    root,
    replies: REPLIES,
    viewerId: "tanaka",
    canPost: true,
    isOpen: true,
    channelName: "営業",
    members: MEMBERS,
    decideKey: () => null,
    onPost: fn(async () => true),
    onClose: fn(),
  },
} satisfies StoryMeta<ThreadPaneProps>;

export const Replies: Story<ThreadPaneProps> = {};
export const NoReplies: Story<ThreadPaneProps> = { args: { replies: [] } };
export const CannotPost: Story<ThreadPaneProps> = { args: { canPost: false } };
