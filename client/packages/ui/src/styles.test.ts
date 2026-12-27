import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const css = readFileSync(join(import.meta.dir, "components.css"), "utf8");

function declarations(source: string): string[] {
  return Array.from(source.replace(/\/\*[^]*?\*\//g, "").matchAll(/([^{}]+)\{([^{}]*)\}/g)).flatMap(
    ([, selector = "", body = ""]) =>
      body.split(";").flatMap((line) => (line.trim() === "" ? [] : [`${selector.trim()} { ${line.trim()}`])),
  );
}

test("部品の CSS を @pelway/ui/components.css として読める", () => {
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
