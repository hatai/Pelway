import { expect, test } from "bun:test";
import {
  copyFileSync,
  linkSync,
  mkdtempSync,
  readFileSync,
  renameSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { generateThemesCss, generateThemeVariables } from "./generate";
import { writeThemesCssFrom } from "./write-css-from";
import { writeThemesCss } from "./write-themes-css";
import { symlinkTest } from "../../../test/platform";

type Obj = Record<string, unknown>;
type VariableMap = Record<string, string>;

interface CanonToken {
  path: string[];
  value: unknown;
  pelway: Obj;
  name: string;
  selector: string;
  theme: string | undefined;
  mobile: boolean;
}

function isObj(value: unknown): value is Obj {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function obj(value: unknown, label: string): Obj {
  if (!isObj(value)) throw new Error(`${label} がオブジェクトではありません`);
  return value;
}

function scopeOf(path: readonly string[], themes: readonly string[]) {
  const [group, theme, mobile, ...rest] = path;
  if ((group === "color" || group === "themed") && theme !== undefined && themes.includes(theme)) {
    if (mobile === "mobile") {
      return { selector: `[data-pw-theme="${theme}"][data-pw-platform="mobile"]`, rest, theme, mobile: true };
    }
    return {
      selector: `[data-pw-theme="${theme}"]`,
      rest: [mobile, ...rest].filter((part): part is string => part !== undefined),
      theme,
      mobile: false,
    };
  }
  return { selector: ":root", rest: [...path], theme: undefined, mobile: false };
}

function canonicalTokens(root: Obj): { themes: string[]; tokens: CanonToken[]; byPath: Map<string, CanonToken> } {
  const pelway = obj(obj(root["$extensions"], "$extensions")["pelway"], "$extensions.pelway");
  if (!Array.isArray(pelway["themes"]) || !pelway["themes"].every((theme) => typeof theme === "string")) {
    throw new Error("themes が文字列の配列ではありません");
  }
  const themes = pelway["themes"] as string[];
  const prefix = typeof pelway["cssPrefix"] === "string" ? pelway["cssPrefix"] : "--pw-";
  const tokens: CanonToken[] = [];
  const walk = (node: Obj, path: string[] = []) => {
    for (const [key, value] of Object.entries(node)) {
      if (key.startsWith("$") || !isObj(value)) continue;
      const next = [...path, key];
      if (!("$value" in value)) {
        walk(value, next);
        continue;
      }
      const extensions = isObj(value["$extensions"]) ? value["$extensions"] : {};
      const leafPelway = isObj(extensions["pelway"]) ? extensions["pelway"] : {};
      const scope = scopeOf(next, themes);
      const css = leafPelway["css"];
      const name = typeof css === "string" && css.startsWith("--") ? css : `${prefix}${scope.rest.join("-")}`;
      tokens.push({ path: next, value: value["$value"], pelway: leafPelway, name, ...scope });
    }
  };
  walk(root);
  return { themes, tokens, byPath: new Map(tokens.map((token) => [token.path.join("."), token])) };
}

function parseCssBlocks(css: string): Map<string, VariableMap> {
  const blocks = new Map<string, VariableMap>();
  for (const chunk of css
    .trim()
    .replace(/^\/\*[\s\S]*?\*\/\n/, "")
    .split("\n\n")) {
    const match = /^([^\n]+) \{\n([\s\S]*?)\n\}$/.exec(chunk);
    if (match === null) throw new Error(`CSS block を読めません: ${chunk.slice(0, 80)}`);
    const selector = match[1];
    const body = match[2];
    if (selector === undefined || body === undefined) throw new Error("CSS block の読み取りが欠けています");
    const variables: VariableMap = {};
    for (const line of body.split("\n")) {
      const declaration = /^ {2}(--[\w-]+): (.+);$/.exec(line);
      if (declaration === null) throw new Error(`CSS declaration を読めません: ${line}`);
      const name = declaration[1];
      const value = declaration[2];
      if (name === undefined || value === undefined) throw new Error("CSS declaration の読み取りが欠けています");
      if (name in variables) throw new Error(`CSS 変数が重なっています: ${name}`);
      variables[name] = value;
    }
    if (blocks.has(selector)) throw new Error(`CSS セレクターが重なっています: ${selector}`);
    blocks.set(selector, variables);
  }
  return blocks;
}

function dimText(value: unknown): string {
  const object = obj(value, "dimension");
  return `${String(object["value"])}${String(object["unit"])}`;
}

function fontPartText(value: unknown): string {
  return typeof value === "string" && /^[a-zA-Z-]+$/.test(value) ? value : JSON.stringify(value);
}

function colorText(value: unknown): string {
  const object = obj(value, "color");
  if (object["alpha"] === 1 && typeof object["hex"] === "string") return object["hex"];
  const components = Array.isArray(object["components"]) ? object["components"].map(String).join(" ") : "";
  return `color(${String(object["colorSpace"])} ${components} / ${String(object["alpha"])})`;
}

function hasKeys(value: unknown, keys: readonly string[]): value is Obj {
  return isObj(value) && keys.every((key) => key in value);
}

function referencePath(value: string): string | undefined {
  return /^\{([^{}]+)\}$/.exec(value)?.[1];
}

function canonicalTokenValue(token: CanonToken, byPath: Map<string, CanonToken>, stack: string[] = []): string {
  const key = token.path.join(".");
  if (stack.includes(key)) throw new Error(`参照が循環しています: ${key}`);
  const cssValue = token.pelway["cssValue"];
  if (typeof cssValue === "string") return cssValue;
  return canonicalValue(token.value, token, byPath, [...stack, key]);
}

function canonicalWidth(value: unknown, byPath: Map<string, CanonToken>): string {
  let width = value;
  for (let depth = 0; typeof width === "string" && depth < 10; depth += 1) {
    const reference = referencePath(width);
    width = reference === undefined ? undefined : byPath.get(reference)?.value;
  }
  if (!hasKeys(width, ["value", "unit"]))
    throw new Error(`border の width が寸法ではありません: ${JSON.stringify(value)}`);
  return dimText(width);
}

function canonicalValue(value: unknown, current: CanonToken, byPath: Map<string, CanonToken>, stack: string[]): string {
  if (typeof value === "string") {
    const reference = referencePath(value);
    if (reference === undefined) return JSON.stringify(value);
    const target = byPath.get(reference);
    if (target === undefined) throw new Error(`参照先がありません: ${reference}`);
    return canonicalTokenValue(target, byPath, stack);
  }
  if (typeof value === "number") return String(value);
  if (Array.isArray(value)) {
    if (value.length === 4 && value.every((part) => typeof part === "number")) {
      return `cubic-bezier(${value.map(String).join(", ")})`;
    }
    if (value.every((part) => typeof part === "string")) return value.map(fontPartText).join(", ");
    return value.map((part) => canonicalValue(part, current, byPath, stack)).join(", ");
  }
  if (hasKeys(value, ["colorSpace", "components", "alpha"])) return colorText(value);
  if (hasKeys(value, ["value", "unit"])) return dimText(value);
  if (hasKeys(value, ["fontFamily", "fontSize", "fontWeight", "lineHeight"])) {
    return `${String(value["fontWeight"])} ${dimText(value["fontSize"])}/${String(value["lineHeight"])} ${canonicalValue(value["fontFamily"], current, byPath, stack)}`;
  }
  if (hasKeys(value, ["color", "offsetX", "offsetY", "blur", "spread"])) {
    return `${value["inset"] === true ? "inset " : ""}${dimText(value["offsetX"])} ${dimText(value["offsetY"])} ${dimText(value["blur"])} ${dimText(value["spread"])} ${canonicalValue(value["color"], current, byPath, stack)}`;
  }
  if (hasKeys(value, ["color", "style", "width"])) {
    return `${canonicalWidth(value["width"], byPath)} ${String(value["style"])} ${canonicalValue(value["color"], current, byPath, stack)}`;
  }
  if (hasKeys(value, ["duration", "delay", "timingFunction"])) {
    const timing = `${dimText(value["duration"])} ${canonicalValue(value["timingFunction"], current, byPath, stack)} ${dimText(value["delay"])}`;
    return String(current.pelway["property"])
      .split(", ")
      .map((property) => `${property} ${timing}`)
      .join(", ");
  }
  throw new Error(`未対応のトークン値です: ${current.path.join(".")}`);
}

function lookupCssVariable(
  blocks: Map<string, VariableMap>,
  name: string,
  theme: string,
  mobile: boolean,
): string | undefined {
  const base = blocks.get(`[data-pw-theme="${theme}"]`);
  const override = blocks.get(`[data-pw-theme="${theme}"][data-pw-platform="mobile"]`);
  return (mobile ? override?.[name] : undefined) ?? base?.[name] ?? blocks.get(":root")?.[name];
}

function cssSemanticValue(
  value: string,
  blocks: Map<string, VariableMap>,
  theme: string,
  mobile: boolean,
  stack: string[] = [],
): string {
  return value.replace(/var\((--[\w-]+)\)/g, (_match, name: string) => {
    if (stack.includes(name)) throw new Error(`CSS 変数が循環しています: ${name}`);
    const target = lookupCssVariable(blocks, name, theme, mobile);
    if (target === undefined) throw new Error(`CSS 変数がありません: ${name}`);
    return cssSemanticValue(target, blocks, theme, mobile, [...stack, name]);
  });
}

function visibleContexts(token: CanonToken, themes: readonly string[]): Array<[string, boolean]> {
  if (token.theme === undefined) {
    return themes.flatMap((theme): Array<[string, boolean]> => [
      [theme, false],
      [theme, true],
    ]);
  }
  return token.mobile
    ? [[token.theme, true]]
    : [
        [token.theme, false],
        [token.theme, true],
      ];
}

function color(hex: string, alpha = 1): Obj {
  return { colorSpace: "srgb", components: [0, 0, 0], alpha, hex };
}

function token(value: unknown, css: string, pelway: Obj = {}): Obj {
  return { $value: value, $extensions: { pelway: { css, ...pelway } } };
}

function dimension(value: number, unit = "px"): Obj {
  return { value, unit };
}

test("テーマごとの base と mobile override を CSS ブロックに出す", () => {
  const fixture = {
    $extensions: { pelway: { themes: ["light", "dark"], cssPrefix: "--pw-" } },
    color: {
      light: { bg: token(color("#111111"), "--pw-bg"), mobile: { bg: token(color("#222222"), "--pw-bg") } },
      dark: { bg: token(color("#333333"), "--pw-bg") },
    },
    space: { "4": token({ value: 4, unit: "px" }, "--pw-space-4") },
  };

  const css = generateThemesCss(JSON.stringify(fixture));

  expect(css).toContain(":root {\n  --pw-space-4: 4px;\n}");
  expect(css).toContain('[data-pw-theme="light"] {\n  --pw-bg: #111111;\n}');
  expect(css).toContain('[data-pw-theme="light"][data-pw-platform="mobile"] {\n  --pw-bg: #222222;\n}');
  expect(css).toContain('[data-pw-theme="dark"] {\n  --pw-bg: #333333;\n}');
});

test("通常の参照は var にし、mobile で自分に戻る参照は実値に解決する", () => {
  const fixture = {
    $extensions: { pelway: { themes: ["dark"], cssPrefix: "--pw-" } },
    color: {
      dark: { bg: token(color("#010101"), "--pw-bg"), mobile: { bg: token("{color.dark.bg}", "--pw-bg") } },
    },
    space: {
      "4": token({ value: 4, unit: "px" }, "--pw-space-4"),
      semantic: { gap: token("{space.4}", "--pw-space-gap") },
    },
  };

  const variables = generateThemeVariables(JSON.stringify(fixture));

  expect(variables.global["--pw-space-gap"]).toBe("var(--pw-space-4)");
  expect(variables.themes["dark"]?.mobile["--pw-bg"]).toBe("#010101");
});

test("複合値・cssValue・typography の letter-spacing を CSS 値にする", () => {
  const fixture = {
    $extensions: { pelway: { themes: ["light"], cssPrefix: "--pw-" } },
    font: { family: { sans: token(["Geist", "Noto Sans JP", "sans-serif"], "--pw-font-sans") } },
    color: { light: { line: token(color("#010203"), "--pw-line") } },
    radius: { round: token(dimension(9999), "--pw-radius-round", { cssValue: "50%" }) },
    typography: {
      display: token(
        {
          fontFamily: "{font.family.sans}",
          fontSize: dimension(16),
          fontWeight: 600,
          letterSpacing: dimension(-0.2),
          lineHeight: 1.5,
        },
        "--pw-type-display",
        { letterSpacingCss: "-0.01em" },
      ),
      body: token(
        {
          fontFamily: "{font.family.sans}",
          fontSize: dimension(14),
          fontWeight: 400,
          letterSpacing: dimension(-0.2),
          lineHeight: 1.4,
        },
        "--pw-type-body",
      ),
    },
    themed: {
      light: {
        border: {
          tile: token({ color: "{color.light.line}", style: "dashed", width: dimension(2) }, "--pw-border-tile"),
        },
        shadow: {
          tile: token(
            {
              color: color("#112233", 0.5),
              offsetX: dimension(1),
              offsetY: dimension(2),
              blur: dimension(3),
              spread: dimension(4),
              inset: true,
            },
            "--pw-shadow-tile",
          ),
        },
      },
    },
    motion: {
      highlight: token(
        { duration: dimension(300, "ms"), delay: dimension(0, "ms"), timingFunction: [0.25, 0.1, 0.25, 1] },
        "--pw-motion-highlight",
        { property: "background" },
      ),
    },
  };

  const source = JSON.stringify(fixture);
  const variables = generateThemeVariables(source);
  const root = parseCssBlocks(generateThemesCss(source)).get(":root");

  expect(variables.global["--pw-font-sans"]).toBe('Geist, "Noto Sans JP", sans-serif');
  expect(variables.global["--pw-radius-round"]).toBe("50%");
  expect(variables.global["--pw-type-display"]).toBe("600 16px/1.5 var(--pw-font-sans)");
  expect(root?.["--pw-type-display-letter-spacing"]).toBe("-0.01em");
  expect(root?.["--pw-type-body-letter-spacing"]).toBe("-0.2px");
  expect(variables.global["--pw-motion-highlight"]).toBe("background 300ms cubic-bezier(0.25, 0.1, 0.25, 1) 0ms");
  expect(variables.themes["light"]?.base["--pw-border-tile"]).toBe("2px dashed var(--pw-line)");
  expect(variables.themes["light"]?.base["--pw-shadow-tile"]).toBe("inset 1px 2px 3px 4px color(srgb 0 0 0 / 0.5)");
});

function borderWidthFixture(width: unknown): string {
  return JSON.stringify({
    $extensions: { pelway: { themes: ["light"], cssPrefix: "--pw-" } },
    border: {
      hairline: token(dimension(1), "--pw-border-hairline"),
      alias: token("{border.hairline}", "--pw-border-alias"),
      percent: token(dimension(50), "--pw-border-percent", { cssValue: "50%" }),
      negative: token(dimension(-1), "--pw-border-negative"),
      broken: token("(border.hairline)", "--pw-border-broken"),
    },
    motion: { delay: token(dimension(300, "ms"), "--pw-motion-delay") },
    color: {
      light: {
        line: token(color("#020202"), "--pw-line"),
        alias: token("{color.light.line}", "--pw-line-alias"),
      },
    },
    themed: {
      light: {
        border: { overlay: token({ color: color("#010101"), width, style: "solid" }, "--pw-border-overlay") },
      },
    },
  });
}

test("border の width が参照のときは var にする", () => {
  const variables = generateThemeVariables(borderWidthFixture("{border.hairline}"));

  expect(variables.themes["light"]?.base["--pw-border-overlay"]).toBe("var(--pw-border-hairline) solid #010101");
});

test("border の width が別名の別名でも、終点が寸法なら var にする", () => {
  const variables = generateThemeVariables(borderWidthFixture("{border.alias}"));

  expect(variables.themes["light"]?.base["--pw-border-overlay"]).toBe("var(--pw-border-alias) solid #010101");
});

test.each([
  ["色", "{color.light.line}"],
  ["色の別名", "{color.light.alias}"],
  ["時間", "{motion.delay}"],
  ["cssValue で置き換わる値", "{border.percent}"],
  ["負の寸法", "{border.negative}"],
  ["括弧を誤った参照", "{border.broken}"],
])("border の width の参照の終点が%sならエラーにする", (_label, width) => {
  expect(() => generateThemeVariables(borderWidthFixture(width))).toThrow("border の width が長さではありません");
});

test.each(["(border.hairline)", "{border.hairline)", "(border.hairline}", "[border.hairline]"])(
  "border の width の参照の括弧が誤っていればエラーにする: %s",
  (width) => {
    expect(() => generateThemeVariables(borderWidthFixture(width))).toThrow("border の width が長さではありません");
  },
);

test.each(["(border.hairline)", "{border.broken}"])("期待値の計算も括弧を誤った width を拒否する: %s", (width) => {
  const { byPath } = canonicalTokens(obj(JSON.parse(borderWidthFixture("{border.hairline}")), "fixture"));

  expect(canonicalWidth("{border.alias}", byPath)).toBe("1px");
  expect(() => canonicalWidth(width, byPath)).toThrow("border の width が寸法ではありません");
});

test("複数プロパティの transition はプロパティごとに時間・曲線・遅延を付ける", () => {
  const tokensPath = join(import.meta.dir, "../../../../docs/design-system/tokens/pelway.tokens.json");
  const variables = generateThemeVariables(readFileSync(tokensPath, "utf8"));

  expect(variables.global["--pw-motion-panel"]).toBe(
    "transform 0.2s cubic-bezier(0, 0, 0.58, 1) 0ms, opacity 0.2s cubic-bezier(0, 0, 0.58, 1) 0ms",
  );
});

test("transition の property に空の要素があればエラーにする", () => {
  const fixture = {
    $extensions: { pelway: { themes: ["light"], cssPrefix: "--pw-" } },
    motion: {
      panel: token(
        { duration: dimension(0.2, "s"), delay: dimension(0, "ms"), timingFunction: [0, 0, 0.58, 1] },
        "--pw-motion-panel",
        { property: "transform, " },
      ),
    },
  };

  expect(() => generateThemeVariables(JSON.stringify(fixture))).toThrow("CSS property 指定が空です");
});

test("border の width が参照でない文字列ならエラーにする", () => {
  expect(() => generateThemeVariables(borderWidthFixture("1px"))).toThrow("border の width が長さではありません");
});

test("同名の宣言で隠れる参照は指定先の実値に解決する", () => {
  const fixture = {
    $extensions: { pelway: { themes: ["light"], cssPrefix: "--pw-" } },
    shared: { global: token(color("#020202"), "--pw-shared") },
    dimension: {
      labelSpacing: token(dimension(1), "--pw-label-letter-spacing"),
    },
    color: {
      light: {
        shared: token(color("#010101"), "--pw-shared"),
        line: token("{shared.global}", "--pw-line"),
        alias: token("{color.light.line}", "--pw-base-alias"),
        captionSpacing: token(dimension(3), "--pw-caption-letter-spacing"),
        captionAlias: token("{color.light.captionSpacing}", "--pw-caption-alias"),
        labelAlias: token("{dimension.labelSpacing}", "--pw-label-alias"),
        mobile: {
          line: token(color("#030303"), "--pw-line"),
          alias: token("{color.light.line}", "--pw-mobile-alias"),
          caption: token(
            {
              fontFamily: ["Inter", "sans-serif"],
              fontSize: dimension(12),
              fontWeight: 400,
              letterSpacing: dimension(4),
              lineHeight: 1.2,
            },
            "--pw-caption",
          ),
        },
      },
    },
    themed: {
      light: {
        label: token(
          {
            fontFamily: ["Inter", "sans-serif"],
            fontSize: dimension(14),
            fontWeight: 500,
            letterSpacing: dimension(2),
            lineHeight: 1.4,
          },
          "--pw-label",
        ),
      },
    },
  };

  const blocks = parseCssBlocks(generateThemesCss(JSON.stringify(fixture)));
  const base = blocks.get('[data-pw-theme="light"]');
  const mobile = blocks.get('[data-pw-theme="light"][data-pw-platform="mobile"]');

  expect(base?.["--pw-line"]).toBe("#020202");
  expect(base?.["--pw-base-alias"]).toBe("#020202");
  expect(mobile?.["--pw-line"]).toBe("#030303");
  expect(mobile?.["--pw-mobile-alias"]).toBe("#020202");
  expect(base?.["--pw-label-alias"]).toBe("1px");
  expect(base?.["--pw-caption-alias"]).toBe("3px");
});

test("全トークン試験の CSS 解析は同じセレクターの重複を拒否する", () => {
  const css =
    '[data-pw-theme="light"] {\n  --pw-ink: #FFFFFF !important;\n}\n\n[data-pw-theme="light"] {\n  --pw-ink: #141416;\n}';

  expect(() => parseCssBlocks(css)).toThrow("CSS セレクターが重なっています");
});

test("正本 JSON の全トークンを出力 CSS の名前と値に写す", () => {
  const tokensPath = join(import.meta.dir, "../../../../docs/design-system/tokens/pelway.tokens.json");
  const tokensText = readFileSync(tokensPath, "utf8");
  const root = obj(JSON.parse(tokensText), "tokens json");
  const canonical = canonicalTokens(root);
  const blocks = parseCssBlocks(generateThemesCss(tokensText));

  expect(canonical.themes).toEqual(["light", "dark", "light-high-contrast", "dark-high-contrast"]);
  expect([...blocks.keys()]).toEqual([
    ":root",
    ...canonical.themes.flatMap((theme) => [
      `[data-pw-theme="${theme}"]`,
      `[data-pw-theme="${theme}"][data-pw-platform="mobile"]`,
    ]),
  ]);

  const expectedBlocks = new Map<string, VariableMap>();
  for (const token of canonical.tokens) {
    const declarations = expectedBlocks.get(token.selector) ?? {};
    declarations[token.name] = canonicalTokenValue(token, canonical.byPath);
    if (hasKeys(token.value, ["fontFamily", "fontSize", "fontWeight", "lineHeight"])) {
      const letterSpacingCss = token.pelway["letterSpacingCss"];
      declarations[`${token.name}-letter-spacing`] =
        typeof letterSpacingCss === "string" ? letterSpacingCss : dimText(token.value["letterSpacing"]);
    }
    expectedBlocks.set(token.selector, declarations);
  }
  for (const [selector, declarations] of expectedBlocks) {
    expect(Object.keys(blocks.get(selector) ?? {}).sort()).toEqual(Object.keys(declarations).sort());
  }

  let checked = 0;
  for (const token of canonical.tokens) {
    const expectedValue = canonicalTokenValue(token, canonical.byPath);
    for (const [theme, mobile] of visibleContexts(token, canonical.themes)) {
      const actualValue = blocks.get(token.selector)?.[token.name] ?? "";
      expect(cssSemanticValue(actualValue, blocks, theme, mobile)).toBe(expectedValue);
      if (hasKeys(token.value, ["fontFamily", "fontSize", "fontWeight", "lineHeight"])) {
        const letterSpacingCss = token.pelway["letterSpacingCss"];
        const expectedLetterSpacing =
          typeof letterSpacingCss === "string" ? letterSpacingCss : dimText(token.value["letterSpacing"]);
        const actualLetterSpacing = blocks.get(token.selector)?.[`${token.name}-letter-spacing`] ?? "";
        expect(cssSemanticValue(actualLetterSpacing, blocks, theme, mobile)).toBe(expectedLetterSpacing);
      }
      checked += 1;
    }
  }
  expect(checked).toBeGreaterThan(1500);
});

test("別名同士の循環参照は生成時にエラーにする", () => {
  const fixture = {
    $extensions: { pelway: { themes: ["light"], cssPrefix: "--pw-" } },
    space: {
      a: token("{space.b}", "--pw-space-a"),
      b: token("{space.a}", "--pw-space-b"),
    },
  };

  expect(() => generateThemeVariables(JSON.stringify(fixture))).toThrow("トークン参照が循環しています");
});

test("base から mobile 側の同名変数への参照はエラーにする", () => {
  const fixture = {
    $extensions: { pelway: { themes: ["light"], cssPrefix: "--pw-" } },
    color: {
      light: {
        only: token(color("#020202"), "--pw-only"),
        use: token("{color.light.mobile.only}", "--pw-use"),
        mobile: { only: token(color("#010101"), "--pw-only") },
      },
    },
  };

  expect(() => generateThemeVariables(JSON.stringify(fixture))).toThrow("参照できない変数");
});

test("別テーマの変数への参照はエラーにする", () => {
  const fixture = {
    $extensions: { pelway: { themes: ["light", "dark"], cssPrefix: "--pw-" } },
    color: {
      light: {
        ink: token(color("#141416"), "--pw-ink"),
        alias: token("{color.dark.ink}", "--pw-light-ink"),
      },
      dark: { ink: token(color("#EDEBE6"), "--pw-ink") },
    },
  };

  expect(() => generateThemeVariables(JSON.stringify(fixture))).toThrow("参照できない変数");
});

test("正本 JSON の 4 テーマの base ブロックに代表変数を出す", () => {
  const tokensPath = join(import.meta.dir, "../../../../docs/design-system/tokens/pelway.tokens.json");
  const blocks = parseCssBlocks(generateThemesCss(readFileSync(tokensPath, "utf8")));
  const expectedBackgrounds: VariableMap = {
    light: "#E6E5E0",
    dark: "#121214",
    "light-high-contrast": "#E6E5E0",
    "dark-high-contrast": "#121214",
  };

  for (const [theme, background] of Object.entries(expectedBackgrounds)) {
    expect(blocks.get(`[data-pw-theme="${theme}"]`)?.["--pw-bg"]).toBe(background);
  }
});

test("正本 JSON から出力先へ CSS を書く", () => {
  const directory = mkdtempSync(join(tmpdir(), "pelway-tokens-"));
  try {
    const outputPath = join(directory, "tokens.css");
    writeFileSync(outputPath, "\0".repeat(100_000));
    writeThemesCss(outputPath);
    const css = readFileSync(outputPath, "utf8");
    expect(css).toContain(":root {");
    expect(css).toContain('[data-pw-theme="dark-high-contrast"][data-pw-platform="mobile"] {');
    expect(css).toContain("--pw-type-body-letter-spacing:");
    expect(css).not.toContain("\0");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

symlinkTest("出力先が正本 JSON と同じ実ファイルなら書かずにエラーにする", () => {
  const directory = mkdtempSync(join(tmpdir(), "pelway-tokens-protect-"));
  try {
    const sourcePath = join(import.meta.dir, "../../../../docs/design-system/tokens/pelway.tokens.json");
    const tokensPath = join(directory, "pelway.tokens.json");
    copyFileSync(sourcePath, tokensPath);
    const before = readFileSync(tokensPath, "utf8");
    const symlinkPath = join(directory, "tokens-symlink.css");
    const hardLinkPath = join(directory, "tokens-hard-link.css");
    symlinkSync(tokensPath, symlinkPath, "file");
    linkSync(tokensPath, hardLinkPath);

    for (const outputPath of [tokensPath, symlinkPath, hardLinkPath]) {
      expect(() => writeThemesCssFrom(tokensPath, outputPath)).toThrow("正本 JSON");
      expect(readFileSync(tokensPath, "utf8")).toBe(before);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

symlinkTest("CSS を作る間に正本が別のファイルに置き換わっても、新しい正本に書かない", () => {
  const directory = mkdtempSync(join(tmpdir(), "pelway-tokens-replace-"));
  try {
    const sourcePath = join(import.meta.dir, "../../../../docs/design-system/tokens/pelway.tokens.json");
    const tokensPath = join(directory, "pelway.tokens.json");
    const savedPath = join(directory, "saved.json");
    const symlinkPath = join(directory, "tokens-symlink.css");
    copyFileSync(sourcePath, tokensPath);
    const saved = `${readFileSync(tokensPath, "utf8")}\n`;
    writeFileSync(savedPath, saved);
    symlinkSync(tokensPath, symlinkPath, "file");

    expect(() => writeThemesCssFrom(tokensPath, symlinkPath, () => renameSync(savedPath, tokensPath))).toThrow(
      "正本 JSON",
    );
    expect(readFileSync(tokensPath, "utf8")).toBe(saved);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("入力を選べる書き出しは、パッケージの外から呼べない", async () => {
  expect(Object.keys(await import("@pelway/tokens/write-themes-css"))).toEqual(["writeThemesCss"]);
  expect(() => import.meta.resolve("@pelway/tokens/write-css-from")).toThrow();
});
