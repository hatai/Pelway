import { expect, test } from "bun:test";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { readFeedUrl, registerUpdateIpc, startUpdate, type UpdaterLike } from "./updater";

const FEED = "https://updates.example/desktop/preview/";
type RequestFilter = (details: { url: string }, respond: (response: { cancel?: boolean }) => void) => void;
const APP = { isPackaged: true, platform: "linux" };
const file = (url: string) => ({ url, sha512: "x" });

/** electron-updater の代わり。manifest を受け取ったら、本物と同じく isUpdateSupported に聞いてから取りに行く。 */
function fakeUpdater(manifest: { version: string; files?: unknown; path?: string }, download = async () => ["file"]) {
  const requests: string[] = [];
  let filter: RequestFilter | undefined;
  const updater = {
    netSession: { webRequest: { onBeforeRequest: (listener: RequestFilter) => void (filter = listener) } },
    logger: null,
    disableWebInstaller: false,
    isUpdateSupported: () => true,
    async checkForUpdates() {
      requests.push("manifest");
      if (!(await updater.isUpdateSupported(manifest as never))) return { updateInfo: manifest };
      requests.push("download");
      return { updateInfo: manifest, downloadPromise: download() };
    },
  } as unknown as UpdaterLike;
  const isBlocked = (url: string) => {
    let blocked: boolean | undefined;
    filter?.({ url }, ({ cancel }) => void (blocked = cancel));
    return blocked;
  };
  return { updater, requests, isBlocked };
}

function start(updater: UpdaterLike, app = APP) {
  const logs: unknown[][] = [];
  const reply = startUpdate(
    app,
    () => ({ updater, feedUrl: FEED }),
    (...entry) => void logs.push(entry),
  );
  return { reply, logs };
}

test("新しい版を取り終えたら、その版を返す", async () => {
  const { updater, requests } = fakeUpdater({ version: "0.0.2", files: [file("pelway-0.0.2-linux-x86_64.AppImage")] });
  expect(await start(updater).reply).toEqual({ readyVersion: "0.0.2" });
  expect(requests).toEqual(["manifest", "download"]);
});

test.each([
  ["macOS", { isPackaged: true, platform: "darwin" }],
  ["開発版", { isPackaged: false, platform: "win32" }],
])("%s では更新を確かめず、electron-updater も読まない", async (_name, app) => {
  const reply = startUpdate(
    app,
    () => {
      throw new Error("読んではいけない");
    },
    () => {},
  );
  expect(await reply).toEqual({ readyVersion: null });
});

test("Windows の配布版でも更新を確かめる", async () => {
  const { updater, requests } = fakeUpdater({ version: "0.0.2", files: [file("pelway-0.0.2-win-x64.exe")] });
  await start(updater, { isPackaged: true, platform: "win32" }).reply;
  expect(requests).toContain("download");
});

test.each([
  "https://evil.example/pelway.AppImage",
  "//evil.example/pelway.AppImage",
  "\\\\evil.example\\pelway.AppImage",
  "../production/pelway.AppImage",
  "%2e%2e/pelway.AppImage",
  "",
])("manifest の中の、チャネルの外を指す名前（%s）には取りに行かない", async (url) => {
  for (const manifest of [
    { version: "0.0.2", files: [file("pelway.AppImage"), file(url)] },
    { version: "0.0.2", path: url },
  ]) {
    const { updater, requests } = fakeUpdater(manifest);
    expect(await start(updater).reply).toHaveProperty("error");
    expect(requests).toEqual(["manifest"]);
  }
});

test("更新の通信は、リダイレクトの先も含めて、取得先のフォルダの中だけを通す", async () => {
  const { updater, isBlocked } = fakeUpdater({ version: "0.0.2", files: [file("pelway.AppImage")] });
  await start(updater).reply;
  expect(isBlocked(`${FEED}latest-linux.yml?noCache=1`)).toBe(false);
  for (const url of [
    "https://evil.example/desktop/preview/pelway.AppImage",
    "https://updates.example/desktop/production/pelway.AppImage",
    "http://updates.example/desktop/preview/pelway.AppImage",
  ]) {
    expect(isBlocked(url)).toBe(true);
  }
});

test("取得先は配布物の中の app-update.yml から読み、読めなければ失敗する", () => {
  const resources = mkdtempSync(join(tmpdir(), "pelway-feed-"));
  try {
    expect(() => readFeedUrl(resources)).toThrow();
    const write = (text: string) => writeFileSync(join(resources, "app-update.yml"), text);
    write(`provider: generic\nurl: ${FEED}\nupdaterCacheDirName: a\n`);
    expect(readFeedUrl(resources)).toBe(FEED);
    // 末尾の / が無いと、前方一致で隣のフォルダも通る。
    for (const url of ["https://updates.example/desktop/preview", "", "a/"]) {
      write(`url: ${url}\n`);
      expect(() => readFeedUrl(resources)).toThrow("取得先");
    }
  } finally {
    rmSync(resources, { recursive: true, force: true });
  }
});

test("electron-updater が元から断る版は、断ったままにする", async () => {
  const { updater, requests } = fakeUpdater({ version: "0.0.2", files: [file("pelway.AppImage")] });
  updater.isUpdateSupported = () => false;
  expect(await start(updater).reply).toEqual({ readyVersion: null });
  expect(requests).toEqual(["manifest"]);
});

test("確かめ・取得・読み込みのどの失敗も、throw せずに記録し、利用者に見せるエラーにする", async () => {
  const manifest = { version: "0.0.2", files: [file("pelway.AppImage")] };
  const failure = new Error("net::ERR_CONNECTION_REFUSED");
  const refused = fakeUpdater(manifest).updater;
  refused.checkForUpdates = () => Promise.reject(failure);
  const interrupted = fakeUpdater(manifest, () => Promise.reject(failure)).updater;
  for (const updater of [refused, interrupted]) {
    const { reply, logs } = start(updater);
    expect(await reply).toMatchObject({ error: { kind: "network" } });
    expect(logs).toEqual([["error", "新しい版を取得できなかった", failure]]);
  }
  const unloadable = startUpdate(
    APP,
    () => {
      throw failure;
    },
    () => {},
  );
  expect(await unloadable).toHaveProperty("error");
});

test("画面には、信頼する送り元からだけ結果を渡す", async () => {
  let handler: ((event: unknown) => unknown) | undefined;
  registerUpdateIpc(
    { handle: (_channel, listener) => void (handler = listener) },
    "pelway://app",
    Promise.resolve({ readyVersion: "0.0.2" }),
  );
  expect(await handler?.({ senderFrame: { url: "pelway://app/index.html" } })).toEqual({ readyVersion: "0.0.2" });
  expect(() => handler?.({ senderFrame: { url: "https://evil.example/" } })).toThrow("untrusted IPC sender");
});
