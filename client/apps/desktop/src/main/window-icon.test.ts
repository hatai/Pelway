import { expect, test } from "bun:test";
import { existsSync } from "node:fs";
import { join } from "node:path";
import { CHANNELS } from "../../packaging/channel";
import { windowIcon } from "./window-icon";

const desktop = join(import.meta.dirname, "../..");

test("開発版は、リポジトリにある開発版だけのアイコンを使う", () => {
  const icon = windowIcon(join(desktop, "out/main"), false);
  expect(existsSync(icon)).toBe(true);
  const packaged = Object.values(CHANNELS).map((channel) => join(desktop, channel.icon));
  expect(packaged.every(existsSync)).toBe(true);
  expect(new Set([icon, ...packaged]).size).toBe(3);
});

test("配布版は、asar の隣に置いたアイコンを使う", () => {
  expect(windowIcon(join("/opt/pelway/resources/app.asar/out/main"), true)).toBe(
    join("/opt/pelway/resources/icon.png"),
  );
});
