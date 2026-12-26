import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { generateThemesCss } from "../../tokens/src/index";

const css = readFileSync(join(import.meta.dir, "components.css"), "utf8");

const tokensJson = join(import.meta.dir, "../../../../docs/design-system/tokens/pelway.tokens.json");
const tokens = new Set(generateThemesCss(readFileSync(tokensJson, "utf8")).match(/--pw-[a-z0-9-]+(?=:)/g));
const structural =
  /^(?:display|align-items|align-content|justify-content|flex-direction|flex-wrap|cursor|list-style|clip-path|box-sizing|position|overflow-y|overflow-wrap|white-space|field-sizing|resize): |^flex: (?:none|1)$|^(?:min|max|inset)?-?(?:block|inline)-(?:size|end|start): (?:0|100%|\d+dvh)$/;
const themed =
  /^(?:(?:margin|padding|border): 0(?: TOKEN)?|box-shadow:(?:\s+inset 0 0 0 TOKEN TOKEN,?)+|grid-template-columns: TOKEN minmax\(0, 1fr\)|max-inline-size: calc\(100% - TOKEN - TOKEN\)|[a-z-]+: TOKEN(?: (?:TOKEN|solid))*)$/;

function declarations(source: string): string[] {
  return Array.from(source.replace(/\/\*[^]*?\*\//g, "").matchAll(/([^{}]+)\{([^{}]*)\}/g)).flatMap(
    ([, selector = "", body = ""]) =>
      body.split(";").flatMap((line) => (line.trim() === "" ? [] : [`${selector.trim()} { ${line.trim()}`])),
  );
}

/** 配置だけの宣言（structural）を除き、正本にあるトークン以外の値を持つ宣言を返す。知らない性質の宣言も違反にする。 */
function hardcoded(source: string): string[] {
  return declarations(source).filter((entry) => {
    const declaration = entry
      .slice(entry.indexOf("{ ") + 2)
      .replace(/var\((--pw-[a-z0-9-]+)\)/g, (use, name) => (tokens.has(name) ? "TOKEN" : use));
    return !structural.test(declaration) && !themed.test(declaration);
  });
}

test("UI 部品の CSS は色・寸法・書体をトークンの CSS 変数からだけ引く", () => {
  expect(hardcoded(css)).toEqual([]);
  expect(
    hardcoded(".a { color: red; font: 12px Geist; gap: var(--pw-space-2, 2px); fill: var(--pw-on-ac) }"),
  ).toHaveLength(4);
  expect(import.meta.resolve("@pelway/ui/components.css")).toBe(import.meta.resolve("./components.css"));
});

test("操作できる部品すべてのフォーカス表示をトークンで描き、ほかの規則で消さない", () => {
  const focus = ":is(.pw-button, .pw-input, .pw-list-option, .pw-dialog, .pw-timeline):focus-visible";
  expect(declarations(css).filter((entry) => entry.includes("{ outline"))).toEqual([
    `${focus} { outline: var(--pw-cue-focus-ring-width) solid var(--pw-focus-ring)`,
    `${focus} { outline-offset: var(--pw-cue-focus-ring-offset)`,
  ]);
});

test("会話の入力欄は静止時に枠が無く、AI アバターは地の色と違う線を内側に持つ", () => {
  const rule = (selector: string) => declarations(css).filter((entry) => entry.startsWith(`${selector} {`));
  expect(rule(".pw-composer-input")).toContain(".pw-composer-input { border: 0");
  expect(rule(".pw-avatar-ai").find((entry) => entry.includes("{ box-shadow"))).toMatch(
    /inset 0 0 0 var\(--pw-border-focus-m\) var\(--pw-avatar-ai-fg\)$/,
  );
});

test("危険の形は八角形、注意の形は三角形に切り抜く", () => {
  const corners = (shape: string) => {
    const polygon = new RegExp(`\\.${shape} \\{[^}]*clip-path: polygon\\(([^)]*)\\)`).exec(css)?.[1] ?? "";
    return new Set(polygon.split(/,\s*/)).size;
  };
  expect([corners("pw-shape-octagon"), corners("pw-shape-triangle")]).toEqual([8, 3]);
});

function lint(source: string) {
  const command = ["node", "scripts/canary-bun.ts", "lint", "--format=unix", "--stdin"];
  const result = Bun.spawnSync([...command, "--stdin-filename=packages/ui/src/probe.ts"], {
    cwd: join(import.meta.dir, "../../.."),
    stdin: Buffer.from(source),
  });
  return { exitCode: result.exitCode, rejected: result.stdout.toString().match(/no-restricted-syntax/g)?.length ?? 0 };
}

test("lint は packages/ui から preload・main・Electron への依存を動的 import も含めて拒む", () => {
  const forbidden = [
    'import "electron";',
    'export * from "@octanejs/electron";',
    'export { createBridge } from "../../../apps/desktop/src/preload/bridge";',
    'export const main = () => import("./../../../apps/desktop/src/main/index");',
    "export const electron = () => import(`electron`);",
    'export const required = require("electron");',
    'export type App = import("electron").App;',
    "export const bridge = window.__OCTANE_ELECTRON__;",
    'export const byKey = globalThis["__OCTANE_ELECTRON__"];',
    "export const { __OCTANE_ELECTRON__: destructured } = globalThis;",
  ];
  expect(lint(forbidden.join("\n"))).toEqual({ exitCode: 1, rejected: forbidden.length });
  const allowed = 'export * from "octane";\nexport const list = () => import("./List");';
  expect(lint(allowed)).toEqual({ exitCode: 0, rejected: 0 });
});
