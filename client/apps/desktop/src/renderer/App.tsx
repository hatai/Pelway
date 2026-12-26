import { useInvokeState } from "@octanejs/electron";
import { SERVER_CONFIG_CHANNEL, type FetchLike, type ServerConfig } from "@pelway/contracts";
import { initialLocale, type Locale } from "@pelway/i18n";
import { ChannelView } from "@pelway/ui";
import { useLiveSession } from "./useLiveSession";

export interface AppProps {
  locale?: Locale;
  /** 試験で偽のサーバーにつなぐときに渡す。 */
  fetch?: FetchLike;
}

const browserFetch: FetchLike = (input, init) => globalThis.fetch(input, init);

export function App({ locale = initialLocale(navigator.language), fetch = browserFetch }: AppProps = {}) {
  const config = useInvokeState<ServerConfig>(SERVER_CONFIG_CHANNEL);
  const live = useLiveSession(config.data?.serverUrl ?? null, fetch);
  const members = live.channel?.members ?? [];
  const nameOf = (id: string) => members.find((member) => member.member_id === id)?.display_name ?? id;
  return (
    <ChannelView
      locale={locale}
      connection={config.status === "error" ? "offline" : live.connection}
      channelName={live.channel?.name ?? null}
      viewers={members
        .filter((member) => member.member_kind === "human")
        .map((member) => ({ id: member.member_id, name: member.display_name }))}
      viewerId={live.actorId}
      messages={live.messages.map(({ message_id, author_id, body }) => ({
        id: message_id,
        author: nameOf(author_id),
        body,
      }))}
      onSelectViewer={live.switchActor}
      onPost={live.post}
    />
  );
}
