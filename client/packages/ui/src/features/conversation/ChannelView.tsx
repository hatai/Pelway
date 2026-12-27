/** @jsxImportSource octane */
import { message } from "@pelway/i18n";
import { Banner, List } from "@pelway/ui";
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
}

/** 左に表示ユーザーの切り替え、右にチャンネルの会話と入力欄を置く。 */
export function ChannelView(props: ChannelViewProps) {
  const { locale, connection, offlineReason = null, channelName, viewers, viewerId, onSelectViewer } = props;
  const { messages, approvals, onApprove, onRevise, onShowLatest, onConfirmOutcome } = props;
  const { members, decideKey, onPost, canPost } = props;
  const viewerName = viewers.find((viewer) => viewer.id === viewerId)?.name;
  const viewingAs = viewerName === undefined ? null : message(locale, "rail-viewing-as", { name: viewerName });

  return (
    <main class="pw-channel" lang={locale}>
      <div class="pw-rail">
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
      <div class="pw-conversation">
        <h1 class="pw-conversation-title">{channelName ?? message(locale, "app-name")}</h1>
        {connection === "connected" ? null : (
          <Banner tone={connection === "offline" ? "warning" : "info"}>
            {message(locale, connection === "offline" ? "connection.offline" : "connection.connecting")}
            {connection === "offline" && offlineReason !== null ? <div>{offlineReason}</div> : null}
          </Banner>
        )}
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
