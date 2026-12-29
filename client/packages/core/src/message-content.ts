// 発言の本文（Markdown）を、画面が描いてよい要素だけの型に変える。対応する書式と上限、その理由は ADR 0020 にある。
import type { Code, Nodes, Text } from "mdast";
import { fromMarkdown } from "mdast-util-from-markdown";
import { gfmStrikethroughFromMarkdown } from "mdast-util-gfm-strikethrough";
import { cjkFriendlyExtension } from "micromark-extension-cjk-friendly";
import { gfmStrikethroughCjkFriendly } from "micromark-extension-cjk-friendly-gfm-strikethrough";

export type MessageInline =
  | { readonly kind: "text" | "code" | "mention"; readonly text: string }
  | { readonly kind: "strong" | "emphasis" | "strikethrough"; readonly children: readonly MessageInline[] }
  | {
      readonly kind: "link";
      readonly href: string;
      /** 文字の直後に添えるリンク先のホスト。文字が URL そのもので、見えるホストも同じなら null。 */
      readonly host: string | null;
      readonly children: readonly MessageInline[];
    };

export type MessageBlock =
  | { readonly kind: "paragraph" | "heading"; readonly children: readonly MessageInline[] }
  /** 書いたままの文字で出す範囲。 */
  | { readonly kind: "text"; readonly text: string }
  /** `info` は、囲みの記号と同じ行に書いた、言語名に見えない文。中身ではないので「コピー」に入れない。 */
  | { readonly kind: "code"; readonly text: string; readonly info?: string }
  | { readonly kind: "quote"; readonly children: readonly MessageBlock[] }
  | {
      readonly kind: "list";
      /** 番号付きリストの最初の番号。番号の無いリストは null。 */
      readonly start: number | null;
      readonly items: readonly (readonly MessageBlock[])[];
    };

const MAX_LENGTH = 20_000;
const MAX_EMPHASIS_MARKS = 1_000;
const MAX_DEPTH = 32;
// 行頭に 9 個以上続く引用とリストの記号。リストの記号は、後ろに空白か行末が要る（`---------` は数えない）。
const DEEP_NESTING =
  /^[^\S\r\n\u2028\u2029\u3000]*(?:(?:>|(?:[-*+]|\d{1,9}[.)])(?=[^\S\u3000]|$))[^\S\r\n\u2028\u2029\u3000]*){9}/mu;

const DISABLED = [
  "htmlFlow",
  "htmlText",
  "labelStartImage",
  "definition",
  "characterReference",
  "setextUnderline",
  "thematicBreak",
  "codeIndented",
];

// 技術 06 の「表示名の文字規則」（#ch06-display-name）が禁じる文字。
const HIDDEN_CHARACTER = /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\p{Variation_Selector}\u{E0000}-\u{E007F}]/u;

