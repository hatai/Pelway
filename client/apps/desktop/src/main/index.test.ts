// main の入口（index.ts）が、画面に届く応答へ CSP を実際に付けることを確かめる。electron は偽物に差し替える。
import { afterEach, expect, mock, spyOn, test } from "bun:test";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { OPEN_LINK_CHANNEL, PREVIOUS_EXIT_CHANNEL, SERVER_CONFIG_CHANNEL } from "@pelway/contracts";
import { message } from "@pelway/i18n";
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
  crashReporter: unknown[];
  events: Map<string, () => void>;
  dialogs: string[];
  exits: string[];
} = {
  ipc: new Map(),
  protocol: new Map(),
  headers: [],
  loaded: [],
  switches: new Map(),
  opened: [],
  isPermitted: null,
  crashReporter: [],
  events: new Map(),
  dialogs: [],
  exits: [],
};

const userDataDir = mkdtempSync(join(tmpdir(), "pelway-main-"));
const startRecord = join(userDataDir, "start-attempts.json");
/** 復旧の窓で押すボタン。 */
let recoveryAnswer: "recovery-retry" | "recovery-quit" = "recovery-retry";
let canLoadPage = true;
/** false なら、HTML は読めても、画面の初期化が前回の終わり方を聞くところまで進まない。 */
let canRender = true;
let isFirstInstance = true;

const app = {
  isPackaged: false,
  commandLine: {
    appendSwitch: (name: string, value: string) => void registered.switches.set(name, value),
    removeSwitch: (name: string) => void registered.switches.delete(name),
  },
  on: (event: string, listener: () => void) => void registered.events.set(event, listener),
  whenReady: () => Promise.resolve(),
  quit: () => void registered.exits.push("quit"),
  exit: () => void registered.exits.push("exit"),
  getPath: (name: string) => (name === "userData" ? userDataDir : join(userDataDir, name)),
  getVersion: () => "0.0.0",
  getLocale: () => "ja",
  requestSingleInstanceLock: () => isFirstInstance,
};

