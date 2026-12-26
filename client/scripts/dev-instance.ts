// worktree ごとの開発版のポートと、動いているプロセスの PID の記録。
// 複数の worktree が同時に読み書きするので、排他を SQLite のトランザクションに任せる。
import { Database } from "bun:sqlite";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { DEFAULT_DEV_SERVER_PORT } from "../apps/desktop/dev-server-port";
import { DEFAULT_SERVER_URL } from "../apps/desktop/src/main/server-config";

// Chromium は 6000（X11）などのポートを開かないので、その手前までにする。
const LAST_PORT = 5999;
const DEFAULT_SERVER_ADDR = new URL(DEFAULT_SERVER_URL).host;

interface Row {
  worktree: string;
  port: number;
  server_addr: string;
  dev_pid: number;
  dev_started: string | null;
  desktop_pid: number | null;
  desktop_started: string | null;
}

/** 記録のファイル。どの worktree からも同じ場所を指すように、リポジトリの外に置く。 */
export function registryPath(env: Readonly<Record<string, string | undefined>>, platform = process.platform): string {
  const state = (platform === "win32" ? env["LOCALAPPDATA"] : env["XDG_STATE_HOME"]) || join(homedir(), ".local/state");
  return join(state, "pelway/client-dev/instances-v1.sqlite");
}

/** 開発版のユーザーデータ。worktree の中に置くので、worktree を消せば一緒に消える。 */
export function devUserDataDir(worktree: string): string {
  return join(worktree, "client/apps/desktop/.dev-user-data");
}

export function openRegistry(file: string): Database {
  mkdirSync(dirname(file), { recursive: true });
  const registry = new Database(file);
  registry.run("PRAGMA busy_timeout = 10000");
  registry.run(`CREATE TABLE IF NOT EXISTS instances (
    worktree TEXT PRIMARY KEY,
    port INTEGER NOT NULL UNIQUE,
    server_addr TEXT NOT NULL,
    dev_pid INTEGER NOT NULL,
    dev_started TEXT,
    desktop_pid INTEGER,
    desktop_started TEXT
  )`);
  return registry;
}

/**
 * プロセスの起動時刻。PID は使い回されるので、記録したプロセスと同じものかをこの値で見分ける。
 * 動いていなければ null。
 */
function processStarted(pid: number): string | null {
  try {
    process.kill(pid, 0);
  } catch (error) {
    if ((error as { code?: string }).code === "ESRCH") return null;
  }
  if (process.platform === "linux") {
    try {
      // 2 番目の項目（実行ファイル名）は空白や括弧を含みうるので、最後の ")" の後ろから数える。
      const stat = readFileSync(`/proc/${pid}/stat`, "utf8");
      const fields = stat.slice(stat.lastIndexOf(")") + 2).split(" ");
      if (fields[0] === "Z") return null;
      return `${readFileSync("/proc/sys/kernel/random/boot_id", "utf8").trim()}:${fields[19]}`;
    } catch {
      return null;
    }
  }
  const [file, args] =
    process.platform === "win32"
      ? ["powershell", ["-NoProfile", "-Command", `(Get-Process -Id ${pid}).StartTime.ToFileTimeUtc()`]]
      : ["ps", ["-o", "lstart=", "-p", String(pid)]];
  const result = spawnSync(file as string, args as string[], {
    encoding: "utf8",
    env: { ...process.env, LC_ALL: "C", TZ: "UTC" },
  });
  if (result.error) throw result.error;
  return result.stdout.trim() || null;
}

function livePids(row: Row): number[] {
  return [[row.dev_pid, row.dev_started] as const, [row.desktop_pid, row.desktop_started] as const].flatMap(
    ([pid, started]) => (pid !== null && started !== null && processStarted(pid) === started ? [pid] : []),
  );
}

/** Vite が待ち受ける localhost は 127.0.0.1 と ::1 のどちらにもなるので、両方が空いていることを確かめる。 */
function portFree(port: number): boolean {
  return ["127.0.0.1", "::1"].every((hostname) => {
    try {
      Bun.listen({ hostname, port, socket: { data() {} } }).stop(true);
      return true;
    } catch (error) {
      // IPv6 の無い環境の失敗は、使用中とは扱わない。
      return (error as { code?: string }).code !== "EADDRINUSE";
    }
  });
}

