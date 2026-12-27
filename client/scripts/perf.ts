// ビルドしたアプリの起動時間と、プロセス木全体のメモリ・CPU を測る。2 つの結果の差も出す。
import { type ChildProcess, execFileSync, spawn } from "node:child_process";
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { cpus, loadavg, release, tmpdir, type } from "node:os";
import { join, resolve } from "node:path";
import { parseArgs } from "node:util";
import type { EnvLike } from "../apps/desktop/src/main/server-config";
import { runDev } from "./dev";
import { withAppWindow } from "./dev-drive";

const USAGE = `使い方:
  mise run client:perf -- --out <保存先.json> [--runs <回数>]   ビルドして測り、保存する
  bun client/scripts/perf.ts compare <前.json> <後.json>        2 つの結果の差を出す`;
/** ADR 0014 のメモリの目標。 */
const MEMORY_TARGET_MIB = 800;
/** 起動の仕事が落ち着くまで待つ時間と、その後で CPU を測る時間。後者は、画面がサーバーを取り直す間隔（`useLiveSession.ts` の POLL_INTERVAL_MS）の整数倍にする。 */
const SETTLE_SECONDS = 5;
const IDLE_SECONDS = 6;
/** /proc の CPU 時間の単位。Linux は利用者に見せる値を 1 秒 100 刻みに固定している。 */
const TICKS_PER_SECOND = 100;
/** 読んでいる途中でプロセスが入れ替わったときに、読む回数の上限。 */
const MAX_READS = 10;

/** 項目の名前から値へ。`pss_mib.renderer` のように、点の後ろはプロセスの種別。 */
type Metrics = Record<string, number>;

export interface Report {
  commit: string;
  /** 測り終えた時点の、1 分間の負荷平均。ほかの作業が動いていたかの手がかりにする。 */
  load: number;
  conditions: { os: string; cpu: string; display: string; settleSeconds: number; idleSeconds: number };
  runs: Metrics[];
  median: Metrics;
}

interface ProcessSample {
  pid: number;
  parent: number;
  kind: string;
  pssKb: number;
  rssKb: number;
  /** 自分が使った CPU 時間。 */
  ticks: number;
  /** 終わった子（その子孫を含む）から引き継いだ CPU 時間。 */
  childTicks: number;
}

/** 測る間に終わったプロセスは null にする。権限が無いなどの失敗は、合計が小さく出ないようにそのまま投げる。 */
export function readIfAlive(file: string): string | null {
  try {
    return readFileSync(file, "utf8");
  } catch (error) {
    if (["ENOENT", "ESRCH"].includes((error as NodeJS.ErrnoException).code ?? "")) return null;
    throw error;
  }
}

type CpuTimes = Pick<ProcessSample, "pid" | "parent" | "ticks" | "childTicks">;

/** root とその子孫。renderer と GPU は zygote の子になるので、直接の子だけでは足りない。 */
function scanTree(root: number, procDir: string, read: typeof readIfAlive): CpuTimes[] {
  const processes = new Map<number, CpuTimes>();
  const children = new Map<number, number[]>();
  for (const pid of readdirSync(procDir)
    .filter((name) => /^[0-9]+$/.test(name))
    .map(Number)
    .sort((a, b) => a - b)) {
    const stat = read(join(procDir, String(pid), "stat"));
    if (stat === null) continue;
    // プロセス名は空白と括弧を含みうるので、最後の括弧の後ろから数える。
    const fields = stat.slice(stat.lastIndexOf(")") + 2).split(" ");
    const parent = Number(fields[1]);
    const sum = (first: number) => Number(fields[first]) + Number(fields[first + 1]);
    children.set(parent, [...(children.get(parent) ?? []), pid]);
    processes.set(pid, { pid, parent, ticks: sum(11), childTicks: sum(13) });
  }
  const pids = [root];
  for (const pid of pids) pids.push(...(children.get(pid) ?? []));
  return pids.flatMap((pid) => processes.get(pid) ?? []);
}

/**
 * プロセス木のメモリと CPU を読む。読んでいる途中で子が回収されると、その CPU 時間が子にも親にも入らない。
 * 前後の 2 回の走査で、居るプロセスと、終わった子から引き継いだ CPU 時間が同じになるまで取り直す。
 */
