import { expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import {
  catalogKeysReferencedInSource,
  duplicateKeysInSource,
  placeholdersIn,
  runI18nCheck,
  validateCatalogs,
} from "./i18n-check";
import { rustUsedKeys } from "./rust-used-keys";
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

test.each([
  ["変数への代入", `import { message } from "@pelway/i18n";\nconst read = message;\nread(locale, "real-key");\n`],
  ["二重の別名", `import { text } from "@pelway/i18n";\nconst a = text;\nconst b = a;\nb(locale, "real-key");\n`],
  [
    "namespace のメソッド",
    `import * as i18n from "@pelway/i18n";\nconst read = i18n.message;\nread(locale, "real-key");\n`,
  ],
  [
    "namespace の分割代入",
    `import * as i18n from "@pelway/i18n";\nconst { message: read, initialLocale } = i18n;\nread(initialLocale(tag), "real-key");\n`,
  ],
  [
    "キーの別名",
    `import { message } from "@pelway/i18n";\nconst baseKey = "real-key";\nconst key = baseKey;\nmessage(locale, key);\n`,
  ],
  [
    "同名のプロパティ・型・仮引数",
    `import { message } from "@pelway/i18n";\ntype Read = typeof message;\nconst view = { message: message(locale, "real-key") };\nconst f = ({ message }: { message: string }) => [message, view.message];\n`,
  ],
])("別名の解決: %s", (_label, source) => {
  expect(usedKeys(source)).toEqual(["real-key"]);
});

test.each([
  ["引数", `import { message } from "@pelway/i18n";\nrender(message);\n`],
  ["let の別名", `import { message } from "@pelway/i18n";\nlet read = message;\n`],
  ["条件式", `import { message, text } from "@pelway/i18n";\n(flag ? message : text)(locale, "real-key");\n`],
  ["メソッド経由", `import { message } from "@pelway/i18n";\nmessage.call(null, locale, "real-key");\n`],
  ["省略記法のプロパティ", `import { message } from "@pelway/i18n";\nconst api = { message };\n`],
  ["namespace の受け渡し", `import * as i18n from "@pelway/i18n";\nrender(i18n);\n`],
  ["namespace の計算参照", `import * as i18n from "@pelway/i18n";\ni18n[name](locale, "real-key");\n`],
  ["namespace の残余", `import * as i18n from "@pelway/i18n";\nconst { initialLocale, ...rest } = i18n;\n`],
  ["カタログの直接参照", `import { messages } from "@pelway/i18n";\nmessages.ja["real-key"];\n`],
  ["別名の export", `import { message } from "@pelway/i18n";\nexport const read = message;\n`],
  ["export の指定", `import { message } from "@pelway/i18n";\nexport { message };\n`],
  ["再 export", `\nexport { message } from "@pelway/i18n";\n`],
  ["すべての再 export", `\nexport * from "@pelway/i18n";\n`],
  ["動的 import", `\nconst api = import("@pelway/i18n");\n`],
])("追えない文言 API の参照は位置を示して失敗にする: %s", (_label, source) => {
  expect(() => usedKeys(source)).toThrow(/fixture\.tsx:2:\d+ 文言 API の参照を静的に追えません/);
});

test("循環した別名で止まらない", () => {
  const source = `import { message } from "@pelway/i18n";\nconst a = b;\nconst b = a;\nmessage(locale, a);\n`;
  expect(() => usedKeys(source)).toThrow("キーを静的に解決できません");
});

test("message のキーが静的に解決できない参照形は失敗にする", () => {
  const source = `import { message } from "@pelway/i18n";\nconst keys = { key: "real-key" };\nmessage(locale, keys.key);\n`;
  expect(() => usedKeys(source)).toThrow("静的に解決できません");
});

const JA = `export const ja = { "used-key": "使う", "slint-key": "画面" } as const;`;
const EN = `export const en = { "used-key": "Used", "slint-key": "Screen" } as const;`;
const RUST = `pub const USED_KEYS: &[&str] = &["used-key", "slint-key"];\n`;
const CATALOG_FILE = "packages/i18n/src/messages.ts";
const RUST_FILE = "crates/pelway-client-ui/src/i18n.rs";

function checkFixture(options: { ja?: string; en?: string; rust?: string; link?: string } = {}) {
  const root = mkdtempSync(join(tmpdir(), "pelway-i18n-catalog-"));
  for (const directory of ["packages/i18n/src", "apps/desktop/src/renderer", "packages/ui", dirname(RUST_FILE)]) {
    mkdirSync(join(root, directory), { recursive: true });
  }
  const files = {
    [CATALOG_FILE]: `${options.ja ?? JA}\n${options.en ?? EN}\nexport const messages = { ja, en } as const;\n`,
    [RUST_FILE]: options.rust ?? RUST,
  };
  for (const [file, content] of Object.entries(files)) {
    if (file === options.link) symlinkSync(join(root, "missing"), join(root, file));
    else writeFileSync(join(root, file), content);
  }
  const lines: string[] = [];
  return { code: runI18nCheck(root, root, (line) => lines.push(line)), lines };
}

test("検証したカタログの内容を静的に読む", () => {
  expect(checkFixture()).toEqual({ code: 0, lines: [] });
});

test.each([
  ["en のキーの欠落", { en: `export const en = { "slint-key": "Screen" } as const;` }, ["en に無いキー: used-key"]],
  ["ja のキーの欠落", { ja: `export const ja = { "slint-key": "画面" } as const;` }, ["ja に無いキー: used-key"]],
  [
    "重複したキー",
    { en: `export const en = { "used-key": "Used", "used-key": "Used", "slint-key": "Screen" } as const;` },
    ["重複したキー: used-key"],
  ],
  [
    "コメントにしか残らない USED_KEYS のキー",
    {
      rust: `// pub const USED_KEYS: &[&str] = &["slint-key"];\n/* 入れ子 /* "slint-key" */ USED_KEYS ]; */\npub const USED_KEYS: &[&str] = &[\n  "used-key", // ]; "slint-key"\n  // "slint-key",\n];\n`,
    },
    ["使われていないキー: slint-key"],
  ],
])("検査の入口は失敗を終了値 1 と診断で返す: %s", (_label, options, lines) => {
  expect(checkFixture(options)).toEqual({ code: 1, lines });
});

test("USED_KEYS の宣言を Rust の字句として読み、読めない形は失敗にする", () => {
  const prefix = `const NOTE: &str = "pub const USED_KEYS = [\\"x\\"];";\nconst RAW: &str = r#"" // "#;\nconst QUOTE: char = '"';\nfn f<'a>(v: &'a str) {}\n`;
  expect(rustUsedKeys(`${prefix}${RUST}`)).toEqual(["used-key", "slint-key"]);
  expect(() => rustUsedKeys(`// ${RUST}`)).toThrow("USED_KEYS");
  expect(() => rustUsedKeys(`pub const USED_KEYS: &[&str] = &[KEY, "used-key"];\n`)).toThrow("USED_KEYS");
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

test.each([CATALOG_FILE, RUST_FILE])("入口では境界検査が読み込みに先行する: %s", (link) => {
  expect(() => checkFixture({ link })).toThrow("symlink");
});
