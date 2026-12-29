/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import {
  Banner,
  Button,
  countWaiting,
  DemoBanner,
  List,
  TodayView,
  type TodayViewProps,
  useDecisionAnnouncement,
} from "@pelway/ui";
import { useEffect, useId, useLayoutEffect, useRef, useState } from "octane";
import type { KeyboardEvent } from "octane";
import { Composer, type ComposerProps } from "./Composer";
import { InfoPanel, type InfoPanelProps } from "./InfoPanel";
import { ListStatus, type ConnectionStatus } from "./ListStatus";
import { mentionOf, type MentionMember } from "./mention";
import { groupThreads } from "./thread";
import type { TimelineMessage } from "./MessageRow";
import { ThreadPane, threadButtonId } from "./ThreadPane";
import { Timeline, type TimelineProps } from "./Timeline";

export interface ChannelViewProps
  extends
    Pick<ComposerProps, "locale" | "members" | "decideKey">,
    Omit<
      TimelineProps,
      "label" | "connection" | "openThreadId" | "failedThreadIds" | "onToggleThread" | "cardToShow" | "onCardShown"
    > {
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
  today: Omit<TodayViewProps, "locale" | "onDecide" | "canOpen" | "onOpen">;
  /** このチャンネルの AI Bot の状態。 */
  aiStatuses: InfoPanelProps["aiStatuses"];
  /** AI Bot が LLM を呼ばず、決まった応答を返しているか。 */
  isScriptMode: boolean;
}

/** 右に出す画面。 */
export type ChannelViewName = "today" | "channel";

/** AI Bot への依頼文の候補。AI Bot が居なければ空。どれも、AI Bot が A/B の 2 案で答えられる頼み方にする。 */
function requestSuggestions(locale: Locale, members: readonly MentionMember[]): string[] {
  const agent = members.find(({ isAi }) => isAi);
  if (agent === undefined) return [];
  const mention = mentionOf(agent, members);
  return [
    message(locale, "request-suggestion-extend", { mention }),
    message(locale, "request-suggestion-reply", { mention }),
  ];
}

/** 窓が狭いときに重ねて出す列。広いときは、開け閉めに関係なく並べて出す（components.css）。 */
type Side = "rail" | "info";

/**
 * スレッドの見分け。サーバーが記録を失うと、別の発言に同じ id が付くことがあるので、投稿者と本文も合わせる。
 * 時刻は使わない。デモのサーバーは、起動のたびに最初の発言を今の時刻で作り直す。
 */
const threadKey = ({ id, authorId, body }: TimelineMessage) => JSON.stringify([id, authorId, body]);

/**
 * 上の帯にデモの印を置き、その下に 3 列を並べる。左は画面と表示ユーザーの切り替え、中央は「今日」か、チャンネルの会話と
 * 入力欄、右は情報パネル。
 */
