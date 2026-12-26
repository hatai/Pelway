import { once } from "node:events";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { text } from "node:stream/consumers";
import { test as base } from "@e2e-dev/electron";
import { createFakePelwayServer, type FakePelwayServer } from "../../../test/fake-pelway-server";
import { SERVER_URL_ENV } from "../src/main/server-config";

/** ビルドしたアプリの画面の Origin（`src/main/security.ts` の `APP_ORIGIN`）。 */
const APP_ORIGIN = "pelway://app";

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

/** 試験ごとに偽のサーバーを立て、それにつないだアプリを起動してから試験を始める。 */
export const test = base.extend<{ server: PelwayServer }>({
  server: [
    async ({ electron }, use) => {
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
        await electron.launch({ env: { [SERVER_URL_ENV]: `http://127.0.0.1:${port}` } });
        await use(Object.assign(fake, { stop }));
      } finally {
        await stop();
      }
    },
    { auto: true },
  ],
});
