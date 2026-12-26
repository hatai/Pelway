interface SwitchList {
  appendSwitch(name: string, value?: string): void;
  removeSwitch(name: string): void;
}

/**
 * デバッグポート（CDP）を開くかを決める。Electron が起動引数を読む前（app の ready より前）に呼ぶ。
 * 起動引数で指定された口はいつも消し、開発版で PELWAY_CLIENT_DEBUG=1 のときだけ開き直す。
 */
export function applyDebugPort(
  commandLine: SwitchList,
  env: Readonly<Record<string, string | undefined>>,
  isPackaged: boolean,
): void {
  commandLine.removeSwitch("remote-debugging-port");
  commandLine.removeSwitch("remote-debugging-pipe");
  // 0 は空きポートの意味。決まったポートはユーザーデータの DevToolsActivePort に書かれ、dev-drive.ts が読む。
  if (!isPackaged && env["PELWAY_CLIENT_DEBUG"] === "1") commandLine.appendSwitch("remote-debugging-port", "0");
}
