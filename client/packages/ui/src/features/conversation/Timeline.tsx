/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import {
  ApprovalCard,
  Banner,
  Button,
  DecisionCard,
  HandoverCard,
  type ApprovalActions,
  type ApprovalCardItem,
  type ChangeAssignee,
  type Decide,
  type DecisionCardItem,
  type HandoverItem,
  type TodayItemKind,
} from "@pelway/ui";
import { useLayoutEffect } from "octane";
import type { KeyboardEvent } from "octane";
import { useFollowBottom } from "./follow-bottom";
import { ListStatus, type ConnectionStatus } from "./ListStatus";
import { MessageRow, type MessageActions, type TimelineMessage } from "./MessageRow";
import { groupThreads } from "./thread";
import { threadButtonId, threadPaneId } from "./ThreadPane";

export interface TimelineProps extends ApprovalActions, MessageActions {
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
  /** 開いているスレッドの、最初の発言の id。 */
  openThreadId: string | null;
  /** 投稿できなかった返信が残っているスレッドの、最初の発言の id。閉じている間も分かるようにする。 */
  failedThreadIds: readonly string[];
  onToggleThread: (rootId: string) => void;
  /** 見せて、フォーカスを移すカード。移したら `onCardShown` を呼ぶ。 */
  cardToShow: { kind: TodayItemKind; id: string } | null;
  onCardShown: () => void;
}

const cardElementId = (kind: TodayItemKind, id: string) => `conversation-${kind}-${id}`;

/** 会話の一覧。返信は並べず、返信先の発言に件数のボタンを出す。 */
export function Timeline(props: TimelineProps) {
  const { locale, label, messages, viewerId, connection, approvals, decisions, ...rest } = props;
  const { onDecide, handovers, onChangeAssignee, openThreadId, failedThreadIds, onToggleThread, ...others } = rest;
  const { cardToShow, onCardShown, onOpenLink, onCopy, ...actions } = others;
  const { roots, replies, anchors } = groupThreads(messages);
  const { scrollerRef, listRef, onScroll, showItem } = useFollowBottom(roots.at(-1), viewerId);
  useLayoutEffect(() => {
    if (cardToShow === null) return;
    const card = document.getElementById(cardElementId(cardToShow.kind, cardToShow.id));
    if (card !== null) {
      showItem(card);
      card.focus({ preventScroll: true });
    }
    onCardShown();
  }, [cardToShow]);

  const isAfter =
    (messageId: string | null) =>
    ({ afterMessageId: after }: { afterMessageId: string | null }) =>
      (after === null ? null : (anchors.get(after) ?? null)) === messageId;
  const cardsAfter = (messageId: string | null) => [
    ...decisions.filter(isAfter(messageId)).map((item) => (
      <li
        key={`decision-${item.id}`}
        id={cardElementId("decision", item.id)}
        class="pw-conversation-card pw-message-card"
        tabindex={-1}
      >
        <DecisionCard locale={locale} item={item} onDecide={onDecide} />
      </li>
    )),
    ...approvals.filter(isAfter(messageId)).flatMap((item) => [
      <li
        key={`approval-${item.id}`}
        id={cardElementId("approval", item.id)}
        class="pw-conversation-card"
        tabindex={-1}
      >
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
    <div ref={scrollerRef} class="pw-timeline" role="log" aria-label={label} tabindex={0} onScroll={onScroll}>
      {messages.length === 0 ? <ListStatus locale={locale} list="messages" connection={connection} /> : null}
      <ol ref={listRef} class="pw-messages">
        {roots.flatMap((root) => {
          const count = replies.get(root.id)?.length ?? 0;
          return [
            <MessageRow key={root.id} locale={locale} message={root} onOpenLink={onOpenLink} onCopy={onCopy}>
              <div
                onKeyDown={(event: KeyboardEvent<HTMLElement>) => {
                  // 「閉じる」を押したままの Enter がフォーカスと一緒に戻ってきても、開き直さない。
                  if (event.repeat && event.key === "Enter") event.preventDefault();
                }}
              >
                <Button
                  id={threadButtonId(root.id)}
                  variant="quiet"
                  controls={{ id: threadPaneId(root.id), expanded: openThreadId === root.id }}
                  onClick={() => onToggleThread(root.id)}
                >
                  {count === 0
                    ? message(locale, "thread-input-placeholder")
                    : message(locale, "thread-replies", { n: count })}
                </Button>
                {failedThreadIds.includes(root.id) ? (
                  <Banner tone="danger">{message(locale, "thread-reply-failed")}</Banner>
                ) : null}
              </div>
            </MessageRow>,
            ...cardsAfter(root.id),
          ];
        })}
        {cardsAfter(null)}
      </ol>
    </div>
  );
}
