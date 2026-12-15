import { expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { generateThemesCss, generateThemeVariables } from "./generate";
import { writeThemesCss } from "./write-themes-css";

type Obj = Record<string, unknown>;
type VariableMap = Record<string, string>;

interface CanonToken {
  path: string[];
  value: unknown;
  pelway: Obj;
  name: string;
  selector: string;
}

const GENERIC_FONT_FAMILIES = new Set(
  "serif sans-serif monospace cursive fantasy system-ui ui-serif ui-sans-serif ui-monospace ui-rounded emoji math fangsong".split(
    " ",
  ),
);

function isObj(value: unknown): value is Obj {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function obj(value: unknown, label: string): Obj {
  if (!isObj(value)) throw new Error(`${label} がオブジェクトではありません`);
  return value;
}

function child(parent: Obj, key: string): Obj | undefined {
  const value = parent[key];
  return isObj(value) ? value : undefined;
}

function pathKey(path: readonly string[]): string {
  return path.join(".");
}

function scopeOf(path: readonly string[], themes: readonly string[]): { selector: string; rest: string[] } {
  const [group, theme, mobile, ...rest] = path;
  if ((group === "color" || group === "themed") && theme !== undefined && themes.includes(theme)) {
    if (mobile === "mobile") {
      return { selector: `[data-pw-theme="${theme}"][data-pw-platform="mobile"]`, rest };
    }
    return {
      selector: `[data-pw-theme="${theme}"]`,
      rest: [mobile, ...rest].filter((part): part is string => part !== undefined),
    };
  }
  return { selector: ":root", rest: [...path] };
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
      if ("$value" in value) {
        const extensions = child(value, "$extensions");
        const leafPelway = extensions === undefined ? {} : (child(extensions, "pelway") ?? {});
        const { selector, rest } = scopeOf(next, themes);
        const css = leafPelway["css"];
        const name = typeof css === "string" && css.startsWith("--") ? css : `${prefix}${rest.join("-")}`;
        tokens.push({ path: next, value: value["$value"], pelway: leafPelway, name, selector });
      } else {
        walk(value, next);
      }
    }
  };
  walk(root);
  return { themes, tokens, byPath: new Map(tokens.map((token) => [pathKey(token.path), token])) };
}

function num(value: unknown): string {
  if (typeof value !== "number" || !Number.isFinite(value)) throw new Error("数値でないトークン値があります");
  return String(value);
}

function dim(value: unknown): string {
  const object = obj(value, "dimension");
  return `${num(object["value"])}${typeof object["unit"] === "string" ? object["unit"] : ""}`;
}

function font(value: unknown): string {
  if (typeof value !== "string") throw new Error("font family が文字列ではありません");
  return GENERIC_FONT_FAMILIES.has(value) || /^[a-zA-Z-]+$/.test(value) ? value : JSON.stringify(value);
}

function col(value: unknown): string {
  const object = obj(value, "color");
  if (object["alpha"] === 1 && typeof object["hex"] === "string") return object["hex"];
  if (!Array.isArray(object["components"]) || typeof object["alpha"] !== "number") {
    throw new Error("color の形が想定と違います");
  }
  const components = object["components"].map(num).join(" ");
  return `color(${typeof object["colorSpace"] === "string" ? object["colorSpace"] : "srgb"} ${components} / ${object["alpha"]})`;
}

function expected(token: CanonToken, tokens: Map<string, CanonToken>, stack: string[] = []): string {
  const key = pathKey(token.path);
  if (stack.includes(key)) throw new Error(`参照が循環しています: ${key}`);
  const cssValue = token.pelway["cssValue"];
  if (typeof cssValue === "string") return cssValue;
  return raw(token.value, token, tokens, [...stack, key]);
}

