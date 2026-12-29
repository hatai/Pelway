/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import type { OctaneNode } from "octane";

// 発言の本文を描く形（ADR 0020）。`@pelway/core` の `messageContent` が作る値と同じ形を、この部品の側でも決める。
export type MessageInline =
  | { readonly kind: "text" | "code" | "mention"; readonly text: string }
  | { readonly kind: "strong" | "emphasis" | "strikethrough"; readonly children: readonly MessageInline[] }
  | {
      readonly kind: "link";
      readonly href: string;
      readonly host: string | null;
      readonly children: readonly MessageInline[];
    };

export type MessageBlock =
  | { readonly kind: "paragraph" | "heading"; readonly children: readonly MessageInline[] }
  | { readonly kind: "code" | "text"; readonly text: string }
  | { readonly kind: "quote"; readonly children: readonly MessageBlock[] }
  | { readonly kind: "list"; readonly start: number | null; readonly items: readonly (readonly MessageBlock[])[] };

export interface MessageBodyProps {
  locale: Locale;
  content: readonly MessageBlock[];
}

/** 発言の本文。文字は必ず要素の子として渡し、HTML としては読ませない。 */
export function MessageBody({ locale, content }: MessageBodyProps) {
  return <div class="pw-message-body">{content.map((block, key) => renderBlock(locale, block, key))}</div>;
}

function renderBlock(locale: Locale, block: MessageBlock, key: number): OctaneNode {
  switch (block.kind) {
    case "paragraph":
      return (
        <p key={key} class="pw-message-block">
          {block.children.map((child, index) => renderInline(locale, child, index))}
        </p>
      );
    // 画面の見出しの階層に混ざらないように、見出しの要素は使わない。
    case "heading":
      return (
        <p key={key} class="pw-message-block">
          <strong>{block.children.map((child, index) => renderInline(locale, child, index))}</strong>
        </p>
      );
    case "text":
      return (
        <p key={key} class="pw-message-block">
          {block.text}
        </p>
      );
    case "code":
      return (
        <pre key={key} class="pw-message-block pw-message-pre">
          <code class="pw-message-code">{block.text}</code>
        </pre>
      );
    case "quote":
      return (
        <blockquote key={key} class="pw-message-block pw-message-quote">
          {block.children.map((child, index) => renderBlock(locale, child, index))}
        </blockquote>
      );
    case "list": {
      const items = block.items.map((item, index) => (
        <li key={index}>{item.map((child, at) => renderBlock(locale, child, at))}</li>
      ));
      return block.start === null ? (
        <ul key={key} class="pw-message-block pw-message-list">
          {items}
        </ul>
      ) : (
        <ol key={key} class="pw-message-block pw-message-list" start={block.start}>
          {items}
        </ol>
      );
    }
  }
}

function renderInline(locale: Locale, inline: MessageInline, key: number): OctaneNode {
  switch (inline.kind) {
    case "text":
      return inline.text;
    case "code":
      return (
        <code key={key} class="pw-message-code">
          {inline.text}
        </code>
      );
    case "mention":
      return (
        <span key={key} class="pw-message-mention">
          {inline.text}
        </span>
      );
    case "strong":
      return <strong key={key}>{inline.children.map((child, index) => renderInline(locale, child, index))}</strong>;
    case "emphasis":
      return <em key={key}>{inline.children.map((child, index) => renderInline(locale, child, index))}</em>;
    case "strikethrough":
      return <del key={key}>{inline.children.map((child, index) => renderInline(locale, child, index))}</del>;
    // 押して開く処理はまだ無いので、押せない文字として出し、リンク先を添える。
    case "link":
      return (
        <span key={key} title={inline.href}>
          {inline.children.map((child, index) => renderInline(locale, child, index))}
          {inline.host === null ? null : (
            <span class="pw-message-host">{message(locale, "message-link-host", { host: inline.host })}</span>
          )}
        </span>
      );
  }
}
