import { afterEach, beforeEach, expect, test } from "bun:test";
import { mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createFileLog, createRedactor, REDACTED } from "./index";

let root: string;
beforeEach(() => (root = mkdtempSync(join(tmpdir(), "pelway-log-"))));
afterEach(() => rmSync(root, { recursive: true, force: true }));

test("秘密を伏せてから、時刻と重さを付けて 1 行で書く", () => {
  const redactor = createRedactor();
  const log = createFileLog({ dir: join(root, "logs"), redactor });
  redactor.register("opaque-value");
  log("info", "起動した\n2 行目");
  log("error", "失敗した", new Error("opaque-value", { cause: { headers: { Authorization: "Bearer abc123" } } }));
  const text = readFileSync(join(root, "logs/main.log"), "utf8");
  expect(text).toMatch(/^\d{4}-\d\d-\d\dT[\d:.]+Z \[info\] 起動した\n {2}2 行目\n/);
  expect(text).toContain("[error] 失敗した { Error: ");
  expect(text).toContain(REDACTED);
  expect(text).not.toContain("opaque-value");
  expect(text).not.toContain("abc123");
});

test("決まった大きさを超える前に回し、決まった数だけ残す", () => {
  const dir = join(root, "logs");
  const log = createFileLog({ dir, redactor: createRedactor(), maxBytes: 100, maxFiles: 3 });
  for (const index of [1, 2, 3, 4, 5]) log("info", `${index}`.repeat(60));
  expect(readdirSync(dir).sort()).toEqual(["main.1.log", "main.2.log", "main.log"]);
  expect(readFileSync(join(dir, "main.log"), "utf8")).toContain("555");
  expect(readFileSync(join(dir, "main.2.log"), "utf8")).toContain("333");
});

test("ログを書けなくても、呼び出し側を失敗させない", () => {
  writeFileSync(join(root, "logs"), "フォルダではない");
  const log = createFileLog({ dir: join(root, "logs"), redactor: createRedactor() });
  expect(() => log("info", "書けない")).not.toThrow();
});

test("長いヘッダーや、値がいくつもあるヘッダーも、行に分かれずに伏せる", () => {
  const values = Array.from({ length: 10 }, (_, index) => `sid${index}=opaque-value-${index}-${"x".repeat(80)}`);
  const error = Object.assign(new Error("応答が不正"), {
    response: { rawHeaders: ["Accept", "a".repeat(100), "Cookie", values[0]], headers: { "set-cookie": values } },
  });
  const echoed: string[] = [];
  createFileLog({ dir: root, redactor: createRedactor(), echo: (line) => void echoed.push(line) })(
    "error",
    "失敗",
    error,
  );
  const text = readFileSync(join(root, "main.log"), "utf8");
  expect(text).toContain("応答が不正");
  expect(text).not.toContain("opaque-value");
  expect(echoed).toEqual([text.trimEnd()]);
});
