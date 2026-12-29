import { describe, expect, test } from "bun:test";
import { LiveError, LiveSession, type LiveSessionOptions } from "@pelway/core";
import { locales, message } from "@pelway/i18n";
import { toUserError, USER_ERROR_KEYS, userErrorMessage } from "./index";

const withCode = (code: unknown, text = "boom") => Object.assign(new Error(text), { code });

describe("エラーを種類に分ける", () => {
  test.each([
    ["接続の拒否", withCode("ECONNREFUSED"), "network", "PW-NETWORK-ECONNREFUSED"],
    ["名前が引けない", withCode("ENOTFOUND"), "network", "PW-NETWORK-ENOTFOUND"],
    ["ブラウザーの fetch の失敗", new TypeError("Failed to fetch"), "network", "PW-NETWORK"],
    [
      "Electron の net の失敗",
      new Error("net::ERR_CONNECTION_REFUSED"),
      "network",
      "PW-NETWORK-ERR_CONNECTION_REFUSED",
    ],
    ["通信層の失敗", new LiveError("network"), "network", "PW-NETWORK"],
    ["通信層の時間切れ", new LiveError("timeout"), "timeout", "PW-TIMEOUT"],
    ["AbortSignal.timeout", new DOMException("timed out", "TimeoutError"), "timeout", "PW-TIMEOUT"],
    ["接続の時間切れ", withCode("ETIMEDOUT"), "timeout", "PW-TIMEOUT-ETIMEDOUT"],
    ["Electron の net の時間切れ", new Error("net::ERR_TIMED_OUT"), "timeout", "PW-TIMEOUT-ERR_TIMED_OUT"],
    ["504", new LiveError("status", 504), "timeout", "PW-TIMEOUT-504"],
    ["401", new LiveError("status", 401), "auth", "PW-AUTH-401"],
    ["403", { status: 403 }, "auth", "PW-AUTH-403"],
    ["429", new LiveError("status", 429), "rate-limit", "PW-RATE-LIMIT-429"],
    ["500", new LiveError("status", 500), "server", "PW-SERVER-500"],
    ["契約の形でない応答", new LiveError("response"), "server", "PW-SERVER"],
    ["接続先の設定の誤り", withCode("ERR_SERVER_URL"), "config", "PW-CONFIG-ERR_SERVER_URL"],
    ["トークン保存の失敗", withCode("ERR_TOKEN_STORAGE"), "unknown", "PW-UNKNOWN-ERR_TOKEN_STORAGE"],
  ] as const)("%s", (_name, error, kind, reference) => {
    expect(toUserError(error)).toEqual({ kind, messageKey: `error.${kind}`, reference });
  });

  test.each([
    ["ただの Error", new Error("boom"), "PW-UNKNOWN"],
    ["プログラムの誤りの TypeError", new TypeError("x is not a function"), "PW-UNKNOWN"],
    ["利用者の中止", new DOMException("aborted", "AbortError"), "PW-UNKNOWN"],
    ["分類に無い 4xx", new LiveError("status", 404), "PW-UNKNOWN-404"],
    ["成功のステータス", { status: 200 }, "PW-UNKNOWN"],
    ["Object の既定の名前と同じ code", withCode("constructor"), "PW-UNKNOWN"],
    ["文字列", "ECONNREFUSED", "PW-UNKNOWN"],
    ["null", null, "PW-UNKNOWN"],
    ["undefined", undefined, "PW-UNKNOWN"],
  ])("知らないエラーは不明にする: %s", (_name, error, reference) => {
    expect(toUserError(error)).toEqual({ kind: "unknown", messageKey: "error.unknown", reference });
  });

  test("包まれたエラーは cause をたどって分ける", () => {
    const fetchFailed = new TypeError("fetch failed", { cause: withCode("ETIMEDOUT") });
    expect(toUserError(fetchFailed).kind).toBe("timeout");
    expect(toUserError(new Error("load", { cause: fetchFailed })).reference).toBe("PW-TIMEOUT-ETIMEDOUT");
    const secretCause = new TypeError("fetch failed", { cause: new Error("?") });
    expect(toUserError(secretCause).reference).toBe("PW-NETWORK");
    expect(toUserError(new Error("x", { cause: new LiveError("status", 404) })).reference).toBe("PW-UNKNOWN-404");
  });

  test("cause が循環していても終わる", () => {
    const error = new Error("loop");
    error.cause = error;
    expect(toUserError(error).kind).toBe("unknown");
  });
});

