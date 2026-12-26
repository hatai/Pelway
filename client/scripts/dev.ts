// ローカルの Pelway サーバーと Electron の開発版を一緒に動かす（`mise run client:dev`）。
// サーバーは標準入力の EOF で終わる。その口をこのプロセスだけが持つので、強制終了されて後片付けが
// 走らないときも、OS が口を閉じてサーバーは終わる。
import { spawn } from "node:child_process";
import { createRequire } from "node:module";
import { constants } from "node:os";
import { dirname, join } from "node:path";
import { createInterface } from "node:readline";
import { type EnvLike, SERVER_URL_ENV, serverUrlFromEnv } from "../apps/desktop/src/main/server-config";
import { DEV_SERVER_PORT_ENV } from "../apps/desktop/dev-server-port";
import { claimInstance, type Instance, openRegistry, recordDesktop, registryPath, stopProcess } from "./dev-instance";

const BIND_ADDR_ENV = "PELWAY_DEMO_BIND_ADDR";
const SAFE_MODE_LINE = /^pelway-demo-server safe-mode /;
const CORS_ENV = "PELWAY_CORS_ALLOWED_ORIGINS";
const READY_LINE = /^pelway-demo-server ready addr=(127\.0\.0\.1:[0-9]+) /;

/** サーバーに渡す待ち受けアドレス。undefined ならサーバーの既定値に任せる。 */
export function demoBindAddr(env: EnvLike): string | undefined {
  const bindAddr = env[BIND_ADDR_ENV];
  if (env[SERVER_URL_ENV] === undefined) return bindAddr;
  const fromUrl = serverUrlFromEnv(env).slice("http://".length);
  if (bindAddr !== undefined && bindAddr !== fromUrl) {
    throw new Error(`${SERVER_URL_ENV} と ${BIND_ADDR_ENV} が違うアドレスを指しています。どちらか一方だけを設定する`);
  }
  return fromUrl;
}

/** 割り当てを Electron の側とサーバーに渡す環境変数にする。利用者が明示した CORS の許可は変えない。 */
export function devInstanceEnv(env: EnvLike, { port, serverAddr }: Instance): EnvLike {
  return {
    [CORS_ENV]: `pelway://app,${devOrigin(port)}`,
    ...env,
    [DEV_SERVER_PORT_ENV]: String(port),
    [BIND_ADDR_ENV]: serverAddr,
  };
}

function devOrigin(port: number): string {
  return `http://localhost:${port}`;
}

export interface Command {
  file: string;
  args: string[];
  cwd: string;
}

