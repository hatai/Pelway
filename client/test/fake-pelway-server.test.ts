import { describe, expect, spyOn, test } from "bun:test";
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
const GET_ROUTES = [CHANNELS, CHANNEL, `${CHANNEL}/approvals`, `${CHANNEL}/bot-status`, MESSAGES];
const MEMBER = { "x-pelway-member-id": "m-tanaka", "x-pelway-member-kind": "human" };
const REQUEST = { client_msg_id: "c-1", body: "本文", thread_root: null };
const BAD_REQUEST = [400, { code: "bad_request" }] as const;
/** 実サーバーの要求本文の上限（`crates/pelway-http` の `MAX_BODY_BYTES`。64 KiB）。偽サーバーの定数ではなくここで固定する。 */
const MAX_BODY_BYTES = 64 * 1024;

const get = (server: FakePelwayServer, path: string) => server.fetch(`${SERVER_URL}${path}`);
const post = (server: FakePelwayServer, rawBody: string, headers: Record<string, string>) =>
  server.fetch(`${SERVER_URL}${MESSAGES}`, {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body: rawBody,
  });
const code = async (response: Response) => [response.status, await response.json()] as const;
// 成功応答は本文だけではなく、ステータスも 200 であることを確かめる（実サーバーの成功はすべて 200）。
const seqs = async (server: FakePelwayServer, query: string) => {
  const response = await get(server, `${MESSAGES}?actor=m-tanaka&${query}`);
  expect(response.status).toBe(200);
  return ((await response.json()) as { seq: number }[]).map((m) => m.seq);
};
const posted = async (response: Response) => {
  expect(response.status).toBe(200);
  return (await response.json()) as StoredMessage;
};
const utf8Length = (text: string) => new TextEncoder().encode(text).length;
/** 投稿の JSON 全体の UTF-8 のバイト長がちょうど `bytes` になる本文（上限の境界を作る）。 */
const postBodyOfBytes = (bytes: number, clientMsgId: string) => {
  const request = { client_msg_id: clientMsgId, body: "", thread_root: null };
  return JSON.stringify({ ...request, body: "x".repeat(bytes - utf8Length(JSON.stringify(request))) });
};

