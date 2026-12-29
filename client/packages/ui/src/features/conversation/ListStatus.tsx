/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import { Banner } from "@pelway/ui";

export type ConnectionStatus = "connecting" | "connected" | "offline";

const KEYS = {
  channels: { connected: "channels.empty", connecting: "channels.loading", offline: "channels.failed" },
  messages: { connected: "messages.empty", connecting: "messages.loading", offline: "messages.failed" },
} as const;

export interface ListStatusProps {
  locale: Locale;
  list: keyof typeof KEYS;
  connection: ConnectionStatus;
}

/** 一覧に 1 件も無いときの表示。つながっていれば空、取得の前なら読込中、つながらなければ失敗とみなす。 */
export function ListStatus({ locale, list, connection }: ListStatusProps) {
  const text = message(locale, KEYS[list][connection]);
  if (connection === "offline") return <Banner tone="danger">{text}</Banner>;
  return (
    <p class="pw-list-status" role="status">
      {text}
    </p>
  );
}
