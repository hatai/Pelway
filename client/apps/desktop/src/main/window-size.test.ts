import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { generateThemesCss } from "@pelway/tokens";
import { WINDOW_SIZE } from "./window-size";

test("窓の最小の大きさと最初の幅は、トークンの値と同じ", () => {
  const tokens = join(import.meta.dir, "../../../../../docs/design-system/tokens/pelway.tokens.json");
  const css = generateThemesCss(readFileSync(tokens, "utf8"));
  const px = (name: string): number => {
    const value = new RegExp(`${name}: ([^;]+);`).exec(css)?.[1] ?? "";
    const alias = /^var\((.+)\)$/.exec(value)?.[1];
    return alias === undefined ? Number.parseInt(value, 10) : px(alias);
  };
  expect(WINDOW_SIZE).toMatchObject({
    width: px("--pw-bp-panel-inline"),
    minWidth: px("--pw-size-window-min-w"),
    minHeight: px("--pw-size-window-min-h"),
  });
});
