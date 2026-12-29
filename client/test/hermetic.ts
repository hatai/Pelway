// bun test の前に最初に読み込み、試験を開発者の環境から切り離す。
// 秘密めいた環境変数を消し、HOME を一時ディレクトリに、TZ と LANG を決まった値にする。
import { afterAll } from "bun:test";
import { mkdtempSync, rmSync } from "node:fs";
import { syncBuiltinESMExports } from "node:module";
import os from "node:os";
import { join } from "node:path";

// 消す環境変数の名前の決まり。ここだけに置く。
const REMOVED_NAMES = [
  // 秘密を持つ名前。試験が本物の鍵で外につながったり、失敗の出力に値を残したりしないようにする。
  // AWS_ACCESS_KEY_ID のように途中に来る名前も、PGPASSWORD のように前の語とつながる名前も当てる。
  /(KEY|TOKEN|SECRET|PASSWORD|PASSWD|PASSPHRASE|CREDENTIAL)S?(_|$)/i,
  // PAT は短いので、PATH や COMPAT に当たらないよう語の全体で見る。
  /(^|_)PAT(_|$)/i,
  // 名前は秘密に見えないが、値にパスワードを含む URL と、鍵を使える ssh-agent の口。
  /^(DATABASE_URL|SSH_AUTH_SOCK)$/i,
  // mise が、変えた環境変数の元の値と新しい値をまとめて入れておく変数。秘密も入りうる。
  /^__MISE_/i,
  // HOME を変えても、設定や状態の置き場所を本物のホームに向けたままにする上書き。
  /^XDG_|_HOME$|_CONFIG_DIR$|^GIT_CONFIG_GLOBAL$|^(LOCAL)?APPDATA$/i,
  // 開発版の接続先やデバッグの切り替え。設定したままだと、main や client:dev の試験の結果が変わる。
  /^PELWAY_/i,
  // node の起動の設定。存在しないモジュールの --require などがあると、試験が起動する node が落ちる。
  /^NODE_OPTIONS$/i,
  // LANG より優先される言語の指定。
  /^(LC_.*|LANGUAGE)$/i,
];

for (const name of Object.keys(process.env)) {
  if (REMOVED_NAMES.some((pattern) => pattern.test(name))) delete process.env[name];
}

const home = mkdtempSync(join(os.tmpdir(), "pelway-client-test-home-"));
afterAll(() => rmSync(home, { recursive: true, force: true }));
Object.assign(process.env, { HOME: home, USERPROFILE: home, TZ: "UTC", LANG: "C.UTF-8" });

// bun の os.homedir() は、起動した後に変えた HOME を見ない。
os.homedir = () => home;
syncBuiltinESMExports();

// Bun.spawn と Bun.spawnSync は、env を省くと process.env ではなく起動時の環境を子に渡すので、消した秘密が戻る。
function withTestEnv<T extends (...args: never[]) => unknown>(spawn: T): T {
  const wrapped = (first: object, second?: object) =>
    Reflect.apply(spawn, Bun, Array.isArray(first) ? [first, fillEnv(second)] : [fillEnv(first)]);
  return wrapped as unknown as T;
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

Bun.spawn = withTestEnv(Bun.spawn);
Bun.spawnSync = withTestEnv(Bun.spawnSync);

// グローバルの Worker も、env を省くと起動時の環境を受け取る。node:worker_threads の Worker は process.env を受け取るので、包まない。
globalThis.Worker = new Proxy(Worker, {
  construct: (target, [url, options], newTarget) => Reflect.construct(target, [url, fillEnv(options)], newTarget),
});