export function ChannelView(props: ChannelViewProps) {
  const { locale, connection, offlineReason = null, channelName, viewers, viewerId, onSelectViewer } = props;
  const { messages, approvals, onApprove, onRevise, onShowLatest, onConfirmOutcome, onOpenLink, onCopy } = props;
  const { members, decideKey, onPost, canPost } = props;
  const { view, onSelectView, today, isScriptMode, aiStatuses, decisions, onDecide, handovers, onChangeAssignee } =
    props;
  const viewerName = viewers.find((viewer) => viewer.id === viewerId)?.name;
  const viewingAs = viewerName === undefined ? null : message(locale, "rail-viewing-as", { name: viewerName });
  const [openSide, setOpenSide] = useState<Side | null>(null);
  const { roots, replies } = groupThreads(messages);
  /** 今開いているスレッドと、開いたことのあるスレッド。 */
  const [openThread, setOpenThread] = useState<string | null>(null);
  const [visitedThreads, setVisitedThreads] = useState<readonly string[]>([]);
  const [failedThreads, setFailedThreads] = useState<readonly string[]>([]);
  const threadRoot = roots.find((root) => threadKey(root) === openThread);
  const toggleThread = (rootId: string) => {
    const root = roots.find(({ id }) => id === rootId);
    if (root === undefined || root === threadRoot) {
      setOpenThread(null);
      document.getElementById(threadButtonId(rootId))?.focus({ preventScroll: true });
      return;
    }
    const key = threadKey(root);
    setOpenThread(key);
    setVisitedThreads((keys) => (keys.includes(key) ? keys : [...keys, key]));
  };
  const markFailed = (key: string, failed: boolean) =>
    setFailedThreads((keys) => [...keys.filter((other) => other !== key), ...(failed ? [key] : [])]);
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
  // フォーカスを受けない所をクリックすると、フォーカスは body へ移る。そこで押した Esc でも閉じるように、document で受ける。
  useEffect(() => {
    if (openSide === null) return;
    const onKeyDown = (event: globalThis.KeyboardEvent) => {
      if (event.key === "Escape") dismiss();
    };
    document.addEventListener("keydown", onKeyDown);
    return () => document.removeEventListener("keydown", onKeyDown);
  }, [openSide]);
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
  const announcement = useDecisionAnnouncement(locale, [...decisions, ...today.decisions]);
  const isToday = view === "today";
  const waiting = countWaiting(today);
  const todayLabel = message(locale, "rail-today");
  /** 「今日」から開くカード。会話が見えるようになってから渡す。 */
  const [cardToOpen, setCardToOpen] = useState<TimelineProps["cardToShow"]>(null);
  const notice =
    connection === "connected" ? null : (
      <Banner tone={connection === "offline" ? "warning" : "info"}>
        {message(locale, connection === "offline" ? "connection.offline" : "connection.connecting")}
        {connection === "offline" && offlineReason !== null ? <div>{offlineReason}</div> : null}
      </Banner>
    );

  return (
    <main class="pw-app" lang={locale}>
      <div class="pw-topbar">
        {toggle("rail", railLabel)}
        <div class="pw-topbar-mark">
          <DemoBanner locale={locale} isScriptMode={isScriptMode} />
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
              <TodayView
                locale={locale}
                {...today}
                onDecide={onDecide}
                canOpen={(kind, id) => (kind === "decision" ? decisions : approvals).some((item) => item.id === id)}
                onOpen={(kind, id) => {
                  setCardToOpen({ kind, id });
                  // 狭い窓では、開いたままのスレッドがカードを隠す。
                  setOpenThread(null);
                  onSelectView("channel");
                }}
              />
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
                  failedThreadIds={roots.filter((root) => failedThreads.includes(threadKey(root))).map(({ id }) => id)}
                  onToggleThread={toggleThread}
                  cardToShow={isToday ? null : cardToOpen}
                  onCardShown={() => setCardToOpen(null)}
                  approvals={approvals}
                  handovers={handovers}
                  onChangeAssignee={onChangeAssignee}
                  decisions={decisions}
                  onDecide={onDecide}
                  onApprove={onApprove}
                  onRevise={onRevise}
                  onShowLatest={onShowLatest}
                  onConfirmOutcome={onConfirmOutcome}
                  onOpenLink={onOpenLink}
                  onCopy={onCopy}
                />
                {canPost ? (
                  <Composer
                    locale={locale}
                    channelName={channelName}
                    members={members}
                    decideKey={decideKey}
                    onPost={onPost}
                    suggestions={requestSuggestions(locale, members)}
                  />
                ) : null}
              </>
            )}
          </div>
          {channelName === null
            ? null
            : roots
                .filter((root) => visitedThreads.includes(threadKey(root)))
                .map((root) => (
                  <ThreadPane
                    key={threadKey(root)}
                    locale={locale}
                    channelName={channelName}
                    members={members}
                    decideKey={decideKey}
                    root={root}
                    replies={replies.get(root.id) ?? []}
                    viewerId={viewerId}
                    canPost={canPost}
                    isOpen={root === threadRoot}
                    hidden={isToday}
                    onPost={(body) => onPost(body, root.id)}
                    onFailedChange={(failed) => markFailed(threadKey(root), failed)}
                    onClose={() => toggleThread(root.id)}
                    onOpenLink={onOpenLink}
                    onCopy={onCopy}
                  />
                ))}
        </div>
        {/* スレッドを開いている間は、右の列をスレッドに譲る。ボタンで重ねて出したときは見せる。 */}
        <aside
          class="pw-info"
          hidden={threadRoot !== undefined && !isToday && openSide !== "info"}
          {...sideProps("info", infoLabel)}
        >
          <InfoPanel locale={locale} members={members} aiStatuses={aiStatuses} />
        </aside>
      </div>
      {announcement}
    </main>
  );
}
