import { expect, test } from "bun:test";
import { copyFileSync, linkSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { generateThemesCss, generateThemeVariables } from "./generate";
import { writeThemesCss, writeThemesCssFrom } from "./write-themes-css";

type Obj = Record<string, unknown>;
type VariableMap = Record<string, string>;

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

test("出力先が正本 JSON と同じ実ファイルなら書かずにエラーにする", () => {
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
