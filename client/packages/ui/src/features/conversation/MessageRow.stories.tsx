/** @jsxImportSource react */
import { fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { MESSAGES } from "../../story-fixtures";
import { MessageRow, type MessageRowProps } from "./MessageRow";

const [human, ai] = MESSAGES;
if (human === undefined || ai === undefined) throw new Error("発言の見本が足りません");

const Hosted = asReact(MessageRow);

export default {
  component: Hosted,
  // MessageRow は発言一覧の 1 件なので、使う側と同じく ol の中に置く。
  render: (args) => (
    <ol className="pw-messages">
      <Hosted {...args} />
    </ol>
  ),
  args: { locale: "ja", onOpenLink: fn(), onCopy: fn(), message: human },
} satisfies StoryMeta<MessageRowProps>;

export const Human: Story<MessageRowProps> = {};
export const Ai: Story<MessageRowProps> = { args: { message: ai } };
/** AI の発言のリンクを押したときの確認。長い URL でも、題のホストとボタンが見える。 */
export const AiLinkConfirm: Story<MessageRowProps> = {
  args: {
    message: {
      ...ai,
      body: "[進行表](https://example.com/plan)",
      content: [
        {
          kind: "paragraph",
          children: [
            {
              kind: "link",
              href: `https://example.com/plan?q=${"a1b2".repeat(400)}`,
              host: "example.com",
              children: [{ kind: "text", text: "進行表" }],
            },
          ],
        },
      ],
    },
  },
  play: async ({ canvas, userEvent }) => {
    await userEvent.click(canvas.getByRole("link"));
  },
};
