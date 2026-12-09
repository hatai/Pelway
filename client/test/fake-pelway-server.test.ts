import { describe, expect, test } from "bun:test";
import {
  DEMO_CHANNEL_ID,
  DEMO_WORKSPACE_ID,
  createFakePelwayServer,
  type FakePelwayServer,
} from "./fake-pelway-server";

// 偽のサーバー自身が Issue 327 の契約どおりに応じることを確かめる。通信層と画面の試験はこの上で動く。
const SERVER_URL = "http://127.0.0.1:8787";
const CHANNELS = `/v1/workspaces/${DEMO_WORKSPACE_ID}/channels`;
const MESSAGES = `/v1/channels/${DEMO_CHANNEL_ID}/messages`;
const MEMBER = { "x-pelway-member-id": "m-tanaka", "x-pelway-member-kind": "human" };
const REQUEST = { client_msg_id: "c-1", body: "本文", thread_root: null };

const get = (server: FakePelwayServer, path: string) => server.fetch(`${SERVER_URL}${path}`);
const post = (server: FakePelwayServer, body: object, headers: Record<string, string>) =>
  server.fetch(`${SERVER_URL}${MESSAGES}`, {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body: JSON.stringify(body),
  });

describe("偽の Pelway サーバー", () => {
  test("GET はクエリ actor が必須", async () => {
    const server = createFakePelwayServer();
    expect((await get(server, CHANNELS)).status).toBe(400);
    expect((await get(server, `${CHANNELS}?actor=m-tanaka`)).status).toBe(200);
    expect((await get(server, `${MESSAGES}?actor=m-tanaka`)).status).toBe(200);
  });

  test("POST は合成ヘッダーが両方必須で、クエリ actor は要求しない", async () => {
    const server = createFakePelwayServer();
    expect((await post(server, REQUEST, {})).status).toBe(400);
    expect((await post(server, REQUEST, { "x-pelway-member-id": "m-tanaka" })).status).toBe(400);
    expect((await post(server, REQUEST, MEMBER)).status).toBe(200);
    expect(server.messages.at(-1)?.author_id).toBe("m-tanaka");
  });

  test("同じ投稿者・同じ client_msg_id の再投稿は同じメッセージを返し、本文が違えば 409", async () => {
    const server = createFakePelwayServer();
    const first = (await (await post(server, REQUEST, MEMBER)).json()) as { message_id: string };
    const again = (await (await post(server, REQUEST, MEMBER)).json()) as { message_id: string };
    expect(again.message_id).toBe(first.message_id);
    expect(server.messages.filter((m) => m.client_msg_id === "c-1")).toHaveLength(1);
    expect((await post(server, { ...REQUEST, body: "別の本文" }, MEMBER)).status).toBe(409);
  });

  test("GET messages は limit と after_seq でページ送りする", async () => {
    const server = createFakePelwayServer();
    const seqs = async (query: string) =>
      ((await (await get(server, `${MESSAGES}?actor=m-tanaka&${query}`)).json()) as { seq: number }[]).map(
        (m) => m.seq,
      );
    expect(await seqs("limit=2")).toEqual([1, 2]);
    expect(await seqs("limit=2&after_seq=2")).toEqual([3]);
  });

  test("受けた要求をメソッド・パス・クエリ・ヘッダー・本文つきで記録する", async () => {
    const server = createFakePelwayServer();
    await get(server, `${MESSAGES}?actor=m-tanaka&limit=2`);
    await post(server, REQUEST, MEMBER);
    expect(server.requests.map((r) => [r.method, r.path])).toEqual([
      ["GET", MESSAGES],
      ["POST", MESSAGES],
    ]);
    expect(server.requests[0]?.query.get("limit")).toBe("2");
    expect(server.requests[1]?.headers.get("x-pelway-member-kind")).toBe("human");
    expect(server.requests[1]?.body).toEqual(REQUEST);
  });
});
