import { afterEach, beforeEach, expect, test } from "bun:test";
import { createPackage } from "@electron/asar";
import { FuseState, FuseV1Options } from "@electron/fuses";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import config from "../electron-builder.config";
import signedConfig from "../electron-builder.signed.config";
import { checkAsar, checkFuses, checkLicenses, checksums } from "./verify";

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
  const packages = [{ name: "octane", version: "1.0.0", dir: root }];
  writeFileSync(join(licenses, "electron.txt"), "Copyright (c) Electron contributors");
  writeFileSync(join(licenses, "chromium.html"), "<title>Credits</title>The Chromium Authors");
  writeFileSync(join(licenses, "npm.txt"), "octane@1.0.1\nMIT\n");
  const failures = checkLicenses(root, packages);
  expect(failures).toHaveLength(2);
  expect(failures.join()).toContain("Node.js");
  expect(failures.join()).toContain("octane@1.0.0");

  writeFileSync(join(licenses, "chromium.html"), 'The Chromium Authors <span class="title">Node.js</span>');
  writeFileSync(join(licenses, "npm.txt"), "octane@1.0.0\nMIT\n");
  expect(checkLicenses(root, packages)).toEqual([]);
  rmSync(join(licenses, "electron.txt"));
  expect(checkLicenses(root, packages).join()).toContain("Electron");
});

test("配布物の sha256 を出し、1 つも無ければ失敗する", () => {
  expect(() => checksums(root)).toThrow("配布物が無い");
  writeFileSync(join(root, "a.AppImage"), "abc");
  writeFileSync(join(root, "builder-debug.yml"), "");
  expect(checksums(root)).toEqual(["ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  a.AppImage"]);
});

test("署名を求めるのは、署名の設定のファイルだけ", () => {
  expect(config.forceCodeSigning).toBeUndefined();
  expect(signedConfig.forceCodeSigning).toBe(true);
  expect(signedConfig.mac?.identity).toBeUndefined();
  expect(signedConfig.electronFuses).toEqual(config.electronFuses);
});
