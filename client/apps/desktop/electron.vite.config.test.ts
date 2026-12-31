import { expect, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { isAbsolute, join, relative, resolve } from "node:path";
import { build } from "electron-vite";
import { devServerPort } from "./dev-server-port";
import config from "./electron.vite.config";

function attributesOfElements(html: string, selector: string): Map<string, string>[] {
  const elements: Map<string, string>[] = [];
  new HTMLRewriter()
    .on(selector, {
      element(element) {
        elements.push(new Map(element.attributes));
      },
    })
    .transform(html);
  return elements;
}

function htmlElementAttributes(html: string): Map<string, string> {
  const attributes = attributesOfElements(html, "html")[0];
  if (attributes === undefined) throw new Error("renderer HTML に <html> がありません");
  return attributes;
}

function activeStylesheetHrefs(html: string): string[] {
  return attributesOfElements(html, "link")
    .filter((attributes) => (attributes.get("rel") ?? "").toLowerCase().split(/\s+/).includes("stylesheet"))
    .map((attributes) => attributes.get("href"))
    .filter((href): href is string => href !== undefined);
}

function builtStylesheetPath(rendererRoot: string, href: string): string {
  if (!href.startsWith("./")) throw new Error(`stylesheet が同梱の資産を相対参照していません: ${href}`);
  const pathname = href.split(/[?#]/, 1)[0] ?? "";
  const path = resolve(rendererRoot, pathname);
  const inside = relative(rendererRoot, path);
  if (inside.startsWith("..") || isAbsolute(inside))
    throw new Error(`stylesheet がビルド出力の外を指しています: ${href}`);
  return path;
}

function activeCspContents(html: string): string[] {
  return attributesOfElements(html, "meta")
    .filter((attributes) => (attributes.get("http-equiv") ?? "").toLowerCase() === "content-security-policy")
    .map((attributes) => attributes.get("content"))
    .filter((content): content is string => content !== undefined);
}

function cspDirectives(content: string): Map<string, string[]> {
  const directives = new Map<string, string[]>();
  for (const part of content.split(";")) {
    const [name = "", ...values] = part.trim().split(/\s+/);
    if (name === "") continue;
    const key = name.toLowerCase();
    if (!directives.has(key)) directives.set(key, values);
  }
  return directives;
}

function stylesheetElementSources(content: string): string[] | undefined {
  const directives = cspDirectives(content);
  return directives.get("style-src-elem") ?? directives.get("style-src") ?? directives.get("default-src");
}

function cspAllowsBundledStylesheet(html: string): boolean {
  const policies = activeCspContents(html);
  if (policies.length === 0) return false;
  return policies.every((content) => {
    const sources = stylesheetElementSources(content);
    return sources === undefined || sources.includes("'self'");
  });
}

test("stylesheet の検査は HTML コメントの中の link を数えない", () => {
  const html =
    '<html data-pw-theme="light" data-pw-platform="desktop"><head><!-- <link rel="stylesheet" href="./generated/tokens.css" /> --></head></html>';

  expect(activeStylesheetHrefs(html)).toEqual([]);
});

test("renderer HTML の検査はコメントの中の html 要素を読まない", () => {
  const html =
    '<!-- <html data-pw-theme="dark" data-pw-platform="mobile"> --><html data-pw-theme="light" data-pw-platform="desktop"></html>';

  expect(htmlElementAttributes(html).get("data-pw-theme")).toBe("light");
  expect(htmlElementAttributes(html).get("data-pw-platform")).toBe("desktop");
});

test("CSP の検査は同梱 stylesheet を拒否する style-src を検出する", () => {
  const htmlWithPolicy = (policy: string) =>
    `<html><head><meta http-equiv="Content-Security-Policy" content="${policy}"><link rel="stylesheet" href="./generated/tokens.css"></head></html>`;

  expect(cspAllowsBundledStylesheet(htmlWithPolicy("default-src 'self'; style-src 'self'"))).toBe(true);
  expect(cspAllowsBundledStylesheet(htmlWithPolicy("default-src 'self'; style-src 'none'"))).toBe(false);
});

test("CSP の検査は style-src-elem と default-src の fallback に従う", () => {
  const htmlWithPolicy = (policy: string) =>
    `<html><head><meta http-equiv="Content-Security-Policy" content="${policy}"></head></html>`;

  expect(cspAllowsBundledStylesheet(htmlWithPolicy("default-src 'self'; script-src 'self'"))).toBe(true);
  expect(
    cspAllowsBundledStylesheet(htmlWithPolicy("default-src 'self'; style-src 'self'; style-src-elem 'none'")),
  ).toBe(false);
});

test("CSP の検査は複数の meta ポリシーのどれかが拒否すれば stylesheet を許さない", () => {
  const html =
    '<html><head><meta http-equiv="Content-Security-Policy" content="default-src \'self\'; style-src \'self\'"><meta http-equiv="Content-Security-Policy" content="style-src \'none\'"></head></html>';

  expect(cspAllowsBundledStylesheet(html)).toBe(false);
});

test("開発サーバーは、CORS で許した既定のポートが空いていなければ別のポートへ移らずに失敗する", () => {
  expect(config.renderer?.server?.strictPort).toBe(true);
});

// main と preload のビルド出力の検査。electron-vite は既定で dependencies を bundle の外に置く。
// @pelway/contracts の公開先は拡張子の無い相対 import を持つ TypeScript で、Electron（Node）の ESM
// ローダーはそれを読めないため、外に残ると main は app.whenReady() の前に落ちる。bun test は bun 自身が
// 解決して読むので、この経路はビルド出力を見ないと検出できない（Issue 333 PR-2a のレビュー）。
test("main・preload・renderer のビルド出力が依存 bundle とテーマ CSS を保つ", async () => {
  const outDir = mkdtempSync(join(tmpdir(), "pelway-desktop-build-"));
  // electron-vite は設定ファイルも入力（src/main/index.ts）もカレントディレクトリ基準で解決する。
  const cwd = process.cwd();
  process.chdir(import.meta.dirname);
  try {
    await build({ build: { outDir } });
    const main = readFileSync(join(outDir, "main", "index.js"), "utf8");
    const preload = readFileSync(join(outDir, "preload", "index.cjs"), "utf8");
    // contracts の実体（チャンネルの定数）が出力に含まれ、パッケージへの参照は残らない。
    expect(main).toContain("app:server-config");
    expect(preload).toContain("app:server-config");
    for (const output of [main, preload]) {
      expect(output).not.toMatch(/["']@pelway\/[^"']+["']/);
    }
    // 配布物に node_modules は入らないので、外に残すと起動できない。
    expect(main).toContain("app-update.yml");
    expect(main).not.toMatch(/(from|require\()\s*["'](electron-updater|builder-util-runtime)["']/);

    const rendererRoot = join(outDir, "renderer");
    // 発言の本文を読む部品は、文字参照を innerHTML で読む実装（index.dom.js）でなく、表で読む実装を入れる（ADR 0020）。
    const rendererScripts = [...new Bun.Glob("**/*.js").scanSync(rendererRoot)]
      .map((path) => readFileSync(join(rendererRoot, path), "utf8"))
      .join("\n");
    expect(rendererScripts).toContain("CounterClockwiseContourIntegral");
    const rendererHtml = readFileSync(join(rendererRoot, "index.html"), "utf8");
    const htmlAttributes = htmlElementAttributes(rendererHtml);
    expect(htmlAttributes.get("data-pw-theme")).toBe("light");
    expect(htmlAttributes.get("data-pw-platform")).toBe("desktop");
    expect(cspAllowsBundledStylesheet(rendererHtml)).toBe(true);
    const hrefs = activeStylesheetHrefs(rendererHtml);
    expect(hrefs).toHaveLength(1);
    const href = hrefs[0];
    if (href === undefined) throw new Error("renderer HTML に有効な stylesheet がありません");
    const cssPath = builtStylesheetPath(rendererRoot, href);
    expect(existsSync(cssPath)).toBe(true);
    const builtCss = readFileSync(cssPath, "utf8");
    const generatedCss = readFileSync(join(import.meta.dirname, "src/renderer/generated/tokens.css"), "utf8");
    expect(builtCss.startsWith(generatedCss)).toBe(true);
    // app.css の `@import "@pelway/ui/components.css"` は中身に展開される（残ると配布版で読めない）。
    const componentsCss = readFileSync(new URL(import.meta.resolve("@pelway/ui/components.css")), "utf8");
    expect(builtCss).toContain(componentsCss.trim());
    expect(builtCss).not.toContain("@import");
  } finally {
    process.chdir(cwd);
    rmSync(outDir, { recursive: true, force: true });
  }
}, 20_000);

test("開発サーバーは割り当てられたポートを使い、指定が不正なら既定に戻さない", () => {
  expect(devServerPort({ PELWAY_CLIENT_DEV_PORT: "5180" })).toBe(5180);
  expect(devServerPort({})).toBe(5173);
  for (const value of ["", "abc", "0", "65536"]) {
    expect(() => devServerPort({ PELWAY_CLIENT_DEV_PORT: value })).toThrow("PELWAY_CLIENT_DEV_PORT");
  }
});
