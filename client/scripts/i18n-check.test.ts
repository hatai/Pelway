import { afterEach, expect, test } from "bun:test";
import { copyFileSync, cpSync, mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { checkCatalog, referencedKeys, runI18nCheck } from "./i18n-check";
import { symlinkTest } from "../test/platform";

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

const IMPORT = `import { message, text, type MessageKey } from "@pelway/i18n";\n`;
test.each([
  ["直接の引数", `${IMPORT}message(locale, "a");`, ["a"]],
  ["text の引数", `${IMPORT}text(locale, "a");`, ["a"]],
  ["式の無いテンプレート", `${IMPORT}message(locale, \`a\`);`, ["a"]],
  ["属性の中の呼び出し", `${IMPORT}const x = <i aria-label={message(locale, "a")} />;`, ["a"]],
  ["別名の import", `import { message as m } from "@pelway/i18n"; m(locale, "a");`, ["a"]],
  ["namespace の import", `import * as i18n from "@pelway/i18n"; i18n.message(locale, "a");`, ["a"]],
  ["条件式の両枝", `${IMPORT}message(locale, state === "x" ? "a" : "b");`, ["a", "b"]],
  ["定数", `${IMPORT}const KEY = "a"; message(locale, KEY);`, ["a"]],
  ["定数の別名", `${IMPORT}const A = "a"; const B = A; message(locale, B);`, ["a"]],
  ["互いを指す定数", `${IMPORT}const A = B; const B = A; message(locale, A);`, []],
  ["キーの表", `${IMPORT}const KEYS = { x: "a", "y": "b" } as const; message(locale, KEYS[state]);`, ["a", "b"]],
  ["キーを返す関数", `${IMPORT}function keyOf() { return "a"; } message(locale, keyOf());`, ["a"]],
  [
    "MessageKey と書いた配列を回す",
    `${IMPORT}const KEYS: MessageKey[] = ["a", "b"]; KEYS.map((key) => message(locale, key));`,
    ["a", "b"],
  ],
  ["MessageKey を返す関数", `${IMPORT}const keyOf = (on: boolean): MessageKey => (on ? "a" : "b");`, ["a", "b"]],
  ["MessageKey の satisfies", `${IMPORT}const T = [{ key: "a" }] satisfies { key: MessageKey }[];`, ["a"]],
  [
    "同じオブジェクトの別のプロパティは数えない",
    `${IMPORT}const field = { labelKey: "a", testId: "b" } as const; const x = <i data-testid={field.testId} aria-label={message(locale, field.labelKey)} />;`,
    ["a"],
  ],
  [
    "分割代入で取り出したプロパティ",
    `${IMPORT}const field = { labelKey: "a", testId: "b" }; const { labelKey: key } = field; message(locale, key);`,
    ["a"],
  ],
  [
    "表の中のプロパティ",
    `${IMPORT}const T = { x: { key: "a", id: "b" }, ...{ y: { key: "c" } } }; message(locale, T[state].key);`,
    ["a", "c"],
  ],
  [
    "関数の戻り値だけ",
    `${IMPORT}function keyOf(s) { const id = "b"; log("c"); const f = () => { return "d"; }; if (s === "e") return "a"; return id2; } const id2 = "f"; message(locale, keyOf("g"));`,
    ["a", "f"],
  ],
  ["関数が返すオブジェクト", `${IMPORT}const of = () => ({ key: "a", id: "b" }); message(locale, of().key);`, ["a"]],
  ["代入", `${IMPORT}let key = "a"; if (on) key = "b"; message(locale, key);`, ["a", "b"]],
  ["既定値", `${IMPORT}message(locale, label ?? "a");`, ["a"]],
  ["引数の既定値", `${IMPORT}function f(key: MessageKey = "a") { return message(locale, key); }`, ["a"]],
  ["MessageKey と書いた引数の既定値", `${IMPORT}function f(key: MessageKey = "a") { return show(key); }`, ["a"]],
  ["分割代入の既定値", `${IMPORT}const { key = "a" } = props; message(locale, key);`, ["a"]],
  ["分割代入の既定値と元の値", `${IMPORT}const { key = "a" } = { key: "b" }; message(locale, key);`, ["a", "b"]],
  ["引数の分割代入の既定値", `${IMPORT}const f = ({ key: k = "a", id = "b" }) => message(locale, k);`, ["a"]],
  ["キーに使わない既定値", `${IMPORT}function f(id = "a") { return id; }`, []],
  [
    "MessageKey と書いたプロパティだけ",
    `${IMPORT}const T = [{ key: "a", id: "b" }] as const satisfies readonly { key: MessageKey; id: string }[];`,
    ["a"],
  ],
  ["Record の値", `${IMPORT}const T: Readonly<Record<State, MessageKey>> = { x: "a", y: "b" };`, ["a", "b"]],
  ["Record のキーは数えない", `${IMPORT}const T: Record<MessageKey, string> = { a: "b" };`, []],
  [
    "MessageKey を返す関数の型",
    `${IMPORT}const of: (s: State) => MessageKey = (s) => { log("b"); return "a"; };`,
    ["a"],
  ],
  ["互いのプロパティを指す定数", `${IMPORT}const A = B.x; const B = A.x; message(locale, A);`, []],
  ["注釈", `${IMPORT}// message(locale, "a")`, []],
  ["型", `${IMPORT}type Key = "a";`, []],
  ["属性の文字列", `${IMPORT}const x = <i id="a" />;`, []],
  ["属性の式の文字列", `${IMPORT}const x = <i data-testid={"a"} />;`, []],
  ["キーに使わない定数", `${IMPORT}const TEST_ID = "a";`, []],
  ["キーでない引数", `${IMPORT}message(locale, "b", { name: "a" });`, ["b"]],
  ["別のモジュールの同名の関数", `import { message } from "./log"; message(level, "a");`, []],
])("使用に数えるキー: %s", (_label, source, expected) => {
  expect([...referencedKeys("fixture.tsx", source)].sort()).toEqual(expected);
});

const created: string[] = [];
afterEach(() => {
  for (const directory of created.splice(0)) rmSync(directory, { recursive: true, force: true });
});

const makeTree = (messages: string): string => {
  const root = mkdtempSync(join(tmpdir(), "pelway-i18n-check-"));
  created.push(root);
  const files = {
    "client/packages/i18n/src/messages.ts": messages,
    "client/packages/ui/src/View.tsx": `${IMPORT}message(locale, "ui");`,
    "client/packages/user-errors/src/index.ts": `${IMPORT}message(locale, "error");`,
    "client/apps/desktop/src/main/index.ts": `${IMPORT}message(locale, "main");`,
    "client/apps/desktop/src/renderer/App.tsx": `${IMPORT}message(locale, "app");`,
    "client/apps/desktop/src/renderer/App.test.tsx": `${IMPORT}message(locale, "only-test");`,
  };
  for (const [path, content] of Object.entries(files)) {
    mkdirSync(dirname(join(root, path)), { recursive: true });
    writeFileSync(join(root, path), content);
  }
  return root;
};

const runInTree = (messages: string): { code: number; errors: string[] } => {
  const root = makeTree(messages);
  const errors: string[] = [];
  return { code: runI18nCheck(join(root, "client"), (line) => errors.push(line)), errors };
};

test("入口は main・画面・部品・エラーの包みの使用を合わせて調べ、誤りがあれば 1 を返す", () => {
  const all = `"ui": "u", "error": "e", "app": "a", "main": "m"`;
  expect(runInTree(catalog(all, all))).toEqual({ code: 0, errors: [] });
  expect(runInTree(catalog(all, `"ui": "u", "error": "e", "main": "m"`))).toEqual({
    code: 1,
    errors: ["en に無いキー: app"],
  });
  const withTestOnly = `${all}, "only-test": "t"`;
  expect(runInTree(catalog(withTestOnly, withTestOnly))).toEqual({
    code: 1,
    errors: ["どこからも使われないキー: only-test"],
  });
});

symlinkTest("カタログのコードを実行せずに調べる", () => {
  const all = `"ui": "u", "error": "e", "app": "a", "main": "m"`;
  const source = `${catalog(all, all)}export const messages = { ja, en };\nthrow new Error("実行された");\n`;
  const client = join(makeTree(""), "client");
  cpSync(join(import.meta.dir, "../packages/i18n/src"), join(client, "packages/i18n/src"), { recursive: true });
  writeFileSync(join(client, "packages/i18n/src/messages.ts"), source);
  mkdirSync(join(client, "scripts"));
  for (const name of ["i18n-check.ts", "source-ast.ts"]) {
    copyFileSync(join(import.meta.dir, name), join(client, "scripts", name));
  }
  symlinkSync(join(import.meta.dir, "../node_modules"), join(client, "node_modules"));
  const result = Bun.spawnSync([process.execPath, join(client, "scripts/i18n-check.ts")]);
  expect(result.stderr.toString()).toBe("");
  expect(result.exitCode).toBe(0);
});