const URL_CHARACTER = /[\w\-.~:/?#[\]@!$&'()*+,;=%]/;

// 宛先の切り出しは、サーバーの規則（`crates/pelway-contract/src/store.rs` の `mention_tokens`）に合わせる。
const MENTION = /(?<![A-Za-z0-9._%+-])[@＠]([\p{Alphabetic}\p{N}_-]+)/uy;
const HOST_END = /[\p{Alphabetic}\p{N}]\.[A-Za-z]{2,}(?::\d*)?$/u;
const MAX_HOST_END = 80;
const AFTER_HOST = /[\w\-.~:/?#@＠!$&'*+,;=%]/;
const AFTER_URL = /[\w\-.~:/?#@＠!$&'*+,;=%\p{Alphabetic}\p{N}]/u;

/** 本文を表示用の型に変える。`names` は、チャンネルの参加者の ID と表示名。 */
export function messageContent(body: string, names: ReadonlySet<string>): readonly MessageBlock[] {
  const plain: readonly MessageBlock[] = [{ kind: "text", text: body }];
  if (body.length > MAX_LENGTH || DEEP_NESTING.test(body)) return plain;
  if ((body.match(/[*_~]/g)?.length ?? 0) > MAX_EMPHASIS_MARKS) return plain;
  try {
    const tree = fromMarkdown(body, {
      extensions: [
        cjkFriendlyExtension(),
        gfmStrikethroughCjkFriendly({ singleTilde: false }),
        { disable: { null: DISABLED } },
      ],
      mdastExtensions: [gfmStrikethroughFromMarkdown()],
    });
    return new Converter(body, mentionRanges(body, names)).document(tree.children);
  } catch {
    return plain;
  }
}

/** `messageContent` の結果を本文ごとに覚える。描き直すたびに変換しないようにする。 */
export function messageContents(names: ReadonlySet<string>): (body: string) => readonly MessageBlock[] {
  const known = new Map<string, readonly MessageBlock[]>();
  return (body) => {
    const content = known.get(body) ?? messageContent(body, names);
    known.set(body, content);
    return content;
  };
}

/** 半開区間 `[start, end)`。 */
type Range = readonly [start: number, end: number];

class Converter {
  constructor(
    readonly body: string,
    readonly mentions: readonly Range[],
  ) {}

  document(nodes: readonly Nodes[]): MessageBlock[] {
    return nodes.map((node) => this.#orSource(node, this.#block(node, 1)));
  }

  /** `#` や `* * *` のように、文字の残らない要素は、書いたままの文字で出す。 */
  #orSource(node: Nodes, block: MessageBlock): MessageBlock {
    return blockText(block).trim() === "" ? { kind: "text", text: this.#source(node) } : block;
  }

  /** コードの囲み。囲みの記号と同じ行に、言語名に見えない文を書いていたら、消さずに出す。 */
  #code(node: Code): MessageBlock {
    const isLanguage = /^[\w#+.-]*$/.test(node.lang ?? "") && node.meta == null;
    if (isLanguage) return { kind: "code", text: node.value };
    const [opening = ""] = this.#source(node).split(/[\r\n]/, 1);
    const info = opening.replace(/^(?:`+|~+)\s*/, "");
    return node.value === "" ? { kind: "code", text: info } : { kind: "code", text: node.value, info };
  }

  blocks(nodes: readonly Nodes[], depth: number): MessageBlock[] {
    return nodes.map((node) => this.#block(node, depth));
  }

  #block(node: Nodes, depth: number): MessageBlock {
    if (depth > MAX_DEPTH) throw new RangeError("入れ子が深すぎます");
    switch (node.type) {
      case "paragraph":
      case "heading":
        return this.#orSource(node, { kind: node.type, children: this.#inlines(node.children, depth + 1, false) });
      case "code":
        return this.#orSource(node, this.#code(node));
      case "blockquote":
        return { kind: "quote", children: this.blocks(node.children, depth + 1) };
      case "list":
        return {
          kind: "list",
          start: node.ordered === true ? (node.start ?? 1) : null,
          items: node.children.map((item) => this.blocks(item.children, depth + 2)),
        };
      default:
        return { kind: "text", text: this.#source(node) };
    }
  }

  #inlines(nodes: readonly Nodes[], depth: number, isInLink: boolean): MessageInline[] {
    return nodes.flatMap((node, index) => {
      if (node.type === "text") {
        return isInLink ? [{ kind: "text" as const, text: node.value }] : this.#text(node, nodes[index + 1]);
      }
      return [this.#inline(node, depth, isInLink)];
    });
  }

  #inline(node: Nodes, depth: number, isInLink: boolean): MessageInline {
    if (depth > MAX_DEPTH) throw new RangeError("入れ子が深すぎます");
    switch (node.type) {
      case "strong":
      case "emphasis":
        return { kind: node.type, children: this.#inlines(node.children, depth + 1, isInLink) };
      case "delete":
        return { kind: "strikethrough", children: this.#inlines(node.children, depth + 1, isInLink) };
      case "inlineCode":
        return { kind: "code", text: node.value };
      case "break":
        return { kind: "text", text: "\n" };
      case "link": {
        const children = this.#inlines(node.children, depth + 1, true);
        return link(node.url, children) ?? { kind: "text", text: this.#source(node) };
      }
      default:
        return { kind: "text", text: this.#source(node) };
    }
  }

  /** テキストを、べた書きの URL とメンションで区切る。 */
  #text(node: Text, next: Nodes | undefined): MessageInline[] {
    const { value } = node;
    const marks: { range: Range; inline: MessageInline }[] = [];
    for (const { range, end } of urlRanges(value)) {
      // `https://example.com/_a_` のように URL の途中が書式に読まれたら、切れた URL をリンクにしない。
      if (end === value.length && next !== undefined && URL_CHARACTER.test(visibleText(next)[0] ?? "")) continue;
      const url = value.slice(...range);
      const inline = link(url, [{ kind: "text", text: url }]);
      if (inline !== null) marks.push({ range, inline });
    }
    const links = marks.map((mark) => mark.range);
    for (const range of this.#visibleMentions(node)) {
      if (links.some((url) => range[0] < url[1] && url[0] < range[1])) continue;
      marks.push({ range, inline: { kind: "mention", text: value.slice(...range) } });
    }
    const inlines: MessageInline[] = [];
    let at = 0;
    for (const { range, inline } of marks.sort((left, right) => left.range[0] - right.range[0])) {
      if (at < range[0]) inlines.push({ kind: "text", text: value.slice(at, range[0]) });
      inlines.push(inline);
      at = range[1];
    }
    if (at < value.length) inlines.push({ kind: "text", text: value.slice(at) });
    return inlines;
  }

  /** 本文の中のメンションのうち、`node` に全体が収まり、書いた文字と見える文字が同じものの、`node.value` での範囲。 */
  #visibleMentions(node: Text): Range[] {
    const [from, to] = offsets(node);
    const inside = this.mentions.filter(([start, end]) => from <= start && end <= to);
    if (inside.length === 0) return [];
    const visible = visibleOffsets(this.body.slice(from, to), node.value);
    return inside.flatMap(([start, end]) => {
      const at = visible.get(start - from);
      if (at === undefined) return [];
      const range: Range = [at, at + end - start];
      return node.value.slice(...range) === this.body.slice(start, end) ? [range] : [];
    });
  }

  #source(node: Nodes): string {
    return this.body.slice(...offsets(node));
  }
}

function blockText(block: MessageBlock): string {
  if ("text" in block) return block.text;
  if (block.kind === "list") return block.items.flat().map(blockText).join("");
  if (block.kind === "quote") return block.children.map(blockText).join("");
  return block.children.map(inlineText).join("");
}

function offsets(node: Nodes): Range {
  const start = node.position?.start.offset;
  const end = node.position?.end.offset;
  if (start === undefined || end === undefined) throw new Error("mdast のノードに位置がありません");
  return [start, end];
}

function visibleText(node: Nodes): string {
  if ("value" in node) return node.value;
  return "children" in node ? node.children.map(visibleText).join("") : "";
}

/** 書いた文字の位置から、見える文字の位置を引く表。`\` と、続きの行の頭の空白と `>` は見える文字に無い。 */
function visibleOffsets(source: string, value: string): Map<number, number> {
  const offsetOf = new Map<number, number>();
  const sourceLines = [...source.matchAll(/([^\r\n]*)(?:\r\n|\r|\n|$)/g)];
  let valueAt = 0;
  for (const [index, line] of value.split(/\r\n|\r|\n/).entries()) {
    const written = sourceLines[index];
    if (written === undefined) break;
    const kept = [...(written[1] ?? "").matchAll(/\\([!-/:-@[-`{-~])|[^]/g)].map((match) => ({
      character: match[1] ?? match[0],
      at: written.index + match.index + match[0].length - 1,
    }));
    const text = kept.map(({ character }) => character).join("");
    const lead = text.lastIndexOf(line);
    // 前後に落ちてよいのは、行末の空白と、行頭の空白と引用の記号だけ。違えばこの行の対応は取らない。
    if (lead >= 0 && /^[\s>]*$/.test(text.slice(0, lead)) && text.slice(lead + line.length).trim() === "") {
      for (let i = 0; i < line.length; i += 1) offsetOf.set(kept[lead + i]?.at ?? -1, valueAt + i);
    }
    valueAt += line.length;
    valueAt += value.startsWith("\r\n", valueAt) ? 2 : 1;
  }
  return offsetOf;
}

/** 開いてよい URL ならリンクにする。そうでなければ null。 */
function link(url: string, children: readonly MessageInline[]): MessageInline | null {
  const label = children.map(inlineText).join("");
  if (HIDDEN_CHARACTER.test(label) || HIDDEN_CHARACTER.test(url) || !URL.canParse(url)) return null;
  const { protocol, username, password, host, href } = new URL(url);
  if (protocol !== "https:" || username !== "" || password !== "") return null;
  return { kind: "link", href, host: label === url && showsHost(url, host) ? null : host, children };
}

/** 書かれた URL から、実際に開くホストが読み取れるか。`аpple.com`（先頭がキリル文字）のような見せかけの名前は、実際のホストと違う。 */
function showsHost(url: string, host: string): boolean {
  const written = url.toLowerCase();
  const start = `https://${host}`;
  return written === start || ["/", "?", "#"].some((next) => written.startsWith(start + next));
}

const inlineText = (inline: MessageInline): string =>
  "text" in inline ? inline.text : inline.children.map(inlineText).join("");

/** URL に使える ASCII の文字が続く範囲。対になる開きの無い閉じ括弧の手前で終わる。 */
function urlEnd(text: string, start: number): number {
  let parens = 0;
  let brackets = 0;
  let at = start;
  for (; at < text.length; at += 1) {
    const character = text[at] ?? "";
    if (!URL_CHARACTER.test(character)) break;
    if (character === "(") parens += 1;
    if (character === "[") brackets += 1;
    if (character === ")" && --parens < 0) break;
    if (character === "]" && --brackets < 0) break;
  }
  return at;
}

/** べた書きの URL の範囲（末尾の句読点を除く）と、句読点を除く前の終わり。 */
function urlRanges(text: string): { range: Range; end: number }[] {
  const ranges: { range: Range; end: number }[] = [];
  for (let start = text.indexOf("https://"); start >= 0;) {
    const end = urlEnd(text, start);
    let last = end;
    while (/[.,:;!?'*_~]/.test(text[last - 1] ?? "")) last -= 1;
    ranges.push({ range: [start, last], end });
    start = text.indexOf("https://", end);
  }
  return ranges;
}

/** 本文の中の、参加者の ID か表示名に完全に一致するメンションの範囲（`@` を含む）。 */
function mentionRanges(body: string, names: ReadonlySet<string>): Range[] {
  const ranges: Range[] = [];
  let at = 0;
  // URL の続きに使える文字。続きでなければ null。範囲の決め方はサーバーの `UrlPath` に合わせる。
  let path: RegExp | null = null;
  while (at < body.length) {
    if (/^https?:\/\//i.test(body.slice(at, at + 8))) {
      const url = body.slice(at, urlEnd(body, at));
      // `**https://…**@名前` のように、`@` の直前にある強調の閉じで終える。
      const close = url.search(/[*~]@/);
      at += close < 0 ? url.length : close;
      path = AFTER_URL;
      continue;
    }
    const character = String.fromCodePoint(body.codePointAt(at) ?? 0);
    if (path?.test(character) !== true) path = null;
    if (character === "/" && HOST_END.test(body.slice(Math.max(0, at - MAX_HOST_END), at))) path ??= AFTER_HOST;
    MENTION.lastIndex = at;
    const match = path !== null && body[at - 1] === "/" ? null : MENTION.exec(body);
    if (match !== null && names.has(match[1] ?? "")) ranges.push([at, at + match[0].length]);
    if (match !== null) path = null;
    // 名前の直後の URL も飛ばせるように、サーバーと同じく 1 文字ずつ進む。
    at += character.length;
  }
  return ranges;
}
