// hermetic.test.ts が、汚した環境で `bun test` を起動して読む。見えた環境を PROBE_OUT に書く。
// 名前を *.test.ts にしないのは、普段の `bun test` に拾わせないため。
import { test } from "bun:test";
import { spawnSync } from "node:child_process";
import { existsSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { Worker as NodeWorker } from "node:worker_threads";

// Worker の中で見えた環境とホームと、env を省いて起動した子に見えた環境を返す。
const WORKER_SOURCE = `
const command = [process.execPath, "-e", "console.log(JSON.stringify(process.env))"];
(async () => {
  require("node:worker_threads").parentPort.postMessage({
    env: { ...process.env },
    home: require("node:os").homedir(),
    preloaded: globalThis.probePreloaded === true,
    bunSpawn: await new Response(Bun.spawn(command).stdout).json(),
    bunSpawnSync: JSON.parse(Bun.spawnSync(command).stdout.toString()),
  });
})();`;
const NESTED_WORKER_SOURCE = `
const worker = new Worker(URL.createObjectURL(new Blob([${JSON.stringify(WORKER_SOURCE)}])));
worker.onmessage = (event) => postMessage(event.data);
worker.onerror = (event) => { throw new Error(event.message); };`;

type WorkerView = Record<"env" | "bunSpawn" | "bunSpawnSync", unknown> & { home: string; preloaded: boolean };

function viewFromWorker(source: string, options?: WorkerOptions): Promise<WorkerView> {
  const url = URL.createObjectURL(new Blob([source]));
  return new Promise((resolve, reject) => {
    const worker = options === undefined ? new Worker(url) : new Worker(url, options);
    worker.onmessage = (event) => resolve(event.data);
    worker.onerror = (event) => reject(new Error(event.message));
  });
}

function viewFromNodeWorker(): Promise<WorkerView> {
  return new Promise((resolve, reject) => {
    new NodeWorker(WORKER_SOURCE, { eval: true }).once("message", resolve).once("error", reject);
  });
}

test("見えた環境を書き出す", async () => {
  const command = [process.execPath, "-e", "console.log(JSON.stringify(process.env))"] as const;
  const [file, ...args] = command;
  const worker = await viewFromWorker(WORKER_SOURCE);
  const nestedWorker = await viewFromWorker(NESTED_WORKER_SOURCE);
  const nodeWorker = await viewFromNodeWorker();
  const explicit = await viewFromWorker(WORKER_SOURCE, { env: { GH_TOKEN: "given" } });
  const preload = `data:text/javascript,${encodeURIComponent("globalThis.probePreloaded = true")}`;
  const seen = {
    home: homedir(),
    homeExists: existsSync(homedir()),
    hour: new Date(0).getHours(),
    workerHomes: {
      worker: worker.home,
      nestedWorker: nestedWorker.home,
      nodeWorker: nodeWorker.home,
      workerExplicit: explicit.home,
    },
    workerPreloaded: (await viewFromWorker(WORKER_SOURCE, { preload })).preloaded,
    envs: {
      process: process.env,
      nodeSpawnSync: JSON.parse(spawnSync(file, args, { encoding: "utf8" }).stdout),
      bunSpawnSync: JSON.parse(Bun.spawnSync([...command]).stdout.toString()),
      bunSpawn: await new Response(Bun.spawn({ cmd: [...command] }).stdout).json(),
      worker: worker.env,
      workerBunSpawn: worker.bunSpawn,
      workerBunSpawnSync: worker.bunSpawnSync,
      nestedWorker: nestedWorker.env,
      nestedWorkerBunSpawn: nestedWorker.bunSpawn,
      nestedWorkerBunSpawnSync: nestedWorker.bunSpawnSync,
      nodeWorker: nodeWorker.env,
      nodeWorkerBunSpawn: nodeWorker.bunSpawn,
      nodeWorkerBunSpawnSync: nodeWorker.bunSpawnSync,
      workerExplicit: explicit.env,
    },
  };
  writeFileSync(process.env["PROBE_OUT"] ?? "", JSON.stringify(seen));
});
