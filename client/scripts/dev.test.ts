import { afterEach, describe, expect, test } from "bun:test";
import { type ChildProcess, spawn } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { demoBindAddr, devInstanceEnv } from "./dev";

const dirs: string[] = [];
const children: ChildProcess[] = [];
afterEach(() => {
  for (const child of children.splice(0)) child.kill("SIGKILL");
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

const READY = "pelway-demo-server ready addr=127.0.0.1:45678 pid=1 llm=script store=memory mail=simulated";
/** 本物のサーバーと同じく、標準入力の EOF で終わる。 */
const SERVER = `require("fs").writeFileSync("server.pid", String(process.pid)); console.log("${READY}"); process.stdin.resume(); process.stdin.on("end", () => process.exit(0));`;
const DESKTOP = `require("fs").writeFileSync("desktop.url", process.env.PELWAY_SERVER_URL);`;
const STAY = "setInterval(() => {}, 1000);";

/** 偽のサーバーと Electron を渡して、起動の流れを別のプロセスで動かす。 */
function start(
  serverCode: string,
  desktopCode: string,
  onDesktopStarted = `(pid) => require("fs").writeFileSync("reported.pid", String(pid))`,
) {
  const dir = mkdtempSync(join(tmpdir(), "pelway-client-dev-"));
  dirs.push(dir);
  const command = (code: string) => ({ file: process.execPath, args: ["-e", code], cwd: dir });
  writeFileSync(
    join(dir, "entry.ts"),
    `import { runDev } from ${JSON.stringify(join(import.meta.dir, "dev.ts"))};
process.exit(await runDev(${JSON.stringify(command(serverCode))}, ${JSON.stringify(command(desktopCode))}, process.env, ${onDesktopStarted}));`,
  );
  const child = spawn(process.execPath, [join(dir, "entry.ts")], { cwd: dir, stdio: "ignore" });
  children.push(child);
  const exit = new Promise<number | null>((done) => child.on("close", done));
  return { child, exit, path: (name: string) => join(dir, name) };
}

async function until(condition: () => boolean): Promise<void> {
  const deadline = Date.now() + 4000;
  while (!condition()) {
    if (Date.now() > deadline) throw new Error("時間内に条件を満たさない");
    await Bun.sleep(20);
  }
}

function alive(pid: number): boolean {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
}

describe("サーバーと Electron の同時起動", () => {
  test("サーバーが待ち受けたアドレスを Electron に渡し、Electron が終わるとサーバーも終わる", async () => {
    const run = start(SERVER, DESKTOP);
    expect(await run.exit).toBe(0);
    expect(readFileSync(run.path("desktop.url"), "utf8")).toBe("http://127.0.0.1:45678");
    expect(alive(Number(readFileSync(run.path("server.pid"), "utf8")))).toBe(false);
  });

  test("起動した Electron の PID を知らせる", async () => {
    const run = start(SERVER, `require("fs").writeFileSync("desktop.pid", String(process.pid)); ${DESKTOP}`);
    expect(await run.exit).toBe(0);
    expect(readFileSync(run.path("reported.pid"), "utf8")).toBe(readFileSync(run.path("desktop.pid"), "utf8"));
  });

  test("Electron の PID を記録できなければ、起動したものを残さずに失敗で終わる", async () => {
    const record = `(pid) => { require("fs").writeFileSync("reported.pid", String(pid)); throw new Error("busy"); }`;
    const run = start(SERVER, STAY, record);
    await until(() => existsSync(run.path("reported.pid")));
    const desktop = Number(readFileSync(run.path("reported.pid"), "utf8"));
    try {
      expect(await run.exit).toBe(1);
      expect(alive(desktop)).toBe(false);
      expect(alive(Number(readFileSync(run.path("server.pid"), "utf8")))).toBe(false);
    } finally {
      if (alive(desktop)) process.kill(desktop, "SIGKILL");
    }
  });

  test("サーバーが起動に失敗したら Electron を起動しない", async () => {
    const run = start("process.exit(2)", DESKTOP);
    expect(await run.exit).toBe(1);
    expect(existsSync(run.path("desktop.url"))).toBe(false);
  });

  // Windows の kill は合図を届けずに終わらせるので、止め方の違いは POSIX でだけ確かめる。
  for (const signal of ["SIGINT", "SIGTERM", "SIGKILL"] as const) {
    test.skipIf(process.platform === "win32")(`${signal} で止めるとサーバーも終わる`, async () => {
      const run = start(SERVER, `require("fs").writeFileSync("desktop.pid", String(process.pid)); ${DESKTOP} ${STAY}`);
      await until(() => existsSync(run.path("desktop.url")));
      const server = Number(readFileSync(run.path("server.pid"), "utf8"));
      const desktop = Number(readFileSync(run.path("desktop.pid"), "utf8"));
      try {
        expect(alive(server)).toBe(true);
        run.child.kill(signal);
        await run.exit;
        await until(() => !alive(server));
        // SIGKILL では後片付けが走らないので、Electron の側は対象にしない。
        if (signal !== "SIGKILL") expect(alive(desktop)).toBe(false);
      } finally {
        if (alive(desktop)) process.kill(desktop, "SIGKILL");
      }
    });
  }
});

describe("サーバーの待ち受けアドレス", () => {
  test("PELWAY_SERVER_URL があれば、そのポートで待ち受けさせる", () => {
    expect(demoBindAddr({})).toBeUndefined();
    expect(demoBindAddr({ PELWAY_DEMO_BIND_ADDR: "127.0.0.1:0" })).toBe("127.0.0.1:0");
    expect(demoBindAddr({ PELWAY_SERVER_URL: "http://127.0.0.1:9999/" })).toBe("127.0.0.1:9999");
  });

  test("2 つの変数が食い違うか、接続先の形が不正ならエラーにする", () => {
    const both = { PELWAY_SERVER_URL: "http://127.0.0.1:9999", PELWAY_DEMO_BIND_ADDR: "127.0.0.1:8888" };
    expect(() => demoBindAddr(both)).toThrow("PELWAY_DEMO_BIND_ADDR");
    expect(() => demoBindAddr({ PELWAY_SERVER_URL: "http://192.0.2.1:8787" })).toThrow("PELWAY_SERVER_URL");
  });
});

describe("割り当てに合わせてサーバーに渡す環境変数", () => {
  const alone = { port: 5180, othersRunning: false };
  const together = { port: 5180, othersRunning: true };

  test("割り当てたポートの Origin を許す。明示した許可の一覧は広げない", () => {
    expect(devInstanceEnv({ KEEP: "1" }, alone)).toEqual({
      KEEP: "1",
      PELWAY_CLIENT_DEV_PORT: "5180",
      PELWAY_CORS_ALLOWED_ORIGINS: "pelway://app,http://localhost:5180",
    });
    const explicit = "http://localhost:4173";
    expect(devInstanceEnv({ PELWAY_CORS_ALLOWED_ORIGINS: explicit }, alone)["PELWAY_CORS_ALLOWED_ORIGINS"]).toBe(
      explicit,
    );
  });

  test("ほかの開発版が動いているときだけ、サーバーに空いているポートを選ばせる", () => {
    const bindAddr = (env: Record<string, string>, instance: typeof alone) =>
      demoBindAddr(devInstanceEnv(env, instance));
    expect(bindAddr({}, alone)).toBeUndefined();
    expect(bindAddr({}, together)).toBe("127.0.0.1:0");
    expect(bindAddr({ PELWAY_DEMO_BIND_ADDR: "127.0.0.1:8888" }, together)).toBe("127.0.0.1:8888");
    expect(bindAddr({ PELWAY_SERVER_URL: "http://127.0.0.1:9999" }, together)).toBe("127.0.0.1:9999");
  });
});
