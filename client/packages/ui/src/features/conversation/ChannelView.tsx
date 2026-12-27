/** @jsxImportSource octane */
import { message } from "@pelway/i18n";
import { Banner, Button, countWaiting, DemoBanner, List, TodayView, type TodayViewProps } from "@pelway/ui";
import { useId, useLayoutEffect, useRef, useState } from "octane";
import type { KeyboardEvent } from "octane";
import { Composer, type ComposerProps } from "./Composer";
import { InfoPanel } from "./InfoPanel";
import { ListStatus, type ConnectionStatus } from "./ListStatus";
import { groupThreads } from "./thread";
import { ThreadPane, threadButtonId } from "./ThreadPane";
import { Timeline, type TimelineProps } from "./Timeline";

export interface ChannelViewProps
  extends
    Pick<ComposerProps, "locale" | "members" | "decideKey">,
    Omit<TimelineProps, "label" | "connection" | "openThreadId" | "onOpenThread"> {
  /** 投稿がサーバーに保存されたら true。スレッドへの返信には、最初の発言の id を渡す。 */
  onPost: (body: string, threadRootId?: string) => Promise<boolean>;
  connection: ConnectionStatus;
  /** つながらない理由の文。分からないときは null。 */
  offlineReason?: string | null;
  /** 取得前と、チャンネルが無いときは null。 */
  channelName: string | null;
  /** false の間は投稿欄を出さない。 */
  canPost: boolean;
  /** 表示ユーザーとして選べる人。 */
  viewers: readonly { id: string; name: string }[];
  onSelectViewer: (id: string) => void;
  view: ChannelViewName;
  onSelectView: (view: ChannelViewName) => void;
  /** 「今日」の画面の中身。 */
  today: Omit<TodayViewProps, "locale" | "onDecide">;
  /** このチャンネルで AI Bot が待っている判断のうち、表示ユーザーに見えるものの数。 */
  aiWaiting: number;
}

/** 右に出す画面。 */
export type ChannelViewName = "today" | "channel";

/** 窓が狭いときに重ねて出す列。広いときは、開け閉めに関係なく並べて出す（components.css）。 */
type Side = "rail" | "info";

/**
 * 上の帯にデモの印を置き、その下に 3 列を並べる。左は画面と表示ユーザーの切り替え、中央は「今日」か、チャンネルの会話と
 * 入力欄、右は情報パネル。
 */
