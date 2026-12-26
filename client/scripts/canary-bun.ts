// npm の `bun` 包みに入る OS ごとの bun（bun lint のため。ADR 0014）を起動する。mise の Node で動かす（`node scripts/canary-bun.ts lint`）。
// 依存の postinstall は走らせない（bunfig.toml の ignoreScripts）ので、npm の `bun` の bin は
// 置き換え前のままになる。代わりに、bun.lock の sha512 で照合して入った OS ごとの本体
// `@oven/bun-<OS>` の実行ファイルを直接起動する。見つからなければ失敗する。
import { spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { dirname, join, sep } from "node:path";

/** この機械の本体の包みの名前の後ろの部分（例: linux-x64、linux-x64-musl、darwin-aarch64）。 */
export function currentTarget(): string | undefined {
  const arch = ({ x64: "x64", arm64: "aarch64" } as Record<string, string>)[process.arch];
  const os = ({ linux: "linux", darwin: "darwin", win32: "windows", freebsd: "freebsd" } as Record<string, string>)[
    process.platform
  ];
  if (arch === undefined || os === undefined) return undefined;
  const report = process.report?.getReport() as { header?: { glibcVersionRuntime?: string } } | undefined;
  const header = report?.header;
  const musl = os === "linux" && header?.glibcVersionRuntime === undefined;
  return `${os}-${arch}${musl ? "-musl" : ""}`;
}

/**
 * clientDir/node_modules の中にある `@oven/bun-<target>` の実行ファイルのパスを返す。
 * clientDir/node_modules の外（親の node_modules、NODE_PATH、外を指すシンボリックリンク）で見つかった本体は
 * bun.lock で照合していないので返さない。見つからなければ undefined。
 */
export function findCanaryBinary(clientDir: string, target: string, platform: string): string | undefined {
  try {
    const modules = realpathSync(join(clientDir, "node_modules")) + sep;
    const fromClient = createRequire(join(clientDir, "package.json"));
    const fromBun = createRequire(fromClient.resolve("bun/package.json"));
    const pkg = fromBun.resolve(`@oven/bun-${target}/package.json`);
    const binary = join(dirname(pkg), "bin", platform === "win32" ? "bun.exe" : "bun");
    return existsSync(binary) && realpathSync(binary).startsWith(modules) ? binary : undefined;
  } catch {
    return undefined;
  }
}

const REENTRY_GUARD = "PELWAY_CANARY_BUN_REENTRY";

function stripAnsi(text: string): string {
  const parts: string[] = [];
  let plainStart = 0;
  let index = 0;
  while (index < text.length) {
    if (text.charCodeAt(index) !== 0x1b || text.charCodeAt(index + 1) !== 0x5b) {
      index += 1;
      continue;
    }
    parts.push(text.slice(plainStart, index));
    index += 2;
    while (index < text.length) {
      const code = text.charCodeAt(index);
      index += 1;
      if (code >= 0x40 && code <= 0x7e) break;
    }
    plainStart = index;
  }
  parts.push(text.slice(plainStart));
  return parts.join("");
}

export function probeLintSupport(
  binary: string,
  probeCwd: string,
  timeoutMs = 5000,
): { supported: boolean; detail: string; timedOut: boolean } {
  const result = spawnSync(binary, ["lint", "--no-script", "--help"], {
    cwd: probeCwd,
    encoding: "utf8",
    timeout: timeoutMs,
  });
  if (result.error !== undefined) {
    const code = (result.error as { code?: unknown }).code;
    return { supported: false, detail: result.error.message, timedOut: code === "ETIMEDOUT" };
  }
  return { supported: result.status === 0, detail: `exit ${result.status ?? "不明"}`, timedOut: false };
}

// import.meta.main の無い処理系では下の判定が偽になり、lint をせずに exit 0 で終わる。黙って通さずに失敗させる。
if (import.meta.main === undefined) {
  throw new Error(
    `canary-bun: この処理系（${process.version}）には import.meta.main が無い。mise.toml で固定した Node で動かす。`,
  );
}

if (import.meta.main) {
  const target = currentTarget();
  if (process.env[REENTRY_GUARD] === "1") {
    console.error(
      `canary-bun: bun lint が package.json の lint script に戻ってきたため停止した。@oven/bun-${target} の本体が bun lint を持たないか、script 解決が壊れている。client/package.json の bun と bun.lock を確かめる。`,
    );
    process.exit(1);
  }
  const binary =
    target === undefined ? undefined : findCanaryBinary(join(import.meta.dirname, ".."), target, process.platform);
  if (binary === undefined) {
    console.error(
      `canary-bun: @oven/bun-${target} の実行ファイルが見つからない。mise run client:bootstrap で入れ直す。`,
    );
    process.exit(1);
  }
  const args = process.argv.slice(2);
  if (args[0] === "lint") {
    const probeCwd = mkdtempSync(join(tmpdir(), "canary-bun-lint-probe-"));
    writeFileSync(join(probeCwd, "package.json"), "{}");
    let probe: { supported: boolean; detail: string; timedOut: boolean };
    try {
      probe = probeLintSupport(binary, probeCwd);
    } finally {
      rmSync(probeCwd, { recursive: true, force: true });
    }
    if (!probe.supported) {
      if (probe.timedOut) {
        console.error(
          `canary-bun: @oven/bun-${target} の本体の probe が時間内に終わらなかったため停止した（lint --no-script --help: ${probe.detail}）。bun lint の有無は未確認なので、再実行し、続くなら runner の遅延を確かめる。`,
        );
      } else {
        console.error(
          `canary-bun: @oven/bun-${target} の本体は bun lint を持たないため停止した（lint --no-script --help: ${probe.detail}）。npm の bun を bun lint を持つ canary に固定し、client/package.json と bun.lock を確かめる。`,
        );
      }
      process.exit(1);
    }
  }
  const runArgs =
    args[0] === "lint" && !args.slice(1).includes("--no-script") ? [args[0], "--no-script", ...args.slice(1)] : args;
  const result = spawnSync(binary, runArgs, {
    stdio: ["inherit", "inherit", "pipe"],
    encoding: "utf8",
    env: { ...process.env, [REENTRY_GUARD]: "1" },
    maxBuffer: 16 * 1024 * 1024,
  });
  const stderr = result.stderr ?? "";
  if (stderr !== "") process.stderr.write(stderr);
  if (result.error !== undefined) {
    console.error(`canary-bun: @oven/bun-${target} の本体の実行に失敗した: ${result.error.message}`);
  }
  const status = result.status ?? 1;
  const stderrForMatch = stripAnsi(stderr);
  const silentScriptSpawnFailure = status === 0 && /^error: Failed to run script lint:/m.test(stderrForMatch);
  const erroredAfterSuccess = result.error !== undefined && status === 0;
  if (silentScriptSpawnFailure) {
    console.error(
      "canary-bun: bun が script の起動失敗を exit 0 で返したため失敗として扱う。Bun は script 本体の起動失敗を終了コードに写さない。",
    );
  }
  process.exitCode = silentScriptSpawnFailure || erroredAfterSuccess ? 1 : status;
}
