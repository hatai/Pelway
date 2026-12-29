/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import { Button } from "@pelway/ui";
import type { MouseEvent, OctaneNode } from "octane";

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
  | { readonly kind: "text"; readonly text: string }
  | { readonly kind: "code"; readonly text: string; readonly info?: string }
  | { readonly kind: "quote"; readonly children: readonly MessageBlock[] }
  | { readonly kind: "list"; readonly start: number | null; readonly items: readonly (readonly MessageBlock[])[] };

export interface MessageBodyActions {
  onOpenLink: (link: { href: string; host: string }) => void;
  /** 文字をクリップボードに書く。 */
  onCopy: (text: string) => void;
}

export interface MessageBodyProps extends MessageBodyActions {
  locale: Locale;
  content: readonly MessageBlock[];
}

/** 発言の本文。文字は必ず要素の子として渡し、HTML としては読ませない。 */
export function MessageBody({ content, ...context }: MessageBodyProps) {
  return <div class="pw-message-body">{content.map((block, key) => renderBlock(context, block, key))}</div>;
}

type Context = Omit<MessageBodyProps, "content">;

function renderBlock(context: Context, block: MessageBlock, key: number): OctaneNode {
  switch (block.kind) {
    case "paragraph":
      return (
        <p key={key} class="pw-message-block">
          {block.children.map((child, index) => renderInline(context, child, index))}
        </p>
      );
    // 画面の見出しの階層に混ざらないように、見出しの要素は使わない。
    case "heading":
      return (
        <p key={key} class="pw-message-block">
          <strong>{block.children.map((child, index) => renderInline(context, child, index))}</strong>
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
        <div key={key} class="pw-message-block pw-message-pre">
          <pre class="pw-message-block">
            <code class="pw-message-code">
              {block.info === undefined ? block.text : `${block.info}\n${block.text}`}
            </code>
          </pre>
          <Button variant="quiet" onClick={() => context.onCopy(block.text)}>
            {message(context.locale, "message-copy-code")}
          </Button>
        </div>
      );
    case "quote":
      return (
        <blockquote key={key} class="pw-message-block pw-message-quote">
          {block.children.map((child, index) => renderBlock(context, child, index))}
        </blockquote>
      );
    case "list": {
      const items = block.items.map((item, index) => (
        <li key={index}>{item.map((child, at) => renderBlock(context, child, at))}</li>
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

function renderInline(context: Context, inline: MessageInline, key: number): OctaneNode {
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
      return <strong key={key}>{inline.children.map((child, index) => renderInline(context, child, index))}</strong>;
    case "emphasis":
      return <em key={key}>{inline.children.map((child, index) => renderInline(context, child, index))}</em>;
    case "strikethrough":
      return <del key={key}>{inline.children.map((child, index) => renderInline(context, child, index))}</del>;
    case "link": {
      const { href, host } = inline;
      return (
        <span key={key}>
          <a
            class="pw-message-link"
            href={href}
            title={href}
            onClick={(event: MouseEvent<HTMLAnchorElement>) => {
              event.preventDefault();
              // ダブルクリックで 2 回開かない。
              if (event.detail < 2) context.onOpenLink({ href, host: new URL(href).host });
            }}
          >
            {inline.children.map((child, index) => renderInline(context, child, index))}
          </a>
          {host === null ? null : (
            <span class="pw-message-host">{message(context.locale, "message-link-host", { host })}</span>
          )}
        </span>
      );
    }
  }
}
