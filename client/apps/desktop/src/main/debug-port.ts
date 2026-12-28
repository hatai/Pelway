interface SwitchList {
  appendSwitch(name: string, value?: string): void;
  removeSwitch(name: string): void;
}

/**
 * デバッグポート（CDP）を開くかを決める。Electron が起動引数を読む前（app の ready より前）に呼ぶ。
 * 起動引数で指定されたポートはいつも消し、開発版で PELWAY_CLIENT_DEBUG=1 のときだけ開き直す。
 * パイプは起動した親プロセスだけが使える口で、E2E の道具がこれで画面を動かす。パッケージにしていない版で
 * PELWAY_CLIENT_DEBUG=pipe のときだけ残し、ほかは消す。
 */
export function applyDebugPort(
  commandLine: SwitchList,
  env: Readonly<Record<string, string | undefined>>,
  isPackaged: boolean,
): void {
  commandLine.removeSwitch("remote-debugging-port");
  if (isPackaged || env["PELWAY_CLIENT_DEBUG"] !== "pipe") commandLine.removeSwitch("remote-debugging-pipe");
  // 0 は空きポートの意味。決まったポートはユーザーデータの DevToolsActivePort に書かれ、dev-drive.ts が読む。
  if (!isPackaged && env["PELWAY_CLIENT_DEBUG"] === "1") commandLine.appendSwitch("remote-debugging-port", "0");
}
