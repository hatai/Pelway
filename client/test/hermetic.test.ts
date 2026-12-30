import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const SECRETS = [
  "OPENAI_API_KEY",
  "GH_TOKEN",
  "SLACK_SIGNING_SECRET",
  "AWS_ACCESS_KEY_ID",
  "GOOGLE_APPLICATION_CREDENTIALS",
  "PGPASSWORD",
  "GITHUB_PAT",
  "npm_config__authToken",
  "DATABASE_URL",
  "SSH_AUTH_SOCK",
  "__MISE_DIFF",
];
const HOME_OVERRIDES = ["XDG_CONFIG_HOME", "XDG_STATE_HOME", "CODEX_HOME", "GH_CONFIG_DIR", "GIT_CONFIG_GLOBAL"];
const PELWAY_SETTINGS = ["PELWAY_SERVER_URL", "PELWAY_CLIENT_DEBUG"];
const REMOVED = [...SECRETS, ...HOME_OVERRIDES, ...PELWAY_SETTINGS, "NODE_OPTIONS"];
const REAL_HOME = "/developer-home";

type Env = Record<string, string | undefined>;
let dir: string;
let seen: {
  home: string;
  homeExists: boolean;
  hour: number;
  workerHomes: Record<string, string>;
  workerPreloaded: boolean;
  envs: Record<string, Env>;
};

// 前処理はこの試験より先に済んでいるので、汚した環境で `bun test` をもう 1 つ起動して確かめる。
beforeAll(() => {
  dir = mkdtempSync(join(tmpdir(), "pelway-hermetic-test-"));
  const out = join(dir, "seen.json");
  const polluted = Object.fromEntries(REMOVED.map((name) => [name, "leaked"]));
  const child = Bun.spawnSync([process.execPath, "test", "./test/hermetic.probe.ts"], {
    cwd: join(import.meta.dirname, ".."),
    env: {
      ...process.env,
      ...polluted,
      HOME: REAL_HOME,
      USERPROFILE: REAL_HOME,
      TZ: "Asia/Tokyo",
      LANG: "de_DE.UTF-8",
      LC_ALL: "de_DE.UTF-8",
      MONKEYPATH: "kept",
      PROBE_OUT: out,
    },
  });
  if (child.exitCode !== 0) throw new Error(child.stderr.toString());
  seen = JSON.parse(readFileSync(out, "utf8"));
});

afterAll(() => rmSync(dir, { recursive: true, force: true }));

const WORKERS = ["worker", "nestedWorker", "nodeWorker"];
const SOURCES = [
  "process",
  "nodeSpawnSync",
  "bunSpawnSync",
  "bunSpawn",
  ...WORKERS.flatMap((from) => [from, `${from}BunSpawn`, `${from}BunSpawnSync`]),
];

describe.each(SOURCES)("bun test の環境（%s）", (from) => {
  const env = (): Env => seen.envs[from] ?? {};

  test("秘密めいた環境変数と、HOME や開発版や node の設定の上書きが無い", () => {
    expect(REMOVED.filter((name) => name in env())).toEqual([]);
  });

  test("HOME が一時ディレクトリになる", () => {
    expect(env()["HOME"]).toStartWith(join(tmpdir(), "pelway-client-test-home-"));
    expect(env()["USERPROFILE"]).toBe(env()["HOME"]);
  });

  test("TZ と LANG が固定され、LC_ALL で上書きされない", () => {
    expect([env()["TZ"], env()["LANG"], env()["LC_ALL"]]).toEqual(["UTC", "C.UTF-8", undefined]);
  });

  test("ほかの変数は残す", () => {
    // Windows の環境変数は名前の大文字と小文字を区別しないため、Path と書かれることがある。
    const pathName = Object.keys(env()).find((name) => name.toUpperCase() === "PATH");
    expect(pathName === undefined ? undefined : env()[pathName]).toBeTruthy();
    expect(env()["MONKEYPATH"]).toBe("kept");
  });
});

test("env を明示した Worker には、指定した環境がそのまま渡る", () => {
  expect(seen.envs["workerExplicit"]).toEqual({ GH_TOKEN: "given" });
});

test.each(WORKERS)("Worker の中の os.homedir() も、その Worker の HOME と同じ一時ディレクトリを返す（%s）", (from) => {
  expect(seen.workerHomes[from]).toBe(seen.home);
  expect(seen.workerHomes[from]).toBe(seen.envs[from]?.["HOME"] ?? "");
});

test("env を明示して HOME を省いた Worker でも、os.homedir() は開発者のホームを返さない", () => {
  expect(seen.workerHomes["workerExplicit"]).toBeTruthy();
  expect(seen.workerHomes["workerExplicit"]).not.toBe(REAL_HOME);
});

test("Worker に渡した preload も動く", () => {
  expect(seen.workerPreloaded).toBe(true);
});

test("os.homedir() と Date も、固定した HOME と TZ に従う", () => {
  expect(seen.home).toBe(seen.envs["process"]?.["HOME"] ?? "");
  expect(seen.homeExists).toBe(true);
  expect(seen.hour).toBe(0);
});

test("一時 HOME は、試験が終わると消す", () => {
  expect(seen.home).not.toBe(REAL_HOME);
  expect(existsSync(seen.home)).toBe(false);
});
