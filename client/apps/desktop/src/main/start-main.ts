// main の起動手順。electron の実体は引数で受け取るので、試験はモジュールを差し替えずに偽物を渡せる。
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { resolveAppAsset } from "./app-protocol";
import { applyDevServerCsp, serverConnectPolicy, withCsp } from "./csp";
import { applyDebugPort } from "./debug-port";
import { devLocaleOverride } from "./dev-locale";
import { registerOpenLinkIpc } from "./open-link";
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
import { createServerTokenStore, registerServerTokenIpc, type SafeStorageLike } from "./server-token";
import { WINDOW_SIZE } from "./window-size";

interface CommandLineSwitches {
  appendSwitch(name: string, value?: string): void;
  removeSwitch(name: string): void;
}

interface AppLike {
  isPackaged: boolean;
  commandLine: CommandLineSwitches;
  getPath(name: string): string;
  on(event: string, listener: (...args: never[]) => void): void;
  whenReady(): Promise<void>;
  quit(): void;
}

interface BrowserWindowLike {
  loadURL(url: string): unknown;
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
}

export interface MainElectron {
  app: AppLike;
  BrowserWindow: BrowserWindowConstructor;
  ipcMain: IpcMainLike;
  net: NetLike;
  protocol: ProtocolLike;
  safeStorage: SafeStorageLike;
  session: { defaultSession: SessionLike };
  shell: ShellLike;
}

/**
 * 窓を 1 つ開き、同梱の画面を独自のスキームで読む（ADR 0014）。返す Promise は `app.whenReady()` の後の登録まで終わる。
 * 製品の入口では待たず、試験では待って登録済みのハンドラを確かめる。
 */
export function startMain(electron: MainElectron, env: EnvLike): Promise<void> {
  const { app, BrowserWindow, ipcMain, net, protocol, safeStorage, session, shell } = electron;
  // 開発版では electron-vite の開発サーバーが画面を出す。
  const devServerUrl = app.isPackaged ? undefined : env["ELECTRON_RENDERER_URL"];
  const trustedOrigin = (devServerUrl && originOf(devServerUrl)) || APP_ORIGIN;
  const rendererDir = join(import.meta.dirname, "../renderer");
  const localeOverride = devLocaleOverride(env, app.isPackaged);
  if (localeOverride !== undefined) app.commandLine.appendSwitch("lang", localeOverride);
  applyDebugPort(app.commandLine, env, app.isPackaged);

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
    void window.loadURL(devServerUrl ?? `${APP_ORIGIN}/index.html`);
  }

  const ready = app.whenReady().then(() => {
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
    registerServerConfigIpc(ipcMain, trustedOrigin, env);
    registerOpenLinkIpc(ipcMain, trustedOrigin, (url) => shell.openExternal(url));
    registerServerTokenIpc(ipcMain, trustedOrigin, createServerTokenStore(app.getPath("userData"), safeStorage));
    createWindow();
  });

  app.on("window-all-closed", () => app.quit());
  return ready;
}
