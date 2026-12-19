import { expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  catalogKeysReferencedInSource,
  duplicateKeysInSource,
  placeholdersIn,
  runI18nCheck,
  validateCatalogs,
} from "./i18n-check";
import { sourceFilesInRoots } from "./source-ast";

const usedKeys = (
  source: string,
  keys = ["greeting-title", "rail-today", "real-key", "namespace-key", "shadowed-key", "switch-key"],
): string[] => [...catalogKeysReferencedInSource("fixture.tsx", source, new Set(keys))].sort();
const failures = (catalogs: Parameters<typeof validateCatalogs>[0], usedKeys: string[] = []): string =>
  validateCatalogs(catalogs, { usedKeys: new Set(usedKeys) }).join("\n");
const pair = (key: string, ja: string, en: string): Parameters<typeof validateCatalogs>[0] => ({
  ja: { [key]: ja },
  en: { [key]: en },
});

test.each([
  ["直接", `export const ja = { "rail-today": "今日", "rail-today": "今日" };`, "rail-today"],
  ["計算", `export const ja = { "app-name": "a", ["app-" + "name"]: "b" };`, "app-name"],
])("%sキーの重複を TypeScript のソースから見つける", (_label, source, key) => {
  expect(duplicateKeysInSource(`${source}\n`)).toEqual([key]);
});

test("解決できない計算キーとスプレッドをカタログで拒否する", () => {
  expect(() => duplicateKeysInSource(`export const ja = { [key]: "a" };\n`)).toThrow("静的に解決できません");
  expect(() => duplicateKeysInSource(`export const ja = { ...base, "app-name": "a" };\n`)).toThrow("スプレッド");
});

test("片方の言語にしか無いキー・プレースホルダ差・未使用キーを失敗にする", () => {
  expect(failures({ ja: { "rail-today": "今日" }, en: {} }, ["rail-today"])).toContain("en に無いキー: rail-today");
  expect(
    failures(pair("rail-viewing-as", "{ $name }として表示", "Viewing as { $user }"), ["rail-viewing-as"]),
  ).toContain("rail-viewing-as のプレースホルダが en と ja で食い違います: en=[user], ja=[name]");
  expect(failures(pair("rail-today", "今日", "Today"))).toContain("使われていないキー: rail-today");
});

test("通信基盤の固定文言だったキーも未使用なら失敗にする", () => {
  const catalogs = {
    ja: { "connection.offline": "つながっていません", "channel.compose": "メッセージ", "channel.post": "投稿" },
    en: { "connection.offline": "Not connected", "channel.compose": "Message", "channel.post": "Post" },
  };
  const output = failures(catalogs);
  for (const key of ["connection.offline", "channel.compose", "channel.post"]) {
    expect(output).toContain(`使われていないキー: ${key}`);
  }
});

test("ドットで区切った安定IDを通し、空の区切りは失敗にする", () => {
  expect(failures(pair("connection.offline", "つながっていません", "Not connected"), ["connection.offline"])).toBe("");
  expect(failures(pair("connection.", "つながっていません", "Not connected"), ["connection."])).toContain(
    "キーの形が安定IDではありません: connection.",
  );
});

test("正しいカタログを通し、Fluent と同じ形のプレースホルダを読む", () => {
  expect(failures(pair("rail-viewing-as", "{ $name }として表示", "Viewing as { $name }"), ["rail-viewing-as"])).toBe(
    "",
  );
  expect([...placeholdersIn("{ $name }さんが{ $n }件を見ました")].sort()).toEqual(["n", "name"]);
});

test("カタログキーと同じ文字列の識別子だけでは使用に数えない", () => {
  const source = `export function Fixture() { return <section aria-labelledby="greeting-title"><h1 id="greeting-title">見出し</h1></section>; }\n`;
  expect(usedKeys(source, ["greeting-title"])).toEqual([]);
});

test.each([
  [
    "直接呼び出し",
    `import { message, text } from "@pelway/i18n";\nexport function Fixture() { return <p>{message(locale, "greeting-title")}{text(locale, "rail-today")}</p>; }\n`,
    ["greeting-title", "rail-today"],
  ],
  [
    "const のキー",
    `import { message } from "@pelway/i18n";\nconst key = "real-key";\nexport function Fixture() { return <p>{message(locale, key)}</p>; }\n`,
    ["real-key"],
  ],
  [
    "named import の shadow",
    `import { message } from "@pelway/i18n";\nfunction f(message: unknown) { message(locale, "shadowed-key"); }\nmessage(locale, "real-key");\n`,
    ["real-key"],
  ],
  [
    "namespace import の shadow",
    `import * as i18n from "@pelway/i18n";\nfunction f(i18n: unknown) { i18n.message(locale, "shadowed-key"); }\ni18n.message(locale, "real-key");\n`,
    ["real-key"],
  ],
])("参照解決: %s", (_label, source, expected) => {
  expect(usedKeys(source)).toEqual(expected);
});

