/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";

export interface DemoBannerProps {
  locale: Locale;
  /** AI Bot が LLM を呼ばず、決まった応答を返しているか。 */
  isScriptMode: boolean;
}

/**
 * どの画面にも出し続ける、デモの印。台本モードの間は、その印を並べる。閉じる操作と隠す設定は作らず、文は省略せずに折り返す。
 * 三角形は「つながっていません」などの注意だけに使うので、付けない。
 */
export function DemoBanner({ locale, isScriptMode }: DemoBannerProps) {
  return (
    <div class="pw-demo-banner" role="note">
      <span class="pw-badge pw-tone-warning">{message(locale, "banner-demo-mock")}</span>
      {isScriptMode ? <span class="pw-badge pw-tone-warning">{message(locale, "banner-script-mode")}</span> : null}
    </div>
  );
}
