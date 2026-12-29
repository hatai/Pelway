import { expect, test } from "bun:test";
import { messageContent, messageContents, type MessageBlock, type MessageInline } from "./message-content";

const names = new Set(["ハル", "m-hal", "alice", "alice_bot"]);
const convert = (body: string) => messageContent(body, names);
const text = (value: string): MessageInline => ({ kind: "text", text: value });
const link = (label: string, href: string, host: string | null): MessageInline => ({
  kind: "link",
  href,
  host,
  children: [text(label)],
});
const inlines = (body: string): readonly MessageInline[] => {
  const [block, ...rest] = convert(body);
  if (block?.kind !== "paragraph" || rest.length > 0) throw new Error(`段落 1 つになりません: ${body}`);
  return block.children;
};
const plain = (body: string): MessageBlock[] => [{ kind: "text", text: body }];
const mentions = (value: unknown): string[] => {
  if (Array.isArray(value)) return value.flatMap(mentions);
  if (typeof value !== "object" || value === null) return [];
  if ("kind" in value && value.kind === "mention" && "text" in value) return [String(value.text)];
  return Object.values(value).flatMap(mentions);
};

test("段落、太字、斜体、取り消し線、コード、見出し、引用、リストを読む", () => {
  expect(convert("1 行目\n2 行目\n\n`a*b*`")).toEqual([
    { kind: "paragraph", children: [text("1 行目\n2 行目")] },
    { kind: "paragraph", children: [{ kind: "code", text: "a*b*" }] },
  ]);
  expect(inlines("これは**「強調」**です。*斜*、~~消~~、~残~")).toEqual([
    text("これは"),
    { kind: "strong", children: [text("「強調」")] },
    text("です。"),
    { kind: "emphasis", children: [text("斜")] },
    text("、"),
    { kind: "strikethrough", children: [text("消")] },
    text("、~残~"),
  ]);
  expect(convert("## 見出し\n> 引用\n\n3. 三\n   - 中\n\n```ts\nconst a = 1;\n```")).toEqual([
    { kind: "heading", children: [text("見出し")] },
    { kind: "quote", children: [{ kind: "paragraph", children: [text("引用")] }] },
    {
      kind: "list",
      start: 3,
      items: [
        [
          { kind: "paragraph", children: [text("三")] },
          { kind: "list", start: null, items: [[{ kind: "paragraph", children: [text("中")] }]] },
        ],
      ],
    },
    { kind: "code", text: "const a = 1;" },
  ]);
});

test.each([
  "<img src=x onerror=alert(1)>",
  "<script>alert(1)</script>",
  "&nbsp;&#x202e;&lt;",
  "[資料][a]",
  "見出し\n---\n次",
  "***",
  "[x](javascript:alert(1))",
  "[x](data:text/html,a)",
  "[x](http://example.com)",
  "[x](/path)",
  "<mailto:a@example.com>",
  "www.example.com a@example.com",
  "[x](https://user:pass@example.com)",
  "https://user:pass@example.com",
  "[x](https://good.example@evil.example/)",
  "[x](https://:pass@example.com/)",
  "| a | b |\n|---|---|\n| c | d |",
  "本文[^1]",
  "[見え\u200Bない](https://example.com)",
  "[x](https://example.com/\u202Ea)",
])("%j は要素にせず、書いた文字のまま出す", (body) => {
  expect(inlines(body).every(({ kind }) => kind === "text")).toBe(true);
  expect(
    inlines(body)
      .map((inline) => ("text" in inline ? inline.text : ""))
      .join(""),
  ).toBe(body);
});

test("字下げはコードにせず、タスクリストの記号は文字で残す", () => {
  expect(inlines("    字下げ")).toEqual([text("字下げ")]);
  expect(convert("- [ ] 確認")).toEqual([
    { kind: "list", start: null, items: [[{ kind: "paragraph", children: [text("[ ] 確認")] }]] },
  ]);
});

test("画像は読み込まず、「!」とリンクにする。参照の定義は行を消さない", () => {
  expect(inlines("![図](https://example.com/a.png)")).toEqual([
    text("!"),
    link("図", "https://example.com/a.png", "example.com"),
  ]);
  expect(inlines("[a]: https://example.com/")).toEqual([
    text("[a]: "),
    link("https://example.com/", "https://example.com/", null),
  ]);
});

test("文字が URL そのものでないリンクには、実際のホストを添える", () => {
  expect(inlines("[資料](https://例え.jp:8443/a)")).toEqual([
    link("資料", "https://xn--r8jz45g.jp:8443/a", "xn--r8jz45g.jp:8443"),
  ]);
  expect(inlines("[https://good.example](https://evil.example/)")).toEqual([
    link("https://good.example", "https://evil.example/", "evil.example"),
  ]);
  expect(inlines("<https://example.com/a>")).toEqual([link("https://example.com/a", "https://example.com/a", null)]);
});

test.each([
  ["https://example.com/aを見て", "https://example.com/a", "を見て"],
  ["https://example.com/a。次", "https://example.com/a", "。次"],
  ["https://example.com/a. 次", "https://example.com/a", ". 次"],
  ["https://example.com/a_(b)) 次", "https://example.com/a_(b)", ") 次"],
  ["https://example.com/a**太字**", "https://example.com/a", "太字"],
])("べた書きの %j は、URL の終わりで区切る", (body, url, rest) => {
  const [first, second] = inlines(body);
  expect(first).toEqual(link(url, url, null));
  expect(second).toEqual(rest === "太字" ? { kind: "strong", children: [text(rest)] } : text(rest));
});

