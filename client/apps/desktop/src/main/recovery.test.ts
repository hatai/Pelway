import { expect, test } from "bun:test";
import { message } from "@pelway/i18n";
import type { MessageBoxOptions } from "electron";
import { showRecovery } from "./recovery";

/** answers の文言のボタンを順に押す。 */
async function recover(...answers: Parameters<typeof message>[1][]) {
  const shown: MessageBoxOptions[] = [];
  const done: string[] = [];
  const isRetry = await showRecovery({
    dialog: {
      showMessageBox: (async (options: MessageBoxOptions) => {
        shown.push(options);
        return { response: options.buttons!.indexOf(message("ja", answers.shift()!)), checkboxChecked: false };
      }) as Electron.Dialog["showMessageBox"],
    },
    locale: "ja",
    userDataDir: "/home/tanaka/pelway",
    saveDiagnostics: async () => void done.push("診断情報"),
    showInFolder: (path) => void done.push(path),
  });
  return { shown, done, isRetry };
}

test("ユーザーデータを退避する手順と場所を出し、もう一度起動するか終了するかを返す", async () => {
  const { shown, isRetry } = await recover("recovery-retry");
  expect(shown[0]?.detail).toContain("退避");
  expect(shown[0]?.detail).toContain("/home/tanaka/pelway");
  expect(isRetry).toBe(true);
  expect((await recover("recovery-quit")).isRetry).toBe(false);
  expect(shown[0]?.buttons?.[shown[0].cancelId!]).toBe(message("ja", "recovery-quit"));
});

test("診断情報の書き出しとフォルダの表示の後は、手順の窓に戻る", async () => {
  const { shown, done } = await recover("diagnostics-export", "recovery-show-data", "recovery-quit");
  expect(done).toEqual(["診断情報", "/home/tanaka/pelway"]);
  expect(shown).toHaveLength(3);
});
