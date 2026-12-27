/** @jsxImportSource octane */
import { message } from "@pelway/i18n";
import { Banner, countWaiting, DemoBanner, List, TodayView, type TodayViewProps } from "@pelway/ui";
import { Composer, type ComposerProps } from "./Composer";
import { ListStatus, type ConnectionStatus } from "./ListStatus";
import { Timeline, type TimelineProps } from "./Timeline";

export interface ChannelViewProps
  extends Omit<ComposerProps, "channelName">, Omit<TimelineProps, "label" | "connection"> {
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
}

/** 右に出す画面。 */
export type ChannelViewName = "today" | "channel";

/** 左にデモの印と、画面と表示ユーザーの切り替え、右に「今日」か、チャンネルの会話と入力欄を置く。 */
export function ChannelView(props: ChannelViewProps) {
  const { locale, connection, offlineReason = null, channelName, viewers, viewerId, onSelectViewer } = props;
  const { messages, approvals, onApprove, onRevise, onShowLatest, onConfirmOutcome } = props;
  const { members, decideKey, onPost, canPost } = props;
  const { view, onSelectView, today, decisions, onDecide, handovers, onChangeAssignee } = props;
  const viewerName = viewers.find((viewer) => viewer.id === viewerId)?.name;
  const viewingAs = viewerName === undefined ? null : message(locale, "rail-viewing-as", { name: viewerName });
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
    <main class="pw-channel" lang={locale}>
      <div class="pw-rail">
        <DemoBanner locale={locale} />
        {channelName === null ? null : (
          <List
            label={message(locale, "rail-views")}
            items={[
              { id: "today", label: waiting === 0 ? todayLabel : `${todayLabel} ${waiting}` },
              { id: "channel", label: channelName },
            ]}
            selectedId={view}
            onSelect={(id) => onSelectView(id === "today" ? "today" : "channel")}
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
              onSelect={onSelectViewer}
            />
          </>
        )}
      </div>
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
    </main>
  );
}
