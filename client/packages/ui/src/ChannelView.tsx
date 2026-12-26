import { message, type Locale } from "@pelway/i18n";
import { useState } from "octane";
import { Button } from "./Button";
import { Banner } from "./feedback";
import { List } from "./List";
import { TextInput } from "./TextInput";

export interface ChannelViewProps {
  locale: Locale;
  connection: "connecting" | "connected" | "offline";
  /** 取得前と、チャンネルが無いときは null。 */
  channelName: string | null;
  /** 表示ユーザーとして選べる人。 */
  viewers: readonly { id: string; name: string }[];
  viewerId: string;
  messages: readonly { id: string; author: string; body: string }[];
  onSelectViewer: (id: string) => void;
  /** 投稿がサーバーに保存されたら true。false なら入力を残す。 */
  onPost: (body: string) => Promise<boolean>;
}

/** チャンネルの会話と入力欄。タイムラインの作り込みは会話の画面（Issue 820）で行う。 */
export function ChannelView(props: ChannelViewProps) {
  const { locale, connection, channelName, viewers, viewerId, messages, onSelectViewer, onPost } = props;
  const [draft, setDraft] = useState("");
  const [posting, setPosting] = useState(false);
  const [failed, setFailed] = useState(false);
  const viewerName = viewers.find((viewer) => viewer.id === viewerId)?.name;
  const canPost = channelName !== null && !posting && draft.trim() !== "";

  const submit = async (event: { preventDefault: () => void }) => {
    event.preventDefault();
    if (!canPost) return;
    setPosting(true);
    const saved = await onPost(draft);
    setPosting(false);
    setFailed(!saved);
    if (saved) setDraft("");
  };

  return (
    <main lang={locale}>
      <h1>{channelName ?? message(locale, "app-name")}</h1>
      {connection === "connected" ? null : (
        <Banner tone={connection === "offline" ? "warning" : "info"}>
          {message(locale, connection === "offline" ? "connection.offline" : "connection.connecting")}
        </Banner>
      )}
      {viewerName === undefined ? null : (
        <List
          label={message(locale, "rail-viewing-as", { name: viewerName })}
          items={viewers.map(({ id, name }) => ({ id, label: name }))}
          selectedId={viewerId}
          onSelect={onSelectViewer}
        />
      )}
      <ol>
        {messages.map(({ id, author, body }) => (
          <li key={id}>
            <strong>{author}</strong> <span>{body}</span>
          </li>
        ))}
      </ol>
      {channelName === null ? null : (
        <form onSubmit={submit}>
          <TextInput
            id="channel-compose"
            label={message(locale, "channel.compose")}
            value={draft}
            disabled={posting}
            onValueChange={setDraft}
          />
          {failed ? <Banner tone="danger">{message(locale, "channel.post-failed")}</Banner> : null}
          <Button type="submit" disabled={!canPost}>
            {message(locale, "channel.post")}
          </Button>
        </form>
      )}
    </main>
  );
}
