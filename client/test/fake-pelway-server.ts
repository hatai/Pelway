// Issue 327 の契約に沿った偽の Pelway サーバー。実サーバーを起動しない試験（docs/client-ui-testing.md の 1 節）で、
// 通信層と画面がワイヤに何を書いたかを確かめるために使う。保存部はデモ seed（crates/pelway-contract の
// new_demo_seeded）と同じ形。入力の検査と、応答のステータスと JSON は実サーバー
// （crates/pelway-http/src/lib.rs の handle_*・query_param*・HttpError と、crates/pelway-contract の
// store.rs の post_message）に揃える。ずれると、実サーバーなら拒まれる要求をこの上の試験が成功として通す。
import type { Channel, FetchLike, MemberKind, PostMessageRequest, StoredMessage } from "@pelway/contracts";

export const DEMO_WORKSPACE_ID = "ws-demo-01";
export const DEMO_CHANNEL_ID = "ch-demo-anken-b";

export const MEMBER_KINDS: readonly MemberKind[] = ["human", "bot", "external_agent", "external_tool"];

/** 受けた要求（1 件）。`search` は `?` つきのクエリ文字列そのもの、`rawBody` は本文そのもの。 */
export interface RecordedRequest {
  method: string;
  path: string;
  query: URLSearchParams;
  search: string;
  headers: Headers;
  /** 本文を JSON として読めた値。読めなければ null。 */
  body: unknown;
  rawBody: string | null;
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
  addMessage(
    authorId: string,
    memberKind: MemberKind,
    body: string,
    clientMsgId?: string,
    threadRoot?: string | null,
  ): StoredMessage;
}

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === "object" && value !== null && !Array.isArray(value);
const json = (status: number, value: unknown) =>
  new Response(JSON.stringify(value), { status, headers: { "content-type": "application/json" } });
// エラー応答の JSON（実サーバーの HttpError。tag = "code"）。
const badRequest = () => json(400, { code: "bad_request" });
const notFound = () => json(404, { code: "not_found" });
const methodNotAllowed = () => json(405, { code: "method_not_allowed" });

/** クエリパラメータの生の値（実サーバーの query_param）。`key=value` の形の最初の組だけで、デコードしない。 */
function queryParam(search: string, key: string): string | undefined {
  if (!search.startsWith("?")) return undefined;
  for (const pair of search.slice(1).split("&")) {
    const index = pair.indexOf("=");
    if (index !== -1 && pair.slice(0, index) === key) return pair.slice(index + 1);
  }
  return undefined;
}

/** `%XX` だけをデコードする（`+` はそのまま）。UTF-8 として無効なら undefined（実サーバーの pct_decode）。 */
function pctDecode(text: string): string | undefined {
  const bytes: number[] = [];
  for (let i = 0; i < text.length; i++) {
    const hex = text.slice(i + 1, i + 3);
    if (text[i] === "%" && /^[0-9a-f]{2}$/i.test(hex)) {
      bytes.push(Number.parseInt(hex, 16));
      i += 2;
    } else {
      bytes.push(...new TextEncoder().encode(text[i]));
    }
  }
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(new Uint8Array(bytes));
  } catch {
    return undefined;
  }
}

/** GET の表示ユーザー（実サーバーの query_param_decoded）。デコードして前後の空白を除き、空なら undefined。 */
function actorOf(request: RecordedRequest): string | undefined {
  const raw = queryParam(request.search, "actor");
  if (raw === undefined) return undefined;
  const actor = pctDecode(raw)?.trim();
  return actor ? actor : undefined;
}

/** ページ送りの引数（after_seq・before_seq・limit）。実サーバーは生の値を u64 として parse する。 */
interface PageParams {
  afterSeq: number | null;
  beforeSeq: number | null;
  limit: number | null;
}

/** 1 つでも u64 として読めない引数があれば undefined（実サーバーは 400 を返す）。 */
function pageParams(request: RecordedRequest): PageParams | undefined {
  const u64 = (key: string): number | null | undefined => {
    const raw = queryParam(request.search, key);
    if (raw === undefined) return null;
    return /^[0-9]+$/.test(raw) && BigInt(raw) <= 18_446_744_073_709_551_615n ? Number(raw) : undefined;
  };
  const afterSeq = u64("after_seq");
  const beforeSeq = u64("before_seq");
  const limit = u64("limit");
  return afterSeq === undefined || beforeSeq === undefined || limit === undefined
    ? undefined
    : { afterSeq, beforeSeq, limit };
}

