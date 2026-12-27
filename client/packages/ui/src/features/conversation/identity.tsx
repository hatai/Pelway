/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";

/** 人は名前の頭文字の丸、人以外は「AI」の角丸四角。名前の横に出すので、読み上げには含めない。 */
export function Avatar({ name, isAi, locale }: { name: string; isAi: boolean; locale: Locale }) {
  return (
    <span class={["pw-avatar", isAi ? "pw-avatar-ai" : "pw-avatar-human"]} aria-hidden="true">
      {isAi ? message(locale, "ai-badge") : Array.from(name)[0]}
    </span>
  );
}

/** 人でない参加者の名前の直後に必ず付ける印。 */
export function AiBadge({ locale }: { locale: Locale }) {
  return (
    <span class="pw-ai-badge" role="img" aria-label={message(locale, "ai-bot-label")}>
      {message(locale, "ai-badge")}
    </span>
  );
}
