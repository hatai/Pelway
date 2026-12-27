/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";

/**
 * どの画面にも出し続ける、デモの印。閉じる操作と隠す設定は作らず、文は省略せずに折り返す。
 * 三角形は「つながっていません」などの注意だけに使うので、付けない。
 */
export function DemoBanner({ locale }: { locale: Locale }) {
  return (
    <div class="pw-badge pw-tone-warning pw-demo-banner" role="note">
      {message(locale, "banner-demo-mock")}
    </div>
  );
}
