import { expect, test } from "bun:test";
import { registerUpdateIpc, startUpdate, type UpdaterLike } from "./updater";

const APP = { isPackaged: true, platform: "linux" };
const file = (url: string) => ({ url, sha512: "x" });

/** electron-updater の代わり。manifest を受け取ったら、本物と同じく isUpdateSupported に聞いてから取りに行く。 */
function fakeUpdater(manifest: { version: string; files?: unknown; path?: string }, download = async () => ["file"]) {
  const requests: string[] = [];
  const updater = {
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
  return { updater, requests };
}

function start(updater: UpdaterLike, app = APP) {
  const logs: unknown[][] = [];
  const reply = startUpdate(
    app,
    () => updater,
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
