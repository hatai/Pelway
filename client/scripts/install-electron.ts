// Electron の本体を取ってくる（既にあれば何もしない）。`bun scripts/install-electron.ts` で使う。
// 取得は electron に同梱の install.js と同じ @electron/get と控えの場所で行い、展開は install.js に任せる。
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { pathToFileURL } from "node:url";

const WAITS_MS = [2_000, 8_000, 30_000];

/** 429 と 5xx の応答で失敗したときだけ、間を空けてやり直す。ほかの失敗はそのまま投げる。 */
export async function retryTransient<T>(run: () => Promise<T>, wait: (ms: number) => Promise<unknown>): Promise<T> {
  for (const ms of WAITS_MS) {
    try {
      return await run();
    } catch (error) {
      const status = (error as { response?: { status?: number } }).response?.status ?? 0;
      if (status !== 429 && status < 500) throw error;
      console.error(`install-electron: ${(error as Error).message}。${ms / 1000} 秒後にやり直します`);
      await wait(ms);
    }
  }
  return run();
}

function isInstalled(electronDir: string, version: string): boolean {
  try {
    return readFileSync(join(electronDir, "dist/version"), "utf8").replace(/^v/, "") === version;
  } catch {
    return false;
  }
}

async function installElectron(): Promise<void> {
  const desktop = createRequire(join(import.meta.dirname, "../apps/desktop/package.json"));
  const manifest = desktop.resolve("electron/package.json");
  const electronDir = dirname(manifest);
  const { version } = desktop(manifest) as { version: string };
  if (!isInstalled(electronDir, version)) {
    // electron が使う版をそのまま読む。包みの入口は ESM だけなので、パスを求めてから import する。
    const getEntry = pathToFileURL(createRequire(manifest).resolve("@electron/get")).href;
    const { downloadArtifact } = (await import(getEntry)) as {
      downloadArtifact(details: Record<string, unknown>): Promise<string>;
    };
    const env = process.env;
    const details = {
      version,
      artifactName: "electron",
      cacheRoot: env["electron_config_cache"],
      checksums: desktop("electron/checksums.json") as Record<string, string>,
      platform: env["ELECTRON_INSTALL_PLATFORM"] || env["npm_config_platform"] || process.platform,
      arch: env["ELECTRON_INSTALL_ARCH"] || env["npm_config_arch"] || process.arch,
    };
    await retryTransient(() => downloadArtifact(details), Bun.sleep);
  }
  const { status } = spawnSync("node", [join(electronDir, "install.js")], { stdio: "inherit" });
  if (status !== 0) throw new Error("Electron の本体を展開できませんでした");
}

if (import.meta.main) {
  try {
    await installElectron();
  } catch (error) {
    console.error(`install-electron: ${(error as Error).message}`);
    process.exit(1);
  }
}