describe("通信層が投げた失敗を分ける", () => {
  const failureOf = (fetch: LiveSessionOptions["fetch"]) => {
    const options = { serverUrl: "http://127.0.0.1", workspaceId: "w", actorId: "m", requestTimeoutMs: 5 };
    return new LiveSession({ ...options, fetch }).refresh().then(
      () => null,
      (error: unknown) => toUserError(error).kind,
    );
  };
  const untilAborted = (init?: RequestInit) =>
    new Promise<never>((_resolve, reject) =>
      init?.signal?.addEventListener("abort", () => reject(new Error("aborted"))),
    );

  test("応答が始まらないときは timeout", async () => {
    expect(await failureOf((_url, init) => untilAborted(init))).toBe("timeout");
  });

  test("本文が途中で止まったときは timeout", async () => {
    const stalled = (init?: RequestInit) => Object.assign(new Response(""), { text: () => untilAborted(init) });
    expect(await failureOf((_url, init) => Promise.resolve(stalled(init)))).toBe("timeout");
  });

  test("接続を拒否されたときは network", async () => {
    expect(await failureOf(() => Promise.reject(new TypeError("Failed to fetch")))).toBe("network");
  });
});

test("読み出すと例外を投げるエラーも不明にする", () => {
  const hostile = (property: string) =>
    Object.defineProperty(new Error("x"), property, {
      get() {
        throw new Error("getter");
      },
    });
  for (const error of [hostile("code"), hostile("cause"), new Error("outer", { cause: hostile("status") })]) {
    expect(toUserError(error)).toEqual({ kind: "unknown", messageKey: "error.unknown", reference: "PW-UNKNOWN" });
  }
});

test("種類ごとのキーに、ja と en の文がある", () => {
  for (const [kind, key] of Object.entries(USER_ERROR_KEYS)) {
    expect(key).toBe(`error.${kind}` as typeof key);
    for (const locale of locales) expect(message(locale, key)).not.toBe("");
  }
});

test("秘密やスタックを文と参照番号に出さない", () => {
  const secret = "sk-live-CANARY";
  const leaky = Object.assign(new Error(`Bearer ${secret}`, { cause: withCode(secret, secret) }), {
    code: secret,
    status: secret,
    name: secret,
    token: secret,
  });
  const known = Object.assign(new Error(`https://user:${secret}@example.test/`), { code: "ECONNREFUSED" });
  const net = new Error(`net::ERR_${secret}`);
  for (const error of [leaky, known, net, secret, { ...leaky }]) {
    const sent = JSON.stringify(toUserError(error));
    const shown = locales.map((locale) => userErrorMessage(locale, toUserError(error))).join("\n");
    for (const text of [sent, shown]) {
      expect(text).not.toContain("CANARY");
      expect(text).not.toContain("example.test");
      expect(text).not.toContain("index.test.ts");
    }
  }
});

test("文は画面の言語で訳し、参照番号を添える", () => {
  const error = toUserError(new LiveError("status", 429));
  expect(userErrorMessage("ja", error)).toBe(`${message("ja", "error.rate-limit")}（参照番号：PW-RATE-LIMIT-429）`);
  expect(userErrorMessage("en", error)).toBe(`${message("en", "error.rate-limit")} (Reference: PW-RATE-LIMIT-429)`);
});
