// main の起動手順が、画面に届く応答へ CSP を実際に付けることを確かめる。electron には偽物を渡す。
import { afterEach, expect, spyOn, test } from "bun:test";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  IPC_INVOKE_CHANNELS,
  OPEN_LINK_CHANNEL,
  PREVIOUS_EXIT_CHANNEL,
  SERVER_CONFIG_CHANNEL,
  SERVER_TOKEN_CLEAR_CHANNEL,
  SERVER_TOKEN_LOAD_CHANNEL,
  SERVER_TOKEN_SAVE_CHANNEL,
} from "@pelway/contracts";
import { message } from "@pelway/i18n";
import type { HeadersReceivedListener } from "./csp";
import { startMain, type MainElectron } from "./start-main";
import type { UpdaterLike } from "./updater";
import { readZip } from "./zip-reader.fixture";

type Handler = (event: unknown, value?: unknown) => unknown;

interface Registered {
  ipc: Map<string, Handler>;
  ipcOrder: string[];
  protocol: Map<string, (request: { url: string }) => Promise<Response>>;
  headers: { urls: string[]; listener: HeadersReceivedListener }[];
  loaded: string[];
  switches: Map<string, string>;
  opened: string[];
  isPermitted: ((contents: null, permission: string, origin: string) => boolean) | null;
  crashReporter: unknown[];
  dockIcons: string[];
  events: Map<string, () => void>;
  menu: { label: string; submenu?: { click: () => void }[] }[];
  dialogs: string[];
  exits: string[];
  /** 起動の中で掛けたタイマー。時間が来たことにするときに、試験から呼ぶ。 */
  timers: (() => void)[];
  /** 画面が受け取った、前回の終わり方。 */
  previousExit: unknown;
  /** 更新を確かめた回数。 */
  updateChecks: number;
}

const PAGE = "pelway://app/index.html";
const userDataDir = mkdtempSync(join(tmpdir(), "pelway-main-"));
const startRecord = join(userDataDir, "start-attempts.json");
const readStartRecord = () => JSON.parse(readFileSync(startRecord, "utf8")) as unknown;
afterEach(() => {
  rmSync(userDataDir, { recursive: true, force: true });
  mkdirSync(userDataDir);
});

interface Situation {
  canLoadPage?: boolean;
  /** false なら、HTML は読めても、画面の初期化が前回の終わり方を聞くところまで進まない。 */
  canRender?: boolean;
  isFirstInstance?: boolean;
  /** AppImage の起動スクリプトなどが --no-sandbox を付けて起動した。 */
  isSandboxDisabled?: boolean;
  /** 復旧の窓で押すボタン。 */
  recoveryAnswer?: "recovery-retry" | "recovery-quit";
}

