import { afterEach, beforeEach, expect, test } from "bun:test";
import { createPackage } from "@electron/asar";
import { FuseState, FuseV1Options } from "@electron/fuses";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { CHANNELS } from "./channel";
import config from "../electron-builder.config";
import signedConfig from "../electron-builder.signed.config";
import { npmLicensesText } from "./licenses";
import { forgetArtifacts, recordArtifacts, verifiedChecksums } from "./sums";
import { checkAsar, checkFuses, checkLicenses, checkManifests, checkUpdateConfig, findUnpackedApps } from "./verify";

// @electron/asar は読んだ asar の header をパスごとに覚えるので、試験ごとに別の場所を使う。
let root: string;
beforeEach(() => {
  root = mkdtempSync(join(tmpdir(), "pelway-package-"));
});
afterEach(() => rmSync(root, { recursive: true, force: true }));

/** Electron の本体に埋め込まれた fuse の並びだけを持つファイル。 */
function writeExecutable(changed: Partial<Record<FuseV1Options, FuseState>> = {}): string {
  const wire = Array.from({ length: 9 }, () => FuseState.DISABLE);
  wire[FuseV1Options.EnableEmbeddedAsarIntegrityValidation] = FuseState.ENABLE;
  wire[FuseV1Options.OnlyLoadAppFromAsar] = FuseState.ENABLE;
  for (const [fuse, state] of Object.entries(changed)) wire[Number(fuse)] = state;
  const file = join(root, "pelway");
  writeFileSync(
    file,
    Buffer.from(["dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX", String.fromCharCode(1, wire.length, ...wire)].join("")),
  );
  return file;
}

test("fuse が決めたとおりなら通る", async () => {
  expect(await checkFuses(writeExecutable())).toEqual([]);
});

test.each([
  [FuseV1Options.RunAsNode, FuseState.ENABLE],
  [FuseV1Options.EnableNodeOptionsEnvironmentVariable, FuseState.ENABLE],
  [FuseV1Options.EnableNodeCliInspectArguments, FuseState.ENABLE],
  [FuseV1Options.EnableEmbeddedAsarIntegrityValidation, FuseState.DISABLE],
  [FuseV1Options.OnlyLoadAppFromAsar, FuseState.DISABLE],
  [FuseV1Options.GrantFileProtocolExtraPrivileges, FuseState.ENABLE],
])("fuse %d が外れていると、その名前を挙げて失敗する", async (fuse, state) => {
  const failures = await checkFuses(writeExecutable({ [fuse]: state }));
  expect(failures).toHaveLength(1);
  expect(failures[0]).toContain(FuseV1Options[fuse]);
});

async function writeResources(files = ["out/main/index.js", "out/preload/index.cjs", "out/renderer/index.html"]) {
  for (const file of files) {
    mkdirSync(join(root, "app", file, ".."), { recursive: true });
    writeFileSync(join(root, "app", file), `中身 ${file}`);
  }
  const resources = join(root, "resources");
  mkdirSync(resources);
  await createPackage(join(root, "app"), join(resources, "app.asar"));
  return resources;
}

test("asar の中身が header のハッシュと合えば通り、書き換えると失敗する", async () => {
  const resources = await writeResources();
  expect(checkAsar(resources)).toEqual([]);

  const asar = join(resources, "app.asar");
  const bytes = readFileSync(asar);
  bytes[bytes.length - 1] = (bytes.at(-1) ?? 0) ^ 1;
  writeFileSync(asar, bytes);
  expect(checkAsar(resources).join()).toContain("ハッシュ");
});

test("asar に画面が無いとき、依存が丸ごと入ったとき、asar の外に app があるときは失敗する", async () => {
  const resources = await writeResources(["out/main/index.js", "out/preload/index.cjs", "node_modules/a/index.js"]);
  mkdirSync(join(resources, "app"));
  const failures = checkAsar(resources).join("\n");
  expect(failures).toContain("out/renderer/index.html");
  expect(failures).toContain("node_modules");
  expect(failures).toContain("app/");
});

test("ライセンスの一覧に、Electron・Chromium・Node.js・npm の依存のどれかが無いと失敗する", () => {
  const licenses = join(root, "licenses");
  mkdirSync(licenses);
  const packages = [{ name: "octane", version: "1.0.0", license: "MIT", dir: join(root, "octane") }];
  mkdirSync(join(root, "octane"));
  writeFileSync(join(root, "octane/LICENSE"), "octane の文面");
  writeFileSync(join(licenses, "electron.txt"), "Copyright (c) Electron contributors");
  writeFileSync(join(licenses, "chromium.html"), "<title>Credits</title>The Chromium Authors");
  writeFileSync(join(licenses, "npm.txt"), "octane@1.0.1\nMIT\n");
  const failures = checkLicenses(root, packages);
  expect(failures).toHaveLength(2);
  expect(failures.join()).toContain("Node.js");
  expect(failures.join()).toContain("octane@1.0.0");

  writeFileSync(join(licenses, "chromium.html"), 'The Chromium Authors <span class="title">Node.js</span>');
  // 名前と版があっても、ライセンスの文面が抜けていれば通さない。
  writeFileSync(join(licenses, "npm.txt"), "octane@1.0.0\nMIT\n");
  expect(checkLicenses(root, packages).join()).toContain("octane@1.0.0");
  writeFileSync(join(licenses, "npm.txt"), npmLicensesText(packages));
  expect(checkLicenses(root, packages)).toEqual([]);
  rmSync(join(licenses, "electron.txt"));
  expect(checkLicenses(root, packages).join()).toContain("Electron");
});

