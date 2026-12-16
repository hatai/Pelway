// 画面の文言（ja・en）を置く（ADR 0014）。Slint 版の文言の移設は #754。
// ここには通信の結線（Issue 333）で使う分だけを置く。ja と en でキーを揃える（index.test.ts が確かめる）。
export const messages = {
  ja: {
    "connection.offline": "つながっていません",
    "channel.compose": "メッセージ",
    "channel.post": "投稿",
  },
  en: {
    "connection.offline": "Not connected",
    "channel.compose": "Message",
    "channel.post": "Post",
  },
} as const;

export type Locale = keyof typeof messages;
export type MessageKey = keyof (typeof messages)[Locale];

export function text(locale: Locale, key: MessageKey): string {
  return messages[locale][key];
}
