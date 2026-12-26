import { message } from "@pelway/i18n";
import { Banner, List } from "@pelway/ui";
import { Composer, type ComposerProps } from "./Composer";
import { Timeline, type TimelineProps } from "./Timeline";

export interface ChannelViewProps extends Omit<ComposerProps, "channelName">, Omit<TimelineProps, "label"> {
  connection: "connecting" | "connected" | "offline";
  /** 取得前と、チャンネルが無いときは null。 */
  channelName: string | null;
  /** 表示ユーザーとして選べる人。 */
  viewers: readonly { id: string; name: string }[];
  onSelectViewer: (id: string) => void;
}

/** 左に表示ユーザーの切り替え、右にチャンネルの会話と入力欄を置く。 */
export function ChannelView(props: ChannelViewProps) {
  const { locale, connection, channelName, viewers, viewerId, onSelectViewer } = props;
  const { messages, approvals, onApprove, onRevise, onShowLatest } = props;
  const { members, decideKey, onPost } = props;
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
          </Banner>
        )}
        {channelName === null ? null : (
          <>
            <Timeline
              locale={locale}
              label={channelName}
              messages={messages}
              viewerId={viewerId}
              approvals={approvals}
              onApprove={onApprove}
              onRevise={onRevise}
              onShowLatest={onShowLatest}
            />
            <Composer
              locale={locale}
              channelName={channelName}
              members={members}
              decideKey={decideKey}
              onPost={onPost}
            />
          </>
        )}
      </div>
    </main>
  );
}
