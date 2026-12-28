// hermetic.test.ts が、汚した環境で `bun test` を起動して読む。見えた環境を PROBE_OUT に書く。
// 名前を *.test.ts にしないのは、普段の `bun test` に拾わせないため。
import { test } from "bun:test";
import { spawnSync } from "node:child_process";
import { existsSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";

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
    },
  };
  writeFileSync(process.env["PROBE_OUT"] ?? "", JSON.stringify(seen));
});
