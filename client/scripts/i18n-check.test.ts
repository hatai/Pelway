import { expect, test } from "bun:test";
import { catalogKeysReferencedInSource, duplicateKeysInSource, placeholdersIn, validateCatalogs } from "./i18n-check";

test("重複キーを TypeScript のソースから見つける", () => {
  const source = `
export const ja = {
  "rail-today": "今日",
  "rail-today": "今日",
};
`;
  expect(duplicateKeysInSource(source)).toEqual(["rail-today"]);
});

test("片方の言語にしか無いキーを失敗にする", () => {
  const failures = validateCatalogs(
    {
      ja: { "rail-today": "今日" },
      en: {},
    },
    { usedKeys: new Set(["rail-today"]) },
  );
  expect(failures.join("\n")).toContain("en に無いキー");
  expect(failures.join("\n")).toContain("rail-today");
});

test("プレースホルダの食い違いを失敗にする", () => {
  const failures = validateCatalogs(
    {
      ja: { "rail-viewing-as": "{ $name }として表示" },
      en: { "rail-viewing-as": "Viewing as { $user}" },
    },
    { usedKeys: new Set(["rail-viewing-as"]) },
  );
  expect(failures.join("\n")).toContain("プレースホルダ");
  expect(failures.join("\n")).toContain("rail-viewing-as");
});

test("どこからも使われないキーを失敗にする", () => {
  const failures = validateCatalogs(
    {
      ja: { "rail-today": "今日" },
      en: { "rail-today": "Today" },
    },
    { usedKeys: new Set() },
  );
  expect(failures.join("\n")).toContain("使われていないキー");
  expect(failures.join("\n")).toContain("rail-today");
});

test("重複・言語差・プレースホルダ差・未使用が無いカタログを通す", () => {
  const failures = validateCatalogs(
    {
      ja: { "rail-viewing-as": "{ $name }として表示" },
      en: { "rail-viewing-as": "Viewing as { $name }" },
    },
    { usedKeys: new Set(["rail-viewing-as"]) },
  );
  expect(failures).toEqual([]);
});

test("Fluent と同じ形のプレースホルダを読む", () => {
  expect([...placeholdersIn("{ $name }さんが{ $n }件を見ました")].sort()).toEqual(["n", "name"]);
});

test("カタログキーと同じ文字列の識別子だけでは使用に数えない", () => {
  const used = catalogKeysReferencedInSource(
    "fixture.tsx",
    `export function Fixture() {
  return <section aria-labelledby="greeting-title"><h1 id="greeting-title">見出し</h1></section>;
}
`,
    new Set(["greeting-title"]),
  );
  expect(used.size).toBe(0);
});

test("文言取得の呼び出しで参照したキーだけを使用に数える", () => {
  const used = catalogKeysReferencedInSource(
    "fixture.tsx",
    `import { message } from "@pelway/i18n";
export function Fixture() {
  return <p>{message(locale, "greeting-title")}</p>;
}
`,
    new Set(["greeting-title", "rail-today"]),
  );
  expect([...used].sort()).toEqual(["greeting-title"]);
});