test("最後のビルドが作った配布物の sha256 だけを出す", () => {
  expect(() => verifiedChecksums(root)).toThrow("desktop:package");
  // 前の版の配布物が同じ場所に残っていても、検査したことにしない。
  writeFileSync(join(root, "old.zip"), "前の版");
  for (const file of ["a.zip", "a.zip.blockmap"]) writeFileSync(join(root, file), "abc");
  recordArtifacts(root, [join(root, "a.zip"), join(root, "a.zip.blockmap")], []);
  expect(verifiedChecksums(root)).toEqual(["ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  a.zip"]);
  writeFileSync(join(root, "a.zip"), "差し替え");
  expect(() => verifiedChecksums(root)).toThrow("a.zip");
  // 作り直しの途中で失敗したら、前の回の記録は使えない。
  forgetArtifacts(root);
  expect(() => verifiedChecksums(root)).toThrow("desktop:package");
});

test.each([
  ["win32", "win-arm64-unpacked", "win-unpacked", ""],
  ["darwin", "mac-arm64", "mac", "Pelway Preview.app"],
])("%s では、最後のビルドが詰めたフォルダだけを検査し、それが無ければ失敗する", (platform, current, old, app) => {
  for (const name of [current, old]) mkdirSync(join(root, name, app), { recursive: true });
  writeFileSync(join(root, "a.zip"), "abc");
  recordArtifacts(root, [join(root, "a.zip")], [join(root, current)]);
  expect(findUnpackedApps(root, platform, CHANNELS.preview).map((found) => found.name)).toEqual([current]);
  rmSync(join(root, current), { recursive: true });
  expect(() => findUnpackedApps(root, platform, CHANNELS.preview)).toThrow(current);
  forgetArtifacts(root);
  expect(() => findUnpackedApps(root, platform, CHANNELS.preview)).toThrow("desktop:package");
});

test("更新の取得先は Windows と Linux の配布物にだけ入り、違う取得先なら失敗する", () => {
  const { updateUrl } = CHANNELS.preview;
  expect(config.publish).toBeNull();
  expect(config.mac?.publish).toBeUndefined();
  for (const target of [config.win, config.linux]) {
    expect(target?.publish).toEqual({ provider: "generic", url: updateUrl });
  }
  expect(checkUpdateConfig(root, "darwin", updateUrl)).toEqual([]);
  expect(checkUpdateConfig(root, "linux", updateUrl)).toHaveLength(1);
  writeFileSync(join(root, "app-update.yml"), `provider: generic\nurl: ${updateUrl}\n`);
  expect(checkUpdateConfig(root, "win32", updateUrl)).toEqual([]);
  expect(checkUpdateConfig(root, "darwin", updateUrl)).toHaveLength(1);
  expect(checkUpdateConfig(root, "win32", CHANNELS.production.updateUrl)).toHaveLength(1);
});

test("更新の manifest が、このビルドの配布物を正しい sha512 と大きさで指していなければ失敗する", () => {
  const artifact = "a.AppImage";
  writeFileSync(join(root, artifact), "abc");
  const sha512 = createHash("sha512").update("abc").digest("base64");
  const check = (url: string, size: number, hash = sha512) => {
    writeFileSync(
      join(root, "latest-linux.yml"),
      `version: 0.0.1\nfiles:\n  - url: ${url}\n    sha512: ${hash}\n    size: ${size}\n`,
    );
    return checkManifests(root, [artifact], "linux");
  };
  expect(checkManifests(root, [artifact], "linux")).toHaveLength(1);
  expect(check(artifact, 3)).toEqual([]);
  expect(check(artifact, 4).join()).toContain("大きさ");
  expect(check(artifact, 3, "AAAA").join()).toContain("sha512");
  expect(check("https://evil.example/a.AppImage", 3).join()).toContain("evil.example");
  // macOS は自動更新をしないので、manifest を作らない。
  expect(checkManifests(root, [artifact], "darwin")).toHaveLength(1);
  // 前のビルドの manifest を、次のビルドの検査に残さない。
  forgetArtifacts(root);
  expect(checkManifests(root, [], "darwin")).toEqual([]);
});

test("更新を取っておくフォルダと Windows の入れ先の名前が、系統ごとに違う", () => {
  expect(config.extraMetadata).toHaveProperty("name", CHANNELS.preview.executableName);
  expect(CHANNELS.preview.executableName).not.toBe(CHANNELS.production.executableName as string);
});

test("macOS の .app の名前になるので、実行ファイルの名前は macOS では決めない", () => {
  expect(config.executableName).toBeUndefined();
  expect(config.mac?.executableName).toBeUndefined();
});

test("署名を求めるのは、署名の設定のファイルだけ", () => {
  expect(config.forceCodeSigning).toBeUndefined();
  // 証明書の環境変数がある PC でも、署名なしの設定では使わない。
  expect(config.win?.signExecutable).toBe(false);
  expect(config.mac?.identity).toBe("-");
  expect(signedConfig.forceCodeSigning).toBe(true);
  expect(signedConfig.win?.signExecutable).toBeUndefined();
  expect(signedConfig.mac?.identity).toBeUndefined();
  expect(signedConfig.electronFuses).toEqual(config.electronFuses);
});
