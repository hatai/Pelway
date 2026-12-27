/** @jsxImportSource octane */
import type { Locale } from "@pelway/i18n";
import {
  ApprovalCard,
  DecisionCard,
  HandoverCard,
  type ApprovalActions,
  type ApprovalCardItem,
  type ChangeAssignee,
  type Decide,
  type DecisionCardItem,
  type HandoverItem,
} from "@pelway/ui";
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

export interface TimelineProps extends ApprovalActions {
  locale: Locale;
  /** 読み上げでの一覧の名前。 */
  label: string;
  /** 時刻の順に並んだ発言。 */
  messages: readonly TimelineMessage[];
  viewerId: string;
  /** 会話の中に出す承認カード。 */
  approvals: readonly ApprovalCardItem[];
  /** 承認カードのすぐ後に出す、引き継ぎ欄。 */
  handovers: readonly HandoverItem[];
  onChangeAssignee: ChangeAssignee;
  /** 会話の中に出す判断カード。 */
  decisions: readonly DecisionCardItem[];
  onDecide: Decide;
  connection: ConnectionStatus;
}

/** 下端からこの距離（px）までなら、下端を見ているとみなす。 */
const BOTTOM_TOLERANCE = 24;

/** 会話の一覧。下端を見ている間と自分が発言したときは、新しい発言に合わせて下端へ動かす。 */
export function Timeline(props: TimelineProps) {
  const { locale, label, messages, viewerId, connection, approvals, decisions, ...rest } = props;
  const { onDecide, handovers, onChangeAssignee, ...actions } = rest;
  const scrollerRef = useRef<HTMLDivElement | null>(null);
  const listRef = useRef<HTMLOListElement | null>(null);
  const isAtBottom = useRef(true);
  const lastTop = useRef(0);
  const [clock, dateTime] = useMemo(
    () => [
      new Intl.DateTimeFormat(locale, { hour: "2-digit", minute: "2-digit", hourCycle: "h23" }),
      new Intl.DateTimeFormat(locale, { dateStyle: "long", timeStyle: "short" }),
    ],
    [locale],
  );
  const scrollToBottom = () => {
    const scroller = scrollerRef.current;
    if (scroller === null) return;
    scroller.scrollTop = scroller.scrollHeight;
    lastTop.current = scroller.scrollTop;
  };

  const last = messages.at(-1);
  useLayoutEffect(() => {
    if (last?.authorId === viewerId) isAtBottom.current = true;
    if (isAtBottom.current) scrollToBottom();
  }, [last?.id]);

  // 入力欄やカードが伸びたときと、窓の大きさが変わったときも、見ていた下端を保つ。
  useEffect(() => {
    const scroller = scrollerRef.current;
    if (scroller === null) return;
    const observer = new ResizeObserver(() => {
      if (isAtBottom.current) scrollToBottom();
    });
    observer.observe(scroller);
    if (listRef.current !== null) observer.observe(listRef.current);
    return () => observer.disconnect();
  }, []);

  const messageIds = new Set(messages.map((message) => message.id));
  const isAfter =
    (messageId: string | null) =>
    ({ afterMessageId: after }: { afterMessageId: string | null }) =>
      (after !== null && messageIds.has(after) ? after : null) === messageId;
  const cardsAfter = (messageId: string | null) => [
    ...decisions.filter(isAfter(messageId)).map((item) => (
      <li key={`decision-${item.id}`} class="pw-message-card">
        <DecisionCard locale={locale} item={item} onDecide={onDecide} />
      </li>
    )),
    ...approvals.filter(isAfter(messageId)).flatMap((item) => [
      <li key={`approval-${item.id}`}>
        <ApprovalCard locale={locale} item={item} {...actions} />
      </li>,
      ...handovers
        .filter(({ cardId }) => cardId === item.id)
        .map((handover) => (
          <li key={`handover-${item.id}`} class="pw-message-card">
            <HandoverCard locale={locale} item={handover} onChangeAssignee={onChangeAssignee} />
          </li>
        )),
    ]),
  ];

  return (
    <div
      ref={scrollerRef}
      class="pw-timeline"
      role="log"
      aria-label={label}
      tabindex={0}
      onScroll={(event) => {
        const { scrollHeight, scrollTop, clientHeight } = event.currentTarget;
        const reachesBottom = scrollHeight - scrollTop - clientHeight <= BOTTOM_TOLERANCE;
        // カードが伸びると、ブラウザが見えている位置を保とうとして下へ動かす。上へ動いたときだけ、読み返しとみなす。
        if (reachesBottom || scrollTop < lastTop.current) isAtBottom.current = reachesBottom;
        lastTop.current = scrollTop;
      }}
    >
      {messages.length === 0 ? <ListStatus locale={locale} list="messages" connection={connection} /> : null}
      <ol ref={listRef} class="pw-messages">
        {messages.flatMap(({ id, author, isAi, body, createdAt }) => [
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
          </li>,
          ...cardsAfter(id),
        ])}
        {cardsAfter(null)}
      </ol>
    </div>
  );
}
