import { describe, expect, test } from "bun:test";
import type { StoredMessage } from "@pelway/contracts";
import {
  DEMO_CHANNEL_ID,
  DEMO_WORKSPACE_ID,
  createFakePelwayServer,
  type FakePelwayServer,
} from "./fake-pelway-server";

// 偽のサーバー自身が、実サーバー（crates/pelway-http の handle_* と store.rs の post_message）と同じ検査・
// 応答をすることを確かめる。通信層と画面の試験はこの上で動くので、ここが緩いと実サーバーなら拒まれる
// 要求が後の試験で成功として通る。
const SERVER_URL = "http://127.0.0.1:8787";
const CHANNELS = `/v1/workspaces/${DEMO_WORKSPACE_ID}/channels`;
const CHANNEL = `/v1/channels/${DEMO_CHANNEL_ID}`;
const MESSAGES = `${CHANNEL}/messages`;
const GET_ROUTES = [CHANNELS, CHANNEL, MESSAGES];
const MEMBER = { "x-pelway-member-id": "m-tanaka", "x-pelway-member-kind": "human" };
const REQUEST = { client_msg_id: "c-1", body: "本文", thread_root: null };
const BAD_REQUEST = [400, { code: "bad_request" }] as const;

const get = (server: FakePelwayServer, path: string) => server.fetch(`${SERVER_URL}${path}`);
const post = (server: FakePelwayServer, rawBody: string, headers: Record<string, string>) =>
  server.fetch(`${SERVER_URL}${MESSAGES}`, {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body: rawBody,
  });
const code = async (response: Response) => [response.status, await response.json()] as const;
const seqs = async (server: FakePelwayServer, query: string) =>
  ((await (await get(server, `${MESSAGES}?actor=m-tanaka&${query}`)).json()) as { seq: number }[]).map((m) => m.seq);
const posted = async (response: Response) => (await response.json()) as StoredMessage;

