// main の入口。窓を 1 つ開き、同梱の画面を独自のスキームで読む（ADR 0014）。
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { initialLocale, message } from "@pelway/i18n";
import { createFileLog, createRedactor } from "@pelway/logging";
import { app, BrowserWindow, crashReporter, dialog, ipcMain, Menu, net, protocol, session, shell } from "electron";
import { resolveAppAsset } from "./app-protocol";
import { applyDevServerCsp, serverConnectPolicy, withCsp } from "./csp";
import { applyDebugPort } from "./debug-port";
import { devLocaleOverride } from "./dev-locale";
import { saveDiagnostics } from "./diagnostics";
import { registerOpenLinkIpc } from "./open-link";
import { registerPreviousExitIpc } from "./previous-exit";
import { showRecovery } from "./recovery";
import { registerServerConfigIpc } from "./server-config";
import {
  APP_ORIGIN,
  APP_SCHEME,
  allowOnlyClipboardWrite,
  disableSpellChecker,
  hardenWebContents,
  originOf,
  secureWebPreferences,
} from "./security";
import { beginStart } from "./start-attempts";
import { WINDOW_SIZE } from "./window-size";

// 開発版では electron-vite の開発サーバーが画面を出す。
const devServerUrl = app.isPackaged ? undefined : process.env.ELECTRON_RENDERER_URL;
const trustedOrigin = (devServerUrl && originOf(devServerUrl)) || APP_ORIGIN;
const rendererDir = join(import.meta.dirname, "../renderer");
const localeOverride = devLocaleOverride(process.env, app.isPackaged);
if (localeOverride !== undefined) app.commandLine.appendSwitch("lang", localeOverride);
applyDebugPort(app.commandLine, process.env, app.isPackaged);

// クラッシュダンプは手元に残すだけで、外へ送らない。
crashReporter.start({ uploadToServer: false });
const userDataDir = app.getPath("userData");
const logDir = join(userDataDir, "logs");
// 秘密（トークンなど）を読み込む処理を足すときは、使う前に redactor.register に渡す。
const redactor = createRedactor();
const isFirstInstance = app.requestSingleInstanceLock();
const log = createFileLog({
  dir: logDir,
  redactor,
  // 2 つのプロセスが同時に回すと、新しいログまで消える。2 つ目は書き足すだけにする。
  ...(isFirstInstance ? {} : { maxBytes: Number.POSITIVE_INFINITY }),
  // 開発版では端末にも、伏せた後の行を出す。
  ...(app.isPackaged ? {} : { echo: console.error }),
});
// 同じユーザーデータで 2 つ目を開いたときは記録しない。1 つ目が動いている途中の記録を、失敗と読み違えるため。
const start = isFirstInstance ? beginStart(userDataDir) : null;
const about = {
  app: app.getVersion(),
  electron: process.versions["electron"] ?? "",
  os: `${process.platform} ${process.arch}`,
};
log("info", "起動", about);
if (start?.previousUnclean) log("warn", "前回はきれいに終わらなかった");

// Monitor は記録だけをする。落ちるときの動きは Electron の既定のまま。
process.on("uncaughtExceptionMonitor", (error) => log("error", "捕まえていない例外", error));
process.on("unhandledRejection", (reason) => log("error", "捕まえていない Promise の失敗", reason));
app.on("render-process-gone", (_event, _contents, details) => {
  log("error", "画面のプロセスが終わった", details);
  start?.failed();
});
app.on("child-process-gone", (_event, details) => log("error", "子プロセスが終わった", details));
app.on("will-quit", () => {
  log("info", "終了");
  start?.exited();
});

protocol.registerSchemesAsPrivileged([
  {
    scheme: APP_SCHEME,
    privileges: { standard: true, secure: true, supportFetchAPI: true },
  },
]);

app.on("web-contents-created", (_event, contents) => hardenWebContents(contents, trustedOrigin));

function createWindow(): void {
  const window = new BrowserWindow({
    ...WINDOW_SIZE,
    // 枠を除いた大きさにしないと、3 列が並ぶ幅に足りなくなる。
    useContentSize: true,
    webPreferences: secureWebPreferences(join(import.meta.dirname, "../preload/index.cjs")),
  });
  // Windows のサインアウトや電源を切る操作では will-quit が来ない。
  window.on("session-end", () => start?.exited());
  // HTML を読めても、画面の初期化に失敗することがある。成功は、画面が描画の後に main へ聞いてきたときに記録する。
  window.loadURL(devServerUrl ?? `${APP_ORIGIN}/index.html`).then(
    () => start?.failed(),
    (error: unknown) => {
      // 読み終わる前に利用者が窓を閉じたときは、失敗ではない。
      if (window.isDestroyed()) return;
      log("error", "画面を読めなかった", error);
      start?.failed();
    },
  );
}

const locale = () => initialLocale(app.getLocale());
const exportDiagnostics = () =>
  saveDiagnostics({ dialog, locale: locale(), log, logDir, dumpDir: app.getPath("crashDumps"), redactor, about });

function addDiagnosticsMenu(): void {
  const submenu = [{ label: message(locale(), "diagnostics-export"), click: () => void exportDiagnostics() }];
  const items = Menu.getApplicationMenu()?.items ?? [];
  Menu.setApplicationMenu(
    Menu.buildFromTemplate([...items, { label: message(locale(), "diagnostics-menu"), submenu }]),
  );
}

async function main(): Promise<void> {
  await app.whenReady();
  // 既定のセッションを最初に読むこの行で、await を挟まずに辞書の一覧を空にする（動かさない）。
  disableSpellChecker(session.defaultSession);
  allowOnlyClipboardWrite(session.defaultSession, trustedOrigin);
  const connectPolicy = serverConnectPolicy(process.env);
  if (devServerUrl) applyDevServerCsp(session.defaultSession, trustedOrigin, connectPolicy);
  protocol.handle(APP_SCHEME, async (request) => {
    const file = resolveAppAsset(rendererDir, request.url);
    if (file === null) return new Response(null, { status: 404 });
    return withCsp(await net.fetch(pathToFileURL(file).toString()), connectPolicy);
  });
  // 画面はこの接続先へ直接 fetch する（ADR 0014）。上の connectPolicy と同じ設定から決める。
  registerServerConfigIpc(ipcMain, trustedOrigin, process.env);
  registerOpenLinkIpc(ipcMain, trustedOrigin, (url) => shell.openExternal(url));
  registerPreviousExitIpc(ipcMain, trustedOrigin, { isUnclean: start?.previousUnclean ?? false }, () =>
    start?.succeeded(),
  );
  addDiagnosticsMenu();
  if (start?.needsRecovery) {
    log("warn", "起動の失敗が続いたので、復旧の窓を出す");
    const showInFolder = (path: string) => shell.showItemInFolder(path);
    const options = { dialog, locale: locale(), userDataDir, saveDiagnostics: exportDiagnostics, showInFolder };
    if (!(await showRecovery(options))) return app.quit();
  }
  createWindow();
}
main().catch((error: unknown) => {
  log("error", "起動に失敗した", error);
  app.exit(1);
});

app.on("window-all-closed", () => app.quit());
