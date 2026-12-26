import { afterEach, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { checkCatalog, referencedStrings, runI18nCheck, rustUsedKeys } from "./i18n-check";

const catalog = (ja: string, en: string): string =>
  `export const ja = {${ja}} as const;\nexport const en = {${en}} as const;\n`;
const check = (ja: string, en: string, used: string[]): string[] =>
  checkCatalog("messages.ts", catalog(ja, en), new Set(used));

test("そろったカタログは通る", () => {
  expect(check(`"a": "{ $x }件", b: "い"`, `"a": "{$x} items", b: "B"`, ["a", "b"])).toEqual([]);
});

test.each([
  ["en に無いキー", `"a": "あ", "b": "い"`, `"a": "A"`, ["a", "b"], ["en に無いキー: b"]],
  ["ja に無いキー", `"a": "あ"`, `"a": "A", "b": "B"`, ["a", "b"], ["ja に無いキー: b"]],
  ["重複", `"a": "あ", "a": "い"`, `"a": "A"`, ["a"], ["ja で重複したキー: a"]],
  ["引用符の有無が違う重複", `"a": "あ"`, `a: "A", "a": "B"`, ["a"], ["en で重複したキー: a"]],
  [
    "プレースホルダの食い違い",
    `"a": "{ $name }さん"`,
    `"a": "{ $user }"`,
    ["a"],
    ["プレースホルダが違うキー: a（ja: name / en: user）"],
  ],
  [
    "片方だけのプレースホルダ",
    `"a": "{ $name }さん"`,
    `"a": "{ name }"`,
    ["a"],
    ["プレースホルダが違うキー: a（ja: name / en: なし）"],
  ],
  ["未使用", `"a": "あ", "b": "い"`, `"a": "A", "b": "B"`, ["a"], ["どこからも使われないキー: b"]],
])("カタログの誤りを診断する: %s", (_label, ja, en, used, expected) => {
  expect(check(ja, en, used)).toEqual(expected);
});

test.each([
  ["スプレッド", catalog(`...base`, `"a": "A"`)],
  ["計算キー", catalog(`[key]: "あ"`, `"a": "A"`)],
  ["文字列でない値", catalog(`"a": label`, `"a": "A"`)],
  ["en の宣言が無い", `export const ja = { "a": "あ" } as const;`],
])("読めない書き方は失敗にする: %s", (_label, source) => {
  expect(() => checkCatalog("messages.ts", source, new Set(["a"]))).toThrow("messages.ts");
});

test.each([
  ["直接の引数", `message(locale, "a");`, true],
  ["条件式", `message(locale, on ? "a" : "b");`, true],
  ["定数", `const KEY: MessageKey = "a"; message(locale, KEY);`, true],
  ["キーの表", `const KEYS = { on: "a" } as const;`, true],
  ["式の無いテンプレート", "message(locale, `a`);", true],
  ["属性の中の呼び出し", `const x = <i aria-label={message(locale, "a")} />;`, true],
  ["注釈", `// message(locale, "a")`, false],
  ["型", `type Key = "a";`, false],
  ["属性の値", `const x = <i id="a" />;`, false],
])("使用に数える文字列: %s", (_label, source, used) => {
  expect(referencedStrings("fixture.tsx", source).has("a")).toBe(used);
});

test("USED_KEYS は注釈を除いて読み、宣言が無ければ失敗にする", () => {
  const source = `pub const USED_KEYS: &[&str] = &[\n  "a", // "b"];\n  /* "c", */ "d",\n];\nconst OTHER: &str = "e";`;
  expect(rustUsedKeys(source)).toEqual(["a", "d"]);
  expect(() => rustUsedKeys(`const OTHER: &[&str] = &["a"];`)).toThrow("USED_KEYS");
});

const created: string[] = [];
afterEach(() => {
  for (const directory of created.splice(0)) rmSync(directory, { recursive: true, force: true });
});

const runInTree = (messages: string): { code: number; errors: string[] } => {
  const root = mkdtempSync(join(tmpdir(), "pelway-i18n-check-"));
  created.push(root);
  const files = {
    "client/packages/i18n/src/messages.ts": messages,
    "client/packages/ui/src/View.tsx": `message(locale, "ui");`,
    "client/apps/desktop/src/renderer/App.tsx": `message(locale, "app");`,
    "client/apps/desktop/src/renderer/App.test.tsx": `message(locale, "only-test");`,
    "crates/pelway-client-ui/src/i18n.rs": `pub const USED_KEYS: &[&str] = &["slint"];`,
  };
  for (const [path, content] of Object.entries(files)) {
    mkdirSync(dirname(join(root, path)), { recursive: true });
    writeFileSync(join(root, path), content);
  }
  const errors: string[] = [];
  return { code: runI18nCheck(join(root, "client"), (line) => errors.push(line)), errors };
};

test("入口は画面・部品・Slint の使用を合わせて調べ、誤りがあれば 1 を返す", () => {
  const all = `"ui": "u", "app": "a", "slint": "s"`;
  expect(runInTree(catalog(all, all))).toEqual({ code: 0, errors: [] });
  expect(runInTree(catalog(all, `"ui": "u", "app": "a"`))).toEqual({ code: 1, errors: ["en に無いキー: slint"] });
  const withTestOnly = `${all}, "only-test": "t"`;
  expect(runInTree(catalog(withTestOnly, withTestOnly))).toEqual({
    code: 1,
    errors: ["どこからも使われないキー: only-test"],
  });
});
