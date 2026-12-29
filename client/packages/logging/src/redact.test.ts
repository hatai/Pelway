import { describe, expect, test } from "bun:test";
import { createRedactor, REDACTED } from "./index";

const JWT = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.c2lnbmF0dXJl";

describe("既知の形の秘密を伏せる", () => {
  test.each([
    ["Authorization: Bearer abc.def-123", "abc.def-123"],
    ['authorization: Digest username="tanaka", response="6629fae4"', "6629fae4"],
    [`{"Authorization":"Basic dXNlcjpwYXNz"}`, "dXNlcjpwYXNz"],
    [`{\\"authorization\\":\\"opaque-value\\"}`, "opaque-value"],
    ["proxy-authorization=opaque-value", "opaque-value"],
    ["[ 'cookie', 'sid=opaque-value' ]", "opaque-value"],
    ["Cookie: theme=light; sid=opaque-value", "opaque-value"],
    ["'set-cookie': [\n        'sid=opaque-value'\n      ]", "opaque-value"],
    ["Set-Cookie: sid=opaque-value; HttpOnly", "opaque-value"],
    ["[\n  'x-api-key',\n  'opaque-value',\n  'accept'\n]", "opaque-value"],
    ["token=合言葉\u3000山と川", "山と川"],
    ['Authorization: Digest username="tanaka",\tresponse="opaque-value"', "opaque-value"],
    ['password: "correct\topaque-value"', "opaque-value"],
    ["https://利用者\u3000名:opaque-value@example.com/", "opaque-value"],
    ["https://user:合言葉\u3000山と川@example.com/", "山と川"],
    ["失敗: Bearer opaque-value を送った", "opaque-value"],
    [`値は ${JWT} です`, JWT],
    ["ghp_1234567890abcdefghijklmnop", "ghp_1234567890abcdefghijklmnop"],
    ["sk-ant-api03-1234567890abcdefghij", "sk-ant-api03-1234567890abcdefghij"],
    ["xoxb-1234567890-abcdefghij", "xoxb-1234567890-abcdefghij"],
    ["AKIAIOSFODNN7EXAMPLE", "AKIAIOSFODNN7EXAMPLE"],
    ["https://example.com/?access_token=opaque-value&page=2", "opaque-value"],
    [`password: "correct horse battery"`, "horse battery"],
    [`{"password":"ab\\"opaque-value"}`, "opaque-value"],
    [`{\\"password\\":\\"ab opaque-value\\"}`, "opaque-value"],
    ["https://user:opaque-value@example.com/", "opaque-value"],
    ["-----BEGIN PRIVATE KEY-----\nopaque-value\n-----END PRIVATE KEY-----", "opaque-value"],
  ])("%s", (input, secret) => {
    const output = createRedactor().redact(input);
    expect(output).not.toContain(secret);
    expect(output).toContain(REDACTED);
  });

  test("秘密でない文は変えない", () => {
    const line = "サーバー http://127.0.0.1:8787/channels に接続しました（tokens: 12 件、code=ECONNREFUSED）";
    expect(createRedactor().redact(line)).toBe(line);
  });
});

describe("後から登録した値を伏せる", () => {
  test("登録した後は、URL や JSON の中の形も伏せる", () => {
    const redactor = createRedactor();
    const secret = 'loaded/"value"+1';
    const forms = [secret, encodeURIComponent(secret), JSON.stringify({ value: secret })].join(" ");
    expect(redactor.redact(forms)).toBe(forms);
    redactor.register(secret);
    expect(redactor.redact(forms)).toBe(`${REDACTED} ${REDACTED} {"value":"${REDACTED}"}`);
  });

  test("登録した値を含むトークンは、残りの部分も伏せる", () => {
    const redactor = createRedactor();
    redactor.register("opaque");
    expect(redactor.redact("Bearer head.opaque.tail です")).toBe(`Bearer ${REDACTED} です`);
  });

  test("重なる値はまとめて伏せ、空の値は登録しない", () => {
    const redactor = createRedactor();
    redactor.register("");
    redactor.register("opaque");
    redactor.register("opaque-value");
    expect(redactor.redact("a opaque-value b")).toBe(`a ${REDACTED} b`);
  });
});

test("バイナリは長さと秘密以外のバイトを変えず、UTF-8 と UTF-16 の秘密を伏せる", () => {
  const redactor = createRedactor();
  redactor.register("登録した値");
  const secrets = ["登録した値", "Bearer opaque-value"];
  const parts = secrets.flatMap((secret) => [Buffer.from(secret), Buffer.from(secret, "utf16le")]);
  const edge = Buffer.from([0, 255, 128, 1]);
  const input = Buffer.concat(parts.flatMap((part) => [edge, part]).concat(edge));

  const output = redactor.redactBytes(input);

  expect(output).toHaveLength(input.length);
  for (const secret of ["登録した値", "opaque-value"]) {
    expect(output.includes(secret)).toBe(false);
    expect(output.includes(Buffer.from(secret, "utf16le"))).toBe(false);
  }
  let at = 0;
  for (const part of [...parts, Buffer.alloc(0)]) {
    expect(output.subarray(at, at + edge.length)).toEqual(edge);
    at += edge.length + part.length;
  }
});

test.each([
  ["複数行の PEM", "-----BEGIN PRIVATE KEY-----\r\nopaque-1\r\nopaque-2\r\n-----END PRIVATE KEY-----", "opaque-"],
  ["日本語を含む値", 'password: "合言葉は山と川"', "山と川"],
  ["全角空白を含む値", "password: 合言葉\u3000山と川", "山と川"],
  ["タブを含むヘッダー", 'Authorization: Digest username="tanaka",\tresponse="opaque-value"', "opaque-value"],
])("UTF-16 の%sを、偶数と奇数のどちらの位置から始まっても伏せる", (_name, text, secret) => {
  for (const offset of [0, 1]) {
    const input = Buffer.concat([Buffer.alloc(offset, 1), Buffer.from(text, "utf16le"), Buffer.from([0, 0, 7])]);
    const output = createRedactor().redactBytes(input);
    expect(output).toHaveLength(input.length);
    expect(output.includes(Buffer.from(secret, "utf16le"))).toBe(false);
    expect(output.at(-1)).toBe(7);
  }
});

test("UTF-16 のヘッダーの中に登録した値があっても、残りの部分まで伏せる", () => {
  const redactor = createRedactor();
  redactor.register("登録した値");
  const output = redactor.redactBytes(Buffer.from("Authorization: 前半 登録した値 opaque-value", "utf16le"));
  expect(output.toString("utf16le")).toMatch(/^Authorization: \u2a2a+$/);
});

test("UTF-8 の値を、空白と同じバイト（0xA0）を含む文字の後ろまで伏せる", () => {
  const output = createRedactor().redactBytes(Buffer.from("password: だ合言葉"));
  expect(output.toString()).toMatch(/^password: \*+$/);
});

test.each(["latin1", "utf8"] as const)("アクセント付きの登録値を、%s の形でも伏せる", (encoding) => {
  const redactor = createRedactor();
  redactor.register("pässwörd");
  const secret = Buffer.from("pässwörd", encoding);
  const output = redactor.redactBytes(Buffer.concat([Buffer.from("value "), secret, Buffer.from(" end")]));
  expect(output.toString("latin1")).toBe(`value ${"*".repeat(secret.length)} end`);
});
