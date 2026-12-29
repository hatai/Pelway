/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import { Button, ConfirmDialog } from "@pelway/ui";
import { useMemo, useState } from "octane";
import type { KeyboardEvent, OctaneNode } from "octane";
import { AiBadge, Avatar } from "./identity";
import { MessageBody, type MessageBlock, type MessageBodyActions } from "./MessageBody";

export interface TimelineMessage {
  id: string;
  authorId: string;
  author: string;
  isAi: boolean;
  /** 書いたままの本文。 */
  body: string;
  /** `body` を画面に描く形に変えたもの。 */
  content: readonly MessageBlock[];
  /** UNIX エポックからのミリ秒。 */
  createdAt: number;
  /** 返信先の発言の id。会話への発言なら null。 */
  threadRootId: string | null;
}

/** 発言の中の操作。 */
export interface MessageActions {
  onOpenLink: (href: string) => void;
  onCopy: MessageBodyActions["onCopy"];
}

export interface MessageRowProps extends MessageActions {
  locale: Locale;
  message: TimelineMessage;
  /** 本文の下に出すもの。 */
  children?: OctaneNode;
}

/** 押したままの Enter で、リンクやコピーを続けて実行したり、出たばかりの確認を通したりしない。 */
function ignoreHeldEnter(event: KeyboardEvent<HTMLElement>): void {
  if (event.repeat && event.key === "Enter") event.preventDefault();
}

/** 発言 1 件。`ol` の中に置く。 */
export function MessageRow({ locale, message: item, onOpenLink, onCopy, children }: MessageRowProps) {
  const { author, isAi, body, content, createdAt } = item;
  const [asked, setAsked] = useState<{ href: string; host: string } | null>(null);
  const [clock, dateTime] = useMemo(
    () => [
      new Intl.DateTimeFormat(locale, { hour: "2-digit", minute: "2-digit", hourCycle: "h23" }),
      new Intl.DateTimeFormat(locale, { dateStyle: "long", timeStyle: "short" }),
    ],
    [locale],
  );
  return (
    <li class="pw-message">
      <Avatar name={author} isAi={isAi} locale={locale} />
      <div class="pw-message-content">
        <div class="pw-message-meta" onKeyDown={ignoreHeldEnter}>
          <strong class="pw-message-author">{author}</strong>
          {isAi ? <AiBadge locale={locale} /> : null}
          <time dateTime={new Date(createdAt).toISOString()} title={dateTime.format(createdAt)}>
            {clock.format(createdAt)}
          </time>
          <Button variant="quiet" onClick={() => onCopy(body)}>
            {message(locale, "message-copy")}
          </Button>
        </div>
        <div onKeyDown={ignoreHeldEnter}>
          <MessageBody
            locale={locale}
            content={content}
            onCopy={onCopy}
            onOpenLink={(link) => (isAi ? setAsked(link) : onOpenLink(link.href))}
          />
          {asked === null ? null : (
            <ConfirmDialog
              open
              title={message(locale, "message-link-confirm-title", { host: asked.host })}
              description={asked.href}
              confirmLabel={message(locale, "message-link-confirm")}
              cancelLabel={message(locale, "approval-revise-cancel")}
              onConfirm={() => {
                setAsked(null);
                onOpenLink(asked.href);
              }}
              onCancel={() => setAsked(null)}
            />
          )}
        </div>
        {children}
      </div>
    </li>
  );
}