void mock.module("electron", () => ({
  app,
  BrowserWindow: class {
    on() {}
    isDestroyed() {
      return false;
    }
    loadURL(url: string) {
      registered.loaded.push(url);
      return canLoadPage ? Promise.resolve() : Promise.reject(new Error("ERR_FAILED"));
    }
  },
  crashReporter: { start: (options: unknown) => void registered.crashReporter.push(options) },
  dialog: {
    showMessageBox: async (box: { message: string; buttons: string[] }) => {
      registered.dialogs.push(box.message);
      return { response: box.buttons.indexOf(message("ja", recoveryAnswer)) };
    },
  },
  ipcMain: { handle: (channel: string, handler: Handler) => registered.ipc.set(channel, handler) },
  net: {
    fetch: (url: string) =>
      Promise.resolve(new Response(readFileSync(fileURLToPath(url)), { headers: { "Content-Type": "text/html" } })),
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
  canLoadPage = true;
  canRender = true;
  isFirstInstance = true;
  rmSync(userDataDir, { recursive: true, force: true });
  mkdirSync(userDataDir);
});

let starts = 0;
/** 起動の中で入口が掛けたタイマー。時間が来たことにするときに、試験から呼ぶ。 */
let timers: (() => void)[] = [];
/** 画面が最後の起動で受け取った、前回の終わり方。 */
let reported: unknown;
const PAGE = "pelway://app/index.html";
const previousExit = () =>
  registered.ipc.get(PREVIOUS_EXIT_CHANNEL)!({
    senderFrame: { url: app.isPackaged ? PAGE : "http://localhost:5173/" },
  });

/** 入口は読み込んだときに環境変数を読むので、起動ごとに別のモジュールとして読み直す。 */
async function startMain(packaged: boolean): Promise<void> {
  registered.ipc.clear();
  registered.protocol.clear();
  registered.headers.length = 0;
  registered.loaded.length = 0;
  registered.dialogs.length = 0;
  registered.exits.length = 0;
  registered.switches = new Map([["remote-debugging-port", "9222"]]);
  process.env["PELWAY_SERVER_URL"] = "http://127.0.0.1:9999";
  process.env["ELECTRON_RENDERER_URL"] = "http://localhost:5173";
  process.env["PELWAY_CLIENT_DEBUG"] = "1";
  app.isPackaged = packaged;
  const entry = `./index.ts?packaged=${packaged}&start=${++starts}`;
  // 入口は process へ記録のハンドラを足す。試験のプロセスの失敗を、それに飲み込ませない。
  const processOn = spyOn(process, "on").mockImplementation(() => process);
  timers = [];
  const setTimer = spyOn(globalThis, "setTimeout").mockImplementation(((run: () => void) =>
    timers.push(run)) as unknown as typeof setTimeout);
  await import(entry);
  processOn.mockRestore();
  await Bun.sleep(1);
  setTimer.mockRestore();
  if (canLoadPage && canRender && registered.loaded.length > 0) reported = previousExit();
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

test("クラッシュダンプを外へ送らず、ログをユーザーデータのフォルダに書く", async () => {
  await startMain(true);
  expect(registered.crashReporter.at(-1)).toEqual({ uploadToServer: false });
  expect(readFileSync(join(userDataDir, "logs/main.log"), "utf8")).toContain("[info] 起動");
});

test("前回きれいに終わらなかったときだけ、それを画面に渡す", async () => {
  await startMain(true);
  expect(reported).toEqual({ isUnclean: false });
  await startMain(true);
  expect(reported).toEqual({ isUnclean: true });
  registered.events.get("will-quit")!();
  await startMain(true);
  expect(reported).toEqual({ isUnclean: false });
});

test.each([
  ["HTML を読めない", () => (canLoadPage = false)],
  ["HTML は読めても画面を初期化できない", () => (canRender = false)],
])("%s起動が 3 回続くと、画面より先に復旧の窓を出す", async (_name, breakScreen) => {
  breakScreen();
  for (let index = 0; index < 3; index++) {
    await startMain(true);
    expect(registered.dialogs).toEqual([]);
    for (const run of timers) run();
    registered.events.get("will-quit")!();
  }
  recoveryAnswer = "recovery-quit";
  await startMain(true);
  expect(registered.dialogs).toEqual([message("ja", "recovery-title")]);
  expect(registered.loaded).toEqual([]);
  expect(registered.exits).toEqual(["quit"]);

  recoveryAnswer = "recovery-retry";
  canLoadPage = true;
  canRender = true;
  await startMain(true);
  expect(registered.loaded).toEqual([PAGE]);
  expect(JSON.parse(readFileSync(startRecord, "utf8"))).toEqual({ phase: "running", failures: 0 });
});

test("HTML を読み終えてすぐ、画面が出る前に利用者が閉じた起動は、失敗に数えない", async () => {
  canRender = false;
  await startMain(true);
  registered.events.get("will-quit")!();
  expect(JSON.parse(readFileSync(startRecord, "utf8"))).toEqual({ phase: "exited", failures: 0 });
});

test("同じユーザーデータで 2 つ目を開いても、1 つ目の記録を読まず、書き換えない", async () => {
  const first = JSON.stringify({ phase: "running", failures: 0 });
  writeFileSync(startRecord, first);
  isFirstInstance = false;
  await startMain(true);
  expect(reported).toEqual({ isUnclean: false });
  registered.events.get("will-quit")!();
  expect(readFileSync(startRecord, "utf8")).toBe(first);
});

test("2 つ目は、上限を超えたログにも書き足すだけで、1 つ目のログを回さない", async () => {
  const logs = join(userDataDir, "logs");
  mkdirSync(logs);
  writeFileSync(join(logs, "main.log"), "x".repeat(2 * 1024 * 1024));
  isFirstInstance = false;
  await startMain(true);
  expect(readdirSync(logs)).toEqual(["main.log"]);
  isFirstInstance = true;
  await startMain(true);
  expect(readdirSync(logs).sort()).toEqual(["main.1.log", "main.log"]);
});
