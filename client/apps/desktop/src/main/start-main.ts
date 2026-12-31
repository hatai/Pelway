// main の起動手順。electron の実体は引数で受け取るので、試験はモジュールを差し替えずに偽物を渡せる。
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import {
  OPEN_LINK_CHANNEL,
  PREVIOUS_EXIT_CHANNEL,
  SERVER_CONFIG_CHANNEL,
  SERVER_TOKEN_CLEAR_CHANNEL,
  SERVER_TOKEN_LOAD_CHANNEL,
  SERVER_TOKEN_SAVE_CHANNEL,
  UPDATE_CHANNEL,
} from "@pelway/contracts";
import { initialLocale, message } from "@pelway/i18n";
import { createFileLog, createRedactor } from "@pelway/logging";
import type { Menu } from "electron";
import { resolveAppAsset } from "./app-protocol";
import { applyDevServerCsp, serverConnectPolicy, withCsp } from "./csp";
import { applyDebugPort } from "./debug-port";
import { devLocaleOverride } from "./dev-locale";
import { saveDiagnostics, type SaveDiagnosticsOptions } from "./diagnostics";
import { registerDeclaredIpcHandlers } from "./ipc-registration";
import { registerOpenLinkIpc } from "./open-link";
import { registerPreviousExitIpc } from "./previous-exit";
import { showRecovery, type RecoveryOptions } from "./recovery";
import {
  APP_ORIGIN,
  APP_SCHEME,
  allowOnlyClipboardWrite,
  disableSpellChecker,
  hardenWebContents,
  originOf,
  secureWebPreferences,
} from "./security";
import { registerServerConfigIpc, type EnvLike, type IpcMainLike } from "./server-config";
import {
  createServerTokenStore,
  registerServerTokenClearIpc,
  registerServerTokenLoadIpc,
  registerServerTokenSaveIpc,
  type SafeStorageLike,
} from "./server-token";
import { beginStart } from "./start-attempts";
import { registerUpdateIpc, startUpdate, type LoadedUpdater } from "./updater";
import { windowIcon } from "./window-icon";
import { WINDOW_SIZE } from "./window-size";

interface CommandLineSwitches {
  appendSwitch(name: string, value?: string): void;
  removeSwitch(name: string): void;
  hasSwitch(name: string): boolean;
}

interface AppLike {
  isPackaged: boolean;
  commandLine: CommandLineSwitches;
  on(event: string, listener: (...args: never[]) => void): void;
  whenReady(): Promise<void>;
  quit(): void;
  exit(code: number): void;
  getPath(name: "userData" | "crashDumps"): string;
  getVersion(): string;
  getLocale(): string;
  requestSingleInstanceLock(): boolean;
  /** macOS だけにある。 */
  dock?: { setIcon(path: string): void } | undefined;
}

interface BrowserWindowLike {
  on(event: "session-end", listener: () => void): unknown;
  isDestroyed(): boolean;
  loadURL(url: string): Promise<void>;
}

type BrowserWindowConstructor = new (options: Record<string, unknown>) => BrowserWindowLike;

interface NetLike {
  fetch(url: string): Promise<Response>;
}

interface ProtocolLike {
  registerSchemesAsPrivileged(schemes: unknown[]): void;
  handle(scheme: string, handler: (request: { url: string }) => Promise<Response>): void;
}

interface SessionLike {
  setSpellCheckerLanguages(languages: string[]): void;
  setPermissionRequestHandler(
    listener: (
      webContents: unknown,
      permission: string,
      callback: (allowed: boolean) => void,
      details: { requestingUrl?: string },
    ) => void,
  ): void;
  setPermissionCheckHandler(
    listener: (webContents: unknown, permission: string, requestingOrigin: string) => boolean,
  ): void;
  webRequest: {
    onHeadersReceived(
      filter: { urls: string[] },
      listener: (
        details: { responseHeaders?: Record<string, string | string[]> },
        callback: (response: { responseHeaders: Record<string, string | string[]> }) => void,
      ) => void,
    ): void;
  };
}

interface ShellLike {
  openExternal(url: string): Promise<void>;
  showItemInFolder(path: string): void;
}

export interface MainElectron {
  app: AppLike;
  BrowserWindow: BrowserWindowConstructor;
  crashReporter: { start(options: { uploadToServer: boolean }): void };
  dialog: RecoveryOptions["dialog"] & SaveDiagnosticsOptions["dialog"];
  ipcMain: IpcMainLike;
  Menu: Pick<typeof Menu, "getApplicationMenu" | "setApplicationMenu" | "buildFromTemplate">;
  net: NetLike;
  protocol: ProtocolLike;
  safeStorage: SafeStorageLike;
  session: { defaultSession: SessionLike };
  shell: ShellLike;
}

/** HTML を読み終えてから、画面が描画を終えて main に聞いてくるまでに待つ時間。 */
const RENDER_GRACE_MS = 2000;

/**
 * 窓を 1 つ開き、同梱の画面を独自のスキームで読む（ADR 0014）。返す Promise は `app.whenReady()` の後の登録まで終わる。
 * 製品の入口では待たず、試験では待って登録済みのハンドラを確かめる。
 */
