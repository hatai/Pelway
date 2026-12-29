// main の入口。窓を 1 つ開き、同梱の画面を独自のスキームで読む（ADR 0014）。
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { app, BrowserWindow, ipcMain, net, protocol, safeStorage, session, shell } from "electron";
import { resolveAppAsset } from "./app-protocol";
import { applyDevServerCsp, serverConnectPolicy, withCsp } from "./csp";
import { applyDebugPort } from "./debug-port";
import { devLocaleOverride } from "./dev-locale";
import { registerOpenLinkIpc } from "./open-link";
import { registerServerConfigIpc } from "./server-config";
import { createServerTokenStore, registerServerTokenIpc } from "./server-token";
import {
  APP_ORIGIN,
  APP_SCHEME,
  allowOnlyClipboardWrite,
  disableSpellChecker,
  hardenWebContents,
  originOf,
  secureWebPreferences,
} from "./security";
import { WINDOW_SIZE } from "./window-size";

// 開発版では electron-vite の開発サーバーが画面を出す。
const devServerUrl = app.isPackaged ? undefined : process.env.ELECTRON_RENDERER_URL;
const trustedOrigin = (devServerUrl && originOf(devServerUrl)) || APP_ORIGIN;
const rendererDir = join(import.meta.dirname, "../renderer");
const localeOverride = devLocaleOverride(process.env, app.isPackaged);
if (localeOverride !== undefined) app.commandLine.appendSwitch("lang", localeOverride);
applyDebugPort(app.commandLine, process.env, app.isPackaged);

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

app.whenReady().then(() => {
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
  registerServerTokenIpc(ipcMain, trustedOrigin, createServerTokenStore(app.getPath("userData"), safeStorage));
  createWindow();
});

app.on("window-all-closed", () => app.quit());
