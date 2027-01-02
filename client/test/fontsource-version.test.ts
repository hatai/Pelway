import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const FONT_PACKAGES = [
  "@fontsource-variable/geist",
  "@fontsource-variable/geist-mono",
  "@fontsource-variable/noto-emoji",
  "@fontsource-variable/noto-sans-jp",
] as const;

test("fontsource の書体 4 パッケージは catalog と lockfile で 6.0.0 になっている", () => {
  const client = join(import.meta.dirname, "..");
  const packageJson = JSON.parse(readFileSync(join(client, "package.json"), "utf8")) as {
    workspaces: { catalog: Record<string, string> };
  };
  const lockfile = readFileSync(join(client, "bun.lock"), "utf8");

  for (const name of FONT_PACKAGES) {
    expect(packageJson.workspaces.catalog[name]).toBe("6.0.0");
    expect(lockfile).toContain(`"${name}": "6.0.0"`);
    expect(lockfile).toContain(`"${name}": ["${name}@6.0.0"`);
  }
});