export function readTree(root: number, procDir = "/proc", read = readIfAlive): ProcessSample[] {
  const state = (tree: CpuTimes[]) => tree.map(({ pid, childTicks }) => `${pid}:${childTicks}`).join();
  for (let attempt = 0; attempt < MAX_READS; attempt++) {
    const tree = scanTree(root, procDir, read);
    if (tree[0]?.pid !== root) throw new Error(`アプリ（PID ${root}）が動いていません`);
    const samples = tree.flatMap((times) => readSample(times, procDir, read) ?? []);
    if (samples.length === tree.length && state(scanTree(root, procDir, read)) === state(tree)) return samples;
  }
  throw new Error("プロセスの入れ替わりが収まらないので、メモリと CPU を集計できません");
}

function readSample(times: CpuTimes, procDir: string, read: typeof readIfAlive): ProcessSample | null {
  const { pid } = times;
  const memory = read(join(procDir, String(pid), "smaps_rollup"));
  const args = read(join(procDir, String(pid), "cmdline"));
  if (memory === null || args === null) return null;
  const kb = (name: string) => {
    const value = new RegExp(`^${name}:\\s+([0-9]+) kB$`, "m").exec(memory)?.[1];
    if (value === undefined) throw new Error(`PID ${pid} の ${name} を読めません`);
    return Number(value);
  };
  const kind = /--type=([\w-]+)/.exec(args)?.[1] ?? "main";
  return { ...times, kind, pssKb: kb("Pss"), rssKb: kb("Rss") };
}

/**
 * 後の時点のメモリと、2 つの時点の間の CPU（1 コアを使い切ると 100%）を、合計と種別ごとに出す。
 * 間に終わったプロセスの CPU は、引き継いだ親の種別に入る。
 */
export function usage(before: ProcessSample[], after: ProcessSample[], seconds: number): Metrics {
  const alive = new Set(after.map(({ pid }) => pid));
  const start = new Map(before.map(({ pid, ticks, childTicks }) => [pid, { ticks, childTicks }]));
  // 親は、子が前の時点までに使った分も一緒に引き継ぐので、その分を親の始まりの値に足す。子孫から先に見る。
  for (const { pid, parent } of before.toReversed()) {
    const [own, heir] = [start.get(pid), start.get(parent)];
    if (!alive.has(pid) && own !== undefined && heir !== undefined) heir.childTicks += own.ticks + own.childTicks;
  }
  const metrics: Metrics = {};
  const add = (name: string, kind: string, value: number) => {
    for (const key of [name, `${name}.${kind}`]) metrics[key] = (metrics[key] ?? 0) + value;
  };
  for (const { pid, kind, pssKb, rssKb, ticks, childTicks } of after) {
    const from = start.get(pid) ?? { ticks: 0, childTicks: 0 };
    if (childTicks < from.childTicks)
      throw new Error(`終わった子の CPU 時間が親（PID ${pid}）に入っていないので、CPU を集計できません`);
    add("pss_mib", kind, pssKb / 1024);
    add("rss_mib", kind, rssKb / 1024);
    add("cpu_percent", kind, ((ticks + childTicks - from.ticks - from.childTicks) / TICKS_PER_SECOND / seconds) * 100);
  }
  return metrics;
}

/** 各回の値。その回に居なかった種別は、何も使っていないので 0 とする。 */
const valuesOf = (runs: Metrics[], key: string) => runs.map((run) => run[key] ?? 0);

export function medians(runs: Metrics[]): Metrics {
  const keys = [...new Set(runs.flatMap((run) => Object.keys(run)))].sort();
  return Object.fromEntries(
    keys.map((key) => {
      const values = valuesOf(runs, key).sort((a, b) => a - b);
      const middle = values.slice(Math.ceil(values.length / 2) - 1, Math.floor(values.length / 2) + 1);
      return [key, middle.reduce((sum, value) => sum + value, 0) / middle.length];
    }),
  );
}

const LABELS: Record<string, [string, string]> = {
  startup_ms: ["最初の描画", "ms"],
  pss_mib: ["PSS", "MiB"],
  rss_mib: ["RSS", "MiB"],
  cpu_percent: ["CPU", "%"],
};

function label(key: string): string {
  const [name = "", kind] = key.split(".");
  const [title, unit] = LABELS[name] ?? [name, ""];
  return `${title}${kind === undefined ? "" : ` ${kind}`} (${unit})`;
}

