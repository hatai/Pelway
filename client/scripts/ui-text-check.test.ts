import { expect, test } from "bun:test";
import { scanUiText, type UiTextIssue } from "./ui-text-check";

function kinds(source: string): Array<UiTextIssue["kind"]> {
  return scanUiText("fixture.tsx", source).map((issue) => issue.kind);
}

test("JSX にべた書きした文言を失敗にする", () => {
  const issues = scanUiText(
    "fixture.tsx",
    `export function Fixture() {
  return <button>送信</button>;
}
`,
  );
  expect(issues).toHaveLength(1);
  expect(issues[0]?.kind).toBe("jsx-text");
  expect(issues[0]?.text).toBe("送信");
});

test("JSX の式の中の文字列だけの文言を失敗にする", () => {
  expect(kinds(`export function Fixture() { return <p>{"送信"}</p>; }\n`)).toEqual(["jsx-text"]);
});

test("文字列の aria-label を失敗にする", () => {
  expect(kinds(`export function Fixture() { return <button aria-label="送信">×</button>; }\n`)).toEqual([
    "jsx-attribute",
    "jsx-text",
  ]);
  expect(kinds(`export function Fixture() { return <button aria-label={"送信"} />; }\n`)).toEqual(["jsx-attribute"]);
});

test("利用者に見える属性の文字列を失敗にする", () => {
  expect(kinds(`export function Fixture() { return <input placeholder="検索" title="検索" alt="説明" />; }\n`)).toEqual(
    ["jsx-attribute", "jsx-attribute", "jsx-attribute"],
  );
});

test("変数を挟むテンプレートの静的な文言も失敗にする", () => {
  const issues = scanUiText(
    "fixture.tsx",
    "export function Fixture({ name }: { name: string }) { return <button aria-label={`${name}として送信`}>{`${name}として送信`}</button>; }\n",
  );
  expect(issues.map((issue) => issue.kind)).toEqual(["jsx-attribute", "jsx-text"]);
  expect(issues[0]?.text).toBe("として送信");
});

test("翻訳関数からの式と識別子の属性は通す", () => {
  const issues = scanUiText(
    "fixture.tsx",
    `export function Fixture({ label }: { label: string }) {
  return <button aria-label={label} id="send-button">{label}</button>;
}
`,
  );
  expect(issues).toEqual([]);
});

test("括弧で包んだ文字列も失敗にする", () => {
  expect(
    kinds(`export function Fixture() { return <button aria-label={("送信")}>{("送信")}</button>; }
`),
  ).toEqual(["jsx-attribute", "jsx-text"]);
});

test("条件式の枝の文言を両方失敗にする", () => {
  const issues = scanUiText(
    "fixture.tsx",
    `export function Fixture({ active }: { active: boolean }) {
  return <button aria-label={active ? "停止" : "開始"}>{active ? "停止" : "開始"}</button>;
}
`,
  );
  expect(issues.filter((issue) => issue.kind === "jsx-attribute").map((issue) => issue.text)).toEqual(["停止", "開始"]);
  expect(issues.filter((issue) => issue.kind === "jsx-text").map((issue) => issue.text)).toEqual(["停止", "開始"]);
});
