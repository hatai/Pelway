// main の入口（index.ts）が、画面に届く応答へ CSP を実際に付けることを確かめる。electron は偽物に差し替える。
import { afterEach, expect, mock, test } from "bun:test";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import {
  OPEN_LINK_CHANNEL,
  SERVER_CONFIG_CHANNEL,
  SERVER_TOKEN_CLEAR_CHANNEL,
  SERVER_TOKEN_LOAD_CHANNEL,
  SERVER_TOKEN_SAVE_CHANNEL,
} from "@pelway/contracts";
import type { HeadersReceivedListener } from "./csp";

type Handler = (event: unknown, value?: unknown) => unknown;

const registered: {
  ipc: Map<string, Handler>;
  protocol: Map<string, (request: { url: string }) => Promise<Response>>;
  headers: { urls: string[]; listener: HeadersReceivedListener }[];
  loaded: string[];
  switches: Map<string, string>;
  opened: string[];
  isPermitted: ((contents: null, permission: string, origin: string) => boolean) | null;
} = {
  ipc: new Map(),
  protocol: new Map(),
  headers: [],
  loaded: [],
  switches: new Map(),
  opened: [],
  isPermitted: null,
};

const app = {
  isPackaged: false,
  commandLine: {
    appendSwitch: (name: string, value: string) => void registered.switches.set(name, value),
    removeSwitch: (name: string) => void registered.switches.delete(name),
  },
  on() {},
  whenReady: () => Promise.resolve(),
  quit() {},
  getPath: (name: string) => (name === "userData" ? "/tmp/pelway-test-user-data" : `/tmp/pelway-test-${name}`),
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
  safeStorage: {
    isEncryptionAvailable: () => true,
    encryptString: (text: string) => Buffer.from(text, "utf8"),
    decryptString: (encrypted: Buffer) => encrypted.toString("utf8"),
  },
  shell: { openExternal: async (url: string) => void registered.opened.push(url) },
  protocol: {
    registerSchemesAsPrivileged() {},
    handle: (scheme: string, handler: (request: { url: string }) => Promise<Response>) =>
      registered.protocol.set(scheme, handler),
  },
  session: {
    defaultSession: {
      setSpellCheckerLanguages() {},
      setPermissionRequestHandler() {},
      setPermissionCheckHandler: (check: typeof registered.isPermitted) => (registered.isPermitted = check),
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

test("main の入口はトークンの保存・読み出し・消去のチャンネルを登録する", async () => {
  await startMain(true);
  for (const channel of [SERVER_TOKEN_SAVE_CHANNEL, SERVER_TOKEN_LOAD_CHANNEL, SERVER_TOKEN_CLEAR_CHANNEL]) {
    expect(registered.ipc.has(channel)).toBe(true);
  }
});

test("リンクは OS のブラウザに渡し、画面の権限はクリップボードへの書き込みだけを許す", async () => {
  await startMain(true);
  const page = "pelway://app/index.html";
  await registered.ipc.get(OPEN_LINK_CHANNEL)?.({ senderFrame: { url: page } }, "https://example.com/a");
  expect(registered.opened).toEqual(["https://example.com/a"]);
  expect(registered.isPermitted?.(null, "clipboard-sanitized-write", page)).toBe(true);
  expect(registered.isPermitted?.(null, "clipboard-read", page)).toBe(false);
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