export function startMain(electron: MainElectron, env: EnvLike, loadUpdater: () => LoadedUpdater): Promise<void> {
  const { app, BrowserWindow, crashReporter, dialog, ipcMain, Menu, net, protocol, safeStorage, session, shell } =
    electron;
  // 開発版では electron-vite の開発サーバーが画面を出す。
  const devServerUrl = app.isPackaged ? undefined : env["ELECTRON_RENDERER_URL"];
  const trustedOrigin = (devServerUrl && originOf(devServerUrl)) || APP_ORIGIN;
  const rendererDir = join(import.meta.dirname, "../renderer");
  const icon = windowIcon(import.meta.dirname, app.isPackaged);
  const localeOverride = devLocaleOverride(env, app.isPackaged);
  if (localeOverride !== undefined) app.commandLine.appendSwitch("lang", localeOverride);
  applyDebugPort(app.commandLine, env, app.isPackaged);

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
      icon,
      webPreferences: secureWebPreferences(join(import.meta.dirname, "../preload/index.cjs")),
    });
    // Windows のサインアウトや電源を切る操作では will-quit が来ない。
    window.on("session-end", () => start?.exited());
    // HTML を読めても、画面の初期化に失敗することがある。成功は、画面が描画の後に main へ聞いてきたときに記録する。
    // 読み終えてすぐ利用者が閉じたときは失敗ではないので、聞いてくるのを少し待ってから失敗とみなす。
    window.loadURL(devServerUrl ?? `${APP_ORIGIN}/index.html`).then(
      () => void setTimeout(() => start?.failed(), RENDER_GRACE_MS),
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

  const ready = app.whenReady().then(async () => {
    // electron-builder の AppImage は、ユーザー名前空間が使えない Linux で黙って --no-sandbox を付ける。
    // webPreferences の sandbox: true より強いので、配布版では画面を開かずに終わる（ADR 0014 の「Electron のセキュリティの既定」#4）。
    if (app.isPackaged && app.commandLine.hasSwitch("no-sandbox")) {
      log("error", "サンドボックスが切られているので起動しない");
      const [text, detail] = [message(locale(), "sandbox-title"), message(locale(), "sandbox-steps")];
      await dialog.showMessageBox({
        type: "error",
        message: text,
        detail,
        buttons: [message(locale(), "recovery-quit")],
      });
      return app.quit();
    }
    // 既定のセッションを最初に読むこの行で、await を挟まずに辞書の一覧を空にする（動かさない）。
    disableSpellChecker(session.defaultSession);
    allowOnlyClipboardWrite(session.defaultSession, trustedOrigin);
    const connectPolicy = serverConnectPolicy(env);
    if (devServerUrl) applyDevServerCsp(session.defaultSession, trustedOrigin, connectPolicy);
    protocol.handle(APP_SCHEME, async (request) => {
      const file = resolveAppAsset(rendererDir, request.url);
      if (file === null) return new Response(null, { status: 404 });
      return withCsp(await net.fetch(pathToFileURL(file).toString()), connectPolicy);
    });
    // 画面はこの接続先へ直接 fetch する（ADR 0014）。上の connectPolicy と同じ設定から決める。
    // 画面を出せない版からも直した版へ更新できるように、復旧の窓や画面より先に始める。
    // 2 つ目のプロセスは、1 つ目と同じ場所へ取って入れ替えようとするので、確かめない。
    const update = startUpdate(
      { isPackaged: app.isPackaged && isFirstInstance, platform: process.platform },
      loadUpdater,
      log,
    );
    const tokenStore = createServerTokenStore(userDataDir, safeStorage);
    registerDeclaredIpcHandlers({
      [SERVER_CONFIG_CHANNEL]: () => registerServerConfigIpc(ipcMain, trustedOrigin, env),
      [OPEN_LINK_CHANNEL]: () => registerOpenLinkIpc(ipcMain, trustedOrigin, (url) => shell.openExternal(url)),
      [PREVIOUS_EXIT_CHANNEL]: () =>
        registerPreviousExitIpc(ipcMain, trustedOrigin, { isUnclean: start?.previousUnclean ?? false }, () =>
          start?.succeeded(),
        ),
      [UPDATE_CHANNEL]: () => registerUpdateIpc(ipcMain, trustedOrigin, update),
      [SERVER_TOKEN_SAVE_CHANNEL]: () => registerServerTokenSaveIpc(ipcMain, trustedOrigin, tokenStore, redactor),
      [SERVER_TOKEN_LOAD_CHANNEL]: () => registerServerTokenLoadIpc(ipcMain, trustedOrigin, tokenStore, redactor),
      [SERVER_TOKEN_CLEAR_CHANNEL]: () => registerServerTokenClearIpc(ipcMain, trustedOrigin, tokenStore),
    });
    addDiagnosticsMenu();
    if (start?.needsRecovery) {
      log("warn", "起動の失敗が続いたので、復旧の窓を出す");
      const showInFolder = (path: string) => shell.showItemInFolder(path);
      const options = { dialog, locale: locale(), userDataDir, saveDiagnostics: exportDiagnostics, showInFolder };
      if (!(await showRecovery(options))) return app.quit();
    }
    // macOS は窓のアイコンを使わない。配布版のアプリのアイコンは electron-builder が付ける。
    if (!app.isPackaged) app.dock?.setIcon(icon);
    createWindow();
  });

  app.on("window-all-closed", () => app.quit());
  return ready.catch((error: unknown) => {
    log("error", "起動に失敗した", error);
    app.exit(1);
  });
}
