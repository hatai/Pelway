import { afterEach, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { runUiFoundationCheck } from "./ui-foundation-check";

const tokens = new Set(["--pw-ink", "--pw-space-2", "--pw-space-8"]);
const roots: string[] = [];

afterEach(() => {
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
});

/** 木を一時ディレクトリに置いて検査し、終了コードと出力の行を返す。 */
function check(tree: Record<string, string>): { code: number; lines: string[] } {
  const clientDir = realpathSync(mkdtempSync(join(tmpdir(), "ui-foundation-")));
  roots.push(clientDir);
  const files = { "apps/desktop/src/renderer/main.tsx": "", "packages/ui/src/index.ts": "", ...tree };
  for (const [path, text] of Object.entries(files)) {
    mkdirSync(dirname(join(clientDir, path)), { recursive: true });
    writeFileSync(join(clientDir, path), text);
  }
  const lines: string[] = [];
  return { code: runUiFoundationCheck(clientDir, tokens, (line) => lines.push(line)), lines };
}

const violating = {
  "apps/desktop/src/renderer/App.tsx": `export const App = ({ wide }: { wide: boolean }) => (
  <main class="pw-app" data-testid="app">
    <button>x</button>
    <dialog open />
    <div role="menu" />
    <i style={{ color: "red", inlineSize: wide ? 12 : "var(--pw-space-8)" }} />
    <b style="color: #fff; gap: 4px" />
    <svg fill="red" stroke="#123456" />
    <p {...{ "data-testid": "p" }} />
  </main>
);
const width = "12px";
const shadow = (x: string) => \`\${x} 0 rgb(0 0 0)\`;
document.querySelector(".pw-queried");
`,
  "apps/desktop/src/renderer/Bound.tsx": `const box = { color: "red", width: 12 };
const boxes = { small: { gap: "4px" } };
export const Bound = ({ wide }: { wide: boolean }) => {
  const size = 3;
  return (
    <p id="pw-anchor" style={wide ? box : { ...boxes.small, zIndex: size }}>
      <svg fill="var(--pw-ink, #f00)" />
    </p>
  );
};
`,
  "apps/desktop/src/renderer/Shared.tsx": `const ratio = "100%";
const classes = { primary: "pw-app", old: "pw-old" };
export const Shared = ({ kind }: { kind: string }) => (
  <p class={[classes.primary, kind === "pw-compared" && "pw-app"]} style={{ inlineSize: ratio, fontSize: ratio }} />
);
document.body.classList.contains("pw-asked");
document.body.classList.replace("pw-replaced", "pw-app");
`,
  "apps/desktop/src/renderer/index.html": `<!-- <button> -->
<body style="color: red">
  <button type="button">x</button>
  <p role="dialog" data-testid="p"></p>
</body>
`,
  "apps/desktop/src/renderer/app.css": `.pw-app {
  color: #ff0000;
  background: red;
  gap: 12px;
  border-radius: var(--pw-unknown);
  margin: var(--pw-space-2, 2px);
}
.pw-queried,
.pw-anchor,
.pw-old,
.pw-compared,
.pw-asked,
.pw-replaced,
.pw-tested {
  color: var(--pw-ink);
}
`,
  "apps/desktop/src/renderer/App.test.tsx": `const used = "pw-tested";\n`,
  "packages/ui/src/components.css": `.pw-dead { font: 12px Geist; }\n`,
};

test("全部違反する木では、種類ごとの違反をすべて位置つきで数えて失敗する", () => {
  const { code, lines } = check(violating);
  const app = "apps/desktop/src/renderer/App.tsx";
  const css = "apps/desktop/src/renderer/app.css";
  expect(code).toBe(1);
  expect(lines).toEqual([
    `${app}:2:24 data-testid: data-testid`,
    `${app}:3:5 packages/ui の外の素の部品: <button>`,
    `${app}:4:5 packages/ui の外の素の部品: <dialog>`,
    `${app}:5:5 packages/ui の外の素の部品: role="menu"`,
    `${app}:6:24 色のリテラル: color: red`,
    `${app}:6:50 トークンを通さない値: inline-size: 12`,
    `${app}:7:14 色のリテラル: color: #fff`,
    `${app}:7:14 トークンを通さない値: gap: 4px`,
    `${app}:8:15 色のリテラル: fill: red`,
    `${app}:8:28 色のリテラル: stroke: #123456`,
    `${app}:9:14 data-testid: data-testid`,
    `${app}:12:15 トークンを通さない値: 12px`,
    `${app}:13:35 色のリテラル: 0 rgb(0 0 0)`,
    "apps/desktop/src/renderer/Bound.tsx:1:22 色のリテラル: color: red",
    "apps/desktop/src/renderer/Bound.tsx:1:36 トークンを通さない値: width: 12",
    "apps/desktop/src/renderer/Bound.tsx:2:31 トークンを通さない値: gap: 4px",
    "apps/desktop/src/renderer/Bound.tsx:4:16 トークンを通さない値: z-index: 3",
    "apps/desktop/src/renderer/Bound.tsx:7:17 色のリテラル: fill: var(--pw-ink, #f00)",
    "apps/desktop/src/renderer/Shared.tsx:1:15 トークンを通さない値: font-size: 100%",
    "apps/desktop/src/renderer/index.html:2:1 色のリテラル: color: red",
    "apps/desktop/src/renderer/index.html:3:3 packages/ui の外の素の部品: <button>",
    `apps/desktop/src/renderer/index.html:4:3 packages/ui の外の素の部品: role="dialog"`,
    "apps/desktop/src/renderer/index.html:4:3 data-testid: data-testid",
    `${css}:2:3 色のリテラル: color: #ff0000`,
    `${css}:3:3 色のリテラル: background: red`,
    `${css}:4:3 トークンを通さない値: gap: 12px`,
    `${css}:5:3 トークンを通さない値: border-radius: var(--pw-unknown)`,
    `${css}:6:3 トークンを通さない値: margin: var(--pw-space-2, 2px)`,
    `${css}:8:1 使っていない CSS クラス: .pw-queried`,
    `${css}:8:1 使っていない CSS クラス: .pw-anchor`,
    `${css}:8:1 使っていない CSS クラス: .pw-old`,
    `${css}:8:1 使っていない CSS クラス: .pw-compared`,
    `${css}:8:1 使っていない CSS クラス: .pw-asked`,
    `${css}:8:1 使っていない CSS クラス: .pw-replaced`,
    `${css}:8:1 使っていない CSS クラス: .pw-tested`,
    "packages/ui/src/components.css:1:1 使っていない CSS クラス: .pw-dead",
    "packages/ui/src/components.css:1:12 トークンを通さない値: font: 12px Geist",
    "UI の基盤の検査: 色のリテラル 10 件、トークンを通さない値 11 件、packages/ui の外の素の部品 5 件、data-testid 3 件、使っていない CSS クラス 8 件（どれも 0 件にする）",
  ]);
});

test("何も違反しない木では、何も出さずに成功する", () => {
  const result = check({
    "apps/desktop/src/renderer/App.tsx": `import { Button } from "@pelway/ui";
export const App = ({ size }: { size: number }) => (
  <main class="pw-app" style={{ color: "var(--pw-ink)", blockSize: size }}>
    <a href="#top" role="status">x</a>
    <Button />
    <svg fill="none" stroke="var(--pw-ink)" style="color:var( --pw-ink );margin:0" />
  </main>
);
document.getElementById("root");
document.body.classList.toggle("pw-toggled");
`,
    "apps/desktop/src/renderer/index.html": `<body class="pw-body"><div id="root"></div></body>`,
    // client:dev が作る生成物。トークンの値を持つので数えない。
    "apps/desktop/src/renderer/generated/tokens.css": `:root { --pw-ink: #000; }\n`,
    "packages/ui/.storybook/generated/tokens.css": `:root { --pw-ink: #000; }\n`,
    "apps/desktop/src/renderer/app.css": `@import "@pelway/ui/components.css";
/* color: #fff; */
.pw-body, .pw-toggled { clip-path: polygon(50% 0%, 100% 100%, 0% 100%); }
.pw-app { margin: 0; color: var(--pw-ink); }
`,
    "packages/ui/src/Button.tsx": `export const Button = ({ variant = "primary", off = false }) => {
  const shapes = { primary: "pw-shape" };
  const shared = { class: "pw-shared" };
  return <button {...shared} class={["pw-button", \`pw-button-\${variant}\`, shapes[variant], { "pw-off": off }]} />;
};
`,
    "packages/ui/src/components.css": `:is(.pw-button, .pw-off, .pw-shape, .pw-shared):hover { gap: var(--pw-space-8); }
.pw-button-primary { display: flex; padding: var(--pw-space-2) var(--pw-space-8); }
`,
  });
  expect(result).toEqual({ code: 0, lines: [] });
});

test.each([
  ["入れ子の規則より前の宣言", ".pw-a { color: red; .pw-a { display: flex } }", ["color: red"]],
  ["@media の中の宣言", "@media (min-width: 600px) { .pw-a { color: red } }", ["color: red"]],
  ["url の中の ;", ".pw-a { background: url(data:image/png;base64,a) }", ["background: url(data:image/png;base64,a)"]],
  ["引用符で囲んだ url の中の )", `.pw-a { cursor: url("data:image/svg+xml,rotate(45)'/>"), auto }`, []],
  [
    "引用符で囲んだ url の中の ) と、その前の文字列の中の }",
    `.pw-a { content: "}" url("a)b"); gap: 1px }`,
    [`content: "}" url("a)b")`, "gap: 1px"],
  ],
  ["文字列の中の } と ;", `.pw-a { content: "};"; gap: 1px }`, [`content: "};"`, "gap: 1px"]],
  [
    "正本に無いトークンと、トークンの代わりの値",
    ".pw-a { color: red; font: 12px Geist; gap: var(--pw-space-2, 2px); fill: var(--pw-in) }",
    ["color: red", "font: 12px Geist", "gap: var(--pw-space-2, 2px)", "fill: var(--pw-in)"],
  ],
  [
    "配置の性質に書いた長さ",
    ".pw-a { clip-path: inset(12px); inset-block-end: 100%; clip-path: inset(-1PX) }",
    ["clip-path: inset(12px)", "clip-path: inset(-1PX)"],
  ],
  ["自前の CSS 変数", ".pw-a { --size: 12px }", ["--size: 12px"]],
])("CSS の宣言を区切る: %s", (_label, css, expected) => {
  const { lines } = check({
    "packages/ui/src/a.css": css,
    "packages/ui/src/a.tsx": `export const A = () => <p class="pw-a" />;\n`,
  });
  expect(lines.slice(0, -1).map((line) => line.replace(/^\S+ [^:]*: /, ""))).toEqual(expected);
});

test("組み立てたクラス名は使っているクラスとして数える", () => {
  const result = check({
    "apps/desktop/src/renderer/App.tsx": `export const App = ({ tone }: { tone: string }) => (
  <main>
    <p class={"pw-tone-" + tone} />
    <p class={\`\${tone}-badge\`} />
  </main>
);
`,
    "apps/desktop/src/renderer/app.css": `.pw-tone-danger { color: var(--pw-ink); }
.primary-badge { color: var(--pw-ink); }
`,
  });
  expect(result).toEqual({ code: 0, lines: [] });
});

test("部品の color props は違反にせず、素の svg の fill は違反にする", () => {
  const { code, lines } = check({
    "apps/desktop/src/renderer/App.tsx": `export const App = () => (
  <main>
    <Icon color="danger" />
    <Icons.Danger color="danger" />
    <svg fill="red" />
  </main>
);
`,
  });
  expect(code).toBe(1);
  expect(lines.some((line) => line.endsWith("色のリテラル: fill: red"))).toBe(true);
  expect(lines.some((line) => line.includes("color: danger"))).toBe(false);
});

test("destructuring の key に外側の束縛を隠されず色を数える", () => {
  const { code, lines } = check({
    "apps/desktop/src/renderer/App.tsx": `const color = "red";
export const Tag = ({ color: tint }) => <p style={{ color }} />;
`,
  });
  expect(code).toBe(1);
  expect(lines.some((line) => line.endsWith("色のリテラル: color: red"))).toBe(true);
});

test("宣言の後で代入したクラス名を使っているクラスとして数える", () => {
  const result = check({
    "apps/desktop/src/renderer/App.tsx": `export const App = () => {
  let cls;
  cls = "pw-a";
  return <p class={cls} />;
};
`,
    "apps/desktop/src/renderer/app.css": `.pw-a { color: var(--pw-ink); }\n`,
  });
  expect(result).toEqual({ code: 0, lines: [] });
});

test("引数の既定値とテンプレートの style に書いた値を数える", () => {
  const { code, lines } = check({
    "apps/desktop/src/renderer/App.tsx": `export const Tag = (color = "red") => <p style={{ color }} />;
export const Size = ({ w }: { w: number }) => <p style={\`height: 12px; width: \${w}px\`} />;
`,
  });
  expect(code).toBe(1);
  expect(lines.some((line) => line.endsWith("色のリテラル: color: red"))).toBe(true);
  expect(lines.some((line) => line.endsWith("トークンを通さない値: height: 12px"))).toBe(true);
});

test("使用より後の代入で前のクラスと色を隠さない", () => {
  const { code, lines } = check({
    "packages/ui/src/App.tsx": `let cls = "pw-a";
const view = <p class={cls} />;
cls = "pw-b";
let color = "red";
const styleView = <p style={{ color }} />;
color = "inherit";
`,
    "packages/ui/src/app.css": `.pw-a { color: var(--pw-ink); }
`,
  });
  expect(code).toBe(1);
  expect(lines.some((line) => line.includes("使っていない CSS クラス: .pw-a"))).toBe(false);
  expect(lines.some((line) => line.endsWith("色のリテラル: color: red"))).toBe(true);
});

test("条件付きの代入では両方の経路のクラスと色を数える", () => {
  const { code, lines } = check({
    "packages/ui/src/App.tsx": `let cls = "pw-a";
let color = "red";
if (flag) {
  cls = "pw-b";
  color = "inherit";
}
const view = <p class={cls} style={{ color }} />;
`,
    "packages/ui/src/app.css": `.pw-a { color: var(--pw-ink); }
.pw-b { color: var(--pw-ink); }
`,
  });
  expect(code).toBe(1);
  expect(lines.some((line) => line.includes("使っていない CSS クラス: .pw-a"))).toBe(false);
  expect(lines.some((line) => line.includes("使っていない CSS クラス: .pw-b"))).toBe(false);
  expect(lines.some((line) => line.endsWith("色のリテラル: color: red"))).toBe(true);
});

test("使用より前の上書きでは後の値だけを数える", () => {
  const { code, lines } = check({
    "packages/ui/src/App.tsx": `let cls = "pw-a";
let color = "red";
cls = "pw-b";
color = "var(--pw-ink)";
const view = <p class={cls} style={{ color }} />;
`,
    "packages/ui/src/app.css": `.pw-a { color: var(--pw-ink); }
.pw-b { color: var(--pw-ink); }
`,
  });
  expect(code).toBe(1);
  expect(lines.some((line) => line.includes("使っていない CSS クラス: .pw-a"))).toBe(true);
  expect(lines.some((line) => line.includes("使っていない CSS クラス: .pw-b"))).toBe(false);
  expect(lines.some((line) => line.endsWith("色のリテラル: color: red"))).toBe(false);
});

test("style テンプレートの引用符の中のセミコロンで宣言を切らない", () => {
  const result = check({
    "packages/ui/src/App.tsx": `export const Icon = ({ svg }: { svg: string }) => (
  <p style={\`background: url("data:image/svg+xml;utf8,\${svg}")\`} />
);
`,
  });
  expect(result).toEqual({ code: 0, lines: [] });
});
