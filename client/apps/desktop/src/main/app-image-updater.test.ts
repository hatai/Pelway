import { afterEach, beforeEach, expect, test } from "bun:test";
import {
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { basename, join } from "node:path";
import { replaceAppImage } from "./app-image-updater";

let root: string;
let folder: string;
let downloaded: string;
beforeEach(() => {
  root = mkdtempSync(join(tmpdir(), "pelway-app-image-"));
  folder = join(root, "apps");
  mkdirSync(folder);
  downloaded = join(root, "pelway-0.0.2-linux-x86_64.AppImage");
  writeFileSync(downloaded, "新しい版");
});
afterEach(() => rmSync(root, { recursive: true, force: true }));

function install(name: string): string {
  writeFileSync(join(folder, name), "今の版");
  return join(folder, name);
}

test.each([
  [
    "版の番号がある名前は、新しい版の名前に変える",
    "pelway-0.0.1-linux-x86_64.AppImage",
    "pelway-0.0.2-linux-x86_64.AppImage",
  ],
  ["利用者が付けた名前は保つ", "Pelway.AppImage", "Pelway.AppImage"],
])("%s", (_name, before, after) => {
  replaceAppImage(install(before), downloaded);
  expect(readdirSync(folder)).toEqual([after]);
  expect(readFileSync(join(folder, after), "utf8")).toBe("新しい版");
  if (process.platform !== "win32") expect(statSync(join(folder, after)).mode & 0o777).toBe(0o755);
});

test.skipIf(process.platform === "win32")("利用者のファイルとリンク先を、途中の写しで上書きも削除もしない", () => {
  const current = install("Pelway.AppImage");
  const outside = join(root, "利用者のファイル");
  writeFileSync(outside, "大事な中身");
  const link = `.${basename(downloaded)}.tmp`;
  symlinkSync(outside, join(folder, link));
  replaceAppImage(current, downloaded);
  expect(readFileSync(outside, "utf8")).toBe("大事な中身");
  expect(readdirSync(folder).sort()).toEqual([link, "Pelway.AppImage"].sort());
  expect(() => replaceAppImage(current, join(root, "無い.AppImage"))).toThrow();
  expect(readdirSync(folder).sort()).toEqual([link, "Pelway.AppImage"].sort());
});

test("写すのにも置き換えるのにも、失敗したら今の版だけが残る", () => {
  const name = "pelway-0.0.1-linux-x86_64.AppImage";
  const current = install(name);
  expect(() => replaceAppImage(current, join(root, "無い.AppImage"))).toThrow();
  expect(readdirSync(folder)).toEqual([name]);

  // 置き換え先がフォルダなので、写した後の rename が失敗する。
  mkdirSync(join(folder, "pelway-0.0.2-linux-x86_64.AppImage"));
  expect(() => replaceAppImage(current, downloaded)).toThrow();
  expect(readdirSync(folder).sort()).toEqual([name, "pelway-0.0.2-linux-x86_64.AppImage"]);
  expect(readFileSync(current, "utf8")).toBe("今の版");
});
