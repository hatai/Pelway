// main の入口（index.ts）が、画面に届く応答へ CSP を実際に付けることを確かめる。electron は偽物に差し替える。
import { afterEach, expect, mock, test } from "bun:test";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { SERVER_CONFIG_CHANNEL } from "@pelway/contracts";
import type { HeadersReceivedListener } from "./csp";

type Handler = (event: unknown) => unknown;

const registered: {
  ipc: Map<string, Handler>;
  protocol: Map<string, (request: { url: string }) => Promise<Response>>;
  headers: { urls: string[]; listener: HeadersReceivedListener }[];
  loaded: string[];
  switches: Map<string, string>;
} = { ipc: new Map(), protocol: new Map(), headers: [], loaded: [], switches: new Map() };

const app = {
  isPackaged: false,
  commandLine: {
    appendSwitch: (name: string, value: string) => void registered.switches.set(name, value),
    removeSwitch: (name: string) => void registered.switches.delete(name),
  },
  on() {},
  whenReady: () => Promise.resolve(),
  quit() {},
};

void mock.module("electron", () => ({
  app,
  BrowserWindow: class {
    loadURL(url: string) {
      registered.loaded.push(url);
      return Promise.resolve();
    }
  },
  ipcMain: { handle: (channel: string, handler: Handler) => registered.ipc.set(channel, handler) },
  net: {
    fetch: (url: string) =>
      Promise.resolve(new Response(readFileSync(fileURLToPath(url)), { headers: { "Content-Type": "text/html" } })),
  },
  shell: { openExternal: () => Promise.resolve() },
  protocol: {
    registerSchemesAsPrivileged() {},
    handle: (scheme: string, handler: (request: { url: string }) => Promise<Response>) =>
      registered.protocol.set(scheme, handler),
  },
  session: {
    defaultSession: {
      setSpellCheckerLanguages() {},
      setPermissionRequestHandler() {},
      setPermissionCheckHandler() {},
      webRequest: {
        onHeadersReceived: (filter: { urls: string[] }, listener: HeadersReceivedListener) =>
          registered.headers.push({ urls: filter.urls, listener }),
      },
    },
  },
}));

const names = ["PELWAY_SERVER_URL", "ELECTRON_RENDERER_URL", "PELWAY_CLIENT_DEBUG"] as const;
const saved = names.map((name) => [name, process.env[name]] as const);
afterEach(() => {
  for (const [name, value] of saved) {
    if (value === undefined) delete process.env[name];
    else process.env[name] = value;
  }
});

let starts = 0;

/** 入口は読み込んだときに環境変数を読むので、起動ごとに別のモジュールとして読み直す。 */
async function startMain(packaged: boolean): Promise<void> {
  registered.ipc.clear();
  registered.protocol.clear();
  registered.headers.length = 0;
  registered.loaded.length = 0;
  registered.switches = new Map([["remote-debugging-port", "9222"]]);
  process.env["PELWAY_SERVER_URL"] = "http://127.0.0.1:9999";
  process.env["ELECTRON_RENDERER_URL"] = "http://localhost:5173";
  process.env["PELWAY_CLIENT_DEBUG"] = "1";
  app.isPackaged = packaged;
  const entry = `./index.ts?packaged=${packaged}&start=${++starts}`;
  await import(entry);
  await Bun.sleep(0);
}

const POLICY = "connect-src 'self' http://127.0.0.1:9999";

test("配布版は同梱の画面を読み、その応答に、IPC で渡す接続先だけを許す CSP が付く", async () => {
  await startMain(true);
  const page = "pelway://app/index.html";
  expect(registered.loaded).toEqual([page]);
  expect(registered.headers).toEqual([]);
  const response = await registered.protocol.get("pelway")!({ url: page });
  expect(response.status).toBe(200);
  expect(response.headers.get("Content-Security-Policy")).toBe(POLICY);
  expect(registered.ipc.get(SERVER_CONFIG_CHANNEL)!({ senderFrame: { url: page } })).toEqual({
    serverUrl: "http://127.0.0.1:9999",
  });
});

test("開発版は開発サーバーの画面を読み、その応答に、IPC で渡す接続先だけを許す CSP が付く", async () => {
  await startMain(false);
  expect(registered.loaded).toEqual(["http://localhost:5173"]);
  expect(registered.headers.map(({ urls }) => urls)).toEqual([["http://localhost:5173/*"]]);
  let headers: unknown;
  registered.headers[0]!.listener({ responseHeaders: {} }, (response) => {
    headers = response.responseHeaders;
  });
  expect(headers).toEqual({ "Content-Security-Policy": [POLICY] });
  expect(registered.ipc.get(SERVER_CONFIG_CHANNEL)!({ senderFrame: { url: "http://localhost:5173/" } })).toEqual({
    serverUrl: "http://127.0.0.1:9999",
  });
});

test("デバッグポートは開発版でだけ開き、配布版では起動引数で指定されても開かない", async () => {
  await startMain(false);
  expect(registered.switches.get("remote-debugging-port")).toBe("0");
  await startMain(true);
  expect(registered.switches.has("remote-debugging-port")).toBe(false);
});
