import { expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { generateThemesCss, generateThemeVariables } from "./generate";
import { writeThemesCss } from "./write-themes-css";

type JsonObject = Record<string, unknown>;

interface ExpectedToken {
  path: string[];
  value: unknown;
  pelway: JsonObject;
  name: string;
}

const GENERIC_FONT_FAMILIES = new Set(
  "serif sans-serif monospace cursive fantasy system-ui ui-serif ui-sans-serif ui-monospace ui-rounded emoji math fangsong".split(
    " ",
  ),
);

function isObject(value: unknown): value is JsonObject {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function requireObject(value: unknown, label: string): JsonObject {
  if (!isObject(value)) throw new Error(`${label} がオブジェクトではありません`);
  return value;
}

function childObject(parent: JsonObject, key: string): JsonObject | undefined {
  const value = parent[key];
  return isObject(value) ? value : undefined;
}

function tokenLeaves(node: JsonObject, path: string[] = []): Array<Omit<ExpectedToken, "name">> {
  const out: Array<Omit<ExpectedToken, "name">> = [];
  for (const [key, child] of Object.entries(node)) {
    if (key.startsWith("$") || !isObject(child)) continue;
    const nextPath = [...path, key];
    if ("$value" in child) {
      const extensions = childObject(child, "$extensions");
      const pelway = extensions === undefined ? {} : (childObject(extensions, "pelway") ?? {});
      out.push({ path: nextPath, value: child["$value"], pelway });
    } else {
      out.push(...tokenLeaves(child, nextPath));
    }
  }
  return out;
}

function scopedRest(path: string[], themes: readonly string[]): { scope: string; rest: string[] } {
  const [group, theme, maybeMobile, ...rest] = path;
  if ((group === "color" || group === "themed") && theme !== undefined && themes.includes(theme)) {
    if (maybeMobile === "mobile") return { scope: `${theme}:mobile`, rest };
    return {
      scope: `${theme}:base`,
      rest: [maybeMobile, ...rest].filter((part): part is string => part !== undefined),
    };
  }
  return { scope: "global", rest: path };
}

function numberText(value: unknown): string {
  if (typeof value !== "number" || !Number.isFinite(value)) throw new Error("数値でないトークン値があります");
  return String(value);
}

function dimensionText(value: unknown): string {
  const object = requireObject(value, "dimension");
  return `${numberText(object["value"])}${typeof object["unit"] === "string" ? object["unit"] : ""}`;
}

function fontFamilyText(value: unknown): string {
  if (typeof value !== "string") throw new Error("font family が文字列ではありません");
  return GENERIC_FONT_FAMILIES.has(value) || /^[a-zA-Z-]+$/.test(value) ? value : JSON.stringify(value);
}

function colorText(value: unknown): string {
  const object = requireObject(value, "color");
  const alpha = object["alpha"];
  if (alpha === 1 && typeof object["hex"] === "string") return object["hex"];
  if (!Array.isArray(object["components"]) || object["components"].length !== 3 || typeof alpha !== "number") {
    throw new Error("color の形が想定と違います");
  }
  const components = object["components"].map(numberText).join(" ");
  return `color(${typeof object["colorSpace"] === "string" ? object["colorSpace"] : "srgb"} ${components} / ${alpha})`;
}

function hasKeys(value: unknown, keys: readonly string[]): boolean {
  return isObject(value) && keys.every((key) => key in value);
}

function isColor(value: unknown): boolean {
  return hasKeys(value, ["colorSpace", "components", "alpha"]);
}

function isDimension(value: unknown): boolean {
  return isObject(value) && typeof value["value"] === "number" && typeof value["unit"] === "string";
}

function isTypography(value: unknown): boolean {
  return hasKeys(value, ["fontFamily", "fontSize", "fontWeight", "lineHeight"]);
}

function isBorder(value: unknown): boolean {
  return hasKeys(value, ["color", "style", "width"]);
}

function isShadow(value: unknown): boolean {
  return hasKeys(value, ["color", "offsetX", "offsetY", "blur", "spread"]);
}

function isTransition(value: unknown): boolean {
  return hasKeys(value, ["duration", "delay", "timingFunction"]);
}

function pathKey(path: readonly string[]): string {
  return path.join(".");
}

function expectedValue(token: ExpectedToken, tokens: Map<string, ExpectedToken>, stack: string[] = []): string {
  const key = pathKey(token.path);
  if (stack.includes(key)) throw new Error(`参照が循環しています: ${key}`);
  const cssValue = token.pelway["cssValue"];
  if (typeof cssValue === "string") return cssValue;
  return expectedRawValue(token["value"], token, tokens, [...stack, key]);
}

function expectedRawValue(
  value: unknown,
  current: ExpectedToken,
  tokens: Map<string, ExpectedToken>,
  stack: string[],
): string {
  if (typeof value === "string") {
    const reference = /^\{([^{}]+)\}$/.exec(value)?.[1];
    if (reference === undefined) return JSON.stringify(value);
    const target = tokens.get(reference);
    if (target === undefined) throw new Error(`参照先がありません: ${reference}`);
    if (target.name === current.name) return expectedValue(target, tokens, stack);
    return `var(${target.name})`;
  }
  if (typeof value === "number") return numberText(value);
  if (Array.isArray(value)) {
    if (value.length === 4 && value.every((part) => typeof part === "number")) {
      return `cubic-bezier(${value.map(numberText).join(", ")})`;
    }
    if (value.every((part) => typeof part === "string")) return value.map(fontFamilyText).join(", ");
    return value.map((part) => expectedRawValue(part, current, tokens, stack)).join(", ");
  }
  if (isColor(value)) return colorText(value);
  if (isDimension(value)) return dimensionText(value);
  if (isTypography(value)) {
    const object = requireObject(value, "typography");
    const fontFamily = expectedRawValue(object["fontFamily"], current, tokens, stack);
    return `${numberText(object["fontWeight"])} ${dimensionText(object["fontSize"])}/${numberText(object["lineHeight"])} ${fontFamily}`;
  }
  if (isShadow(value)) {
    const object = requireObject(value, "shadow");
    const inset = object["inset"] === true ? "inset " : "";
    return `${inset}${dimensionText(object["offsetX"])} ${dimensionText(object["offsetY"])} ${dimensionText(object["blur"])} ${dimensionText(object["spread"])} ${expectedRawValue(object["color"], current, tokens, stack)}`;
  }
  if (isBorder(value)) {
    const object = requireObject(value, "border");
    if (typeof object["style"] !== "string") throw new Error("border style が文字列ではありません");
    return `${dimensionText(object["width"])} ${object["style"]} ${expectedRawValue(object["color"], current, tokens, stack)}`;
  }
  if (isTransition(value)) {
    const object = requireObject(value, "transition");
    const property = current.pelway["property"];
    if (typeof property !== "string") throw new Error("transition に property 指定がありません");
    return `${property} ${dimensionText(object["duration"])} ${expectedRawValue(object["timingFunction"], current, tokens, stack)} ${dimensionText(object["delay"])}`;
  }
  throw new Error(`未対応のトークン値です: ${JSON.stringify(value)}`);
}

function expectedTokens(root: JsonObject): {
  themes: string[];
  tokens: ExpectedToken[];
  byPath: Map<string, ExpectedToken>;
} {
  const extensions = requireObject(root["$extensions"], "$extensions");
  const pelway = requireObject(extensions["pelway"], "$extensions.pelway");
  if (!Array.isArray(pelway["themes"]) || !pelway["themes"].every((theme) => typeof theme === "string")) {
    throw new Error("themes が文字列の配列ではありません");
  }
  const themes = pelway["themes"];
  const prefix = typeof pelway["cssPrefix"] === "string" ? pelway["cssPrefix"] : "--pw-";
  const tokens = tokenLeaves(root).map((leaf) => {
    const css = leaf.pelway["css"];
    const { rest } = scopedRest(leaf.path, themes);
    const name = typeof css === "string" && css.startsWith("--") ? css : `${prefix}${rest.join("-")}`;
    return { ...leaf, name };
  });
  return { themes, tokens, byPath: new Map(tokens.map((token) => [pathKey(token.path), token])) };
}

function color(hex: string, alpha = 1): JsonObject {
  return { colorSpace: "srgb", components: [0, 0, 0], alpha, hex };
}

function token(value: unknown, css: string, pelway: JsonObject = {}): JsonObject {
  return { $value: value, $extensions: { pelway: { css, ...pelway } } };
}

function dim(value: number, unit = "px"): JsonObject {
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
    radius: { round: token(dim(9999), "--pw-radius-round", { cssValue: "50%" }) },
    typography: {
      heading: token(
        {
          fontFamily: "{font.family.sans}",
          fontSize: dim(16),
          fontWeight: 600,
          letterSpacing: dim(-0.2),
          lineHeight: 1.5,
        },
        "--pw-type-heading",
      ),
    },
    themed: {
      light: {
        border: {
          tile: token({ color: "{color.light.line}", style: "dashed", width: dim(2) }, "--pw-border-tile"),
        },
        shadow: {
          tile: token(
            {
              color: color("#112233", 0.5),
              offsetX: dim(1),
              offsetY: dim(2),
              blur: dim(3),
              spread: dim(4),
              inset: true,
            },
            "--pw-shadow-tile",
          ),
        },
      },
    },
    motion: {
      highlight: token(
        { duration: dim(300, "ms"), delay: dim(0, "ms"), timingFunction: [0.25, 0.1, 0.25, 1] },
        "--pw-motion-highlight",
        { property: "background" },
      ),
    },
  };

  const variables = generateThemeVariables(JSON.stringify(fixture));

  expect(variables.global["--pw-font-sans"]).toBe('Geist, "Noto Sans JP", sans-serif');
  expect(variables.global["--pw-radius-round"]).toBe("50%");
  expect(variables.global["--pw-type-heading"]).toBe("600 16px/1.5 var(--pw-font-sans)");
  expect(variables.global["--pw-type-heading-letter-spacing"]).toBe("-0.2px");
  expect(variables.global["--pw-motion-highlight"]).toBe("background 300ms cubic-bezier(0.25, 0.1, 0.25, 1) 0ms");
  expect(variables.themes["light"]?.base["--pw-border-tile"]).toBe("2px dashed var(--pw-line)");
  expect(variables.themes["light"]?.base["--pw-shadow-tile"]).toBe("inset 1px 2px 3px 4px color(srgb 0 0 0 / 0.5)");
});

