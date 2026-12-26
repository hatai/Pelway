import { afterEach, describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { compare, medians, readTree, type Report, usage } from "./perf";

const dirs: string[] = [];
afterEach(() => {
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

interface FakeProcess {
  pid: number;
  ppid: number;
  args?: string[];
  pssKb?: number;
  ticks?: number;
}

/** /proc の代わり。プロセス名には、stat の区切りと紛れる空白と括弧を入れる。 */
function fakeProc(processes: FakeProcess[]): string {
  const dir = mkdtempSync(join(tmpdir(), "pelway-perf-"));
  dirs.push(dir);
  for (const { pid, ppid, args = [], pssKb, ticks = 0 } of processes) {
    mkdirSync(join(dir, String(pid)));
    const write = (name: string, text: string) => writeFileSync(join(dir, String(pid), name), text);
    write("stat", `${pid} (a) b (c) S ${ppid} 1 1 0 -1 0 0 0 0 0 ${ticks} 5 0 0 20 0 1 0 100 0 0`);
    write("cmdline", ["electron", ...args].join("\0"));
    if (pssKb !== undefined) write("smaps_rollup", `Rss:   ${pssKb * 2} kB\nPss:   ${pssKb} kB\nPss_Dirty: 1 kB\n`);
  }
  return dir;
}

const app = (rendererTicks = 0): FakeProcess[] => [
  { pid: 10, ppid: 1, pssKb: 1024 },
  { pid: 11, ppid: 10, args: ["--type=zygote"], pssKb: 1024 },
  { pid: 12, ppid: 11, args: ["--type=renderer"], pssKb: 2048, ticks: rendererTicks },
  { pid: 99, ppid: 1, args: ["--type=renderer"], pssKb: 9999 },
];

describe("プロセス木", () => {
  test("孫まで合計し、ほかのプロセスは数えない", () => {
    const tree = readTree(10, fakeProc(app()));
    expect(usage(tree, tree, 1)).toMatchObject({
      pss_mib: 4,
      rss_mib: 8,
      "pss_mib.main": 1,
      "pss_mib.zygote": 1,
      "pss_mib.renderer": 2,
    });
  });

  test("CPU は、間に使った分を 1 コアに対する割合にする", () => {
    const before = readTree(10, fakeProc(app(100)));
    const after = readTree(10, fakeProc(app(150)));
    expect(usage(before, after, 10)).toMatchObject({
      cpu_percent: 5,
      "cpu_percent.renderer": 5,
      "cpu_percent.main": 0,
    });
  });

  test("測る間に終わったプロセスは飛ばす", () => {
    const tree = readTree(10, fakeProc([...app(), { pid: 13, ppid: 10, args: ["--type=utility"] }]));
    expect(tree.map(({ pid }) => pid)).toEqual([10, 11, 12]);
  });

  test("メモリを読めないプロセスがあれば失敗する", () => {
    const dir = fakeProc([...app(), { pid: 13, ppid: 10 }]);
    // ディレクトリを読もうとすると、権限が無いときと同じく ENOENT 以外の失敗になる。
    mkdirSync(join(dir, "13", "smaps_rollup"));
    expect(() => readTree(10, dir)).toThrow();
  });

  test("アプリの本体が居なければ失敗する", () => {
    expect(() => readTree(77, fakeProc(app()))).toThrow("77");
  });
});

test("中央値は項目ごとに出し、回数が偶数なら中の 2 つの平均にする", () => {
  expect(medians([{ a: 10, b: 1 }, { a: 2 }, { a: 4 }])).toEqual({ a: 4, b: 1 });
  expect(medians([{ a: 1 }, { a: 100 }, { a: 2 }, { a: 4 }])).toEqual({ a: 3 });
});

describe("比較", () => {
  const report = (median: Report["median"], conditions: Partial<Report["conditions"]> = {}): Report => ({
    commit: "abc",
    load: 0.5,
    conditions: { os: "Linux 6", cpu: "x", display: "wayland", settleSeconds: 10, idleSeconds: 10, ...conditions },
    runs: [median],
    median,
  });

  test("前・後・差・割合を並べる", () => {
    const text = compare(report({ startup_ms: 400, pss_mib: 200 }), report({ startup_ms: 500, pss_mib: 150 }));
    expect(text).toMatch(/最初の描画 \(ms\)\s+400\.0\s+500\.0\s+\+100\.0\s+\+25\.0%/);
    expect(text).toMatch(/PSS \(MiB\)\s+200\.0\s+150\.0\s+-50\.0\s+-25\.0%/);
    expect(text).not.toContain("警告");
  });

  test("各回の値の範囲が重なる差には、ばらつき内と付ける", () => {
    const runs = (...values: number[]): Report => ({
      ...report({ startup_ms: values[1] ?? 0 }),
      runs: values.map((startup_ms) => ({ startup_ms })),
    });
    expect(compare(runs(200, 210, 300), runs(290, 400, 500))).toMatch(/\+90\.5%\s+ばらつき内/);
    expect(compare(runs(200, 210, 300), runs(301, 400, 500))).not.toContain("ばらつき内");
  });

  test("片方にしか無い項目は、差を出さずに並べる", () => {
    expect(compare(report({}), report({ "pss_mib.utility": 3 }))).toMatch(/PSS utility \(MiB\)\s+-\s+3\.0\s+-\s+-/);
  });

  test("条件が違うときは、どれが違うかを警告する", () => {
    expect(compare(report({}), report({}, { cpu: "y" }))).toContain("警告: 測った条件が違います（cpu: x / y）");
  });
});