/** 見出しに全角文字があるので、端末での幅をそろえる。 */
function table(rows: string[][]): string {
  const widths = (rows[0] ?? []).map((_, column) => Math.max(...rows.map((row) => Bun.stringWidth(row[column] ?? ""))));
  return rows
    .map((row) =>
      row
        .map((cell, column) => {
          const space = " ".repeat((widths[column] ?? 0) - Bun.stringWidth(cell));
          return column === 0 ? cell + space : space + cell;
        })
        .join("  "),
    )
    .join("\n");
}

export function compare(before: Report, after: Report): string {
  const signed = (value: number) => `${value > 0 ? "+" : ""}${value.toFixed(1)}`;
  const keys = [...new Set([...Object.keys(before.median), ...Object.keys(after.median)])].sort();
  const range = (report: Report, key: string) => {
    const values = valuesOf(report.runs, key);
    return { min: Math.min(...values), max: Math.max(...values) };
  };
  const rows = keys.map((key) => {
    const [x, y] = [range(before, key), range(after, key)];
    const [a, b] = [before.median[key] ?? 0, after.median[key] ?? 0];
    return [
      label(key),
      a.toFixed(1),
      b.toFixed(1),
      signed(b - a),
      a === 0 ? "-" : `${signed(((b - a) / a) * 100)}%`,
      a !== b && x.min <= y.max && y.min <= x.max ? "ばらつき内" : "",
    ];
  });
  const names = Object.keys(before.conditions) as (keyof Report["conditions"])[];
  const different = names
    .filter((name) => before.conditions[name] !== after.conditions[name])
    .map((name) => `${name}: ${before.conditions[name]} / ${after.conditions[name]}`);
  return [
    ...[before, after].map(
      ({ commit, runs, load }, index) =>
        `${index === 0 ? "前" : "後"}: ${commit}（${runs.length} 回の中央値、負荷平均 ${load.toFixed(1)}）`,
    ),
    ...(different.length === 0 ? [] : [`警告: 測った条件が違います（${different.join("、")}）`]),
    table([["項目", "前", "後", "差", "割合", ""], ...rows]),
  ].join("\n");
}

let running: ChildProcess | undefined;

/** アプリを 1 回起動して測り、終わらせる。 */
async function measureOnce(userDataDir: string, idleSeconds = IDLE_SECONDS): Promise<Metrics> {
  const desktopDir = join(import.meta.dirname, "../apps/desktop");
  const electron = createRequire(join(desktopDir, "package.json"))("electron") as string;
  rmSync(join(userDataDir, "DevToolsActivePort"), { force: true });
  // 開発サーバーの画面ではなく、ビルドした画面を読ませる。
  const env = { ...process.env, PELWAY_CLIENT_DEBUG: "1", ELECTRON_RENDERER_URL: undefined };
  const startedAt = Date.now();
  const app = spawn(electron, [desktopDir, `--user-data-dir=${userDataDir}`], { env, stdio: "ignore" });
  running = app;
  const closed = new Promise<void>((done, reject) => {
    app.on("error", reject);
    app.on("close", () => done());
  });
  try {
    await Promise.race([Bun.sleep(SETTLE_SECONDS * 1000), closed]);
    if (app.pid === undefined) throw new Error("Electron を起動できません");
    const before = readTree(app.pid);
    const from = performance.now();
    await Bun.sleep(idleSeconds * 1000);
    const metrics = usage(before, readTree(app.pid), (performance.now() - from) / 1000);
    // 描画の時刻は画面の側に残るので、測る対象に触らないように最後に読む。
    const paintedAt = await withAppWindow(userDataDir, async (send) => {
      const { result } = await send<{ result: { value?: number } }>("Runtime.evaluate", {
        expression:
          'performance.timeOrigin + performance.getEntriesByName("first-contentful-paint")[0]?.startTime || undefined',
        returnByValue: true,
      });
      return result.value;
    });
    if (paintedAt === undefined) throw new Error("最初の描画の記録がありません");
    return { startup_ms: paintedAt - startedAt, ...metrics };
  } finally {
    app.kill();
    await closed;
    running = undefined;
  }
}

