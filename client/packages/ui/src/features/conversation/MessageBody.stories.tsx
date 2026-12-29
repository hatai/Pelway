import { fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { MessageBody, type MessageBlock, type MessageBodyProps, type MessageInline } from "./MessageBody";

const text = (value: string): MessageInline => ({ kind: "text", text: value });
const paragraph = (...children: MessageInline[]): MessageBlock => ({ kind: "paragraph", children });

export default {
  component: asReact(MessageBody),
  args: {
    locale: "ja",
    onOpenLink: fn(),
    onCopy: fn(),
    content: [{ kind: "text", text: "納期を1週間延ばせますか。\n**書いたまま**の文字で出す本文です。" }],
  },
} satisfies StoryMeta<MessageBodyProps>;

export const Plain: Story<MessageBodyProps> = {};

export const Inline: Story<MessageBodyProps> = {
  args: {
    content: [
      paragraph(
        { kind: "mention", text: "@営業アシスタント" },
        text(" 期限は"),
        { kind: "strong", children: [text("1月9日（金）")] },
        text("です。"),
        { kind: "strikethrough", children: [text("1月5日")] },
        text("から"),
        { kind: "emphasis", children: [text("変更")] },
        text("しました。\n件名は "),
        { kind: "code", text: "納期のご相談" },
        text(" にしてください。"),
      ),
    ],
  },
};

export const Links: Story<MessageBodyProps> = {
  args: {
    content: [
      paragraph(
        { kind: "link", href: "https://example.com/plan", host: "example.com", children: [text("進行表")] },
        text("と "),
        {
          kind: "link",
          href: "https://example.com/faq",
          host: null,
          children: [text("https://example.com/faq")],
        },
        text(" を見てください。"),
      ),
    ],
  },
};

export const Blocks: Story<MessageBodyProps> = {
  args: {
    content: [
      { kind: "heading", children: [text("案の比較")] },
      {
        kind: "list",
        start: null,
        items: [
          [
            paragraph(text("A案：全機能をまとめて納品する")),
            {
              kind: "list",
              start: 2,
              items: [[paragraph(text("納期は1週間延びる"))], [paragraph(text("費用は同じ"))]],
            },
          ],
          [paragraph(text("B案：主要機能を先に納品する"))],
        ],
      },
      { kind: "quote", children: [paragraph(text("先方の返事：\n来週までに決めてほしい"))] },
      { kind: "code", text: "件名: 納期のご相談\n  宛先: suzuki@example.com" },
    ],
  },
};

/** 囲みの記号と同じ行に書いた文も、囲みの中に見せる。 */
export const CodeWithInfo: Story<MessageBodyProps> = {
  args: { content: [{ kind: "code", info: "js:app.js", text: 'const title = "納期のご相談";' }] },
};

/** 欄の幅より長い行のコードも、折り返して横にあふれない。 */
export const LongCode: Story<MessageBodyProps> = {
  args: { content: [{ kind: "code", text: `curl https://example.com/${"a1b2/".repeat(60)} -o plan.pdf` }] },
};
