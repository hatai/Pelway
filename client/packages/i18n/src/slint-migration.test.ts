import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { messages } from "./index";

const repoRoot = join(import.meta.dir, "../../../..");

function parseUsedKeys(rustSource: string): string[] {
  const startMarker = "pub const USED_KEYS";
  const start = rustSource.indexOf(startMarker);
  expect(start).toBeGreaterThanOrEqual(0);
  const end = rustSource.indexOf("];", start);
  expect(end).toBeGreaterThan(start);
  return [...rustSource.slice(start, end).matchAll(/"([a-z0-9-]+)"/g)].map((match) => match[1] ?? "");
}

function parseFtl(text: string): Map<string, string> {
  const entries = new Map<string, string>();
  for (const line of text.split(/\r?\n/)) {
    const match = /^([a-z0-9-]+)\s*=\s*(.+)$/.exec(line);
    if (match !== null) entries.set(match[1] ?? "", match[2] ?? "");
  }
  return entries;
}

function readRepoFile(path: string): string {
  return readFileSync(join(repoRoot, path), "utf8");
}

test("Slint の画面で使うキーの文言を ja・en とも TypeScript へ移している", () => {
  const usedKeys = parseUsedKeys(readRepoFile("crates/pelway-client-ui/src/i18n.rs"));
  expect(usedKeys.length).toBeGreaterThan(0);
  const jaFtl = parseFtl(readRepoFile("crates/pelway-client-ui/i18n/ja/main.ftl"));
  const enFtl = parseFtl(readRepoFile("crates/pelway-client-ui/i18n/en/main.ftl"));
  const jaCatalog: Readonly<Record<string, string>> = messages.ja;
  const enCatalog: Readonly<Record<string, string>> = messages.en;

  for (const key of usedKeys) {
    expect(jaFtl.has(key), `ja ftl の ${key}`).toBe(true);
    expect(enFtl.has(key), `en ftl の ${key}`).toBe(true);
    expect(jaCatalog[key], `ja catalog の ${key}`).toBe(jaFtl.get(key));
    expect(enCatalog[key], `en catalog の ${key}`).toBe(enFtl.get(key));
  }
});
