// 画面の文言（ja・en）を置く（ADR 0014）。Slint 版の文言の移設は #754。
// 通信の結線（Issue 333）で使う固定文言は text で引ける。ja と en でキーを揃える（index.test.ts が確かめる）。
import { messages } from "./messages";

export { messages } from "./messages";

export const locales = ["ja", "en"] as const;
export type Locale = (typeof locales)[number];
export type MessageKey = keyof (typeof messages)["ja"];
export type MessageValues = Readonly<Record<string, string | number>>;

const PLACEHOLDER = /\{\s*\$([A-Za-z][A-Za-z0-9_-]*)\s*\}/g;

export function initialLocale(languageTag: string): Locale {
  const primary = languageTag.split(/[-_]/)[0]?.toLowerCase() ?? "";
  return primary === "ja" ? "ja" : "en";
}

export function message(locale: Locale, key: MessageKey, values: MessageValues = {}): string {
  const template: string = messages[locale][key];
  const missing = new Set<string>();
  const text = template.replace(PLACEHOLDER, (match, name: string) => {
    const value = values[name];
    if (value === undefined) {
      missing.add(name);
      return match;
    }
    return String(value);
  });
  if (missing.size > 0) {
    throw new Error(`${key} の変数が足りません: ${[...missing].sort().join(", ")}`);
  }
  return text;
}

export function text(locale: Locale, key: MessageKey): string {
  return message(locale, key);
}
