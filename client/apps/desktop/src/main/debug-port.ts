interface SwitchList {
  appendSwitch(name: string, value?: string): void;
  removeSwitch(name: string): void;
}

/**
 * デバッグポート（CDP）を開くかを決める。Electron が起動引数を読む前（app の ready より前）に呼ぶ。
 * 配布版では、利用者やほかのプログラムが起動引数で開こうとしても消す。
 */
export function applyDebugPort(
  commandLine: SwitchList,
  env: Readonly<Record<string, string | undefined>>,
  isPackaged: boolean,
): void {
  if (isPackaged) {
    commandLine.removeSwitch("remote-debugging-port");
    commandLine.removeSwitch("remote-debugging-pipe");
    return;
  }
  // 0 は空きポートの意味。決まったポートはユーザーデータの DevToolsActivePort に書かれ、dev-drive.ts が読む。
  if (env["PELWAY_CLIENT_DEBUG"] === "1") commandLine.appendSwitch("remote-debugging-port", "0");
}
