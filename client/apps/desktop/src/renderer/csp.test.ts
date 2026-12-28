import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";

/** ディレクティブごとに分ける。名前は大文字小文字を区別せず、重複は例外にする（CSP は最初の 1 つだけを使い、後ろを無視するため）。 */
function parseCsp(policy: string): Map<string, string[]> {
  const directives = new Map<string, string[]>();
  for (const part of policy.split(";")) {
    const [rawName = "", ...values] = part.trim().split(/\s+/);
    const name = rawName.toLowerCase();
    if (name === "") continue;
    if (directives.has(name)) throw new Error(`CSP のディレクティブが重複している: ${name}`);
    directives.set(name, values);
  }
  return directives;
}

test("画面の HTML の CSP が同梱のスクリプトだけを許す", () => {
  const html = readFileSync(join(import.meta.dir, "index.html"), "utf8");
  const match = html.match(/<meta\s+http-equiv="Content-Security-Policy"\s+content="([^"]+)"/);
  expect(match).not.toBeNull();
  const directives = parseCsp(match?.[1] ?? "");
  expect(directives.get("default-src")).toEqual(["'self'"]);
  expect(directives.get("script-src")).toEqual(["'self'"]);
  expect(directives.get("style-src")).toEqual(["'self'"]);
  expect(directives.get("object-src")).toEqual(["'none'"]);
  // 接続先のポートは起動ごとに決まる。1 つのオリジンへの絞り込みは main が応答のヘッダーで重ねる（main の csp.test.ts）。
  expect(directives.get("connect-src")).toEqual(["'self'", "http://127.0.0.1:*"]);
  // frame-ancestors は <meta> の CSP では効かないので書かない（CSP の仕様）。
  expect(directives.has("frame-ancestors")).toBe(false);
});

test("CSP の重複したディレクティブを、大文字小文字の違いも含めて検出する", () => {
  const current = "connect-src 'self' http://127.0.0.1:8787";
  expect(parseCsp(`Connect-Src 'self'; default-src 'self';`).get("connect-src")).toEqual(["'self'"]);
  expect(() => parseCsp(`connect-src 'self'; ${current}`)).toThrow("connect-src");
  expect(() => parseCsp(`Connect-Src 'self'; ${current}`)).toThrow("connect-src");
});