async function measure(out: string, count: number): Promise<void> {
  const userDataDir = mkdtempSync(join(tmpdir(), "pelway-perf-"));
  process.on("exit", () => rmSync(userDataDir, { recursive: true, force: true }));
  for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"] as const) {
    process.on(signal, () => {
      // Electron は終わる間際にもユーザーデータに書くので、終わってから消す。
      if (running === undefined) process.exit(1);
      running.once("close", () => process.exit(1));
      running.kill();
    });
  }
  console.log("1 回目は、ファイルの読み込みと初回だけの準備を含むので捨てます");
  await measureOnce(userDataDir, 0);
  const runs: Metrics[] = [];
  for (let run = 1; run <= count; run++) {
    const metrics = await measureOnce(userDataDir);
    runs.push(metrics);
    const { startup_ms = NaN, pss_mib = NaN, cpu_percent = NaN } = metrics;
    console.log(
      `${run}/${count}: 最初の描画 ${startup_ms.toFixed(0)} ms、PSS ${pss_mib.toFixed(1)} MiB、CPU ${cpu_percent.toFixed(1)}%`,
    );
  }
  const report: Report = {
    commit: execFileSync("git", ["describe", "--always", "--dirty"], { encoding: "utf8" }).trim(),
    load: loadavg()[0] ?? 0,
    conditions: {
      os: `${type()} ${release()}`,
      cpu: cpus()[0]?.model ?? "",
      display: process.env["WAYLAND_DISPLAY"] ?? process.env["DISPLAY"] ?? "",
      settleSeconds: SETTLE_SECONDS,
      idleSeconds: IDLE_SECONDS,
    },
    runs,
    median: medians(runs),
  };
  writeFileSync(out, `${JSON.stringify(report, null, 2)}\n`, { flag: "wx" });
  const rows = Object.entries(report.median).map(([key, value]) => [label(key), value.toFixed(1)]);
  console.log(table([["項目", `${count} 回の中央値`], ...rows]));
  const verdict = (report.median["pss_mib"] ?? NaN) <= MEMORY_TARGET_MIB ? "以下" : "を超過";
  console.log(`PSS の合計は、ADR 0014 の目標 ${MEMORY_TARGET_MIB} MiB ${verdict}。保存しました: ${out}`);
}

/**
 * 専用のデモサーバーを空いているポートで起動する環境。利用者が設定した DB・LLM・メールの接続先や鍵を使うと、
 * 測るたびにそこへ書き込み、画面の中身も変わるので、Pelway の設定はどれも引き継がない。
 */
export function measureEnv(env: EnvLike): EnvLike {
  const inherited = Object.entries(env).filter(([name]) => !name.startsWith("PELWAY_"));
  return { ...Object.fromEntries(inherited), PELWAY_DEMO_BIND_ADDR: "127.0.0.1:0" };
}

async function main(args: string[]): Promise<number> {
  const { positionals, values } = parseArgs({
    args,
    allowPositionals: true,
    options: { out: { type: "string" }, runs: { type: "string", default: "5" } },
  });
  const [command, before, after] = positionals;
  if (command === "compare" && before !== undefined && after !== undefined) {
    const read = (file: string) => JSON.parse(readFileSync(file, "utf8")) as Report;
    console.log(compare(read(before), read(after)));
    return 0;
  }
  const runs = Number(values.runs);
  if (values.out === undefined || !Number.isInteger(runs) || runs < 1) throw new Error(USAGE);
  if (process.platform !== "linux") throw new Error("測れるのは Linux だけです");
  // mise は client/ で動かすので、相対パスは利用者が居た場所から数える。
  const out = resolve(process.env["MISE_ORIGINAL_CWD"] ?? ".", values.out);
  if (command === "measure-app") {
    await measure(out, runs);
    return 0;
  }
  if (command !== "measure") throw new Error(USAGE);
  if (existsSync(out)) throw new Error(`${out} がもうあります。別の名前を指定してください`);
  const cwd = join(import.meta.dirname, "../..");
  return runDev(
    { file: "cargo", args: ["run", "-p", "pelway-http", "--bin", "pelway-demo-server"], cwd },
    {
      file: process.execPath,
      args: [import.meta.path, "measure-app", "--out", out, "--runs", String(runs)],
      cwd,
    },
    measureEnv(process.env),
    () => undefined,
  );
}

if (import.meta.main) {
  try {
    process.exit(await main(process.argv.slice(2)));
  } catch (error) {
    console.error(`perf: ${(error as Error).message}`);
    process.exit(1);
  }
}
