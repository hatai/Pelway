import { expect, test } from "bun:test";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const sourceDir = import.meta.dir;
const css = readFileSync(join(sourceDir, "components.css"), "utf8");
const packageJson = JSON.parse(readFileSync(join(sourceDir, "../package.json"), "utf8")) as {
  exports: Record<string, string>;
};

function productionSources(directory: string): string[] {
  return readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const path = join(directory, entry.name);
    if (entry.isDirectory()) return productionSources(path);
    return /\.tsx?$/.test(entry.name) && !/\.test\.tsx?$/.test(entry.name) && !/\.d\.ts$/.test(entry.name)
      ? [path]
      : [];
  });
}

test("UI 部品の CSS はフォーカス表示を持ち、色・寸法・書体をトークンの CSS 変数から引く", () => {
  expect(css).toContain(":focus-visible");
  expect(css.match(/var\(--pw-[a-z0-9-]+\)/g)?.length ?? 0).toBeGreaterThan(30);
  expect(css).not.toMatch(/#[0-9a-fA-F]{3,8}\b/);
  expect(css).not.toMatch(/\btransparent\b|\bcurrentcolor\b/i);
  expect(css).not.toMatch(/(^|[^\w.-])(?!0(?:\.0+)?(?![\d.]))\d+(?:\.\d+)?(?:px|rem|em)\b/);
  expect(css).not.toMatch(/Geist|Noto|sans-serif|monospace/);
  expect(css).toContain(".pw-shape-octagon");
  expect(css).toContain(".pw-shape-triangle");
  expect(packageJson.exports["./components.css"]).toBe("./src/components.css");
});

test("packages/ui の production ソースは preload・main・Electron を import しない", () => {
  const forbidden: string[] = [];
  for (const path of productionSources(sourceDir)) {
    const source = readFileSync(path, "utf8");
    for (const match of source.matchAll(/(?:import|export)[^;]*?from\s*["']([^"']+)["']|import\s*["']([^"']+)["']/g)) {
      const specifier = match[1] ?? match[2] ?? "";
      if (
        specifier === "electron" ||
        specifier.includes("desktop/src/main") ||
        specifier.includes("desktop/src/preload") ||
        specifier.includes("@octanejs/electron")
      ) {
        forbidden.push(`${path}: ${specifier}`);
      }
    }
  }
  expect(forbidden).toEqual([]);
});