describe("偽の Pelway サーバー", () => {
  test("GET はどの経路でも actor が必須（デコードして White_Space を除いたあとに空だと 400）", async () => {
    const server = createFakePelwayServer();
    for (const route of GET_ROUTES) {
      expect(await code(await get(server, route))).toEqual(BAD_REQUEST);
      expect(await code(await get(server, `${route}?actor=%20`))).toEqual(BAD_REQUEST);
      expect((await get(server, `${route}?actor=m-tanaka`)).status).toBe(200);
      // 実サーバーの trim が除くのは Rust の White_Space。U+0085 だけなら空なので 400、U+FEFF は残るので 200。
      expect(await code(await get(server, `${route}?actor=%C2%85`))).toEqual(BAD_REQUEST);
      expect((await get(server, `${route}?actor=%EF%BB%BF`)).status).toBe(
        route.startsWith("/v1/channels/") ? 404 : 200,
      );
    }
    // `+` は実サーバーではデコードしない（空白にはならないので、空ではない actor として通り、参加していない人になる）。
    expect((await get(server, `${MESSAGES}?actor=+`)).status).toBe(404);
  });

  test("ページ引数は u64 として読める 10 進数（先頭に + を 1 つ付けてもよい）で、それ以外は 400", async () => {
    const server = createFakePelwayServer();
    const bad = [
      "limit=-1",
      "limit=1e1",
      "limit=0x2",
      "limit=1.5",
      "limit=",
      "limit=++1",
      "limit=+",
      "after_seq=",
      "before_seq=x",
    ];
    for (const query of bad) {
      expect(await code(await get(server, `${MESSAGES}?actor=m-tanaka&${query}`))).toEqual(BAD_REQUEST);
    }
    expect(await seqs(server, "limit=2")).toEqual([1, 2]);
    expect(await seqs(server, "limit=2&after_seq=2")).toEqual([3]);
    expect(await seqs(server, "limit=0")).toEqual([]);
    expect(await seqs(server, "before_seq=3")).toEqual([1, 2]);
    expect(await seqs(server, "limit=18446744073709551615")).toEqual([1, 2, 3]);
    // Rust の parse::<u64>() は先頭の + を 1 つ受ける。3 つの引数とも同じ入力を受け、ページの内容も同じ。
    expect(await seqs(server, "limit=+1")).toEqual([1]);
    expect(await seqs(server, "after_seq=+2")).toEqual([3]);
    expect(await seqs(server, "before_seq=+3")).toEqual([1, 2]);
    expect(await seqs(server, "limit=+0")).toEqual([]);
  });

  test("無いチャンネルは 404、無い workspace のチャンネル一覧は 200 の空配列、経路に無いメソッドは 405", async () => {
    const server = createFakePelwayServer();
    expect(await code(await get(server, "/v1/channels/ch-other?actor=m-tanaka"))).toEqual([404, { code: "not_found" }]);
    expect(await code(await get(server, "/v1/channels/ch-other/messages?actor=m-tanaka"))).toEqual([
      404,
      { code: "not_found" },
    ]);
    for (const path of ["/v1/channels/ch-other/bot-status?actor=m-tanaka", `${CHANNEL}/bot-status?actor=m-outsider`]) {
      expect(await code(await get(server, path))).toEqual([404, { code: "not_found" }]);
    }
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

  test("参加していない人には、チャンネルの経路はどれも無いチャンネルと同じ 404 で、投稿も保存しない", async () => {
    const server = createFakePelwayServer();
    const absent = [404, { code: "not_found" }] as const;
    for (const route of GET_ROUTES.filter((path) => path.startsWith("/v1/channels/"))) {
      expect(await code(await get(server, `${route}?actor=m-outsider`))).toEqual(absent);
    }
    expect(await code(await get(server, `${CHANNELS}?actor=m-outsider`))).toEqual([200, []]);
    const outsider = { ...MEMBER, "x-pelway-member-id": "m-outsider" };
    expect(await code(await post(server, JSON.stringify(REQUEST), outsider))).toEqual(absent);
    expect(server.messages).toHaveLength(3);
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

  test("POST の本文は 64 KiB まで。超えたら本文を解析も保持もせずに 413 を返し、保存しない", async () => {
    const server = createFakePelwayServer();
    const atLimit = postBodyOfBytes(MAX_BODY_BYTES, "c-limit");
    expect(utf8Length(atLimit)).toBe(MAX_BODY_BYTES);
    expect((await posted(await post(server, atLimit, MEMBER))).client_msg_id).toBe("c-limit");

    // 上限を超える投稿には別の client_msg_id を使い、冪等の照合（409）ではなく保存して 200 を返す筋を見えるようにする。
    const tooLarge = [413, { code: "payload_too_large" }] as const;
    const over = postBodyOfBytes(MAX_BODY_BYTES + 1, "c-over");
    const parse = spyOn(JSON, "parse");
    expect(await code(await post(server, over, MEMBER))).toEqual(tooLarge);
    // 実サーバーは本文を読む前に Content-Length で判定する。偽サーバーも上限を超えた本文は解析も保持もしない。
    expect(parse).not.toHaveBeenCalledWith(over);
    parse.mockRestore();
    // ヘッダーが欠けていても 400 ではなく 413。
    expect(await code(await post(server, over, {}))).toEqual(tooLarge);
    // 上限は文字数ではなく UTF-8 のバイト長で数える（「あ」は 3 バイト）。
    const multibyte = JSON.stringify({ client_msg_id: "c-wide", body: "あ".repeat(22_000), thread_root: null });
    expect(multibyte.length).toBeLessThan(MAX_BODY_BYTES);
    expect(utf8Length(multibyte)).toBeGreaterThan(MAX_BODY_BYTES);
    expect(await code(await post(server, multibyte, MEMBER))).toEqual(tooLarge);
    // 上限を超えた 3 要求は要求履歴に残らない。残るのは上限ちょうどの 1 件だけ。
    expect(server.requests).toHaveLength(1);
    expect(server.messages).toHaveLength(4);
  });

  test("POST の本文の値が入れ子（オブジェクトや配列）なら 400 で保存しない。64 KiB までの深い入れ子でも fetch は例外にならない", async () => {
    const server = createFakePelwayServer();
    const nest = (depth: number) => `${"[".repeat(depth)}${"]".repeat(depth)}`;
    const bad = [
      '{"client_msg_id":"c-1","body":{"body":"x"},"thread_root":null}',
      '{"client_msg_id":"c-1","body":"本文","thread_root":["msg-1"]}',
      '{"client_msg_id":["c-1"],"body":"本文","thread_root":null}',
      `{"client_msg_id":"c-1","body":${nest(32_700)}}`,
      `{"client_msg_id":"c-1","body":"本文","thread_root":${nest(32_700)}}`,
    ];
    for (const rawBody of bad) {
      expect(utf8Length(rawBody)).toBeLessThanOrEqual(MAX_BODY_BYTES);
      expect(await code(await post(server, rawBody, MEMBER))).toEqual(BAD_REQUEST);
    }
    expect(server.messages).toHaveLength(3);
    // 値の文字列に括弧があっても入れ子ではない。
    const withBrackets = await post(server, '{"client_msg_id":"c-2","body":"[[[x]]]","thread_root":null}', MEMBER);
    expect((await posted(withBrackets)).body).toBe("[[[x]]]");
  });

  test("POST の本文に同じフィールドが複数回あるか、対にならないサロゲートのエスケープがあるときは 400 で保存しない", async () => {
    const server = createFakePelwayServer();
    const bad = [
      '{"client_msg_id":"c-1","body":"前","body":"後","thread_root":null}',
      '{"client_msg_id":"c-1","client_msg_id":"c-2","body":"本文","thread_root":null}',
      '{"client_msg_id":"c-1","body":"本文","thread_root":null,"thread_root":null}',
      '{"client_msg_id":"c-1","\\u0062ody":"前","body":"後","thread_root":null}',
      String.raw`{"client_msg_id":"c-1","body":"\uD83C\uFFFF","thread_root":null}`,
      String.raw`{"client_msg_id":"c-1","body":"\uDC00","thread_root":null}`,
      String.raw`{"client_msg_id":"c-1","body":"末尾\uD83C","thread_root":null}`,
      String.raw`{"client_msg_id":"\uD83C","body":"本文","thread_root":null}`,
      String.raw`{"client_msg_id":"c-1","body":"本文","thread_root":"\uD83C"}`,
    ];
    for (const rawBody of bad) {
      expect(await code(await post(server, rawBody, MEMBER))).toEqual(BAD_REQUEST);
    }
    expect(server.messages).toHaveLength(3);
    // 対になったサロゲートと、エスケープされたバックスラッシュのあとの "u" は正当な文字列。
    const pair = await posted(
      await post(server, String.raw`{"client_msg_id":"c-3","body":"\uD83C\uDC00","thread_root":null}`, MEMBER),
    );
    expect(pair.body).toBe(String.fromCodePoint(0x1f000));
    const literal = await posted(
      await post(server, String.raw`{"client_msg_id":"c-4","body":"\\uD83C","thread_root":null}`, MEMBER),
    );
    expect(literal.body).toBe(String.raw`\uD83C`);
    // JS の文字列に生で入った対にならないサロゲートは、ワイヤでは U+FFFD に置き換わるので実サーバーは受け付ける。
    const replaced = await posted(await post(server, '{"client_msg_id":"c-5","body":"a\uD800b"}', MEMBER));
    expect(replaced.body).toBe("a\uFFFDb");
    expect(server.messages).toHaveLength(6);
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

describe("担当変更と引き継ぎ欄（#335）", () => {
  const change = (server: ReturnType<typeof createFakePelwayServer>, actor: string, kind: string, to: string) =>
    server.fetch(`${SERVER_URL}/v1/approvals/card-1/assignee`, {
      method: "POST",
      headers: { "x-pelway-member-id": actor, "x-pelway-member-kind": kind },
      body: JSON.stringify({ card_id: "card-1", to }),
    });

  test.each([
    { actor: "m-tanaka", kind: "bot", to: "m-sato", status: 403, code: "not_human" },
    { actor: "m-sato", kind: "human", to: "m-sato", status: 409, code: "not_current_assignee" },
    { actor: "m-tanaka", kind: "human", to: "m-tanaka", status: 422, code: "same_assignee" },
    { actor: "m-tanaka", kind: "human", to: "m-hal", status: 422, code: "invalid_assignee" },
  ])("実サーバーと同じ理由で断り、担当を変えない（$code）", async ({ actor, kind, to, status, code }) => {
    const server = createFakePelwayServer();
    server.addCard("card-1", "本文");
    const reply = await change(server, actor, kind, to);
    expect(reply.status).toBe(status);
    expect(await reply.json()).toMatchObject({ code });
    expect(server.assigneeChanges.size).toBe(0);
  });
});
