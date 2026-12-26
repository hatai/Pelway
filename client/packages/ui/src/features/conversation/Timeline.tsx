import type { Locale } from "@pelway/i18n";
import { useEffect, useLayoutEffect, useMemo, useRef } from "octane";
import { AiBadge, Avatar } from "./identity";
import { ListStatus, type ConnectionStatus } from "./ListStatus";

export interface TimelineMessage {
  id: string;
  authorId: string;
  author: string;
  isAi: boolean;
  body: string;
  /** UNIX エポックからのミリ秒。 */
  createdAt: number;
}

export interface TimelineProps {
  locale: Locale;
  /** 読み上げでの一覧の名前。 */
  label: string;
  /** 時刻の順に並んだ発言。 */
  messages: readonly TimelineMessage[];
  viewerId: string;
  connection: ConnectionStatus;
}

/** 下端からこの距離（px）までなら、下端を見ているとみなす。 */
const BOTTOM_TOLERANCE = 24;

/** 会話の一覧。下端を見ている間と自分が発言したときは、新しい発言に合わせて下端へ動かす。 */
export function Timeline({ locale, label, messages, viewerId, connection }: TimelineProps) {
  const scrollerRef = useRef<HTMLDivElement | null>(null);
  const isAtBottom = useRef(true);
  const [clock, dateTime] = useMemo(
    () => [
      new Intl.DateTimeFormat(locale, { hour: "2-digit", minute: "2-digit", hourCycle: "h23" }),
      new Intl.DateTimeFormat(locale, { dateStyle: "long", timeStyle: "short" }),
    ],
    [locale],
  );
  const scrollToBottom = () => {
    const scroller = scrollerRef.current;
    if (scroller !== null) scroller.scrollTop = scroller.scrollHeight;
  };

  const last = messages.at(-1);
  useLayoutEffect(() => {
    if (last?.authorId === viewerId) isAtBottom.current = true;
    if (isAtBottom.current) scrollToBottom();
  }, [last?.id]);

  // 入力欄が伸びたときや窓の大きさが変わったときも、見ていた下端を保つ。
  useEffect(() => {
    if (scrollerRef.current === null) return;
    const observer = new ResizeObserver(() => {
      if (isAtBottom.current) scrollToBottom();
    });
    observer.observe(scrollerRef.current);
    return () => observer.disconnect();
  }, []);

  return (
    <div
      ref={scrollerRef}
      class="pw-timeline"
      role="log"
      aria-label={label}
      tabindex={0}
      onScroll={(event) => {
        const { scrollHeight, scrollTop, clientHeight } = event.currentTarget;
        isAtBottom.current = scrollHeight - scrollTop - clientHeight <= BOTTOM_TOLERANCE;
      }}
    >
      {messages.length === 0 ? <ListStatus locale={locale} list="messages" connection={connection} /> : null}
      <ol class="pw-messages">
        {messages.map(({ id, author, isAi, body, createdAt }) => (
          <li key={id} class="pw-message">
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
            </div>
          </li>
        ))}
      </ol>
    </div>
  );
}
