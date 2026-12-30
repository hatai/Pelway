// Electron の本体を取ってくる（既にあれば何もしない）。`node scripts/install-electron.ts` で使う。
// 中身は electron に同梱の install.js で、その取得が使う fetch にだけ、一時的な失敗のやり直しを足す。
import { createRequire } from "node:module";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";

const WAITS_MS = [2_000, 8_000, 30_000];

type Fetch = (...args: Parameters<typeof globalThis.fetch>) => Promise<Response>;

/** 429 と 5xx の応答のときだけ、間を空けてやり直す。ほかの応答と失敗はそのまま返す。 */
export function retryingFetch(inner: Fetch, wait: (ms: number) => Promise<unknown>): Fetch {
  return async (...args) => {
    for (const ms of WAITS_MS) {
      const response = await inner(...args);
      if (response.status !== 429 && response.status < 500) return response;
      await response.body?.cancel();
      console.error(`install-electron: 応答が ${response.status} だったので、${ms / 1000} 秒後にやり直します`);
      await wait(ms);
    }
    return inner(...args);
  };
}

if (import.meta.main) {
  globalThis.fetch = retryingFetch(globalThis.fetch, sleep) as typeof globalThis.fetch;
  createRequire(join(import.meta.dirname, "../apps/desktop/package.json"))("electron/install.js");
}
