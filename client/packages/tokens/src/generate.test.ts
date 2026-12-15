import { expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { generateThemesCss, generateThemeVariables } from "./generate";
import { writeThemesCss } from "./write-themes-css";

type Obj = Record<string, unknown>;
type VariableMap = Record<string, string>;

interface CanonToken {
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

function canonicalTokens(root: Obj): { themes: string[]; tokens: CanonToken[] } {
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
      tokens.push({ value: value["$value"], pelway: leafPelway, name, ...scope });
    }
  };
  walk(root);
  return { themes, tokens };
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

test("複合値・cssValue・typography の letter-spacing を CSS 値にする", () => {
  const fixture = {
    $extensions: { pelway: { themes: ["light"], cssPrefix: "--pw-" } },
    font: { family: { sans: token(["Geist", "Noto Sans JP", "sans-serif"], "--pw-font-sans") } },
    color: { light: { line: token(color("#010203"), "--pw-line") } },
    radius: { round: token(dimension(9999), "--pw-radius-round", { cssValue: "50%" }) },
    typography: {
      heading: token(
        {
          fontFamily: "{font.family.sans}",
          fontSize: dimension(16),
          fontWeight: 600,
          letterSpacing: dimension(-0.2),
          lineHeight: 1.5,
        },
        "--pw-type-heading",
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

  const variables = generateThemeVariables(JSON.stringify(fixture));

  expect(variables.global["--pw-font-sans"]).toBe('Geist, "Noto Sans JP", sans-serif');
  expect(variables.global["--pw-radius-round"]).toBe("50%");
  expect(variables.global["--pw-type-heading"]).toBe("600 16px/1.5 var(--pw-font-sans)");
  expect(variables.global["--pw-type-heading-letter-spacing"]).toBe("-0.2px");
  expect(variables.global["--pw-motion-highlight"]).toBe("background 300ms cubic-bezier(0.25, 0.1, 0.25, 1) 0ms");
  expect(variables.themes["light"]?.base["--pw-border-tile"]).toBe("2px dashed var(--pw-line)");
  expect(variables.themes["light"]?.base["--pw-shadow-tile"]).toBe("inset 1px 2px 3px 4px color(srgb 0 0 0 / 0.5)");
});

test("同名の宣言で隠れる参照は指定先の実値に解決する", () => {
  const fixture = {
    $extensions: { pelway: { themes: ["light"], cssPrefix: "--pw-" } },
    shared: { global: token(color("#020202"), "--pw-shared") },
    color: {
      light: {
        shared: token(color("#010101"), "--pw-shared"),
        line: token("{shared.global}", "--pw-line"),
        alias: token("{color.light.line}", "--pw-base-alias"),
        mobile: {
          line: token(color("#030303"), "--pw-line"),
          alias: token("{color.light.line}", "--pw-mobile-alias"),
        },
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
});

test("正本 JSON の全トークンを出力 CSS の名前と値に写す", () => {
  const tokensPath = join(import.meta.dir, "../../../../docs/design-system/tokens/pelway.tokens.json");
  const tokensText = readFileSync(tokensPath, "utf8");
  const root = obj(JSON.parse(tokensText), "tokens json");
  const canonical = canonicalTokens(root);
  const css = generateThemesCss(tokensText);
  const variables = generateThemeVariables(tokensText);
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
    const set =
      token.theme === undefined ? variables.global : variables.themes[token.theme]?.[token.mobile ? "mobile" : "base"];
    const expectedValue = set?.[token.name];
    expect(expectedValue).toBeDefined();
    expect(declarations?.[token.name]).toBe(expectedValue);
    if (isObj(token.value) && "fontFamily" in token.value) {
      const expectedLetterSpacing = set?.[`${token.name}-letter-spacing`];
      expect(expectedLetterSpacing).toBeDefined();
      expect(declarations?.[`${token.name}-letter-spacing`]).toBe(expectedLetterSpacing);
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
  expect(blocks.get('[data-pw-theme="dark"]')?.["--pw-border-tile"]).toBe("1px solid #2E2E33");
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
