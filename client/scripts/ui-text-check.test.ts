import { expect, test } from "bun:test";
import { scanUiText } from "./ui-text-check";

const found = (source: string): string[] =>
  scanUiText("fixture.tsx", `${source}\n`).map((issue) => `${issue.kind}:${issue.text}`);
const fixture = (body: string, params = ""): string => `export function Fixture(${params}) { return ${body}; }`;
const activeParam = "{ active }: { active: boolean }";
const labelParam = "{ label }: { label: string }";
const optionalLabelParam = "{ label }: { label?: string }";

test.each([
  ["JSX 本文", fixture(`<button>送信</button>`), ["jsx-text:送信"]],
  ["本文の式", fixture(`<p>{"送信"}</p>`), ["jsx-text:送信"]],
  [
    "利用者に見える属性",
    fixture(`<input aria-label="送信" placeholder="検索" title="検索" alt="説明" />`),
    ["jsx-attribute:送信", "jsx-attribute:検索", "jsx-attribute:検索", "jsx-attribute:説明"],
  ],
  ["空の alt", fixture(`<img src={icon} alt="" />`), []],
  ["式の空の alt", fixture(`<img src={icon} alt={""} />`), []],
  ["spread の空の alt", fixture(`<img src={icon} {...{ alt: "" }} />`), []],
  ["引用符の空の aria-label", fixture(`<input aria-label="" />`), ["jsx-attribute:"]],
  ["テンプレートの空の aria-label", fixture(`<input aria-label={\`\`} />`), ["jsx-attribute:"]],
  ["テンプレートの空白だけの aria-label", fixture(`<input aria-label={\` \`} />`), ["jsx-attribute: "]],
  ["テンプレートの空の alt", fixture(`<img src={icon} alt={\`\`} />`), []],
  ["引用符の空白だけの alt", fixture(`<img src={icon} alt=" " />`), ["jsx-attribute: "]],
  ["テンプレートの空白だけの alt", fixture(`<img src={icon} alt={\` \`} />`), ["jsx-attribute: "]],
  ["spread のテンプレートの空の aria-label", fixture(`<input {...{ "aria-label": \`\` }} />`), ["jsx-attribute:"]],
  ["spread のテンプレートの空の alt", fixture(`<img src={icon} {...{ alt: \`\` }} />`), []],
  ["spread のテンプレートの空白だけの alt", fixture(`<img src={icon} {...{ alt: \` \` }} />`), ["jsx-attribute: "]],
  [
    "条件の空の alt と文言",
    fixture(`<img src={icon} alt={active ? "" : "説明"} />`, activeParam),
    ["jsx-attribute:説明"],
  ],
  [
    "spread の空の alt と文言",
    fixture(`<img src={icon} {...(active ? { alt: "" } : { alt: "説明" })} />`, activeParam),
    ["jsx-attribute:説明"],
  ],
  [
    "テンプレートの静的な部分",
    "export function Fixture({ name }: { name: string }) { return <button aria-label={`${name}として送信`}>{`${name}として送信`}</button>; }",
    ["jsx-attribute:として送信", "jsx-text:として送信"],
  ],
  [
    "括弧と条件式",
    fixture(`<button aria-label={active ? "停止" : "開始"}>{active ? "停止" : "開始"}</button>`, activeParam),
    ["jsx-attribute:停止", "jsx-attribute:開始", "jsx-text:停止", "jsx-text:開始"],
  ],
  ["本文の &&", fixture(`<div>{active && "送信"}</div>`, activeParam), ["jsx-text:送信"]],
  ["属性の ??", fixture(`<button aria-label={label ?? "送信"} />`, optionalLabelParam), ["jsx-attribute:送信"]],
  ["属性の ||", fixture(`<button aria-label={label || "送信"} />`, optionalLabelParam), ["jsx-attribute:送信"]],
  [
    "配列の本文",
    fixture(`<div>{["送信", ...["一覧", "削除"]]}</div>`),
    ["jsx-text:送信", "jsx-text:一覧", "jsx-text:削除"],
  ],
  ["配列 spread の属性", fixture(`<button aria-label={[...["送信"]]} />`), ["jsx-attribute:送信"]],
  [
    "spread 属性のオブジェクト",
    fixture(
      `<button {...(active && (active ? { ["aria" + "-label"]: "送信", ...{ title: "送信中" }, id: "send" } : {}))} />`,
      activeParam,
    ),
    ["jsx-attribute:送信", "jsx-attribute:送信中"],
  ],
  ["翻訳関数からの式", fixture(`<button aria-label={label} id="send-button">{label}</button>`, labelParam), []],
  [
    "括弧でくくった式",
    fixture(`<button aria-label={("送信")}>{("送信")}</button>`),
    ["jsx-attribute:送信", "jsx-text:送信"],
  ],
])("%s のべた書きを検査する", (_label, source, expected) => {
  expect(found(source)).toEqual(expected);
});
