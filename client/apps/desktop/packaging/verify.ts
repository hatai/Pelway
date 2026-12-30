// 作った配布物の検査（`mise run desktop:verify-package`）。fuse・asar・ライセンスの一覧を確かめ、sha256 を出す。
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { extractFile, listPackage, statFile } from "@electron/asar";
import { FuseState, FuseV1Options, getCurrentFuseWire } from "@electron/fuses";
import { currentChannel } from "./channel";
import { listShippedPackages } from "./licenses";

/** 配布物で決まっていなければならない fuse の値（ADR 0014 の「Electron のセキュリティの既定」#19）。 */
const FUSES = [
  [FuseV1Options.RunAsNode, FuseState.DISABLE],
  [FuseV1Options.EnableNodeOptionsEnvironmentVariable, FuseState.DISABLE],
  [FuseV1Options.EnableNodeCliInspectArguments, FuseState.DISABLE],
  [FuseV1Options.GrantFileProtocolExtraPrivileges, FuseState.DISABLE],
  [FuseV1Options.EnableEmbeddedAsarIntegrityValidation, FuseState.ENABLE],
  [FuseV1Options.OnlyLoadAppFromAsar, FuseState.ENABLE],
] as const;

const sha256 = (bytes: Uint8Array) => createHash("sha256").update(bytes).digest("hex");

export async function checkFuses(executable: string): Promise<string[]> {
  const wire = await getCurrentFuseWire(executable);
  return FUSES.filter(([fuse, expected]) => wire[fuse] !== expected).map(
    ([fuse, expected]) =>
      `fuse ${FuseV1Options[fuse]} は ${FuseState[expected]} でなければならない: ${FuseState[wire[fuse] ?? -1] ?? "不明"}`,
  );
}

/** asar の外にアプリのコードが無いことと、中のファイルが header のハッシュと合うことを確かめる。 */
export function checkAsar(resources: string): string[] {
  const asar = join(resources, "app.asar");
  const failures = existsSync(join(resources, "app")) ? ["asar の外に app/ がある"] : [];
  // listPackage は先頭に区切りを付け、Windows では \ で区切る。
  const entries = listPackage(asar, { isPack: false }).map((entry) => entry.slice(1));
  const names = new Set(entries.map((entry) => entry.replaceAll("\\", "/")));
  for (const file of ["out/main/index.js", "out/preload/index.cjs", "out/renderer/index.html"]) {
    if (!names.has(file)) failures.push(`asar に ${file} が無い`);
  }
  if (names.has("node_modules")) failures.push("asar に node_modules が入っている");
  for (const entry of entries) {
    const stat = statFile(asar, entry);
    if ("files" in stat || "link" in stat) continue;
    if (sha256(extractFile(asar, entry)) !== stat.integrity?.hash)
      failures.push(`asar の ${entry} がハッシュと合わない`);
  }
  return failures;
}

export function checkLicenses(resources: string, packages: { name: string; version: string }[]): string[] {
  const read = (file: string) => {
    const path = join(resources, "licenses", file);
    return existsSync(path) ? readFileSync(path, "utf8") : "";
  };
  const chromium = read("chromium.html");
  const npmLines = new Set(read("npm.txt").split("\n"));
  const missing = [
    ...(read("electron.txt").includes("Electron contributors") ? [] : ["Electron"]),
    ...(chromium.includes("The Chromium Authors") ? [] : ["Chromium"]),
    ...(chromium.includes('<span class="title">Node.js</span>') ? [] : ["Node.js"]),
    ...packages.map(({ name, version }) => `${name}@${version}`).filter((heading) => !npmLines.has(heading)),
  ];
  return missing.map((name) => `ライセンスの一覧に ${name} が無い`);
}

/** 配布物のファイルごとの sha256 を、`sha256sum -c` で読める形で返す。 */
export function checksums(dir: string): string[] {
  const files = existsSync(dir) ? readdirSync(dir).filter((file) => /\.(AppImage|exe|dmg|zip)$/.test(file)) : [];
  if (files.length === 0) throw new Error(`${dir} に配布物が無い（先に mise run desktop:package で作る）`);
  return files.sort().map((file) => `${sha256(readFileSync(join(dir, file)))}  ${file}`);
}

/**
 * 検査するアプリの、実行ファイルと資源の場所。Linux では AppImage を workDir に展開したもの、
 * Windows と macOS では、electron-builder がインストーラーに詰めた元のフォルダを見る。
 */
function locateApps(dir: string, workDir: string): { name: string; executable: string; resources: string }[] {
  const { productName, executableName } = currentChannel(process.env);
  const names = readdirSync(dir);
  if (process.platform === "linux") {
    return names
      .filter((name) => name.endsWith(".AppImage"))
      .map((name, index) => {
        const cwd = mkdtempSync(join(workDir, `${index}-`));
        const { status } = spawnSync(join(dir, name), ["--appimage-extract"], { cwd, stdio: "ignore" });
        if (status !== 0) throw new Error(`${name} を展開できない`);
        const root = join(cwd, "squashfs-root");
        return { name, executable: join(root, executableName), resources: join(root, "resources") };
      });
  }
  if (process.platform === "win32") {
    return names
      .filter((name) => /^win-.*unpacked$/.test(name))
      .map((name) => ({
        name,
        executable: join(dir, name, `${executableName}.exe`),
        resources: join(dir, name, "resources"),
      }));
  }
  return names
    .map((name) => ({ name, app: join(dir, name, `${productName}.app`) }))
    .filter(({ app }) => existsSync(app))
    .map(({ name, app }) => ({ name, executable: app, resources: join(app, "Contents/Resources") }));
}

async function main(): Promise<void> {
  const desktop = join(import.meta.dirname, "..");
  const dir = join(desktop, currentChannel(process.env).outputDir);
  const sums = checksums(dir);
  const packages = listShippedPackages(desktop);
  const workDir = mkdtempSync(join(tmpdir(), "pelway-verify-package-"));
  try {
    const apps = locateApps(dir, workDir);
    if (apps.length === 0) throw new Error(`${dir} に、この OS で検査できるアプリが無い`);
    for (const { name, executable, resources } of apps) {
      const failures = [
        ...(await checkFuses(executable)),
        ...checkAsar(resources),
        ...checkLicenses(resources, packages),
      ];
      if (failures.length > 0) throw new Error([`${name} の検査に失敗した`, ...failures].join("\n  - "));
      console.log(`${name}: fuse・asar・ライセンスの一覧（npm の依存 ${packages.length} 件）は正しい`);
    }
  } finally {
    rmSync(workDir, { recursive: true, force: true });
  }
  console.log(sums.join("\n"));
}

if (import.meta.main) {
  try {
    await main();
  } catch (error) {
    console.error(`desktop:verify-package: ${(error as Error).message}`);
    process.exit(1);
  }
}
