/** @jsxImportSource octane */
import type { Locale } from "@pelway/i18n";
import { useMemo } from "octane";
import type { OctaneNode } from "octane";
import { AiBadge, Avatar } from "./identity";

export interface TimelineMessage {
  id: string;
  authorId: string;
  author: string;
  isAi: boolean;
  body: string;
  /** UNIX エポックからのミリ秒。 */
  createdAt: number;
  /** 返信先の発言の id。会話への発言なら null。 */
  threadRootId: string | null;
}

export interface MessageRowProps {
  locale: Locale;
  message: TimelineMessage;
  /** 本文の下に出すもの。 */
  children?: OctaneNode;
}

/** 発言 1 件。`ol` の中に置く。 */
export function MessageRow({ locale, message, children }: MessageRowProps) {
  const { author, isAi, body, createdAt } = message;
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
        <div class="pw-message-meta">
          <strong class="pw-message-author">{author}</strong>
          {isAi ? <AiBadge locale={locale} /> : null}
          <time dateTime={new Date(createdAt).toISOString()} title={dateTime.format(createdAt)}>
            {clock.format(createdAt)}
          </time>
        </div>
        <div class="pw-message-body">{body}</div>
        {children}
      </div>
    </li>
  );
}
