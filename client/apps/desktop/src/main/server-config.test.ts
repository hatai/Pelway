import { describe, expect, test } from "bun:test";
import { IPC_INVOKE_CHANNELS, isInvokeChannel, SERVER_CONFIG_CHANNEL } from "@pelway/contracts";
import {
  DEFAULT_SERVER_URL,
  type EnvLike,
  parseServerUrl,
  registerServerConfigIpc,
  SERVER_URL_ENV,
  serverUrlFromEnv,
} from "./server-config";

const env = (values: Record<string, string>): EnvLike => ({ ...values });

describe("接続先の URL（環境変数）", () => {
  test("PELWAY_SERVER_URL が無ければ既定値（127.0.0.1 の固定ポート）", () => {
    expect(SERVER_URL_ENV).toBe("PELWAY_SERVER_URL");
    expect(DEFAULT_SERVER_URL).toBe("http://127.0.0.1:8787");
    expect(serverUrlFromEnv(env({}))).toBe(DEFAULT_SERVER_URL);
  });

  test("PELWAY_SERVER_URL の値をそのまま使う（http:// が無い host:port と前後の空白も読む）", () => {
    expect(serverUrlFromEnv(env({ PELWAY_SERVER_URL: "http://127.0.0.1:9999" }))).toBe("http://127.0.0.1:9999");
    expect(serverUrlFromEnv(env({ PELWAY_SERVER_URL: " 127.0.0.1:9999/ " }))).toBe("http://127.0.0.1:9999");
  });

  test("設定があるのに loopback 以外・形が不正なら、既定値に戻さずエラーにする", () => {
    const bad = [
      "",
      "not a url",
      "http://192.0.2.1:8787",
      "http://localhost:8787",
      "http://[::1]:8787",
      "https://127.0.0.1:8787",
      "http://127.0.0.1",
      "http://user@127.0.0.1:8787",
      "http://127.0.0.1:8787/path",
      "http://127.0.0.1:8787?x=1",
    ];
    for (const value of bad) {
      expect(() => serverUrlFromEnv(env({ PELWAY_SERVER_URL: value }))).toThrow();
      expect(parseServerUrl(value)).toBeNull();
    }
    // エラーの文に、拒否した値を書き写さない。
    const message = String(
      ((): unknown => {
        try {
          serverUrlFromEnv(env({ PELWAY_SERVER_URL: "http://user:secret@192.0.2.1:8787" }));
        } catch (error) {
          return error;
        }
      })(),
    );
    expect(message).not.toContain("secret");
    expect(message).not.toContain("192.0.2.1");
  });
});

describe("IPC で画面に接続先を渡す", () => {
  type Handler = (event: unknown) => unknown;
  const trusted = { senderFrame: { url: "pelway://app/index.html" } };
  function fakeIpc() {
    const handlers = new Map<string, Handler>();
    return {
      handlers,
      handle(channel: string, listener: Handler) {
        handlers.set(channel, listener);
      },
    };
  }

  test("宣言した invoke のチャンネル 1 つで、信頼する送り元にだけ渡す", () => {
    const ipc = fakeIpc();
    registerServerConfigIpc(ipc, "pelway://app", env({ PELWAY_SERVER_URL: "http://127.0.0.1:9999" }));

    expect(IPC_INVOKE_CHANNELS).toEqual([SERVER_CONFIG_CHANNEL]);
    expect(isInvokeChannel(SERVER_CONFIG_CHANNEL)).toBe(true);
    expect([...ipc.handlers.keys()]).toEqual([SERVER_CONFIG_CHANNEL]);
    const handler = ipc.handlers.get(SERVER_CONFIG_CHANNEL)!;
    expect(handler(trusted)).toEqual({ serverUrl: "http://127.0.0.1:9999" });
    expect(() => handler({ senderFrame: { url: "https://evil.example/" } })).toThrow();
    expect(() => handler({ senderFrame: null })).toThrow();
    expect(() => handler({ senderFrame: { url: "pelway://app.evil.example/" } })).toThrow();
  });

  test("環境変数が不正なときは、ハンドラが呼ばれるごとにエラーを返す（起動は止めない）", () => {
    const ipc = fakeIpc();
    registerServerConfigIpc(ipc, "pelway://app", env({ PELWAY_SERVER_URL: "http://192.0.2.1:8787" }));
    expect(() => ipc.handlers.get(SERVER_CONFIG_CHANNEL)!(trusted)).toThrow();
  });
});
