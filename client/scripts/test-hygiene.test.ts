import { expect, test } from "bun:test";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const client = join(import.meta.dir, "..");
const fixtures = join(import.meta.dir, "test-hygiene-fixtures");
const expectedRules = [
  "no-class-assertions",
  "no-class-selector-queries",
  "no-inner-html-assertions",
  "no-module-mocking",
  "no-sleep-in-tests",
  "no-snapshot-tests",
  "no-testid-queries",
];

function lint(source: string) {
  const result = Bun.spawnSync(
    [
      "node",
      "scripts/canary-bun.ts",
      "lint",
      "--format=unix",
      "--stdin",
      "--stdin-filename=packages/ui/src/probe.test.ts",
    ],
    { cwd: client, stdin: Buffer.from(source) },
  );
  return { exitCode: result.exitCode, output: `${result.stdout}${result.stderr}` };
}

function fixture(rule: string, kind: "positive" | "negative") {
  return readFileSync(join(fixtures, `${rule}.${kind}.fixture`), "utf8");
}

function flaggedLines(source: string): number[] {
  return source
    .split("\n")
    .map((line, index) => (line.trimEnd().endsWith("// flag") ? index + 1 : 0))
    .filter((line) => line > 0);
}

function diagnosticLines(output: string, rule: string): number[] {
  return output
    .split("\n")
    .filter((line) => line.includes(`[Error/pelway-test/${rule}]`))
    .map((line) => Number(/^.*:(\d+):\d+:/.exec(line)?.[1]))
    .filter((line) => Number.isInteger(line))
    .sort((a, b) => a - b);
}

function otherRuleDiagnostic(output: string, rule: string): RegExp {
  return new RegExp(`\\[Error/pelway-test/(?!${rule}\\])`);
}

test("規則ごとに正例と負例の fixture がある", () => {
  const files = readdirSync(fixtures)
    .filter((entry) => entry.endsWith(".fixture"))
    .map((entry) => entry.replace(/\.fixture$/, ""))
    .sort();
  expect(files).toEqual(expectedRules.flatMap((rule) => [`${rule}.negative`, `${rule}.positive`]).sort());
});

test.each(expectedRules)("%s は正例を止めない", (rule) => {
  const result = lint(fixture(rule, "positive"));
  expect(result.exitCode).toBe(0);
  expect(result.output).not.toMatch(otherRuleDiagnostic(result.output, rule));
  expect(result.output).not.toContain(`[Error/pelway-test/${rule}]`);
});

test.each(expectedRules)("%s は負例の flag の行だけを拒む", (rule) => {
  const source = fixture(rule, "negative");
  const expected = flaggedLines(source);
  expect(expected.length).toBeGreaterThan(0);
  const result = lint(source);
  expect(result.exitCode).toBe(1);
  expect(diagnosticLines(result.output, rule)).toEqual(expected);
  expect(result.output).not.toMatch(otherRuleDiagnostic(result.output, rule));
});
