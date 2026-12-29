// hermetic.test.ts が、汚した環境で `bun test` を起動して読む。見えた環境を PROBE_OUT に書く。
// 名前を *.test.ts にしないのは、普段の `bun test` に拾わせないため。
import { test } from "bun:test";
import { spawnSync } from "node:child_process";
import { existsSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { Worker as NodeWorker } from "node:worker_threads";

const WORKER_SOURCE = "require('node:worker_threads').parentPort.postMessage({ ...process.env })";

function workerEnv(options?: WorkerOptions): Promise<unknown> {
  const url = URL.createObjectURL(new Blob([WORKER_SOURCE]));
  return new Promise((resolve, reject) => {
    const worker = options === undefined ? new Worker(url) : new Worker(url, options);
    worker.onmessage = (event) => resolve(event.data);
    worker.onerror = (event) => reject(new Error(event.message));
  });
}

function nodeWorkerEnv(): Promise<unknown> {
  return new Promise((resolve, reject) => {
    new NodeWorker(WORKER_SOURCE, { eval: true }).once("message", resolve).once("error", reject);
  });
}

test("見えた環境を書き出す", async () => {
  const command = [process.execPath, "-e", "console.log(JSON.stringify(process.env))"] as const;
  const [file, ...args] = command;
  const seen = {
    home: homedir(),
    homeExists: existsSync(homedir()),
    hour: new Date(0).getHours(),
    envs: {
      process: process.env,
      nodeSpawnSync: JSON.parse(spawnSync(file, args, { encoding: "utf8" }).stdout),
      bunSpawnSync: JSON.parse(Bun.spawnSync([...command]).stdout.toString()),
      bunSpawn: await new Response(Bun.spawn({ cmd: [...command] }).stdout).json(),
      worker: await workerEnv(),
      workerExplicit: await workerEnv({ env: { GH_TOKEN: "given" } }),
      nodeWorker: await nodeWorkerEnv(),
    },
  };
  writeFileSync(process.env["PROBE_OUT"] ?? "", JSON.stringify(seen));
});
