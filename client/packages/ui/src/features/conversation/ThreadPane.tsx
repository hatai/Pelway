/** @jsxImportSource octane */
import { message } from "@pelway/i18n";
import { Button } from "@pelway/ui";
import { useEffect, useRef } from "octane";
import type { KeyboardEvent } from "octane";
import { Composer, type ComposerProps } from "./Composer";
import { useFollowBottom } from "./follow-bottom";
import { MessageRow, type MessageActions, type TimelineMessage } from "./MessageRow";

export const threadPaneId = (rootId: string) => `thread-pane-${rootId}`;
/** スレッドを開くボタンの id。閉じたときにフォーカスを戻す。 */
export const threadButtonId = (rootId: string) => `thread-open-${rootId}`;

export interface ThreadPaneProps extends Omit<ComposerProps, "purpose">, MessageActions {
  root: TimelineMessage;
  replies: readonly TimelineMessage[];
  viewerId: string;
  /** false の間は投稿欄を出さない。 */
  canPost: boolean;
  /** 今開いているスレッドか。閉じても、書きかけの文と送信中の状態を残すため、外さずに隠す。 */
  isOpen: boolean;
  /** 開いたままでも、「今日」を見ている間は隠す。 */
  hidden?: boolean;
  onClose: () => void;
}

/** 返信のスレッド。最初の発言と返信を 1 段で並べる。開くと、返信の入力欄にフォーカスを移す。 */
export function ThreadPane(props: ThreadPaneProps) {
  const { root, replies, viewerId, canPost, isOpen, hidden = false, onClose, onOpenLink, onCopy, ...composer } = props;
  const { locale } = composer;
  const paneRef = useRef<HTMLElement | null>(null);
  const { scrollerRef, listRef, onScroll } = useFollowBottom(replies.at(-1), viewerId);
  useEffect(() => {
    if (!isOpen) return;
    const pane = paneRef.current;
    (pane?.querySelector("textarea") ?? pane)?.focus({ preventScroll: true });
  }, [isOpen]);
  const title = message(locale, "pane-thread-title");
  return (
    <section
      ref={paneRef}
      id={threadPaneId(root.id)}
      class="pw-thread"
      aria-label={title}
      tabindex={-1}
      hidden={hidden || !isOpen}
      onKeyDown={(event: KeyboardEvent<HTMLElement>) => {
        // 候補を閉じる Esc と、日本語の変換を取り消す Esc では閉じない。
        if (event.key !== "Escape" || event.defaultPrevented || event.isComposing || event.keyCode === 229) return;
        // リンクを開く確認を取り消す Esc では、確認だけを閉じる。
        if (event.target instanceof Element && event.target.closest("dialog") !== null) return;
        onClose();
      }}
    >
      <div class="pw-thread-head">
        <h2 class="pw-conversation-title">{title}</h2>
        <Button variant="secondary" onClick={onClose}>
          {message(locale, "pane-close")}
        </Button>
      </div>
      <div ref={scrollerRef} class="pw-timeline" role="log" aria-label={title} tabindex={0} onScroll={onScroll}>
        <ol ref={listRef} class="pw-messages">
          {[root, ...replies].map((item) => (
            <MessageRow key={item.id} locale={locale} message={item} onOpenLink={onOpenLink} onCopy={onCopy} />
          ))}
        </ol>
      </div>
      {canPost ? <Composer {...composer} purpose="thread" /> : null}
    </section>
  );
}