test.each([
  [
    "後置 const のキー",
    `import { message } from "@pelway/i18n";\nfunction read() { message(locale, key); }\nconst key = "real-key";\nread();\n`,
    ["real-key"],
  ],
  [
    "後置ローカル宣言の shadow",
    `import { message } from "@pelway/i18n";\nfunction outer() {\nconst read = () => message(locale, "shadowed-key");\nconst message = () => "";\nread();\n}\nouter();\n`,
    [],
  ],
  [
    "switch case の後置 const",
    `import { message } from "@pelway/i18n";\nswitch (kind) { case 1: message(locale, key); break; case 2: const key = "switch-key"; }\n`,
    ["switch-key"],
  ],
  [
    "static block の var",
    `import { message } from "@pelway/i18n";\nclass Fixture { static { var message = () => ""; message(locale, "shadowed-key"); } }\nmessage(locale, "real-key");\n`,
    ["real-key"],
  ],
])("参照解決の宣言順: %s", (_label, source, expected) => {
  expect(usedKeys(source)).toEqual(expected);
});

test("message のキーが静的に解決できない参照形は失敗にする", () => {
  const source = `import { message } from "@pelway/i18n";\nconst keys = { key: "real-key" };\nmessage(locale, keys.key);\n`;
  expect(() => usedKeys(source)).toThrow("静的に解決できません");
});

test("検証したカタログの内容を静的に読む", () => {
  const clientDir = mkdtempSync(join(tmpdir(), "pelway-i18n-catalog-"));
  for (const directory of [
    "packages/i18n/src",
    "apps/desktop/src/renderer",
    "packages/ui",
    "crates/pelway-client-ui/src",
  ]) {
    mkdirSync(join(clientDir, directory), { recursive: true });
  }
  writeFileSync(
    join(clientDir, "packages/i18n/src/messages.ts"),
    `export const ja = { "used-key": "使う" } as const;\nexport const en = { "used-key": "Used" } as const;\nexport const messages = { ja, en } as const;\n`,
  );
  writeFileSync(
    join(clientDir, "crates/pelway-client-ui/src/i18n.rs"),
    `pub const USED_KEYS: &[&str] = &["used-key"];\n`,
  );
  expect(runI18nCheck(clientDir, clientDir, () => {})).toBe(0);
});

test("走査では dist と node_modules を外し、通常の TypeScript ソースだけを返す", () => {
  const root = mkdtempSync(join(tmpdir(), "pelway-i18n-scan-"));
  writeFileSync(join(root, "keep.tsx"), "export {};\n");
  writeFileSync(join(root, "skip.test.ts"), "export {};\n");
  for (const directory of ["dist", "node_modules"]) {
    mkdirSync(join(root, directory));
    writeFileSync(join(root, directory, "generated.tsx"), "export {};\n");
  }
  expect(sourceFilesInRoots([root]).map((file) => file.split("/").at(-1))).toEqual(["keep.tsx"]);
});

test("走査ルートとファイルの symlink を拒否する", () => {
  const root = mkdtempSync(join(tmpdir(), "pelway-i18n-scan-link-"));
  writeFileSync(join(root, "target.tsx"), "export {};\n");
  symlinkSync(join(root, "target.tsx"), join(root, "linked.tsx"));
  expect(() => sourceFilesInRoots([root])).toThrow("symlink");

  const realRoot = mkdtempSync(join(tmpdir(), "pelway-i18n-scan-real-"));
  symlinkSync(realRoot, `${realRoot}-link`, "dir");
  expect(() => sourceFilesInRoots([`${realRoot}-link`])).toThrow("symlink");
});

test("カタログ入口では境界検査が読み込みに先行する", () => {
  const clientDir = mkdtempSync(join(tmpdir(), "pelway-i18n-client-"));
  const outsideDir = mkdtempSync(join(tmpdir(), "pelway-i18n-outside-"));
  mkdirSync(join(clientDir, "packages/i18n/src"), { recursive: true });
  writeFileSync(join(outsideDir, "messages.ts"), "throw new Error('loaded');\n");
  symlinkSync(join(outsideDir, "messages.ts"), join(clientDir, "packages/i18n/src/messages.ts"));
  expect(() => runI18nCheck(clientDir, clientDir, () => {})).toThrow("symlink");
});