describe("偽の Pelway サーバー", () => {
  test("GET はどの経路でも actor が必須（デコードして空白を除いたあとに空だと 400）", async () => {
    const server = createFakePelwayServer();
    for (const route of GET_ROUTES) {
      expect(await code(await get(server, route))).toEqual(BAD_REQUEST);
      expect(await code(await get(server, `${route}?actor=%20`))).toEqual(BAD_REQUEST);
      expect((await get(server, `${route}?actor=m-tanaka`)).status).toBe(200);
    }
    // `+` は実サーバーではデコードしない（空白にはならないので、空ではない actor として通る）。
    expect((await get(server, `${MESSAGES}?actor=+`)).status).toBe(200);
  });

  test("ページ引数は u64（10 進の数字だけ）で、それ以外は 400", async () => {
    const server = createFakePelwayServer();
    const bad = ["limit=-1", "limit=1e1", "limit=0x2", "limit=1.5", "limit=", "limit=+1", "after_seq=", "before_seq=x"];
    for (const query of bad) {
      expect(await code(await get(server, `${MESSAGES}?actor=m-tanaka&${query}`))).toEqual(BAD_REQUEST);
    }
    expect(await seqs(server, "limit=2")).toEqual([1, 2]);
    expect(await seqs(server, "limit=2&after_seq=2")).toEqual([3]);
    expect(await seqs(server, "limit=0")).toEqual([]);
    expect(await seqs(server, "before_seq=3")).toEqual([1, 2]);
    expect(await seqs(server, "limit=18446744073709551615")).toEqual([1, 2, 3]);
  });

  test("無いチャンネルは 404、無い workspace のチャンネル一覧は 200 の空配列、経路に無いメソッドは 405", async () => {
    const server = createFakePelwayServer();
    expect(await code(await get(server, "/v1/channels/ch-other?actor=m-tanaka"))).toEqual([404, { code: "not_found" }]);
    expect(await code(await get(server, "/v1/channels/ch-other/messages?actor=m-tanaka"))).toEqual([
      404,
      { code: "not_found" },
    ]);
    expect(await code(await get(server, "/v1/workspaces/ws-other/channels?actor=m-tanaka"))).toEqual([200, []]);
    expect(await code(await get(server, "/v1/unknown?actor=m-tanaka"))).toEqual([404, { code: "not_found" }]);
    for (const [route, method] of [
      [CHANNELS, "POST"],
      [CHANNEL, "POST"],
      [MESSAGES, "PUT"],
    ] as const) {
      expect(await code(await server.fetch(`${SERVER_URL}${route}`, { method }))).toEqual([
        405,
        { code: "method_not_allowed" },
      ]);
    }
  });

  test("POST は合成ヘッダーが両方必須で、種別は 4 値のどれか。クエリ actor は要求しない", async () => {
    const server = createFakePelwayServer();
    const body = JSON.stringify(REQUEST);
    expect(await code(await post(server, body, {}))).toEqual(BAD_REQUEST);
    expect(await code(await post(server, body, { "x-pelway-member-id": "m-tanaka" }))).toEqual(BAD_REQUEST);
    expect(await code(await post(server, body, { ...MEMBER, "x-pelway-member-kind": "robot" }))).toEqual(BAD_REQUEST);
    expect(await code(await post(server, body, { ...MEMBER, "x-pelway-member-id": "" }))).toEqual(BAD_REQUEST);
    expect(server.messages).toHaveLength(3);
    const stored = await posted(await post(server, body, MEMBER));
    expect(stored.author_id).toBe("m-tanaka");
    expect(stored.member_kind).toBe("human");
    expect(server.requests.at(-1)?.search).toBe("");
  });

  test("POST の本文は実契約どおり: 未知のフィールド・不正 JSON・型違いは 400 応答。thread_root の省略は null", async () => {
    const server = createFakePelwayServer();
    const bad = [
      JSON.stringify({ ...REQUEST, extra: 1 }),
      "{not json",
      JSON.stringify({ client_msg_id: 1, body: "本文", thread_root: null }),
      JSON.stringify(["x"]),
    ];
    for (const rawBody of bad) {
      // 不正な JSON でも fetch は拒否されず、実サーバーと同じ 400 応答になる。
      expect(await code(await post(server, rawBody, MEMBER))).toEqual(BAD_REQUEST);
    }
    expect(server.messages).toHaveLength(3);
    const stored = await posted(await post(server, JSON.stringify({ client_msg_id: "c-2", body: "返信" }), MEMBER));
    expect(stored.client_msg_id).toBe("c-2");
    expect(stored.thread_root).toBeNull();
  });

  test("thread_root を保存し、同じ投稿者・ID の再投稿は内容がすべて同じときだけ既存を返す", async () => {
    const server = createFakePelwayServer();
    const withRoot = JSON.stringify({ ...REQUEST, thread_root: "msg-1" });
    const first = await posted(await post(server, withRoot, MEMBER));
    expect(first.thread_root).toBe("msg-1");
    expect(server.messages.find((m) => m.message_id === first.message_id)?.thread_root).toBe("msg-1");
    expect((await posted(await post(server, withRoot, MEMBER))).message_id).toBe(first.message_id);

    const changed = [
      [JSON.stringify({ ...REQUEST, thread_root: null }), MEMBER],
      [JSON.stringify({ ...REQUEST, thread_root: "msg-2" }), MEMBER],
      [JSON.stringify({ ...REQUEST, thread_root: "msg-1", body: "別の本文" }), MEMBER],
      [withRoot, { ...MEMBER, "x-pelway-member-kind": "bot" }],
    ] as const;
    for (const [rawBody, headers] of changed) {
      expect(await code(await post(server, rawBody, headers))).toEqual([409, { code: "conflict" }]);
    }
    expect(server.messages.filter((m) => m.client_msg_id === "c-1")).toHaveLength(1);
  });

  test("受けた要求をメソッド・パス・クエリ・ヘッダー・本文つきで記録する", async () => {
    const server = createFakePelwayServer();
    await get(server, `${MESSAGES}?actor=m-tanaka&limit=2`);
    await post(server, JSON.stringify(REQUEST), MEMBER);
    expect(server.requests.map((r) => [r.method, r.path])).toEqual([
      ["GET", MESSAGES],
      ["POST", MESSAGES],
    ]);
    expect(server.requests[0]?.query.get("limit")).toBe("2");
    expect(server.requests[1]?.headers.get("x-pelway-member-kind")).toBe("human");
    expect(server.requests[1]?.body).toEqual(REQUEST);
    expect(server.requests[1]?.rawBody).toBe(JSON.stringify(REQUEST));
  });
});