/** サーバーの待ち受けを待って Electron を起動し、Electron が終わったらサーバーも終わらせる。終了コードを返す。 */
export async function runDev(
  serverCommand: Command,
  desktopCommand: Command,
  env: EnvLike,
  onDesktopStarted: (pid: number) => void,
): Promise<number> {
  const bindAddr = demoBindAddr(env);
  const server = spawn(serverCommand.file, serverCommand.args, {
    cwd: serverCommand.cwd,
    env: { ...env, ...(bindAddr === undefined ? {} : { [BIND_ADDR_ENV]: bindAddr }) },
    stdio: ["pipe", "pipe", "inherit"],
  });
  let desktop: ReturnType<typeof spawn> | undefined;
  let stoppedBy: NodeJS.Signals | undefined;
  const stop = (signal: NodeJS.Signals) => {
    stoppedBy = signal;
    // ビルド中の cargo は標準入力を読まないので、合図で止める。
    if (desktop === undefined) server.kill();
    // Windows の Ctrl+C は Electron にも届く。kill は合図ではなく強制終了なので、窓を残さないように送らない。
    else if (process.platform !== "win32") desktop.kill(signal);
  };
  for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"] as const) process.on(signal, stop);

  const serverClosed = new Promise<void>((done) => {
    server.on("error", (error) => {
      console.error(`client:dev: サーバーを起動できません: ${error.message}`);
      done();
    });
    server.on("close", () => done());
  });
  const addr = await new Promise<string | undefined>((done) => {
    createInterface({ input: server.stdout }).on("line", (line) => {
      console.log(line);
      const match = READY_LINE.exec(line);
      if (match !== null) done(match[1]);
      // 安全モードのサーバーは何も保存できず、自分では終わらない。
      if (SAFE_MODE_LINE.test(line)) done(undefined);
    });
    void serverClosed.then(() => done(undefined));
  });
  if (stoppedBy !== undefined) {
    server.stdin.end();
    await serverClosed;
    return 128 + constants.signals[stoppedBy];
  }
  if (addr === undefined) {
    server.stdin.end();
    await serverClosed;
    console.error("client:dev: サーバーを使える状態で起動できなかったので、Electron を起動しません");
    return 1;
  }

  const child = spawn(desktopCommand.file, desktopCommand.args, {
    cwd: desktopCommand.cwd,
    env: { ...env, [SERVER_URL_ENV]: `http://${addr}` },
    stdio: "inherit",
  });
  desktop = child;
  let failed = false;
  try {
    if (child.pid !== undefined) onDesktopStarted(child.pid);
  } catch (error) {
    // 記録の無いプロセスは client:stop で止められないので、残さない。
    failed = true;
    console.error(`client:dev: Electron の PID を記録できないので終わります: ${(error as Error).message}`);
    if (child.pid !== undefined) stopProcess(child.pid);
  }
  void serverClosed.then(() => {
    if (child.exitCode !== null || child.signalCode !== null || stoppedBy !== undefined || failed) return;
    failed = true;
    console.error("client:dev: サーバーが終わりました。窓を閉じて client:dev を起動し直してください");
  });
  const code = await new Promise<number>((done) => {
    child.on("error", (error) => {
      console.error(`client:dev: Electron を起動できません: ${error.message}`);
      done(1);
    });
    child.on("close", (exitCode) => done(exitCode ?? 1));
  });
  server.stdin.end();
  await serverClosed;
  if (stoppedBy !== undefined) return 128 + constants.signals[stoppedBy];
  return failed ? 1 : code;
}

if (import.meta.main) {
  const worktree = join(import.meta.dirname, "../..");
  const desktopDir = join(import.meta.dirname, "../apps/desktop");
  const electronVite = createRequire(join(desktopDir, "package.json")).resolve("electron-vite/package.json");
  const server: Command = {
    file: "cargo",
    args: ["run", "-p", "pelway-http", "--bin", "pelway-demo-server"],
    cwd: worktree,
  };
  // 終了の合図を Electron へ渡すのは electron-vite なので、間に bun run を挟まずに直接起動する。
  // ユーザーデータは worktree の中に置く。worktree を消せば一緒に消える。
  const desktop: Command = {
    file: "node",
    args: [
      join(dirname(electronVite), "bin/electron-vite.js"),
      "dev",
      "--",
      `--user-data-dir=${join(desktopDir, ".dev-user-data")}`,
    ],
    cwd: desktopDir,
  };
  try {
    const registry = openRegistry(registryPath(process.env));
    const instance = claimInstance(registry, worktree, process.pid, demoBindAddr(process.env));
    const { port } = instance;
    console.log(`client:dev: 開発サーバーのポートは ${port}、PID は ${process.pid}（止める: mise run client:stop）`);
    const env = devInstanceEnv(process.env, instance);
    if (!env[CORS_ENV]?.split(",").some((origin) => origin.trim() === devOrigin(port))) {
      console.error(`client:dev: ${CORS_ENV} に ${devOrigin(port)} が無いので、画面はサーバーにつながりません`);
    }
    process.exit(await runDev(server, desktop, env, (pid) => recordDesktop(registry, worktree, pid)));
  } catch (error) {
    console.error(`client:dev: ${(error as Error).message}`);
    process.exit(1);
  }
}
