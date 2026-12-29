// main の起動手順が、画面に届く応答へ CSP を実際に付けることを確かめる。electron には偽物を渡す。
import { expect, test } from "bun:test";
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
import { startMain, type MainElectron } from "./start-main";

type Handler = (event: unknown, value?: unknown) => unknown;

interface Registered {
  ipc: Map<string, Handler>;
  protocol: Map<string, (request: { url: string }) => Promise<Response>>;
  headers: { urls: string[]; listener: HeadersReceivedListener }[];
  loaded: string[];
  switches: Map<string, string>;
  opened: string[];
  isPermitted: ((contents: null, permission: string, origin: string) => boolean) | null;
}

function fakeElectron(packaged: boolean): { electron: MainElectron; registered: Registered } {
  const registered: Registered = {
    ipc: new Map(),
    protocol: new Map(),
    headers: [],
    loaded: [],
    switches: new Map([["remote-debugging-port", "9222"]]),
    opened: [],
    isPermitted: null,
  };
  const electron: MainElectron = {
    app: {
      isPackaged: packaged,
      commandLine: {
        appendSwitch: (name: string, value: string) => void registered.switches.set(name, value),
        removeSwitch: (name: string) => void registered.switches.delete(name),
      },
      on() {},
      whenReady: () => Promise.resolve(),
      quit() {},
      getPath: (name: string) => (name === "userData" ? "/tmp/pelway-test-user-data" : `/tmp/pelway-test-${name}`),
    },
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
  };
  return { electron, registered };
}

const ENV = {
  PELWAY_SERVER_URL: "http://127.0.0.1:9999",
  ELECTRON_RENDERER_URL: "http://localhost:5173",
  PELWAY_CLIENT_DEBUG: "1",
};

async function start(packaged: boolean): Promise<Registered> {
  const { electron, registered } = fakeElectron(packaged);
  await startMain(electron, ENV);
  return registered;
}

const POLICY = "connect-src 'self' http://127.0.0.1:9999";

test("配布版は同梱の画面を読み、その応答に、IPC で渡す接続先だけを許す CSP が付く", async () => {
  const registered = await start(true);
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

test("main の起動手順はトークンの保存・読み出し・消去のチャンネルを登録する", async () => {
  const registered = await start(true);
  for (const channel of [SERVER_TOKEN_SAVE_CHANNEL, SERVER_TOKEN_LOAD_CHANNEL, SERVER_TOKEN_CLEAR_CHANNEL]) {
    expect(registered.ipc.has(channel)).toBe(true);
  }
});

test("リンクは OS のブラウザに渡し、画面の権限はクリップボードへの書き込みだけを許す", async () => {
  const registered = await start(true);
  const page = "pelway://app/index.html";
  await registered.ipc.get(OPEN_LINK_CHANNEL)?.({ senderFrame: { url: page } }, "https://example.com/a");
  expect(registered.opened).toEqual(["https://example.com/a"]);
  expect(registered.isPermitted?.(null, "clipboard-sanitized-write", page)).toBe(true);
  expect(registered.isPermitted?.(null, "clipboard-read", page)).toBe(false);
});

test("開発版は開発サーバーの画面を読み、その応答に、IPC で渡す接続先だけを許す CSP が付く", async () => {
  const registered = await start(false);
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
  const dev = await start(false);
  expect(dev.switches.get("remote-debugging-port")).toBe("0");
  const packaged = await start(true);
  expect(packaged.switches.has("remote-debugging-port")).toBe(false);
});
