// Issue 327 の契約（GET はクエリ actor が必須・変更系は合成ヘッダー・client_msg_id で冪等）に沿った
// 偽の Pelway サーバー。実サーバーを起動しない試験（docs/client-ui-testing.md の 1 節）で、通信層と画面が
// ワイヤに何を書いたかを確かめるために使う。保存部はデモ seed（crates/pelway-contract の new_demo_seeded）と同じ形。
import type { Channel, FetchLike, MemberKind, PostMessageRequest, StoredMessage } from "@pelway/contracts";

export const DEMO_WORKSPACE_ID = "ws-demo-01";
export const DEMO_CHANNEL_ID = "ch-demo-anken-b";

export const MEMBER_KINDS: readonly MemberKind[] = ["human", "bot", "external_agent", "external_tool"];

/** 偽のサーバーが受けた要求（1 件）。 */
export interface RecordedRequest {
  method: string;
  path: string;
  query: URLSearchParams;
  headers: Headers;
  body: unknown;
}

/**
 * 応答を差し替える関数（障害の再現）。throw すると fetch の拒否（接続失敗）になる。
 * 第 2 引数は通常の応答を返す関数で、一部の要求だけを差し替え、残りは通常どおりにしたいときに使う。
 */
export type Responder = (
  request: RecordedRequest,
  serve: (request: RecordedRequest) => Promise<Response>,
) => Response | Promise<Response>;

export interface FakePelwayServer {
  fetch: FetchLike;
  /** 受けた要求の記録（受けた順）。 */
  requests: RecordedRequest[];
  channel: Channel;
  messages: StoredMessage[];
  /** null なら通常の応答。セットしたらすべての要求にこの関数の応答を返す。 */
  responder: Responder | null;
  /** ほかのクライアント（別ユーザー）の投稿相当を保存部に足す。clientMsgId は冪等キーを再現するときに渡す。 */
  addMessage(authorId: string, memberKind: MemberKind, body: string, clientMsgId?: string): StoredMessage;
}

const json = (status: number, value: unknown) =>
  new Response(JSON.stringify(value), { status, headers: { "content-type": "application/json" } });

export function createFakePelwayServer(): FakePelwayServer {
  const channel: Channel = {
    workspace_id: DEMO_WORKSPACE_ID,
    channel_id: DEMO_CHANNEL_ID,
    name: "案件B",
    members: [
      { member_id: "m-tanaka", display_name: "田中", member_kind: "human" },
      { member_id: "m-yamamoto", display_name: "山本", member_kind: "human" },
      { member_id: "m-sato", display_name: "佐藤", member_kind: "human" },
      { member_id: "m-hal", display_name: "ハル", member_kind: "bot" },
    ],
  };
  const messages: StoredMessage[] = [];
  let nextSeq = 1;
  let nextId = 1;

  const addMessage = (
    authorId: string,
    memberKind: MemberKind,
    body: string,
    clientMsgId: string | null = null,
  ): StoredMessage => {
    const message: StoredMessage = {
      message_id: `msg-${nextId++}`,
      workspace_id: DEMO_WORKSPACE_ID,
      channel_id: DEMO_CHANNEL_ID,
      seq: nextSeq++,
      author_id: authorId,
      member_kind: memberKind,
      purpose_id: "p01",
      body,
      thread_root: null,
      ...(clientMsgId === null ? {} : { client_msg_id: clientMsgId }),
      created_at: 1_700_000_000_000 + nextSeq,
    };
    messages.push(message);
    return message;
  };
  const history: [string, string][] = [
    ["m-tanaka", "案件B、顧客から納期延長の相談が来ています"],
    ["m-sato", "対応方針を次のミーティングで決めましょう"],
    ["m-yamamoto", "了解です。資料を確認しておきます"],
  ];
  for (const [author, body] of history) addMessage(author, "human", body);

  const requests: RecordedRequest[] = [];
  const responder: { current: Responder | null } = { current: null };

  const serve = async (request: RecordedRequest): Promise<Response> => {
    const actor = request.query.get("actor");
    const requireActor = (): Response | null =>
      actor === null || actor === "" ? json(400, { error: "bad_request" }) : null;
    const messagesPath = `/v1/channels/${DEMO_CHANNEL_ID}/messages`;
    if (request.method === "GET" && request.path === `/v1/workspaces/${DEMO_WORKSPACE_ID}/channels`) {
      return requireActor() ?? json(200, [channel]);
    }
    if (request.method === "GET" && request.path === `/v1/channels/${DEMO_CHANNEL_ID}`) {
      return requireActor() ?? json(200, channel);
    }
    if (request.path === messagesPath) {
      if (request.method === "GET") {
        // GET は actor が必須（POST は合成ヘッダーで投稿者を名乗る）。
        const bad = requireActor();
        if (bad !== null) return bad;
        const limit = Number(request.query.get("limit") ?? "NaN");
        const after = Number(request.query.get("after_seq") ?? "NaN");
        if (
          (request.query.has("limit") && Number.isNaN(limit)) ||
          (request.query.has("after_seq") && Number.isNaN(after))
        ) {
          return json(400, { error: "bad_request" });
        }
        const afterSeq = request.query.has("after_seq") ? after : -1;
        return json(
          200,
          messages.filter((m) => m.seq > afterSeq).slice(0, request.query.has("limit") ? limit : Infinity),
        );
      }
      if (request.method === "POST") {
        const memberId = request.headers.get("x-pelway-member-id");
        const kind = request.headers.get("x-pelway-member-kind");
        if (memberId === null || memberId === "" || kind === null || !MEMBER_KINDS.includes(kind as MemberKind)) {
          return json(400, { error: "bad_request" });
        }
        const body = request.body as Partial<PostMessageRequest> | null;
        if (
          body === null ||
          typeof body !== "object" ||
          typeof body.client_msg_id !== "string" ||
          typeof body.body !== "string" ||
          !("thread_root" in body) ||
          (body.thread_root !== null && typeof body.thread_root !== "string")
        ) {
          return json(400, { error: "bad_request" });
        }
        // 冪等の単位は workspace × author × client_msg_id（04 §2）。同じ ID で本文が違えば 409。
        const existing = messages.find((m) => m.client_msg_id === body.client_msg_id && m.author_id === memberId);
        if (existing !== undefined) {
          return existing.body === body.body ? json(200, existing) : json(409, { error: "conflict" });
        }
        return json(200, addMessage(memberId, kind as MemberKind, body.body, body.client_msg_id));
      }
    }
    return json(404, { error: "not_found" });
  };

  const fetch: FetchLike = async (input, init) => {
    const url = new URL(input);
    const rawBody = init?.body;
    const request: RecordedRequest = {
      method: init?.method ?? "GET",
      path: url.pathname,
      // bun の型では url.searchParams（node:url）に toJSON が無いので、global の URLSearchParams で作り直す。
      query: new URLSearchParams(url.search),
      headers: new Headers(init?.headers),
      body: typeof rawBody === "string" ? JSON.parse(rawBody) : null,
    };
    requests.push(request);
    return responder.current === null ? serve(request) : responder.current(request, serve);
  };

  return {
    fetch,
    requests,
    channel,
    messages,
    get responder() {
      return responder.current;
    },
    set responder(value: Responder | null) {
      responder.current = value;
    },
    addMessage,
  };
}
