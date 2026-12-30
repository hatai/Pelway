// process.env を変えても起動時の値を使い続ける bun の API を、いまの process.env に従わせる。
// 主スレッドは hermetic.ts、Worker の中は hermetic-worker.ts が呼ぶ。bun:test の afterAll は Worker の中で呼ぶと失敗するので、後片付けは hermetic.ts に置く。
import { syncBuiltinESMExports } from "node:module";
import os from "node:os";
import { join } from "node:path";
import workerThreads from "node:worker_threads";

const WORKER_PRELOAD = join(import.meta.dirname, "hermetic-worker.ts");

export function isolateRuntime(home: string): void {
  // bun の os.homedir() は、起動した後に変えた HOME を見ない。
  os.homedir = () => home;

  // Bun.spawn と Bun.spawnSync は、env を省くと process.env ではなく起動時の環境を子に渡すので、消した秘密が戻る。
  Bun.spawn = withTestEnv(Bun.spawn);
  Bun.spawnSync = withTestEnv(Bun.spawnSync);

  // グローバルの Worker も、env を省くと起動時の環境を受け取る。どちらの Worker の中でも上の API は起動時の値に戻るので、前処理を足す。
  globalThis.Worker = withTestPreload(Worker);
  workerThreads.Worker = withTestPreload(workerThreads.Worker);
  syncBuiltinESMExports();
}

function withTestEnv<T extends (...args: never[]) => unknown>(spawn: T): T {
  const wrapped = (first: object, second?: object) =>
    Reflect.apply(spawn, Bun, Array.isArray(first) ? [first, fillEnv(second)] : [fillEnv(first)]);
  return wrapped as unknown as T;
}

function withTestPreload<T extends new (...args: never[]) => object>(worker: T): T {
  return new Proxy(worker, {
    construct: (target, [url, options], newTarget) =>
      Reflect.construct(
        target,
        [url, { ...fillEnv(options), preload: [WORKER_PRELOAD, ...[options?.preload ?? []].flat()] }],
        newTarget,
      ),
  });
}

function fillEnv(options: { env?: unknown } = {}): object {
  return { ...options, env: options.env ?? visibleEnv() };
}

// 省いた env の代わりに、いま見えている環境を値のある変数だけで渡す。TZ と LANG は必ず固定した値を載せる（Windows の Bun は、省いたときに起動時の TZ を子へ渡すことがあるため）。
function visibleEnv(): Record<string, string> {
  const env: Record<string, string> = {};
  for (const [name, value] of Object.entries(process.env)) if (value !== undefined) env[name] = value;
  env["TZ"] = process.env["TZ"] ?? "UTC";
  env["LANG"] = process.env["LANG"] ?? "C.UTF-8";
  return env;
}
