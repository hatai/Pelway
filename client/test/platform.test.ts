import { expect, test } from "bun:test";
import { spawnSync } from "node:child_process";

test("flock を使う書き込み試験は Windows では選ばない", () => {
  const script = `
    import { test } from "bun:test";
    Object.defineProperty(process, "platform", { value: "win32" });
    const helpers = await import("./platform.ts");
    console.log(JSON.stringify({
      flockIsSkip: helpers.flockTest === test.skip,
      flockSymlinkIsSkip: helpers.flockSymlinkTest === test.skip,
    }));
  `;
  const probe = spawnSync("bun", ["-e", script], { cwd: import.meta.dir, encoding: "utf8" });
  expect(probe.stderr).toBe("");
  expect(probe.status).toBe(0);
  expect(JSON.parse(probe.stdout)).toEqual({ flockIsSkip: true, flockSymlinkIsSkip: true });
});