function fakeElectron(packaged: boolean, situation: Situation): { electron: MainElectron; registered: Registered } {
  const registered: Registered = {
    ipc: new Map(),
    ipcOrder: [],
    protocol: new Map(),
    headers: [],
    loaded: [],
    switches: new Map([["remote-debugging-port", "9222"]]),
    opened: [],
    isPermitted: null,
    crashReporter: [],
    dockIcons: [],
    events: new Map(),
    menu: [],
    dialogs: [],
    exits: [],
    timers: [],
    previousExit: undefined,
    updateChecks: 0,
  };
  const electron: MainElectron = {
    app: {
      isPackaged: packaged,
      commandLine: {
        appendSwitch: (name: string, value: string) => void registered.switches.set(name, value),
        removeSwitch: (name: string) => void registered.switches.delete(name),
        hasSwitch: (name: string) => registered.switches.has(name),
      },
      on: (event: string, listener: () => void) => void registered.events.set(event, listener),
      whenReady: () => Promise.resolve(),
      quit: () => void registered.exits.push("quit"),
      exit: () => void registered.exits.push("exit"),
      getPath: (name) => (name === "crashDumps" ? join(userDataDir, "Crashpad") : userDataDir),
      getVersion: () => "0.0.0",
      getLocale: () => "ja",
      requestSingleInstanceLock: () => situation.isFirstInstance ?? true,
      dock: { setIcon: (path: string) => void registered.dockIcons.push(path) },
    },
    BrowserWindow: class {
      on(event: string, listener: () => void) {
        registered.events.set(event, listener);
      }
      isDestroyed() {
        return false;
      }
      loadURL(url: string) {
        registered.loaded.push(url);
        return situation.canLoadPage === false ? Promise.reject(new Error("ERR_FAILED")) : Promise.resolve();
      }
    },
    crashReporter: { start: (options: unknown) => void registered.crashReporter.push(options) },
    dialog: {
      showMessageBox: async (...args: unknown[]) => {
        const box = args.at(-1) as { message: string; buttons?: string[] };
        registered.dialogs.push(box.message);
        const answer = message("ja", situation.recoveryAnswer ?? "recovery-retry");
        return { response: box.buttons?.indexOf(answer) ?? 0, checkboxChecked: false };
      },
      showSaveDialog: async () => ({ canceled: false, filePath: join(userDataDir, "out.zip") }),
    },
    Menu: {
      getApplicationMenu: () => ({ items: [{ label: "既定のメニュー" }] }),
      buildFromTemplate: (items: { label: string }[]) => items,
      setApplicationMenu: (items: { label: string }[]) => (registered.menu = items),
    } as unknown as MainElectron["Menu"],
    ipcMain: {
      handle: (channel: string, handler: Handler) => {
        registered.ipcOrder.push(channel);
        registered.ipc.set(channel, handler);
      },
    },
    net: {
      fetch: (url: string) =>
        Promise.resolve(new Response(readFileSync(fileURLToPath(url)), { headers: { "Content-Type": "text/html" } })),
    },
    safeStorage: {
      isAsyncEncryptionAvailable: async () => true,
      encryptStringAsync: async (text: string) => Buffer.from(text, "utf8"),
      decryptStringAsync: async (encrypted: Buffer) => ({ result: encrypted.toString("utf8"), shouldReEncrypt: false }),
    },
    shell: { openExternal: async (url: string) => void registered.opened.push(url), showItemInFolder() {} },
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

async function start(packaged: boolean, situation: Situation = {}): Promise<Registered> {
  const { electron, registered } = fakeElectron(packaged, situation);
  if (situation.isSandboxDisabled) registered.switches.set("no-sandbox", "");
  // 起動手順は process へ記録のハンドラを足す。試験のプロセスの失敗を、それに飲み込ませない。
  const processOn = spyOn(process, "on").mockImplementation(() => process);
  const setTimer = spyOn(globalThis, "setTimeout").mockImplementation(((run: () => void) =>
    registered.timers.push(run)) as unknown as typeof setTimeout);
  const updater = {
    netSession: { webRequest: { onBeforeRequest() {} } },
    checkForUpdates: async () => {
      registered.updateChecks++;
      return null;
    },
  } as unknown as UpdaterLike;
  await startMain(electron, ENV, () => ({ updater, feedUrl: "https://updates.example/" }));
  await Bun.sleep(0);
  processOn.mockRestore();
  setTimer.mockRestore();
  if (situation.canLoadPage !== false && situation.canRender !== false && registered.loaded.length > 0) {
    const senderFrame = { url: packaged ? PAGE : "http://localhost:5173/" };
    registered.previousExit = registered.ipc.get(PREVIOUS_EXIT_CHANNEL)!({ senderFrame });
  }
  return registered;
}

const POLICY = "connect-src 'self' http://127.0.0.1:9999";

test("配布版は同梱の画面を読み、その応答に、IPC で渡す接続先だけを許す CSP が付く", async () => {
  const registered = await start(true);
  expect(registered.loaded).toEqual([PAGE]);
  expect(registered.headers).toEqual([]);
  const response = await registered.protocol.get("pelway")!({ url: PAGE });
  expect(response.status).toBe(200);
  expect(response.headers.get("Content-Security-Policy")).toBe(POLICY);
  expect(registered.ipc.get(SERVER_CONFIG_CHANNEL)!({ senderFrame: { url: PAGE } })).toEqual({
    serverUrl: "http://127.0.0.1:9999",
  });
});

test("macOS の Dock のアイコンは、開発版でだけ差し替える", async () => {
  expect((await start(false)).dockIcons).toHaveLength(1);
  expect((await start(true)).dockIcons).toEqual([]);
});

test("サンドボックスを切って起動された配布版は、理由を出して、画面を開かずに終わる", async () => {
  const refused = await start(true, { isSandboxDisabled: true });
  expect(refused.dialogs).toEqual([message("ja", "sandbox-title")]);
  expect(refused.loaded).toEqual([]);
  expect(refused.exits).toEqual(["quit"]);
  expect((await start(false, { isSandboxDisabled: true })).loaded).toHaveLength(1);
});

test("宣言した invoke チャンネルそれぞれに main のハンドラがちょうど 1 つある", async () => {
  expect(new Set(IPC_INVOKE_CHANNELS).size).toBe(IPC_INVOKE_CHANNELS.length);
  const registered = await start(true);
  expect([...registered.ipcOrder].sort()).toEqual([...IPC_INVOKE_CHANNELS].sort());
});

test("main の起動手順はトークンの保存・読み出し・消去のチャンネルを登録する", async () => {
  const registered = await start(true);
  for (const channel of [SERVER_TOKEN_SAVE_CHANNEL, SERVER_TOKEN_LOAD_CHANNEL, SERVER_TOKEN_CLEAR_CHANNEL]) {
    expect(registered.ipc.has(channel)).toBe(true);
  }
});

test("リンクは OS のブラウザに渡し、画面の権限はクリップボードへの書き込みだけを許す", async () => {
  const registered = await start(true);
  await registered.ipc.get(OPEN_LINK_CHANNEL)?.({ senderFrame: { url: PAGE } }, "https://example.com/a");
  expect(registered.opened).toEqual(["https://example.com/a"]);
  expect(registered.isPermitted?.(null, "clipboard-sanitized-write", PAGE)).toBe(true);
  expect(registered.isPermitted?.(null, "clipboard-read", PAGE)).toBe(false);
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

test("クラッシュダンプを外へ送らず、ログをユーザーデータのフォルダに書き、書き出しのメニューを既定のメニューに足す", async () => {
  const { crashReporter, menu } = await start(true);
  expect(crashReporter).toEqual([{ uploadToServer: false }]);
  expect(readFileSync(join(userDataDir, "logs/main.log"), "utf8")).toContain("[info] 起動");
  expect(menu.map(({ label }) => label)).toEqual(["既定のメニュー", message("ja", "diagnostics-menu")]);
});

test("メニューから、ログとクラッシュダンプを書き出す", async () => {
  mkdirSync(join(userDataDir, "Crashpad"));
  writeFileSync(join(userDataDir, "Crashpad/a.dmp"), "MDMP");
  const { menu, dialogs } = await start(true);
  menu.at(-1)!.submenu![0]!.click();
  while (dialogs.length === 0) await Bun.sleep(0);
  expect(dialogs).toEqual([message("ja", "diagnostics-exported")]);
  const names = [...readZip(readFileSync(join(userDataDir, "out.zip"))).keys()].sort();
  expect(names).toEqual(["about.json", "crash-dumps/a.dmp", "logs/main.log"]);
});

test("前回きれいに終わらなかったときだけ、それを画面に渡す", async () => {
  expect((await start(true)).previousExit).toEqual({ isUnclean: false });
  const second = await start(true);
  expect(second.previousExit).toEqual({ isUnclean: true });
  second.events.get("will-quit")!();
  expect((await start(true)).previousExit).toEqual({ isUnclean: false });
});

test.each([
  ["HTML を読めない", { canLoadPage: false }],
  ["HTML は読めても画面を初期化できない", { canRender: false }],
])("%s起動が 3 回続くと、画面より先に復旧の窓を出す", async (_name, situation) => {
  for (let index = 0; index < 3; index++) {
    const failing = await start(true, situation);
    expect(failing.dialogs).toEqual([]);
    for (const run of failing.timers) run();
    failing.events.get("will-quit")!();
  }
  const quitting = await start(true, { ...situation, recoveryAnswer: "recovery-quit" });
  expect(quitting.dialogs).toEqual([message("ja", "recovery-title")]);
  expect(quitting.loaded).toEqual([]);
  expect(quitting.exits).toEqual(["quit"]);

  const recovered = await start(true);
  expect(recovered.loaded).toEqual([PAGE]);
  expect(readStartRecord()).toEqual({ phase: "running", failures: 0 });
});

test.skipIf(process.platform === "darwin")("画面を読めない版でも、直した版を取りに行く", async () => {
  expect((await start(true, { canLoadPage: false })).updateChecks).toBe(1);
  expect((await start(false)).updateChecks).toBe(0);
});

test("HTML を読み終えてすぐ、画面が出る前に利用者が閉じた起動は、失敗に数えない", async () => {
  const { events } = await start(true, { canRender: false });
  events.get("will-quit")!();
  expect(readStartRecord()).toEqual({ phase: "exited", failures: 0 });
});

test("画面が出る前に画面のプロセスが落ちた起動は、失敗に数える", async () => {
  const { events } = await start(true, { canRender: false });
  events.get("render-process-gone")!();
  events.get("will-quit")!();
  expect(readStartRecord()).toEqual({ phase: "exited", failures: 1 });
});

test("Windows のサインアウトで終わっても、きれいに終わったと記録する", async () => {
  const { events } = await start(true);
  events.get("session-end")!();
  expect(readStartRecord()).toEqual({ phase: "exited", failures: 0 });
});

test("同じユーザーデータで 2 つ目を開いても、1 つ目の記録を読まず、書き換えない", async () => {
  const first = JSON.stringify({ phase: "running", failures: 0 });
  writeFileSync(startRecord, first);
  const second = await start(true, { isFirstInstance: false });
  expect(second.previousExit).toEqual({ isUnclean: false });
  // 1 つ目と同じ場所へ取って、入れ替えがぶつかる。
  expect(second.updateChecks).toBe(0);
  second.events.get("will-quit")!();
  expect(readFileSync(startRecord, "utf8")).toBe(first);
});

test("2 つ目は、上限を超えたログにも書き足すだけで、1 つ目のログを回さない", async () => {
  const logs = join(userDataDir, "logs");
  mkdirSync(logs);
  writeFileSync(join(logs, "main.log"), "x".repeat(2 * 1024 * 1024));
  await start(true, { isFirstInstance: false });
  expect(readdirSync(logs)).toEqual(["main.log"]);
  await start(true);
  expect(readdirSync(logs).sort()).toEqual(["main.1.log", "main.log"]);
});
