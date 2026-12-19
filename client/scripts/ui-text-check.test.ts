import { expect, test } from "bun:test";
import { scanUiText } from "./ui-text-check";

const found = (source: string): string[] =>
  scanUiText("fixture.tsx", `${source}\n`).map((issue) => `${issue.kind}:${issue.text}`);

test.each([
  ["JSX 本文", `export function Fixture() { return <button>送信</button>; }`, ["jsx-text:送信"]],
  ["本文の式", `export function Fixture() { return <p>{"送信"}</p>; }`, ["jsx-text:送信"]],
  [
    "利用者に見える属性",
    `export function Fixture() { return <input placeholder="検索" title="検索" alt="説明" />; }`,
    ["jsx-attribute:検索", "jsx-attribute:検索", "jsx-attribute:説明"],
  ],
  [
    "テンプレートの静的な部分",
    "export function Fixture({ name }: { name: string }) { return <button aria-label={`${name}として送信`}>{`${name}として送信`}</button>; }",
    ["jsx-attribute:として送信", "jsx-text:として送信"],
  ],
  [
    "括弧と条件式",
    `export function Fixture({ active }: { active: boolean }) { return <button aria-label={active ? "停止" : "開始"}>{active ? "停止" : "開始"}</button>; }`,
    ["jsx-attribute:停止", "jsx-attribute:開始", "jsx-text:停止", "jsx-text:開始"],
  ],
  [
    "本文の &&",
    `export function Fixture({ active }: { active: boolean }) { return <div>{active && "送信"}</div>; }`,
    ["jsx-text:送信"],
  ],
  [
    "属性の ??",
    `export function Fixture({ label }: { label?: string }) { return <button aria-label={label ?? "送信"} />; }`,
    ["jsx-attribute:送信"],
  ],
  [
    "属性の ||",
    `export function Fixture({ label }: { label?: string }) { return <button aria-label={label || "送信"} />; }`,
    ["jsx-attribute:送信"],
  ],
  [
    "配列の本文",
    `export function Fixture() { return <div>{["送信", "一覧"]}</div>; }`,
    ["jsx-text:送信", "jsx-text:一覧"],
  ],
  [
    "spread 属性のオブジェクト",
    `export function Fixture({ active }: { active: boolean }) { return <button {...(active && (active ? { ["aria" + "-label"]: "送信", ...{ title: "送信中" }, id: "send" } : {}))} />; }`,
    ["jsx-attribute:送信", "jsx-attribute:送信中"],
  ],
  [
    "翻訳関数からの式",
    `export function Fixture({ label }: { label: string }) { return <button aria-label={label} id="send-button">{label}</button>; }`,
    [],
  ],
  [
    "括弧でくくった式",
    `export function Fixture() { return <button aria-label={("送信")}>{("送信")}</button>; }`,
    ["jsx-attribute:送信", "jsx-text:送信"],
  ],
])("%s のべた書きを検査する", (_label, source, expected) => {
  expect(found(source)).toEqual(expected);
});
