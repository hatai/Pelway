import { expect, test } from "bun:test";
import {
  catalogKeysReferencedInSource,
  duplicateKeysInSource,
  placeholdersIn,
  PUBLIC_FIXED_TEXT_KEYS,
  validateCatalogs,
} from "./i18n-check";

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

test("未使用の例外は通信基盤の固定文言 3 キーに限る", () => {
  expect([...PUBLIC_FIXED_TEXT_KEYS].sort()).toEqual(["channel.compose", "channel.post", "connection.offline"]);
});

test("通信基盤が先に公開した固定文言キーだけは未使用の例外にする", () => {
  const failures = validateCatalogs(
    {
      ja: { "connection.offline": "つながっていません", "rail-today": "今日" },
      en: { "connection.offline": "Not connected", "rail-today": "Today" },
    },
    { usedKeys: new Set(), allowedUnusedKeys: new Set(["connection.offline"]) },
  );
  expect(failures.join("\n")).not.toContain("使われていないキー: connection.offline");
  expect(failures.join("\n")).toContain("使われていないキー: rail-today");
});

test("ドットで区切った安定IDを通し、空の区切りは失敗にする", () => {
  const valid = validateCatalogs(
    {
      ja: { "connection.offline": "つながっていません" },
      en: { "connection.offline": "Not connected" },
    },
    { usedKeys: new Set(["connection.offline"]) },
  );
  expect(valid).toEqual([]);

  const invalid = validateCatalogs(
    {
      ja: { "connection.": "つながっていません" },
      en: { "connection.": "Not connected" },
    },
    { usedKeys: new Set(["connection."]) },
  );
  expect(invalid.join("\n")).toContain("キーの形が安定IDではありません: connection.");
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

test("固定文言 API の呼び出しで参照したキーも使用に数える", () => {
  const used = catalogKeysReferencedInSource(
    "fixture.tsx",
    `import { text } from "@pelway/i18n";
export function Fixture() {
  return <p>{text(locale, "connection.offline")}</p>;
}
`,
    new Set(["connection.offline", "channel.compose"]),
  );
  expect([...used].sort()).toEqual(["connection.offline"]);
});
