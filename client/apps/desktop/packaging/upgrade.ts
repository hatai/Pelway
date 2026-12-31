// 前の版から新しい版への自動更新の確認（`mise run desktop:upgrade-check`）。Linux の AppImage だけを確かめる。
// 2 つの版を一時フォルダに作り、新しい版を手元の偽のサーバーから配り、前の版を起動して終了したら入れ替わることを見る。
// その前に、チャネルの外へのリダイレクトに従わないことと、入れ替えに失敗しても前の版が残ることも見る。
import { spawn } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, renameSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { currentChannel } from "./channel";

const [OLD, NEW] = ["0.0.1", "0.0.2"];
const TIMEOUT_MS = 60_000;
const { productName } = currentChannel(process.env);
const root = mkdtempSync(join(tmpdir(), "pelway-upgrade-"));

/** チャネルの外のサーバー。ここへの要求は 1 件も来てはいけない。 */
let outsideRequests = 0;
const outside = Bun.serve({
  hostname: "127.0.0.1",
  port: 0,
  fetch() {
    outsideRequests++;
    return new Response(null, { status: 404 });
  },
});
/** 名前がこれで終わる要求を、チャネルの外へリダイレクトする。 */
let redirected: string | undefined;

const server = Bun.serve({
  hostname: "127.0.0.1",
  port: 0,
  fetch(request) {
    const { pathname } = new URL(request.url);
    const file = Bun.file(join(root, NEW, pathname));
    console.log(`  偽のサーバー: ${request.method} ${pathname} ${request.headers.get("range") ?? ""}`);
    if (redirected && pathname.endsWith(redirected)) return Response.redirect(new URL(pathname, outside.url).href);
    return file.size > 0 ? new Response(file) : new Response(null, { status: 404 });
  },
});

async function pack(version: string): Promise<void> {
  const args = [
    ...["node_modules/electron-builder/cli.js", "--config", "electron-builder.config.ts", "--publish", "never"],
    `-c.directories.output=${join(root, version)}`,
    `-c.extraMetadata.version=${version}`,
    // 圧縮は確かめる対象ではなく、時間のほとんどを占める。
    "-c.compression=store",
    `-c.linux.publish.url=${server.url}`,
  ];
  const child = Bun.spawn(["node", ...args], { cwd: join(import.meta.dirname, ".."), stdout: "ignore" });
  if ((await child.exited) !== 0) throw new Error(`${version} を作れない`);
}

const appImages = (dir: string) => readdirSync(dir).filter((file) => file.endsWith(".AppImage"));
const installed = join(root, "installed");
const home = join(root, "home");
const logFile = join(home, "config", productName, "logs/main.log");
const readLog = () => (existsSync(logFile) ? readFileSync(logFile, "utf8") : "");

/** 今入っている版を起動し、ログに expected が出たら、利用者の終了と同じ手順で終わらせる。 */
async function runInstalled(expected: string, beforeQuit = () => {}): Promise<void> {
  const [file = ""] = appImages(installed);
  const before = readLog().length;
  // 開発機のユーザーデータと更新のキャッシュに触れない。
  const env = {
    ...process.env,
    HOME: home,
    XDG_CONFIG_HOME: join(home, "config"),
    XDG_CACHE_HOME: join(home, "cache"),
  };
  const child = spawn(join(installed, file), { env, stdio: "ignore" });
  const exited = new Promise<void>((resolve) => child.once("exit", () => resolve()));
  const deadline = Date.now() + TIMEOUT_MS;
  while (!readLog().slice(before).includes(expected)) {
    if (Date.now() > deadline || child.exitCode !== null) {
      child.kill("SIGKILL");
      throw new Error(`${file} のログに「${expected}」が出ない\n${readLog().slice(before)}`);
    }
    await Bun.sleep(100);
  }
  beforeQuit();
  child.kill("SIGTERM");
  const timer = setTimeout(() => child.kill("SIGKILL"), TIMEOUT_MS);
  await exited;
  clearTimeout(timer);
  if (child.signalCode === "SIGKILL") throw new Error(`${file} が終わらない`);
  console.log(readLog().slice(before).trimEnd());
}

try {
  await Promise.all([pack(OLD), pack(NEW)]);
  for (const dir of [installed, home]) mkdirSync(dir);
  for (const file of appImages(join(root, OLD))) renameSync(join(root, OLD, file), join(installed, file));
  console.log(`前の版: ${appImages(installed).join()}`);
  const expectOld = (situation: string) => {
    if (!appImages(installed).join().includes(OLD)) throw new Error(`${situation}で、前の版が残っていない`);
    if (outsideRequests > 0) throw new Error(`${situation}で、チャネルの外へ要求した`);
    console.log(`${situation}: 前の版が残り、チャネルの外への要求は 0 件`);
  };
  for (const name of [".yml", ".AppImage"]) {
    redirected = name;
    await runInstalled("新しい版を取得できなかった");
    expectOld(`${name} のリダイレクト`);
  }
  redirected = undefined;
  const downloaded = `New version ${NEW} has been downloaded`;
  await runInstalled(downloaded, () => rmSync(join(home, "cache"), { recursive: true }));
  expectOld("取った版が消えたときの入れ替え");
  await runInstalled(downloaded);
  console.log(`終了した後: ${appImages(installed).join()}`);
  await runInstalled(`Update for version ${NEW} is not available`);
  console.log(`${OLD} から ${NEW} へ更新できた`);
} catch (error) {
  console.error(`desktop:upgrade-check: ${(error as Error).message}`);
  process.exitCode = 1;
} finally {
  await Promise.all([server.stop(true), outside.stop(true)]);
  rmSync(root, { recursive: true, force: true });
}
