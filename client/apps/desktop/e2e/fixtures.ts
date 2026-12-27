import { once } from "node:events";
import { readFile } from "node:fs/promises";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { extname, resolve, sep } from "node:path";
import { text } from "node:stream/consumers";
import { BRIDGE_GLOBAL, SERVER_CONFIG_CHANNEL } from "@pelway/contracts";
import { test as base } from "e2e";
import { createFakePelwayServer, type FakePelwayServer } from "../../../test/fake-pelway-server";
import type config from "../e2e.config";
import { SERVER_URL_ENV } from "../src/main/server-config";

/** ビルドしたアプリの画面の Origin（`src/main/security.ts` の `APP_ORIGIN`）。 */
const APP_ORIGIN = "pelway://app";

/** ビルドした画面。ブラウザの試験では、偽のサーバーが API と同じ Origin で出す。 */
const RENDERER_DIR = resolve(import.meta.dirname, "../out/renderer");
const CONTENT_TYPES: Readonly<Record<string, string>> = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
};

/** 要求のパスが指す画面のファイル。画面のファイルでなければ null（API の要求）。 */
async function readAsset(url: string) {
  const { pathname } = new URL(url, "http://127.0.0.1");
  const file = resolve(RENDERER_DIR, pathname === "/" ? "index.html" : `.${pathname}`);
  const type = CONTENT_TYPES[extname(file)];
  if (type === undefined || !file.startsWith(RENDERER_DIR + sep)) return null;
  return { type, body: await readFile(file) };
}

/** 偽のサーバーを 127.0.0.1 の空いているポートで待ち受ける。実サーバーと同じく、アプリの Origin だけを CORS で許す。 */
async function listen(fake: FakePelwayServer) {
  const server = createServer(async (request, response) => {
    if (request.headers.origin === APP_ORIGIN) response.setHeader("access-control-allow-origin", APP_ORIGIN);
    if (request.method === "OPTIONS") {
      response.setHeader("access-control-allow-methods", "GET, POST");
      response.setHeader("access-control-allow-headers", "content-type, x-pelway-member-id, x-pelway-member-kind");
      response.writeHead(204).end();
      return;
    }
    const asset = request.method === "GET" ? await readAsset(request.url ?? "/") : null;
    if (asset !== null) {
      response.writeHead(200, { "content-type": asset.type }).end(asset.body);
      return;
    }
    const body = await text(request);
    const headers = Object.entries(request.headers).flatMap(([name, value]): [string, string][] =>
      typeof value === "string" ? [[name, value]] : [],
    );
    const reply = await fake.fetch(`http://${request.headers.host}${request.url}`, {
      method: request.method ?? "GET",
      headers: Object.fromEntries(headers),
      ...(body === "" ? {} : { body }),
    });
    response.writeHead(reply.status, Object.fromEntries(reply.headers));
    response.end(await reply.text());
  });
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  return server;
}

export interface PelwayServer extends FakePelwayServer {
  /** 待ち受けをやめ、つながっている接続も切る。 */
  stop(): Promise<void>;
}

interface Fixtures {
  server: PelwayServer;
  /** フォーカスのある要素へのキー入力。Electron でもブラウザでも同じに使う。 */
  keyboard: {
    press(key: string): Promise<void>;
    /** 押したままにする。`up` の前に続けて呼ぶと、押し続けたときの繰り返しになる。 */
    down(key: string): Promise<void>;
    up(key: string): Promise<void>;
    type(text: string): Promise<void>;
  };
  /** 画面の大きさを変える。Electron では窓の中身の大きさになる。 */
  resize(width: number, height: number): Promise<void>;
}

/** 試験ごとに偽のサーバーを立て、それにつないだ画面（Electron のアプリかブラウザ）を開いてから試験を始める。 */
export const test = base.extend<Fixtures, {}, typeof config>({
  server: [
    async ({ app, browser, electron, platform }, use) => {
      const fake = createFakePelwayServer();
      const http = await listen(fake);
      const stop = async () => {
        if (!http.listening) return;
        const closed = once(http, "close");
        http.close();
        http.closeAllConnections();
        await closed;
      };
      try {
        const { port } = http.address() as AddressInfo;
        const origin = `http://127.0.0.1:${port}`;
        if (platform === "web") {
          // ブラウザには preload が無いので、画面が接続先を聞く橋だけを代わりに置く。
          await browser.addInitScript(
            ({ bridge, channel, serverUrl }) => {
              Object.assign(globalThis, {
                [bridge]: {
                  invoke: async (name: string) => {
                    if (name !== channel) throw new Error(`unexpected IPC channel: ${name}`);
                    return { serverUrl };
                  },
                  on: () => () => {},
                },
              });
            },
            { bridge: BRIDGE_GLOBAL, channel: SERVER_CONFIG_CHANNEL, serverUrl: origin },
          );
          await app.open(`${origin}/`);
        } else {
          await electron.launch({ env: { [SERVER_URL_ENV]: origin } });
        }
        await use(Object.assign(fake, { stop }));
      } finally {
        await stop();
      }
    },
    { auto: true },
  ],
  keyboard: async ({ browser, electron, platform }, use) => {
    await use(platform === "web" ? browser.keyboard : electron.keyboard);
  },
  resize: async ({ browser, electron, platform }, use) => {
    await use(async (width, height) => {
      if (platform === "web") await browser.setViewport({ width, height });
      else
        await electron.evaluate(
          ({ BrowserWindow }, size) => BrowserWindow.getAllWindows()[0]?.setContentSize(size.width, size.height),
          { width, height },
        );
    });
  },
});
