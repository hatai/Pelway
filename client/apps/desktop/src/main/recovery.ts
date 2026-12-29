// 起動の失敗が続いたときに出す復旧の窓。壊れているのが画面の側でも出せるよう、OS のダイアログを使う。
import { message, type Locale } from "@pelway/i18n";
import type { Dialog } from "electron";

export interface RecoveryOptions {
  dialog: Pick<Dialog, "showMessageBox">;
  locale: Locale;
  userDataDir: string;
  saveDiagnostics: () => Promise<void>;
  showInFolder: (path: string) => void;
}

/** 利用者が「もう一度起動する」を選んだら true、「終了する」を選んだら false。 */
export async function showRecovery(options: RecoveryOptions): Promise<boolean> {
  const { dialog, locale, userDataDir } = options;
  for (;;) {
    const { response } = await dialog.showMessageBox({
      type: "warning",
      message: message(locale, "recovery-title"),
      detail: message(locale, "recovery-steps", { path: userDataDir }),
      buttons: [
        message(locale, "recovery-retry"),
        message(locale, "diagnostics-export"),
        message(locale, "recovery-show-data"),
        message(locale, "recovery-quit"),
      ],
      defaultId: 0,
      cancelId: 3,
      noLink: true,
    });
    if (response === 1) await options.saveDiagnostics();
    else if (response === 2) options.showInFolder(userDataDir);
    else return response === 0;
  }
}
