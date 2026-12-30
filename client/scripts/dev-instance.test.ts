import { afterEach, expect, test } from "bun:test";
import { type ChildProcess, spawn } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { claimInstance, openRegistry, recordDesktop, registryPath, stopInstance } from "./dev-instance";
import { posixTest } from "../test/platform";

const dirs: string[] = [];
const children: ChildProcess[] = [];
afterEach(() => {
  for (const child of children.splice(0)) child.kill("SIGKILL");
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

/** 記録のファイルと、実在する worktree の代わりのディレクトリを作る。 */
function setup(...names: string[]) {
  const root = mkdtempSync(join(tmpdir(), "pelway-dev-instance-"));
  dirs.push(root);
  const file = join(root, "state/instances.sqlite");
  const worktrees = names.map((name) => {
    mkdirSync(join(root, name));
    return join(root, name);
  });
  return { file, registry: openRegistry(file), worktrees };
}

function sleeper(): { child: ChildProcess; pid: number; exit: Promise<unknown> } {
  const child = spawn(process.execPath, ["-e", "setInterval(() => {}, 1000)"], { stdio: "ignore" });
  children.push(child);
  return { child, pid: child.pid!, exit: new Promise((done) => child.on("close", done)) };
}

function deadPid(): number {
  return Bun.spawnSync([process.execPath, "-e", ""]).pid;
}

const running = ({ child }: { child: ChildProcess }) => child.exitCode === null && child.signalCode === null;

posixTest("worktree ごとに違うポートを割り当て、同じ worktree には同じポートを返す", () => {
  const { registry, worktrees } = setup("a", "b");
  const [a, b] = worktrees.map((worktree) => claimInstance(registry, worktree, deadPid()).port);
  expect(a).not.toBe(b);
  expect(claimInstance(registry, worktrees[0]!, deadPid()).port).toBe(a!);
});

posixTest("同時に割り当てても、ポートは重ならない", async () => {
  const names = ["a", "b", "c", "d", "e", "f"];
  const { file, worktrees } = setup(...names);
  const code = `import { claimInstance, openRegistry } from ${JSON.stringify(join(import.meta.dir, "dev-instance.ts"))};
console.log(claimInstance(openRegistry(process.argv[1]), process.argv[2], process.pid).port);`;
  const ports = await Promise.all(
    worktrees.map((worktree) =>
      new Response(Bun.spawn([process.execPath, "-e", code, file, worktree]).stdout).text().then(Number),
    ),
  );
  expect(ports.every((port) => port > 0)).toBe(true);
  expect(new Set(ports).size).toBe(names.length);
});

posixTest("使用中のポートは割り当てず、割り当て済みでも別のポートに替える", () => {
  const { registry, worktrees } = setup("a");
  const first = claimInstance(registry, worktrees[0]!, deadPid()).port;
  const other = Bun.listen({ hostname: "127.0.0.1", port: first, socket: { data() {} } });
  try {
    expect(claimInstance(registry, worktrees[0]!, deadPid()).port).not.toBe(first);
  } finally {
    other.stop(true);
  }
});

posixTest("消えた worktree のポートは、ほかの worktree に回す", () => {
  const { registry, worktrees } = setup("a", "b");
  const port = claimInstance(registry, worktrees[0]!, deadPid()).port;
  rmSync(worktrees[0]!, { recursive: true });
  expect(claimInstance(registry, worktrees[1]!, deadPid()).port).toBe(port);
});

posixTest("サーバーの既定のアドレスを使う開発版が動いているときだけ、空いているポートに替える", async () => {
  const { registry, worktrees } = setup("a", "b", "c");
  const [a, b] = [sleeper(), sleeper()];
  const addr = (index: number, pid: number, requested?: string) =>
    claimInstance(registry, worktrees[index]!, pid, requested).serverAddr;
  expect(addr(0, a.pid, "127.0.0.1:9999")).toBe("127.0.0.1:9999");
  expect(addr(1, b.pid)).toBe("127.0.0.1:8787");
  expect(addr(2, deadPid())).toBe("127.0.0.1:0");
  expect(addr(2, deadPid(), "127.0.0.1:8888")).toBe("127.0.0.1:8888");
  b.child.kill("SIGKILL");
  await b.exit;
  expect(addr(2, deadPid())).toBe("127.0.0.1:8787");
});

posixTest("同じ worktree で動いている間は、2 つ目を起動させない", () => {
  const { registry, worktrees } = setup("a");
  const dev = sleeper();
  claimInstance(registry, worktrees[0]!, dev.pid);
  expect(() => claimInstance(registry, worktrees[0]!, process.pid)).toThrow(String(dev.pid));
});

posixTest("止めるのは、その worktree の記録にあるプロセスだけ", async () => {
  const { registry, worktrees } = setup("a", "b");
  const [mine, others, unrelated] = [sleeper(), sleeper(), sleeper()];
  claimInstance(registry, worktrees[0]!, mine.pid);
  claimInstance(registry, worktrees[1]!, others.pid);
  expect(await stopInstance(registry, worktrees[0]!)).toEqual([mine.pid]);
  await mine.exit;
  expect(running(others)).toBe(true);
  expect(running(unrelated)).toBe(true);
  expect(await stopInstance(registry, worktrees[0]!)).toEqual([]);
});

posixTest("本体が強制終了されていても、残った Electron の側を止める", async () => {
  const { registry, worktrees } = setup("a");
  const [dev, desktop] = [sleeper(), sleeper()];
  claimInstance(registry, worktrees[0]!, dev.pid);
  recordDesktop(registry, worktrees[0]!, desktop.pid);
  dev.child.kill("SIGKILL");
  await dev.exit;
  expect(() => claimInstance(registry, worktrees[0]!, process.pid)).toThrow(String(desktop.pid));
  expect(await stopInstance(registry, worktrees[0]!)).toEqual([desktop.pid]);
  await desktop.exit;
});

posixTest("PID が使い回されて別のプロセスになっていたら、止めない", async () => {
  const { registry, worktrees } = setup("a");
  const reused = sleeper();
  claimInstance(registry, worktrees[0]!, reused.pid);
  registry.run("UPDATE instances SET dev_started = 'earlier'");
  expect(await stopInstance(registry, worktrees[0]!)).toEqual([]);
  expect(running(reused)).toBe(true);
});

test.skipIf(process.platform === "win32")("止まらないときは、止めたと報告せずにエラーにする", async () => {
  const { registry, worktrees } = setup("a");
  const child = spawn("sh", ["-c", "trap '' TERM; echo ready; while :; do sleep 0.1; done"], {
    stdio: ["ignore", "pipe", "ignore"],
  });
  children.push(child);
  await new Promise((done) => child.stdout.once("data", done));
  claimInstance(registry, worktrees[0]!, child.pid!);
  await expect(stopInstance(registry, worktrees[0]!, 200)).rejects.toThrow(String(child.pid));
});

test("記録は、worktree の外の利用者ごとの場所に置く", () => {
  expect(registryPath({ XDG_STATE_HOME: "/state" }, "linux")).toBe(
    join("/state", "pelway/client-dev/instances-v1.sqlite"),
  );
  expect(registryPath({ LOCALAPPDATA: "/local" }, "win32")).toBe(
    join("/local", "pelway/client-dev/instances-v1.sqlite"),
  );
});
