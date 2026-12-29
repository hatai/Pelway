import { afterEach, beforeEach, expect, spyOn, test } from "bun:test";
import * as fs from "node:fs";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import * as fsPromises from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createFileLog, createRedactor } from "@pelway/logging";
import { message } from "@pelway/i18n";
import type { Dialog } from "electron";
import { exportDiagnostics, saveDiagnostics } from "./diagnostics";
import { readZip } from "./zip-reader.fixture";

let root: string;
beforeEach(() => (root = mkdtempSync(join(tmpdir(), "pelway-diagnostics-"))));
afterEach(() => rmSync(root, { recursive: true, force: true }));

test("ログとダンプを zip にし、書いた後に登録した値も含めて秘密を伏せる", async () => {
  const redactor = createRedactor();
  const [logDir, dumpDir, destination] = [join(root, "logs"), join(root, "Crashpad"), join(root, "out.zip")];
  createFileLog({ dir: logDir, redactor })("info", "読み込んだ値 opaque-value");
  mkdirSync(join(dumpDir, "pending"), { recursive: true });
  writeFileSync(join(dumpDir, "pending/a.dmp"), "MDMP\0opaque-value\0Authorization: Bearer abc123\0end");
  writeFileSync(join(dumpDir, "settings.dat"), "ダンプではない");
  redactor.register("opaque-value");

  await exportDiagnostics({ logDir, dumpDir, destination, redactor, about: { app: "1.2.3" } });

  const entries = readZip(readFileSync(destination));
  expect([...entries.keys()].sort()).toEqual(["about.json", "crash-dumps/pending/a.dmp", "logs/main.log"]);
  for (const data of entries.values()) {
    expect(data.includes("opaque-value")).toBe(false);
    expect(data.includes("abc123")).toBe(false);
  }
  expect(entries.get("logs/main.log")!.toString()).toContain("読み込んだ値 [redacted]");
  expect(entries.get("crash-dumps/pending/a.dmp")!.toString()).toMatch(/^MDMP\0\*{12}\0.*\0end$/);
  expect(JSON.parse(entries.get("about.json")!.toString())).toEqual({ app: "1.2.3" });
});

test("ログもダンプもまだ無くても書き出せる", async () => {
  const destination = join(root, "out.zip");
  const nowhere = join(root, "無い");
  await exportDiagnostics({ logDir: nowhere, dumpDir: nowhere, destination, redactor: createRedactor(), about: {} });
  expect([...readZip(readFileSync(destination)).keys()]).toEqual(["about.json"]);
});

/** 保存先を選ぶ窓が filePath を返したことにして書き出し、出した窓とログを返す。 */
async function save(filePath: string | null) {
  const shown: string[] = [];
  const logged: string[] = [];
  const dialog = {
    showSaveDialog: async () => ({ canceled: filePath === null, filePath: filePath ?? "" }),
    showMessageBox: async (box: { message: string; detail: string }) => void shown.push(box.message, box.detail),
  } as unknown as Dialog;
  const log = (level: string, text: string) => void logged.push(level, text);
  const [logDir, dumpDir] = [join(root, "logs"), join(root, "Crashpad")];
  await saveDiagnostics({ dialog, locale: "ja", log, logDir, dumpDir, redactor: createRedactor(), about: {} });
  return { shown, logged };
}

test("選んだ所に書き出したら、外へ送っていないことと、伏せきれない情報があり得ることを伝える", async () => {
  const { shown } = await save(join(root, "out.zip"));
  expect(existsSync(join(root, "out.zip"))).toBe(true);
  expect(shown).toEqual([message("ja", "diagnostics-exported"), message("ja", "diagnostics-exported-detail")]);
});

test("取り消したら何もせず、書けなければ、パスを出さずに失敗を伝える", async () => {
  expect(await save(null)).toEqual({ shown: [], logged: [] });
  const { shown, logged } = await save(join(root, "無い/out.zip"));
  expect(shown[0]).toBe(message("ja", "diagnostics-failed"));
  expect(shown.join()).not.toContain(root);
  expect(logged[0]).toBe("error");
});

test("前の zip は、書き終えてから、本人だけが読める新しいファイルに置き換える", async () => {
  const destination = join(root, "out.zip");
  writeFileSync(destination, "前の zip");
  chmodSync(destination, 0o644);
  const rename = spyOn(fsPromises, "rename").mockRejectedValueOnce(new Error("ENOSPC"));
  await save(destination);
  rename.mockRestore();
  expect(readFileSync(destination, "utf8")).toBe("前の zip");
  expect(readdirSync(root)).toEqual(["out.zip"]);

  await save(destination);
  expect([...readZip(readFileSync(destination)).keys()]).toEqual(["about.json"]);
  if (process.platform !== "win32") expect(statSync(destination).mode & 0o777).toBe(0o600);
});

test("読む前にファイルが移されたら数え直し、残っている記録をすべて書き出す", async () => {
  const [logDir, dumpDir, destination] = [join(root, "logs"), join(root, "Crashpad"), join(root, "out.zip")];
  mkdirSync(dumpDir);
  for (const name of ["a.dmp", "b.dmp"]) writeFileSync(join(dumpDir, name), name);
  const original = fs.readdirSync;
  const list = spyOn(fs, "readdirSync").mockImplementation(((...args: Parameters<typeof original>) => {
    const listed = original(...args);
    const moving = join(dumpDir, "a.dmp");
    if (existsSync(moving)) fs.renameSync(moving, join(dumpDir, "moved.dmp"));
    return listed;
  }) as unknown as typeof original);
  await exportDiagnostics({ logDir, dumpDir, destination, redactor: createRedactor(), about: {} });
  list.mockRestore();
  const names = [...readZip(readFileSync(destination)).keys()].sort();
  expect(names).toEqual(["about.json", "crash-dumps/b.dmp", "crash-dumps/moved.dmp"]);
});

test("列挙する前にダンプのフォルダごと退避されても、ログは書き出す", async () => {
  const [logDir, dumpDir, destination] = [join(root, "logs"), join(root, "Crashpad"), join(root, "out.zip")];
  createFileLog({ dir: logDir, redactor: createRedactor() })("info", "起動");
  mkdirSync(dumpDir);
  const original = fs.readdirSync;
  const list = spyOn(fs, "readdirSync").mockImplementation(((...args: Parameters<typeof original>) => {
    if (args[0] === dumpDir && existsSync(dumpDir)) fs.renameSync(dumpDir, join(root, "退避"));
    return original(...args);
  }) as unknown as typeof original);
  await exportDiagnostics({ logDir, dumpDir, destination, redactor: createRedactor(), about: {} });
  list.mockRestore();
  expect([...readZip(readFileSync(destination)).keys()].sort()).toEqual(["about.json", "logs/main.log"]);
});

test("ファイル名の上限いっぱいの名前にも書き出せる", async () => {
  const destination = join(root, `${"a".repeat(251)}.zip`);
  await save(destination);
  expect(existsSync(destination)).toBe(true);
});
