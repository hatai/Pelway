import { expect, test } from "bun:test";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtempSync, rmSync } from "node:fs";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { retryingFetch } from "./install-electron";

/** 応答の状態を順に返し、尽きたら 200 を返す fetch。 */
function answering(statuses: number[]) {
  const waits: number[] = [];
  let calls = 0;
  const inner = async () => new Response(null, { status: statuses[calls++] ?? 200 });
  const fetch = retryingFetch(inner, async (ms) => void waits.push(ms));
  return { get: () => fetch("https://example.com/electron.zip"), waits, calls: () => calls };
}

test.each([429, 500, 503])("%d はやり直す", async (status) => {
  const target = answering([status, status]);
  expect((await target.get()).status).toBe(200);
  expect(target.calls()).toBe(3);
  expect(target.waits[1]).toBeGreaterThan(target.waits[0] ?? Infinity);
});

test("一時的な失敗が続いても、限られた回数で失敗の応答を返す", async () => {
  const target = answering(Array.from({ length: 100 }, () => 503));
  expect((await target.get()).status).toBe(503);
  expect(target.calls()).toBe(4);
});

test.each([403, 404])("%d はやり直さない", async (status) => {
  const target = answering([status]);
  expect((await target.get()).status).toBe(status);
  expect(target.calls()).toBe(1);
  expect(target.waits).toEqual([]);
});

test("つながらないときは、やり直さずに失敗する", async () => {
  let calls = 0;
  const fetch = retryingFetch(
    () => {
      calls++;
      return Promise.reject(new TypeError("fetch failed"));
    },
    async () => {},
  );
  await expect(fetch("https://example.com/")).rejects.toThrow("fetch failed");
  expect(calls).toBe(1);
});

test("electron の install.js が控えを使わずに取るときも、503 はやり直し、404 で失敗する", async () => {
  const requests: string[] = [];
  const server = createServer((request, response) => {
    requests.push(request.url ?? "");
    response.writeHead(requests.length === 1 ? 503 : 404).end();
  }).listen(0, "127.0.0.1");
  await once(server, "listening");
  const { port } = server.address() as AddressInfo;
  const work = mkdtempSync(join(tmpdir(), "pelway-electron-"));
  try {
    const child = spawn("node", [join(import.meta.dirname, "install-electron.ts")], {
      env: {
        PATH: process.env["PATH"],
        ELECTRON_MIRROR: `http://127.0.0.1:${port}/`,
        // 本体が入っている PC でも取りに行かせる。
        ELECTRON_OVERRIDE_DIST_PATH: join(work, "none"),
        electron_config_cache: join(work, "cache"),
        force_no_cache: "true",
      },
      stdio: "ignore",
    });
    expect(await once(child, "exit")).toEqual([1, null]);
    expect(requests).toHaveLength(2);
    expect(requests[1]).toBe(requests[0] ?? "");
  } finally {
    server.close();
    rmSync(work, { recursive: true, force: true });
  }
}, 20_000);
