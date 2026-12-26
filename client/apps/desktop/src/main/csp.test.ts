import { describe, expect, test } from "bun:test";
import { applyDevServerCsp, type HeadersReceivedListener, serverConnectPolicy, withCsp } from "./csp";

describe("接続先のサーバーだけを許す CSP", () => {
  test("connect-src は、同一オリジンと、main が決めた接続先のオリジン 1 つだけ", () => {
    expect(serverConnectPolicy({})).toBe("connect-src 'self' http://127.0.0.1:8787");
    expect(serverConnectPolicy({ PELWAY_SERVER_URL: "http://127.0.0.1:9999/" })).toBe(
      "connect-src 'self' http://127.0.0.1:9999",
    );
  });

  test("接続先の設定が不正なら 'self' だけにして、どのサーバーも許さない", () => {
    expect(serverConnectPolicy({ PELWAY_SERVER_URL: "http://192.0.2.1:8787" })).toBe("connect-src 'self'");
    expect(serverConnectPolicy({ PELWAY_SERVER_URL: "http://127.0.0.1:9999; script-src *" })).toBe(
      "connect-src 'self'",
    );
  });

  test("同梱の資産の応答に付け、状態・中身・ほかのヘッダーを保つ", async () => {
    const original = new Response("<p>x</p>", { status: 200, headers: { "Content-Type": "text/html" } });
    const response = withCsp(original, "connect-src 'self'");
    expect(response.status).toBe(200);
    expect(response.headers.get("Content-Type")).toBe("text/html");
    expect(response.headers.get("Content-Security-Policy")).toBe("connect-src 'self'");
    expect(await response.text()).toBe("<p>x</p>");
  });

  test("開発サーバーの応答だけを対象に付け、ほかのヘッダーを保つ", () => {
    let registered: { urls: string[]; listener: HeadersReceivedListener } | undefined;
    const session = {
      webRequest: {
        onHeadersReceived(filter: { urls: string[] }, listener: HeadersReceivedListener) {
          registered = { urls: filter.urls, listener };
        },
      },
    };
    applyDevServerCsp(session, "http://localhost:5173", "connect-src 'self'");
    expect(registered?.urls).toEqual(["http://localhost:5173/*"]);
    let result: unknown;
    registered?.listener({ responseHeaders: { "Content-Type": ["text/html"] } }, (response) => {
      result = response;
    });
    expect(result).toEqual({
      responseHeaders: { "Content-Type": ["text/html"], "Content-Security-Policy": ["connect-src 'self'"] },
    });
  });
});