function raw(value: unknown, current: CanonToken, tokens: Map<string, CanonToken>, stack: string[]): string {
  if (typeof value === "string") {
    const reference = /^\{([^{}]+)\}$/.exec(value)?.[1];
    if (reference === undefined) return JSON.stringify(value);
    const target = tokens.get(reference);
    if (target === undefined) throw new Error(`参照先がありません: ${reference}`);
    return target.name === current.name ? expected(target, tokens, stack) : `var(${target.name})`;
  }
  if (typeof value === "number") return num(value);
  if (Array.isArray(value)) {
    if (value.length === 4 && value.every((part) => typeof part === "number")) {
      return `cubic-bezier(${value.map(num).join(", ")})`;
    }
    if (value.every((part) => typeof part === "string")) return value.map(font).join(", ");
    return value.map((part) => raw(part, current, tokens, stack)).join(", ");
  }
  if (!isObj(value)) throw new Error(`未対応のトークン値です: ${JSON.stringify(value)}`);
  if ("colorSpace" in value) return col(value);
  if (typeof value["value"] === "number" && typeof value["unit"] === "string") return dim(value);
  if ("fontFamily" in value) {
    return `${num(value["fontWeight"])} ${dim(value["fontSize"])}/${num(value["lineHeight"])} ${raw(value["fontFamily"], current, tokens, stack)}`;
  }
  if ("offsetX" in value) {
    return `${value["inset"] === true ? "inset " : ""}${dim(value["offsetX"])} ${dim(value["offsetY"])} ${dim(value["blur"])} ${dim(value["spread"])} ${raw(value["color"], current, tokens, stack)}`;
  }
  if ("style" in value && "width" in value) {
    if (typeof value["style"] !== "string") throw new Error("border style が文字列ではありません");
    return `${dim(value["width"])} ${value["style"]} ${raw(value["color"], current, tokens, stack)}`;
  }
  if ("duration" in value) {
    const property = current.pelway["property"];
    if (typeof property !== "string") throw new Error("transition に property 指定がありません");
    return `${property} ${dim(value["duration"])} ${raw(value["timingFunction"], current, tokens, stack)} ${dim(value["delay"])}`;
  }
  throw new Error(`未対応のトークン値です: ${JSON.stringify(value)}`);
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
    blocks.set(selector, variables);
  }
  return blocks;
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

test("正本 JSON の全トークンを出力 CSS の名前と値に写す", () => {
  const tokensPath = join(import.meta.dir, "../../../../docs/design-system/tokens/pelway.tokens.json");
  const tokensText = readFileSync(tokensPath, "utf8");
  const root = obj(JSON.parse(tokensText), "tokens json");
  const canonical = canonicalTokens(root);
  const css = generateThemesCss(tokensText);
  const blocks = parseCssBlocks(css);

  expect(canonical.themes).toEqual(["light", "dark", "light-high-contrast", "dark-high-contrast"]);
  expect([...blocks.keys()]).toEqual([
    ":root",
    ...canonical.themes.flatMap((theme) => [
      `[data-pw-theme="${theme}"]`,
      `[data-pw-theme="${theme}"][data-pw-platform="mobile"]`,
    ]),
  ]);

  let checked = 0;
  for (const token of canonical.tokens) {
    const declarations = blocks.get(token.selector);
    expect(declarations?.[token.name]).toBe(expected(token, canonical.byPath));
    if (isObj(token.value) && "fontFamily" in token.value) {
      const letterSpacingCss = token.pelway["letterSpacingCss"];
      expect(declarations?.[`${token.name}-letter-spacing`]).toBe(
        typeof letterSpacingCss === "string" ? letterSpacingCss : dim(token.value["letterSpacing"]),
      );
    }
    checked += 1;
  }
  expect(checked).toBeGreaterThan(500);

  expect(blocks.get('[data-pw-theme="dark"]')?.["--pw-acc"]).toBe("#8F96FF");
  expect(blocks.get('[data-pw-theme="light"][data-pw-platform="mobile"]')?.["--pw-ext-bg"]).toBe("#141416");
  expect(blocks.get('[data-pw-theme="light"]')?.["--pw-radius-avatar-human"]).toBe("50%");
  expect(blocks.get(":root")?.["--pw-type-display"]).toBe("500 22px/1.2727 var(--pw-font-sans)");
  expect(blocks.get(":root")?.["--pw-type-display-letter-spacing"]).toBe("-0.01em");
  expect(blocks.get(":root")?.["--pw-font-sans"]).toBe('Geist, "Noto Sans JP", sans-serif');
  expect(blocks.get(":root")?.["--pw-shadow-float"]).toBe("0px 20px 40px 0px color(srgb 0.0667 0.0706 0.0784 / 0.25)");
  expect(blocks.get(":root")?.["--pw-motion-highlight"]).toBe("background 0.3s cubic-bezier(0.25, 0.1, 0.25, 1) 0ms");
  expect(blocks.get('[data-pw-theme="light"]')?.["--pw-shadow-menu"]).toBe(
    "0px 1px 2px 0px color(srgb 0.0667 0.0706 0.0784 / 0.05), 0px 10px 30px 0px color(srgb 0.0667 0.0706 0.0784 / 0.06)",
  );
  expect(blocks.get('[data-pw-theme="dark"]')?.["--pw-border-tile"]).toBe("1px solid var(--pw-line)");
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
