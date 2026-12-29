import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { generateThemesCss } from "@pelway/tokens";

const css = readFileSync(join(import.meta.dir, "components.css"), "utf8");

const CARD_FOCUS =
  ":is(.pw-approval-title, .pw-approval-sent > summary, .pw-approval-actions .pw-button, .pw-approval-editor .pw-input):focus-visible";

/** 整形で折り返したセレクタを、1 行の形に戻す。 */
const oneLine = (selector: string) => selector.trim().replace(/\s+/g, " ").replace(/\( /g, "(").replace(/ \)/g, ")");

function declarations(source: string): string[] {
  return Array.from(source.replace(/\/\*[^]*?\*\//g, "").matchAll(/([^{}]+)\{([^{}]*)\}/g)).flatMap(
    ([, selector = "", body = ""]) =>
      body.split(";").flatMap((line) => (line.trim() === "" ? [] : [`${oneLine(selector)} { ${line.trim()}`])),
  );
}

test("部品の CSS を @pelway/ui/components.css として読める", () => {
  expect(import.meta.resolve("@pelway/ui/components.css")).toBe(import.meta.resolve("./components.css"));
});

test("操作できる部品すべてのフォーカス表示をトークンで描き、ほかの規則で消さない", () => {
  const focus =
    ":is(.pw-button, .pw-input, .pw-list-option, .pw-dialog, .pw-dialog-description, .pw-timeline, .pw-rail, .pw-info, .pw-thread, .pw-conversation-card, .pw-approval-title, .pw-approval-sent > summary, .pw-handover-title, .pw-decision-question):focus-visible";
  expect(declarations(css).filter((entry) => entry.includes("{ outline"))).toEqual([
    `${focus} { outline: var(--pw-cue-focus-ring-width) solid var(--pw-focus-ring)`,
    `${focus} { outline-offset: var(--pw-cue-focus-ring-offset)`,
    `${CARD_FOCUS} { outline-color: var(--pw-ext-fg)`,
    // 枠と同じ色のボタンでも枠が見えるように、すき間を空ける。
    `${CARD_FOCUS} { outline-offset: var(--pw-space-2)`,
  ]);
});

/** WCAG 2 のコントラスト比。色は #RRGGBB で渡す。 */
function contrast(a: string, b: string): number {
  const [light = 0, dark = 0] = [a, b]
    .map((color) => {
      if (!/^#[\da-f]{6}$/i.test(color)) throw new Error(`色を読めません: ${color}`);
      const [red = 0, green = 0, blue = 0] = [1, 3, 5].map((at) => {
        const part = Number.parseInt(color.slice(at, at + 2), 16) / 255;
        return part <= 0.04045 ? part / 12.92 : ((part + 0.055) / 1.055) ** 2.4;
      });
      return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
    })
    .sort((x, y) => y - x);
  return (light + 0.05) / (dark + 0.05);
}

test("承認カードの中のフォーカス枠は、どの配色でも、接する地の色と 3:1 以上の差がある", () => {
  const tokenOf = (selector: string, property: string) => {
    const found = declarations(css).find((entry) => entry.startsWith(`${selector} { ${property}: `));
    const token = /var\((--pw-[\w-]+)\)$/.exec(found ?? "")?.[1];
    if (token === undefined) throw new Error(`${selector} の ${property} がありません`);
    return token;
  };
  const pairs = [
    [tokenOf(CARD_FOCUS, "outline-color"), tokenOf(".pw-approval", "background")],
    // 知らせの帯の中の「最新の版を見る」
    ["--pw-focus-ring", tokenOf(".pw-tone-warning", "background")],
  ] as const;
  const tokens = join(import.meta.dir, "../../../../docs/design-system/tokens/pelway.tokens.json");
  const values = declarations(generateThemesCss(readFileSync(tokens, "utf8")));
  const themes = [...new Set(values.flatMap((entry) => /^\[data-pw-theme="([^"]+)"\] \{/.exec(entry)?.[1] ?? []))];
  const colorOf = (theme: string, token: string) => {
    const head = `[data-pw-theme="${theme}"] { ${token}: `;
    return values.find((entry) => entry.startsWith(head))?.slice(head.length) ?? "";
  };
  const low = themes.flatMap((theme) =>
    pairs.flatMap(([ring, ground]) => {
      const ratio = contrast(colorOf(theme, ring), colorOf(theme, ground));
      return ratio >= 3 ? [] : [`${theme}: ${ring} と ${ground} は ${ratio.toFixed(2)}`];
    }),
  );
  expect(low).toEqual([]);
  expect(themes).toEqual(expect.arrayContaining(["light", "dark"]));
});

test("会話の入力欄は静止時に枠が無く、AI アバターは地の色と違う線を内側に持つ", () => {
  const rule = (selector: string) => declarations(css).filter((entry) => entry.startsWith(`${selector} {`));
  expect(rule(".pw-composer-input")).toContain(".pw-composer-input { border: 0");
  expect(rule(".pw-avatar-ai").find((entry) => entry.includes("{ box-shadow"))).toMatch(
    /inset 0 0 0 var\(--pw-border-focus-m\) var\(--pw-avatar-ai-fg\)$/,
  );
});

test("画面の幅と高さの区切りは、トークンの breakpoint と窓の最小の高さと同じ", () => {
  const tokens = join(import.meta.dir, "../../../../docs/design-system/tokens/pelway.tokens.json");
  const themes = generateThemesCss(readFileSync(tokens, "utf8"));
  const breakpoint = (name: string) => new RegExp(`--pw-bp-${name}: (\\d+px);`).exec(themes)?.[1];
  const [sidebar, panel, narrow] = [breakpoint("sidebar-inline"), breakpoint("panel-inline"), breakpoint("rail")];
  expect(css.match(/@media [^{]*(?= \{)/g)).toEqual([
    `@media (width >= ${sidebar})`,
    `@media (width >= ${panel})`,
    `@media (width < ${sidebar})`,
    `@media (width < ${panel})`,
    `@media (width < ${narrow})`,
    `@media (height < ${/--pw-size-window-min-h: (\d+px);/.exec(themes)?.[1]})`,
  ]);
});

test("危険の形は八角形、注意の形は三角形に切り抜く", () => {
  const corners = (shape: string) => {
    const polygon = new RegExp(`\\.${shape} \\{[^}]*clip-path: polygon\\(([^)]*)\\)`).exec(css)?.[1] ?? "";
    return new Set(polygon.split(/,\s*/)).size;
  };
  expect([corners("pw-shape-octagon"), corners("pw-shape-triangle")]).toEqual([8, 3]);
});