export interface Instance {
  port: number;
  /** デモサーバーに待ち受けさせるアドレス。 */
  serverAddr: string;
}

/**
 * この worktree のポートを決め、動かしているプロセスとして devPid を記録する。前と同じポートが空いていれば使い続ける。
 * サーバーのアドレスは、指定が無ければ既定値にする。既定値を使う開発版がもう動いているときだけ、空いているポートを選ばせる。
 */
export function claimInstance(
  registry: Database,
  worktree: string,
  devPid: number,
  requestedServerAddr?: string,
): Instance {
  return registry
    .transaction(() => {
      const rows = registry.query<Row, []>("SELECT * FROM instances").all();
      const own = rows.find((row) => row.worktree === worktree);
      const running = own === undefined ? [] : livePids(own);
      if (running.length > 0) {
        throw new Error(
          `この worktree の開発版はもう動いています（PID ${running.join(", ")}）。mise run client:stop で止められます`,
        );
      }
      const taken = new Set<number>();
      let defaultServerTaken = false;
      for (const row of rows) {
        if (row === own) continue;
        const live = livePids(row).length > 0;
        defaultServerTaken ||= live && row.server_addr === DEFAULT_SERVER_ADDR;
        if (live || existsSync(row.worktree)) taken.add(row.port);
        else registry.run("DELETE FROM instances WHERE worktree = ?", [row.worktree]);
      }
      let port = own?.port ?? DEFAULT_DEV_SERVER_PORT;
      if (own === undefined || !portFree(port)) {
        port = DEFAULT_DEV_SERVER_PORT;
        while (taken.has(port) || !portFree(port)) port++;
        if (port > LAST_PORT)
          throw new Error(`${DEFAULT_DEV_SERVER_PORT}〜${LAST_PORT} に空いているポートがありません`);
      }
      const serverAddr = requestedServerAddr ?? (defaultServerTaken ? "127.0.0.1:0" : DEFAULT_SERVER_ADDR);
      registry.run(
        "INSERT OR REPLACE INTO instances (worktree, port, server_addr, dev_pid, dev_started) VALUES (?, ?, ?, ?, ?)",
        [worktree, port, serverAddr, devPid, processStarted(devPid)],
      );
      return { port, serverAddr };
    })
    .immediate();
}

/** 本体が強制終了されたときにも止められるように、Electron の側（electron-vite）の PID を記録する。 */
export function recordDesktop(registry: Database, worktree: string, pid: number): void {
  registry.run("UPDATE instances SET desktop_pid = ?, desktop_started = ? WHERE worktree = ?", [
    pid,
    processStarted(pid),
    worktree,
  ]);
}

/** Windows の kill は強制終了で子に伝わらないので、子孫もまとめて終わらせる。ほかの OS では、合図を受けた側が子を終わらせる。 */
export function stopProcess(pid: number): void {
  if (process.platform === "win32") spawnSync("taskkill", ["/PID", String(pid), "/T", "/F"]);
  else process.kill(pid, "SIGTERM");
}

/** この worktree の記録にあるプロセスだけを止め、止めた PID を返す。 */
export async function stopInstance(registry: Database, worktree: string, timeoutMs = 10_000): Promise<number[]> {
  const row = registry.query<Row, [string]>("SELECT * FROM instances WHERE worktree = ?").get(worktree);
  const pids = row === null ? [] : livePids(row);
  if (row === null || pids[0] === undefined) return [];
  // 先頭は本体で、合図を受けると Electron とサーバーを終わらせてから終わる。本体が居なければ Electron の側に送る。
  stopProcess(pids[0]);
  const deadline = Date.now() + timeoutMs;
  for (let left = livePids(row); left.length > 0; left = livePids(row)) {
    if (Date.now() > deadline) throw new Error(`止まらないプロセスがあります（PID ${left.join(", ")}）`);
    await Bun.sleep(50);
  }
  return pids;
}