test("正本 JSON の全トークンを 4 テーマの変数と値に写す", () => {
  const tokensPath = join(import.meta.dir, "../../../../docs/design-system/tokens/pelway.tokens.json");
  const tokensText = readFileSync(tokensPath, "utf8");
  const root = requireObject(JSON.parse(tokensText), "tokens json");
  const expected = expectedTokens(root);
  const variables = generateThemeVariables(tokensText);

  expect(expected.themes).toEqual(["light", "dark", "light-high-contrast", "dark-high-contrast"]);
  expect(Object.keys(variables.themes).sort()).toEqual([...expected.themes].sort());

  let checked = 0;
  for (const token of expected.tokens) {
    const { scope } = scopedRest(token.path, expected.themes);
    const target =
      scope === "global"
        ? variables.global
        : variables.themes[scope.split(":")[0] ?? ""]?.[scope.endsWith(":mobile") ? "mobile" : "base"];
    expect(target?.[token.name]).toBe(expectedValue(token, expected.byPath));
    if (isTypography(token["value"])) {
      const typography = requireObject(token["value"], "typography");
      expect(target?.[`${token.name}-letter-spacing`]).toBe(dimensionText(typography["letterSpacing"]));
    }
    checked += 1;
  }
  expect(checked).toBeGreaterThan(500);

  const css = generateThemesCss(tokensText);
  for (const theme of expected.themes) {
    expect(css).toContain(`[data-pw-theme="${theme}"] {`);
    expect(css).toContain(`[data-pw-theme="${theme}"][data-pw-platform="mobile"] {`);
  }
});

test("base から mobile だけの変数への参照はエラーにする", () => {
  const fixture = {
    $extensions: { pelway: { themes: ["light"], cssPrefix: "--pw-" } },
    color: {
      light: {
        use: token("{color.light.mobile.only}", "--pw-use"),
        mobile: { only: token(color("#010101"), "--pw-mobile-only") },
      },
    },
  };

  expect(() => generateThemeVariables(JSON.stringify(fixture))).toThrow("参照できない変数");
});

test("正本 JSON から出力先へ CSS を書く", () => {
  const directory = mkdtempSync(join(tmpdir(), "pelway-tokens-"));
  try {
    const outputPath = join(directory, "tokens.css");
    writeThemesCss(outputPath);
    const css = readFileSync(outputPath, "utf8");
    expect(css).toContain(":root {");
    expect(css).toContain('[data-pw-theme="dark-high-contrast"][data-pw-platform="mobile"] {');
    expect(css).toContain("--pw-type-body-letter-spacing:");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});