/** 投稿の本文（実サーバーの PostMessageRequest）。JSON でない・オブジェクトでない・未知のフィールド・型違いは undefined。 */
function parsePostBody(rawBody: string | null): PostMessageRequest | undefined {
  if (rawBody === null) return undefined;
  let value: unknown;
  try {
    value = JSON.parse(rawBody);
  } catch {
    return undefined;
  }
  if (!isRecord(value)) return undefined;
  if (Object.keys(value).some((key) => key !== "client_msg_id" && key !== "body" && key !== "thread_root"))
    return undefined;
  const clientMsgId = value["client_msg_id"];
  const body = value["body"];
  const root = value["thread_root"];
  if (typeof clientMsgId !== "string" || typeof body !== "string") return undefined;
  if (!(root === undefined || root === null || typeof root === "string")) return undefined;
  // thread_root の省略は null（Rust の Option の None）として受ける。
  return { client_msg_id: clientMsgId, body, thread_root: root ?? null };
}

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
    threadRoot: string | null = null,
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
      thread_root: threadRoot,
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
  const channelsPath = `/v1/workspaces/${DEMO_WORKSPACE_ID}/channels`;
  const messagesPath = `/v1/channels/${DEMO_CHANNEL_ID}/messages`;
  const isChannelPath = (path: string) => /^\/v1\/channels\/[^/]+$/.test(path);
  const isMessagesPath = (path: string) => /^\/v1\/channels\/[^/]+\/messages$/.test(path);

  const listMessages = (request: RecordedRequest): Response => {
    if (actorOf(request) === undefined) return badRequest();
    const page = pageParams(request);
    if (page === undefined) return badRequest();
    // この偽サーバーにチャンネルは 1 つしか無い。ほかのチャンネル ID は実サーバーと同じ 404。
    if (request.path !== messagesPath) return notFound();
    const listed = messages.filter(
      (m) => (page.afterSeq === null || m.seq > page.afterSeq) && (page.beforeSeq === null || m.seq < page.beforeSeq),
    );
    return json(200, page.limit === null ? listed : listed.slice(0, page.limit));
  };

  const postMessage = (request: RecordedRequest): Response => {
    // ヘッダー（投稿者と種別）を先に確かめ、次に本文（実サーバーの handle_post_message の順）。
    const memberId = request.headers.get("x-pelway-member-id");
    if (memberId === null || memberId === "") return badRequest();
    const kind = request.headers.get("x-pelway-member-kind");
    if (kind === null || !(MEMBER_KINDS as readonly string[]).includes(kind)) return badRequest();
    const input = parsePostBody(request.rawBody);
    if (input === undefined) return badRequest();
    if (request.path !== messagesPath) return notFound();
    // 冪等の単位は workspace × author × client_msg_id。同じ単位の再投稿は、内容がすべて同じときだけ
    // 既存の投稿を返し、違えば 409（store.rs の post_message）。
    const existing = messages.find((m) => m.author_id === memberId && m.client_msg_id === input.client_msg_id);
    if (existing !== undefined) {
      const same =
        existing.member_kind === kind && existing.body === input.body && existing.thread_root === input.thread_root;
      return same ? json(200, existing) : json(409, { code: "conflict" });
    }
    return json(200, addMessage(memberId, kind as MemberKind, input.body, input.client_msg_id, input.thread_root));
  };

  const serve = async (request: RecordedRequest): Promise<Response> => {
    if (/^\/v1\/workspaces\/[^/]+\/channels$/.test(request.path)) {
      if (request.method !== "GET") return methodNotAllowed();
      if (actorOf(request) === undefined) return badRequest();
      // 無い workspace のチャンネル一覧は 200 の空配列（実サーバーと同じ）。
      return json(200, request.path === channelsPath ? [channel] : []);
    }
    if (isChannelPath(request.path)) {
      if (request.method !== "GET") return methodNotAllowed();
      if (actorOf(request) === undefined) return badRequest();
      return request.path === `/v1/channels/${DEMO_CHANNEL_ID}` ? json(200, channel) : notFound();
    }
    if (isMessagesPath(request.path)) {
      if (request.method === "GET") return listMessages(request);
      if (request.method === "POST") return postMessage(request);
      return methodNotAllowed();
    }
    return notFound();
  };

  const fetch: FetchLike = async (input, init) => {
    const url = new URL(input);
    const rawBody = typeof init?.body === "string" ? init.body : null;
    let body: unknown = null;
    if (rawBody !== null) {
      try {
        body = JSON.parse(rawBody);
      } catch {
        // 不正な JSON は記録では null にして、応答は serve が 400 で返す。
      }
    }
    const request: RecordedRequest = {
      method: init?.method ?? "GET",
      path: url.pathname,
      query: new URLSearchParams(url.search),
      search: url.search,
      headers: new Headers(init?.headers),
      body,
      rawBody,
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