test("URL の途中が書式に読まれたら、切れた URL をリンクにしない", () => {
  for (const start of ["https://example.com/", "https://example.com/?", "https://example.com/a."]) {
    expect(inlines(`${start}_a_`)).toEqual([text(start), { kind: "emphasis", children: [text("a")] }]);
  }
});

test("参加者の ID か表示名と一致するメンションにだけ印を付ける", () => {
  expect(inlines("依頼です@ハル お願い ＠m-hal @だれか")).toEqual([
    text("依頼です"),
    { kind: "mention", text: "@ハル" },
    text(" お願い "),
    { kind: "mention", text: "＠m-hal" },
    text(" @だれか"),
  ]);
  expect(mentions(convert("- **@ハル**\n\n> 引用\n> \\*です\\* @ハル"))).toEqual(["@ハル", "@ハル"]);
  expect(mentions(convert("taro@ハル `@ハル` [@ハル](https://example.com) https://example.com/@ハル"))).toEqual([]);
  expect(mentions(convert("@だれかhttp://example.com/@alice"))).toEqual([]);
  expect(mentions(convert("```\n@ハル\n```"))).toEqual([]);
  for (const body of [
    "youtube.com/@ハル",
    "Https://example.com/@ハル",
    "日本語.jp/@ハル",
    "資料.pdf/@ハル",
    "Https://example.com/資料/@ハル",
    "https://example.com/資料/@ハル",
    "https://example.com/𠮷野/@ハル",
    "a.example:80/@ハル",
  ]) {
    expect(mentions(convert(body))).toEqual([]);
  }
  for (const body of [
    "**https://example.com/a**@ハル",
    "@だれか/@ハル",
    "v1.2/@ハル",
    "example.com/資料を確認。田中/@ハル",
    "example.com/資料/@ハル",
    "example.com/資料（1）/@ハル",
    "https://example.com/資料（1）/@ハル",
    "https://ja.wikipedia.org/wiki/東京・大阪/@ハル",
    "example.com/a（田中/@ハル）",
    "Next.js/Reactの件で田中/@ハル",
    "[資料](https://example.com/a)@だれか/@ハル",
    "https://example.com/aを確認して！@だれか/@ハル",
  ]) {
    expect(mentions(convert(body))).toEqual(["@ハル"]);
  }
  // サーバーは `\` の手前までを名前として読む。見える文字は `@alice_bot` でも、alice_bot には印を付けない。
  expect(mentions(convert("@alice\\_bot"))).toEqual(["@alice"]);
  expect(mentions(convert("\\@ハル @ハル"))).toEqual(["@ハル", "@ハル"]);
});

test.each([
  ["長すぎる本文", `**a**${"あ".repeat(20_000)}`],
  ["強調の記号が多すぎる本文", "*a* ".repeat(501)],
  ["行頭の記号が多すぎる本文", "- ".repeat(9) + "a"],
  ["空白で始まり、種類の混ざった行頭の記号", `**a**\n \u00A0\t> - 1. ${"> * 2) ".repeat(2)}a`],
])("%sは、変換せずに全体を文字で出す", (_, body) => {
  expect(convert(body)).toEqual(plain(body));
});

test("変換した木が深すぎる本文は、全体を文字で出す", () => {
  const body = Array.from({ length: 40 }, (_, depth) => `${"  ".repeat(depth)}- a`).join("\n");
  expect(convert(body)).toEqual(plain(body));
});

test("上限の手前と、記号だけの線は、ふつうに変換する", () => {
  expect(convert(`${"> ".repeat(8)}a`)[0]?.kind).toBe("quote");
  expect(inlines("-".repeat(40))).toEqual([text("-".repeat(40))]);
});

test("コードの囲みと同じ行に書いた文は、中身と分けて残す", () => {
  const code = (value: string, info?: string) => [
    { kind: "code", text: value, ...(info === undefined ? {} : { info }) },
  ];
  expect(convert("```ts\na\n```")).toEqual(code("a") as MessageBlock[]);
  expect(convert("```c++\na\n```")).toEqual(code("a") as MessageBlock[]);
  expect(convert("```送金先は A です\na\n```")).toEqual(code("a", "送金先は A です") as MessageBlock[]);
  expect(convert("~~~ ts title=x\na\n~~~")).toEqual(code("a", "ts title=x") as MessageBlock[]);
  expect(convert("```至急\n```")).toEqual(code("至急") as MessageBlock[]);
});

test("引用やリストの中でも、文字の残らない見出しとコードは書いたまま出す", () => {
  expect(convert("> 前\n>\n> #")).toEqual([
    {
      kind: "quote",
      children: [
        { kind: "paragraph", children: [text("前")] },
        { kind: "text", text: "#" },
      ],
    },
  ]);
});

test("URL をそのまま書いたリンクでも、見えるホストが実際と違えば、実際のホストを添える", () => {
  const hosts = (body: string) => inlines(body).flatMap((inline) => (inline.kind === "link" ? [inline.host] : []));
  expect(hosts("<https://\u0430pple.com/a>")).toEqual(["xn--pple-43d.com"]);
  expect(hosts("https://apple.com/a")).toEqual([null]);
  expect(hosts("<https://Apple.com>")).toEqual([null]);
  expect(hosts("https://apple.com?x=1")).toEqual([null]);
});

test.each(["#", ">", "* * *", "```\n```"])("文字の残らない %j は、書いた文字のまま出す", (body) => {
  expect(convert(`前\n\n${body}`).at(-1)).toEqual({ kind: "text", text: body });
});

test("同じ本文は変換し直さない", () => {
  const contentOf = messageContents(names);
  expect(contentOf("**a**")).toBe(contentOf("**a**"));
});