export function ChannelView(props: ChannelViewProps) {
  const { locale, connection, offlineReason = null, channelName, viewers, viewerId, onSelectViewer } = props;
  const { messages, approvals, onApprove, onRevise, onShowLatest, onConfirmOutcome } = props;
  const { members, decideKey, onPost, canPost } = props;
  const { view, onSelectView, today, aiWaiting, decisions, onDecide, handovers, onChangeAssignee } = props;
  const viewerName = viewers.find((viewer) => viewer.id === viewerId)?.name;
  const viewingAs = viewerName === undefined ? null : message(locale, "rail-viewing-as", { name: viewerName });
  const [openSide, setOpenSide] = useState<Side | null>(null);
  const [threadId, setThreadId] = useState<string | null>(null);
  /** スレッドごとの、書きかけの返信。閉じても残す。 */
  const drafts = useRef(new Map<string, string>());
  const threads = groupThreads(messages);
  const threadRoot = threads.roots.find(({ id }) => id === threadId);
  const closeThread = (rootId: string) => {
    setThreadId(null);
    document.getElementById(threadButtonId(rootId))?.focus({ preventScroll: true });
  };
  const baseId = useId();
  const sides = { rail: useRef<HTMLElement | null>(null), info: useRef<HTMLElement | null>(null) };
  const toggles = { rail: useRef<HTMLButtonElement | null>(null), info: useRef<HTMLButtonElement | null>(null) };
  useLayoutEffect(() => {
    if (openSide !== null) sides[openSide].current?.focus();
  }, [openSide]);
  const toggle = (side: Side, label: string) => (
    <div
      class={`pw-toggle-${side}`}
      onKeyDown={(event: KeyboardEvent<HTMLElement>) => {
        // 列の中で Enter か Space を押し続けると、閉じて戻ったこのボタンが繰り返しで押され、また開いてしまう。
        if (event.repeat && (event.key === "Enter" || event.key === " ")) event.preventDefault();
      }}
    >
      <Button
        ref={toggles[side]}
        variant="secondary"
        controls={{ id: `${baseId}-${side}`, expanded: openSide === side }}
        onClick={() => setOpenSide(openSide === side ? null : side)}
      >
        {label}
      </Button>
    </div>
  );
  /** 重ねて出した列を閉じ、開いたボタンへフォーカスを戻す。 */
  const dismiss = () => {
    if (openSide === null) return;
    setOpenSide(null);
    toggles[openSide].current?.focus();
  };
  const sideProps = (side: Side, label: string) => ({
    ref: sides[side],
    id: `${baseId}-${side}`,
    "aria-label": label,
    "data-open": openSide === side,
    tabindex: -1,
  });
  const closeSide = () => setOpenSide(null);
  /** 左の列で選んだ後に呼ぶ。左の列が並んで出ているときは、フォーカスを一覧に残す。 */
  const closeAfterChoice = () => (openSide === "rail" ? dismiss() : closeSide());
  const railLabel = message(locale, "rail-label");
  const infoLabel = message(locale, "info-title");
  const isToday = view === "today";
  const waiting = countWaiting(today);
  const todayLabel = message(locale, "rail-today");
  const notice =
    connection === "connected" ? null : (
      <Banner tone={connection === "offline" ? "warning" : "info"}>
        {message(locale, connection === "offline" ? "connection.offline" : "connection.connecting")}
        {connection === "offline" && offlineReason !== null ? <div>{offlineReason}</div> : null}
      </Banner>
    );

  return (
    <main
      class="pw-app"
      lang={locale}
      onKeyDown={(event: KeyboardEvent<HTMLElement>) => {
        if (event.key === "Escape") dismiss();
      }}
    >
      <div class="pw-topbar">
        {toggle("rail", railLabel)}
        <div class="pw-topbar-mark">
          <DemoBanner locale={locale} />
        </div>
        {toggle("info", infoLabel)}
      </div>
      <div class="pw-columns">
        <section class="pw-rail" {...sideProps("rail", railLabel)}>
          {channelName === null ? null : (
            <List
              label={message(locale, "rail-views")}
              items={[
                { id: "today", label: waiting === 0 ? todayLabel : `${todayLabel} ${waiting}` },
                { id: "channel", label: channelName },
              ]}
              selectedId={view}
              onSelect={(id) => {
                onSelectView(id === "today" ? "today" : "channel");
                closeAfterChoice();
              }}
            />
          )}
          {viewingAs === null ? null : (
            <>
              <div class="pw-rail-label" aria-hidden="true">
                {viewingAs}
              </div>
              <List
                label={viewingAs}
                items={viewers.map(({ id, name }) => ({ id, label: name }))}
                selectedId={viewerId}
                onSelect={(id) => {
                  onSelectViewer(id);
                  closeAfterChoice();
                }}
              />
            </>
          )}
        </section>
        {/* 重ねて出した列は、会話に触れるか、フォーカスが移ったら閉じる。会話を隠したままにしないため。 */}
        <div class="pw-center" onPointerDown={closeSide} onFocus={closeSide}>
          {isToday ? (
            <div class="pw-conversation">
              <h1 class="pw-conversation-title">{message(locale, "today-title")}</h1>
              {notice}
              <TodayView locale={locale} {...today} onDecide={onDecide} />
            </div>
          ) : null}
          {/* 「今日」を見ている間も、書きかけの文と読んでいた位置を残すため、外さずに隠す。 */}
          <div class="pw-conversation" hidden={isToday}>
            <h1 class="pw-conversation-title">{channelName ?? message(locale, "app-name")}</h1>
            {notice}
            {channelName === null ? (
              <ListStatus locale={locale} list="channels" connection={connection} />
            ) : (
              <>
                <Timeline
                  locale={locale}
                  label={channelName}
                  messages={messages}
                  viewerId={viewerId}
                  connection={connection}
                  openThreadId={threadRoot?.id ?? null}
                  onOpenThread={setThreadId}
                  approvals={approvals}
                  handovers={handovers}
                  onChangeAssignee={onChangeAssignee}
                  decisions={decisions}
                  onDecide={onDecide}
                  onApprove={onApprove}
                  onRevise={onRevise}
                  onShowLatest={onShowLatest}
                  onConfirmOutcome={onConfirmOutcome}
                />
                {canPost ? (
                  <Composer
                    locale={locale}
                    channelName={channelName}
                    members={members}
                    decideKey={decideKey}
                    onPost={onPost}
                  />
                ) : null}
              </>
            )}
          </div>
          {threadRoot === undefined || channelName === null ? null : (
            <ThreadPane
              key={threadRoot.id}
              locale={locale}
              channelName={channelName}
              members={members}
              decideKey={decideKey}
              root={threadRoot}
              replies={threads.replies.get(threadRoot.id) ?? []}
              viewerId={viewerId}
              canPost={canPost}
              hidden={isToday}
              initialDraft={drafts.current.get(threadRoot.id) ?? ""}
              onDraftChange={(draft) => drafts.current.set(threadRoot.id, draft)}
              onPost={(body) => onPost(body, threadRoot.id)}
              onClose={() => closeThread(threadRoot.id)}
            />
          )}
        </div>
        {/* スレッドを開いている間は、右の列をスレッドに譲る。ボタンで重ねて出したときは見せる。 */}
        <aside
          class="pw-info"
          hidden={threadRoot !== undefined && !isToday && openSide !== "info"}
          {...sideProps("info", infoLabel)}
        >
          <InfoPanel locale={locale} members={members} aiWaiting={aiWaiting} />
        </aside>
      </div>
    </main>
  );
}
