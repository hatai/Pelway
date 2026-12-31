// Issue 327（会話）・328（判断待ち）・332（承認カード）・335（担当変更と引き継ぎ欄）の契約に沿った偽の Pelway サーバー。実サーバーを起動しない試験（docs/client-ui-testing.md の 1 節）で、
// 通信層と画面がワイヤに何を書いたかを確かめるために使う。保存部はデモ seed（crates/pelway-contract の
// new_demo_seeded）と同じ形。入力の検査と、応答のステータスと JSON は実サーバー
// （crates/pelway-http/src/lib.rs の read_request・handle_*・query_param*・HttpError と、crates/pelway-contract の
// decision.rs（同じ動きの DecisionBoard を使う）・store.rs の post_message・assignee.rs、ledger.rs の revise_body・approve・confirm_outcome）に揃える。ずれると、実サーバーなら拒まれる要求をこの上の試験が成功として通す。
// E2E はこのファイルを Node で動かすので、Bun の API は使わない。
import { createHash } from "node:crypto";
import type {
  ApprovalCard,
  ApproveOutcome,
  ApproveRequest,
  AssigneeChange,
  AssigneeError,
  Channel,
  ChannelListing,
  ConfirmOutcomeRequest,
  DecideRequest,
  DecisionCard,
  DecisionError,
  DecisionOutcome,
  FetchLike,
  Handover,
  LlmMode,
  MemberKind,
  OutcomeConfirmation,
  PostMessageRequest,
  ReviseRequest,
  SendResult,
  SendRoute,
  StoredMessage,
} from "@pelway/contracts";
import { DecisionBoard } from "../packages/core/src/decision";

export const DEMO_WORKSPACE_ID = "ws-demo-01";
export const DEMO_CHANNEL_ID = "ch-demo-anken-b";

const MEMBER_KINDS: readonly MemberKind[] = ["human", "bot", "external_agent", "external_tool"];

/** 要求本文の上限（UTF-8 のバイト長）。実サーバーの `MAX_BODY_BYTES`（64 KiB）と同じ。超えたら本文を読まずに 413。 */
const MAX_BODY_BYTES = 64 * 1024;
const MAX_U64 = 18_446_744_073_709_551_615n;

/** 受けた要求（1 件）。`search` は `?` つきのクエリ文字列そのもの。 */
export interface RecordedRequest {
  method: string;
  path: string;
  query: URLSearchParams;
  search: string;
  headers: Headers;
  /** 本文を JSON として読めた値。読めなければ null。 */
  body: unknown;
  /** ワイヤに乗る本文（渡された文字列を UTF-8 で符号化したもの）。本文がなければ null。 */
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
  /** 台帳の承認カード。 */
  cards: Map<string, ApprovalCard>;
  /** 承認したときの送り方。既定は疑似送信。 */
  sendRoute: SendRoute;
  /** 疑似送信でないときに、提供元から返ることにする結果。 */
  mailResult: SendResult;
  /** AI Bot の応答の出どころ。既定は LLM。 */
  llmMode: LlmMode;
  /** AI Bot が案か下書きを作っている依頼の数。 */
  botWorking: number;
  /** 送信した宛先と本文（送った順）。 */
  sends: { recipient: string; body: string }[];
  /** 田中の依頼で runner が作る、山本が承認者のメールのカードを足す。 */
  addCard(cardId: string, body: string): ApprovalCard;
  /** 担当変更の記録（カードごと、古い順）。 */
  assigneeChanges: Map<string, AssigneeChange[]>;
  /** 田中の依頼で runner が作る、山本が決定者の判断待ちを足す。 */
  addDecision(question: string, optionA: string, optionB: string): DecisionCard;
}

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === "object" && value !== null && !Array.isArray(value);
const json = (status: number, value: unknown) =>
  new Response(JSON.stringify(value), { status, headers: { "content-type": "application/json" } });
// エラー応答の JSON（実サーバーの HttpError。tag = "code"）。
const badRequest = () => json(400, { code: "bad_request" });
const notFound = () => json(404, { code: "not_found" });
const methodNotAllowed = () => json(405, { code: "method_not_allowed" });
const payloadTooLarge = () => json(413, { code: "payload_too_large" });
const utf8Bytes = (text: string) => new TextEncoder().encode(text);
/**
 * UTF-8 でのバイト長が `limit` を超えるか。バイト列は作らず、超えた時点で打ち切る。
 * 生の対にならないサロゲートはワイヤで U+FFFD に置き換わるので、3 バイトと数える。
 */
function utf8LengthExceeds(text: string, limit: number): boolean {
  let bytes = 0;
  for (const char of text) {
    const point = char.codePointAt(0) ?? 0;
    bytes += point < 0x80 ? 1 : point < 0x800 ? 2 : point < 0x10000 ? 3 : 4;
    if (bytes > limit) return true;
  }
  return false;
}

/**
 * 渡された文字列を、ワイヤに乗る本文に戻す。fetch は本文の文字列を UTF-8 で符号化して送り、そのとき生の
 * 対にならないサロゲートは U+FFFD に置き換わる。実サーバーは置き換わった本文を受け取るので、偽サーバーも同じにする。
 * 先頭の BOM は実サーバーに届くので残す（TextDecoder の既定は落とす）。
 */
const toWireBody = (text: string) => new TextDecoder("utf-8", { ignoreBOM: true }).decode(utf8Bytes(text));

/** クエリパラメータの生の値（実サーバーの query_param）。`key=value` の形の最初の組だけで、デコードしない。 */
function queryParam(search: string, key: string): string | undefined {
  if (!search.startsWith("?")) return undefined;
  for (const pair of search.slice(1).split("&")) {
    const index = pair.indexOf("=");
    if (index !== -1 && pair.slice(0, index) === key) return pair.slice(index + 1);
  }
  return undefined;
}

/**
 * `%XX` だけをデコードする（`+` はそのまま）。UTF-8 として無効なら undefined（実サーバーの pct_decode）。
 * 先頭の BOM（U+FEFF）も残す。実サーバーの `String::from_utf8` は残すが、TextDecoder の既定は落とす。
 */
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
    return new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(new Uint8Array(bytes));
  } catch {
    return undefined;
  }
}

// 実サーバーの `query_param_decoded` はデコードした値の前後を Rust の `str::trim` で除め、空なら 400 を返す。
// 前後を除いて空になるのは、全体が White_Space のときだけ。集合は `@pelway/core` の `rust-whitespace.ts`
// （`isRustWhitespaceOnly`）と同じ字面をここに置く（index から出ていないため）。ECMAScript の `trim()` とは
// U+0085（Rust だけが除く）と U+FEFF（ECMAScript だけが除く）の 2 文字の扱いが違う。
const RUST_WHITESPACE_ONLY = new RegExp(
  String.raw`^[\u0009-\u000D\u0020\u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]*$`,
  "u",
);

/** GET の表示ユーザー（実サーバーの query_param_decoded）。デコードして前後の White_Space を除いたあと空なら undefined。 */
function actorOf(request: RecordedRequest): string | undefined {
  const raw = queryParam(request.search, "actor");
  if (raw === undefined) return undefined;
  const actor = pctDecode(raw);
  return actor === undefined || RUST_WHITESPACE_ONLY.test(actor) ? undefined : actor;
}

/** ページ送りの引数（after_seq・before_seq・limit）。実サーバーは生の値を u64 として parse する。 */
interface PageParams {
  afterSeq: number | null;
  beforeSeq: number | null;
  limit: number | null;
}

/**
 * 1 つでも u64 として読めない引数があれば undefined（実サーバーは 400 を返す）。
 * 読み方は Rust の `str::parse::<u64>()` と同じ: 先頭に `+` を 1 つ付けてよい。空白・小数・符号の `-` は読めない。
 */
function pageParams(request: RecordedRequest): PageParams | undefined {
  const u64 = (key: string): number | null | undefined => {
    const raw = queryParam(request.search, key);
    if (raw === undefined) return null;
    // BigInt は "0x2" や "" も読めるので、先に字面を 10 進数に絞る。
    return /^\+?[0-9]+$/.test(raw) && BigInt(raw) <= MAX_U64 ? Number(raw) : undefined;
  };
  const afterSeq = u64("after_seq");
  const beforeSeq = u64("before_seq");
  const limit = u64("limit");
  return afterSeq === undefined || beforeSeq === undefined || limit === undefined
    ? undefined
    : { afterSeq, beforeSeq, limit };
}

/**
 * 対にならないサロゲート（`\uD83C` だけのエスケープなど）を含むか。JSON.parse はこれを文字列として受け付けるが、
 * serde_json が Rust の文字列へ読むときは拒む（実サーバーは 400）。`u` フラグを付けたこのクラスは、
 * 対になったサロゲートペア（1 つのコードポイントとして扱われる）には当たらない。
 */
const hasLoneSurrogate = (text: string) => /[\uD800-\uDFFF]/u.test(text);

/**
 * 投稿本文の JSON の字面を、入れ子には入らずに先頭のオブジェクトだけ走査し、`JSON.parse` が隠す 2 つを調べる。
 * `duplicate` は同じキーが 2 回あること（実サーバーの `PostMessageRequest` は重複フィールドを拒む。
 * キーはデコードして比べる）。`nested` は値がオブジェクトか配列であること（契約の値は文字列か null だけなので、
 * 実サーバーでは型違いの 400）。受けるのは `JSON.parse` が受け付けた JSON だけなので、構文の検査はしない。
 * 再帰しないのは、深い入れ子でスタックを使い切って `fetch` が例外になるのを防ぐため（実サーバーは深い入れ子でも 400）。
 */
function scanPostBody(text: string): "ok" | "duplicate" | "nested" {
  let pos = 0;
  const skipSpace = () => {
    while (/\s/.test(text[pos] ?? "")) pos++;
  };
  const readString = (): string => {
    const start = pos;
    pos++; // 開く引用符
    // エスケープは 2 文字飛ばす。`\uXXXX` は 6 文字だが、4 桁の hex に引用符とバックスラッシュは来ない。
    while (text[pos] !== '"') pos += text[pos] === "\\" ? 2 : 1;
    pos++;
    return JSON.parse(text.slice(start, pos)) as string;
  };
  skipSpace();
  // 先頭がオブジェクトでなければ、あとの isRecord の検査が 400 にする。
  if (text[pos] !== "{") return "ok";
  const seen = new Set<string>();
  pos++;
  for (skipSpace(); text[pos] !== "}"; skipSpace()) {
    const key = readString();
    if (seen.has(key)) return "duplicate";
    seen.add(key);
    skipSpace();
    pos++; // コロン
    skipSpace();
    if (text[pos] === "{" || text[pos] === "[") return "nested";
    if (text[pos] === '"') readString();
    else pos += /^[^,}\]\s]+/.exec(text.slice(pos))?.[0].length ?? 0; // 数値・true・false・null
    skipSpace();
    if (text[pos] !== ",") break;
    pos++;
  }
  return "ok";
}

/**
 * 投稿の本文（実サーバーの PostMessageRequest）。JSON でない・オブジェクトでない・未知のフィールド・型違い・
 * 値の入れ子・同じフィールドの重複・対にならないサロゲートのエスケープは undefined。
 */
function parsePostBody(rawBody: string | null): PostMessageRequest | undefined {
  if (rawBody === null) return undefined;
  let value: unknown;
  try {
    value = JSON.parse(rawBody);
  } catch {
    return undefined;
  }
  if (!isRecord(value) || scanPostBody(rawBody) !== "ok") return undefined;
  if (Object.keys(value).some((key) => key !== "client_msg_id" && key !== "body" && key !== "thread_root"))
    return undefined;
  const clientMsgId = value["client_msg_id"];
  const body = value["body"];
  const root = value["thread_root"];
  if (typeof clientMsgId !== "string" || typeof body !== "string") return undefined;
  if (!(root === undefined || root === null || typeof root === "string")) return undefined;
  if ([clientMsgId, body, root].some((s) => typeof s === "string" && hasLoneSurrogate(s))) return undefined;
  // thread_root の省略は null（Rust の Option の None）として受ける。
  return { client_msg_id: clientMsgId, body, thread_root: root ?? null };
}

/** 外部への送信の結果と、人の確定の後の状態（実サーバーの `finish_send` と `confirm_outcome`）。 */
const STATE_AFTER = {
  sent: "sent_awaiting_reply",
  not_sent: "awaiting_send_approval",
  unknown: "outcome_unknown",
} as const;
const DECISION_STATUS: Record<DecisionError["code"], number> = {
  decision_not_found: 404,
  decision_id_mismatch: 422,
  not_decider: 403,
  version_conflict: 409,
  unknown_option: 422,
  already_decided: 409,
};
/** 承認カードへの操作ごとの、`card_id` と `card_version` 以外の本文のキー。 */
const BODY_KEYS: Record<string, string[]> = {
  revise: ["body"],
  approve: ["idempotency_key", "send_route", "snapshot_hash"],
  outcome: ["result", "basis"],
};
const ASSIGNEE_STATUS: Record<AssigneeError["code"], number> = {
  card_not_found: 404,
  card_id_mismatch: 422,
  not_human: 403,
  not_current_assignee: 409,
  same_assignee: 422,
  invalid_assignee: 422,
};

export function createFakePelwayServer(): FakePelwayServer {
  const mail: Pick<FakePelwayServer, "sendRoute" | "mailResult"> = {
    sendRoute: { kind: "simulated" },
    mailResult: { kind: "sent", provider_message_id: "provider-1" },
  };
  const channel: Channel = {
    workspace_id: DEMO_WORKSPACE_ID,
    channel_id: DEMO_CHANNEL_ID,
    name: "案件B",
    visibility: "private",
    description: "",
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

  const cards = new Map<string, ApprovalCard>();
  const sends: { recipient: string; body: string }[] = [];
  /** 済んだ承認。冪等キーごとに、結び付けた内容と結果を持つ。 */
  const approvals = new Map<string, { bound: string; outcome: ApproveOutcome }>();
  const hashOf = (payload: ApprovalCard["payload"]) =>
    `sha256:${createHash("sha256")
      .update(JSON.stringify({ ...payload, body: payload.body.trimEnd() }))
      .digest("hex")}`;
  const addCard = (cardId: string, body: string): ApprovalCard => {
    const payload: ApprovalCard["payload"] = {
      action_kind: "customer_send",
      recipient: "B社 ご担当者",
      subject: "納期のご相談",
      body,
      attachments: [],
      account: "acct-demo-mail",
      scope: [],
    };
    const card: ApprovalCard = {
      workspace_id: DEMO_WORKSPACE_ID,
      channel_id: DEMO_CHANNEL_ID,
      card_id: cardId,
      card_version: 1,
      payload,
      snapshot_hash: hashOf(payload),
      state: "awaiting_send_approval",
      requester: "m-tanaka",
      decider: "m-yamamoto",
      deadline: null,
      comments: [],
      simulated_send_id: null,
      send_attempts: [],
    };
    cards.set(cardId, card);
    return card;
  };

  const DECIDER = "m-yamamoto";
  const board = new DecisionBoard(DEMO_WORKSPACE_ID, DECIDER);
  let clock = 1_700_000_000_000;
  const addDecision = (question: string, optionA: string, optionB: string): DecisionCard => {
    const options = [
      { option_id: "a", body: optionA },
      { option_id: "b", body: optionB },
    ];
    const request_message_id = messages.at(-1)?.message_id ?? "";
    const target = { channel_id: DEMO_CHANNEL_ID, request_message_id, requester: "m-tanaka", decider: DECIDER };
    const created = board.seed({ ...target, question, options }, (clock += 1000));
    if (!created.ok) throw new Error(created.error.code);
    return created.value;
  };
  /** 確定した決定。カードとの結び付きは持たないので、どのカードの引き継ぎ欄にも全部を出す。 */
  const outcomes = new Map<string, DecisionOutcome>();
  const assigneeChanges = new Map<string, AssigneeChange[]>();
  const assigneeOf = (card: ApprovalCard) => assigneeChanges.get(card.card_id)?.at(-1)?.to ?? card.requester;
  const failAssignee = (error: AssigneeError) => json(ASSIGNEE_STATUS[error.code], error);

  const serveAssignee = (request: RecordedRequest, cardId: string): Response => {
    if (request.method !== "POST") return methodNotAllowed();
    const operator = request.headers.get("x-pelway-member-id");
    const kind = request.headers.get("x-pelway-member-kind");
    if (!operator || !(MEMBER_KINDS as readonly (string | null)[]).includes(kind) || !isRecord(request.body))
      return badRequest();
    const { card_id, to } = request.body;
    if (Object.keys(request.body).sort().join() !== "card_id,to" || typeof to !== "string") return badRequest();
    if (card_id !== cardId) return failAssignee({ code: "card_id_mismatch" });
    const card = cards.get(cardId);
    if (card === undefined) return failAssignee({ code: "card_not_found" });
    if (kind !== "human") return failAssignee({ code: "not_human" });
    const current = assigneeOf(card);
    if (operator !== current) return failAssignee({ code: "not_current_assignee", current });
    if (to === current) return failAssignee({ code: "same_assignee" });
    if (!channel.members.some((m) => m.member_id === to && m.member_kind === "human"))
      return failAssignee({ code: "invalid_assignee" });
    const change: AssigneeChange = { from: current, to, changed_at: (clock += 1000) };
    assigneeChanges.set(cardId, [...(assigneeChanges.get(cardId) ?? []), change]);
    return json(200, change);
  };

  const serveHandover = (request: RecordedRequest, cardId: string): Response => {
    if (request.method !== "GET") return methodNotAllowed();
    if (actorOf(request) === undefined) return badRequest();
    const card = cards.get(cardId);
    if (card === undefined) return failAssignee({ code: "card_not_found" });
    const { payload, state } = card;
    const external = card.send_attempts
      .filter((a) => (a.confirmation === null ? a.result?.kind : a.confirmation.result) === "sent")
      .map((a) => ({ simulated: false, route: a.route, payload: a.payload, started_at: a.started_at }));
    const simulated =
      card.simulated_send_id === null
        ? []
        : [{ simulated: true, route: "simulated" as const, payload, started_at: null }];
    const isMemberNext = ["awaiting_decision", "awaiting_send_approval", "outcome_unknown"].includes(state);
    const handover: Handover = {
      card_id: cardId,
      assignee: assigneeOf(card),
      assignee_changes: assigneeChanges.get(cardId) ?? [],
      decisions: [...outcomes.values()],
      sent: [...external, ...simulated],
      current_state: state,
      waiting_on: isMemberNext
        ? { kind: "member", member_id: card.decider }
        : state === "sent_awaiting_reply"
          ? { kind: "recipient", recipient: payload.recipient }
          : null,
    };
    return json(200, handover);
  };

  const serveDecide = (request: RecordedRequest, decisionId: string): Response => {
    if (request.method !== "POST") return methodNotAllowed();
    const operator = request.headers.get("x-pelway-member-id");
    const kind = request.headers.get("x-pelway-member-kind");
    if (!operator || !(MEMBER_KINDS as readonly (string | null)[]).includes(kind) || !isRecord(request.body))
      return badRequest();
    if (Object.keys(request.body).sort().join() !== "decision_id,option_id,version") return badRequest();
    const { decision_id, option_id, version } = request.body as unknown as DecideRequest;
    const fail = (error: DecisionError) => json(DECISION_STATUS[error.code], error);
    if (decision_id !== decisionId) return fail({ code: "decision_id_mismatch" });
    if (board.card(decision_id) !== undefined && operator !== DECIDER) return fail({ code: "not_decider" });
    const decided = board.decide(decision_id, option_id, version, (clock += 1000));
    if (decided.ok) outcomes.set(decision_id, decided.value);
    return decided.ok ? json(200, decided.value) : fail(decided.error);
  };

  const listInbox = (actor: string): Response => {
    const item = (card: ApprovalCard, reason: string) => ({
      card_id: card.card_id,
      channel_id: card.channel_id,
      action_kind: card.payload.action_kind,
      recipient: card.payload.recipient,
      state: card.state,
      requester: card.requester,
      decider: card.decider,
      deadline: card.deadline,
      reason,
    });
    const all = [...cards.values()];
    return json(200, {
      needs_my_decision: all
        .filter((c) => c.decider === actor && c.state === "awaiting_send_approval")
        .map((c) => item(c, "approval")),
      my_requests: all.filter((c) => c.requester === actor).map((c) => item(c, "requested")),
    });
  };

  const revise = (card: ApprovalCard | undefined, operator: string, request: ReviseRequest): Response => {
    if (card === undefined) return json(404, { code: "card_not_found" });
    if (card.decider !== operator) return json(403, { code: "not_decider" });
    if (card.state !== "awaiting_send_approval") return json(409, { code: "not_awaiting_approval", state: card.state });
    if (card.card_version !== request.card_version)
      return json(409, { code: "version_conflict", current_version: card.card_version });
    if (RUST_WHITESPACE_ONLY.test(request.body)) return json(422, { code: "empty_body" });
    const payload = { ...card.payload, body: request.body };
    const next = { ...card, payload, snapshot_hash: hashOf(payload), card_version: card.card_version + 1 };
    cards.set(card.card_id, next);
    const { card_id, card_version, snapshot_hash, state } = next;
    return json(200, { card_id, card_version, snapshot_hash, state });
  };

  const approve = (card: ApprovalCard | undefined, operator: string, request: ApproveRequest): Response => {
    if (card === undefined) return json(404, { code: "card_not_found" });
    if (card.decider !== operator) return json(403, { code: "not_decider" });
    const { card_id, card_version, snapshot_hash, idempotency_key } = request;
    const bound = JSON.stringify([card_id, card_version, snapshot_hash]);
    const done = approvals.get(idempotency_key);
    if (done !== undefined)
      return done.bound === bound ? json(200, done.outcome) : json(422, { code: "idempotency_key_reused" });
    if (card.card_version !== card_version)
      return json(409, { code: "version_conflict", current_version: card.card_version });
    if (card.snapshot_hash !== snapshot_hash) return json(409, { code: "snapshot_mismatch" });
    if (card.state !== "awaiting_send_approval") return json(409, { code: "not_awaiting_approval", state: card.state });
    if (request.send_route !== mail.sendRoute.kind) return json(409, { code: "send_route_mismatch" });
    const { recipient, body } = card.payload;
    sends.push({ recipient, body });
    const isSimulated = mail.sendRoute.kind === "simulated";
    const sent = {
      card_version: card_version + 1,
      state: isSimulated ? ("sent_awaiting_reply" as const) : STATE_AFTER[mail.mailResult.kind],
      simulated_send_id: isSimulated ? `send-${sends.length}` : null,
    };
    const attempt = {
      operation_id: `op-${sends.length}`,
      card_version_approved: card_version,
      snapshot_hash,
      payload: card.payload,
      started_at: 1_700_000_000_000,
      route: mail.sendRoute.kind,
      result: mail.mailResult,
      confirmation: null,
    };
    cards.set(card_id, { ...card, ...sent, send_attempts: [...card.send_attempts, ...(isSimulated ? [] : [attempt])] });
    const outcome: ApproveOutcome = { card_id, ...sent, recipient, body };
    approvals.set(idempotency_key, { bound, outcome });
    return json(200, outcome);
  };

  const confirmOutcome = (
    card: ApprovalCard | undefined,
    operator: string,
    kind: string,
    request: ConfirmOutcomeRequest,
  ) => {
    if (card === undefined) return json(404, { code: "card_not_found" });
    if (card.decider !== operator) return json(403, { code: "not_decider" });
    if (kind !== "human") return json(403, { code: "not_human" });
    const reply = (confirmation: OutcomeConfirmation) =>
      json(200, {
        card_id: card.card_id,
        card_version: confirmation.card_version + 1,
        state: STATE_AFTER[confirmation.result],
        confirmation,
      });
    const { card_version, result, basis } = request;
    const confirmed = card.send_attempts.find((a) => a.confirmation?.card_version === card_version)?.confirmation;
    if (confirmed) return confirmed.result === result ? reply(confirmed) : json(409, { code: "already_confirmed" });
    if (card.state !== "outcome_unknown") return json(409, { code: "not_outcome_unknown", state: card.state });
    if (card.card_version !== card_version)
      return json(409, { code: "version_conflict", current_version: card.card_version });
    if (RUST_WHITESPACE_ONLY.test(basis)) return json(422, { code: "empty_basis" });
    if ([...basis].length > 1000) return json(422, { code: "basis_too_long", max_chars: 1000 });
    const confirmation = { card_version, result, basis, confirmed_by: operator, confirmed_at: 1_700_000_000_000 };
    const send_attempts = card.send_attempts.map((a, i, all) => (i === all.length - 1 ? { ...a, confirmation } : a));
    cards.set(card.card_id, { ...card, send_attempts, card_version: card_version + 1, state: STATE_AFTER[result] });
    return reply(confirmation);
  };

  const serveApproval = (request: RecordedRequest, cardId: string, action: string | undefined): Response => {
    if (request.method !== (action === undefined ? "GET" : "POST")) return methodNotAllowed();
    const card = cards.get(cardId);
    if (action === undefined) {
      if (actorOf(request) === undefined) return badRequest();
      return card === undefined
        ? json(404, { code: "card_not_found" })
        : json(200, { ...card, send_route: mail.sendRoute });
    }
    const operator = request.headers.get("x-pelway-member-id");
    const kind = request.headers.get("x-pelway-member-kind");
    if (operator === null || operator === "" || !(MEMBER_KINDS as readonly (string | null)[]).includes(kind))
      return badRequest();
    const keys = ["card_id", "card_version", ...(BODY_KEYS[action] ?? [])];
    if (!isRecord(request.body) || Object.keys(request.body).sort().join() !== keys.sort().join()) return badRequest();
    if (request.body["card_id"] !== cardId) return json(422, { code: "card_id_mismatch" });
    if (action === "outcome")
      return confirmOutcome(card, operator, kind ?? "", request.body as unknown as ConfirmOutcomeRequest);
    return action === "revise"
      ? revise(card, operator, request.body as unknown as ReviseRequest)
      : approve(card, operator, request.body as unknown as ApproveRequest);
  };

  const requests: RecordedRequest[] = [];
  const responder: { current: Responder | null } = { current: null };
  const channelsPath = `/v1/workspaces/${DEMO_WORKSPACE_ID}/channels`;
  const messagesPath = `/v1/channels/${DEMO_CHANNEL_ID}/messages`;
  // 参加していない人には、どの経路も無いチャンネルと同じ 404（実サーバーの readable_channel）。
  const isMember = (id: string | null | undefined) => channel.members.some(({ member_id }) => member_id === id);
  const joined = (): ChannelListing => ({ membership: "joined", ...channel });
  const isChannelPath = (path: string) => /^\/v1\/channels\/[^/]+$/.test(path);
  const isMessagesPath = (path: string) => /^\/v1\/channels\/[^/]+\/messages$/.test(path);

  const listMessages = (request: RecordedRequest): Response => {
    if (actorOf(request) === undefined) return badRequest();
    const page = pageParams(request);
    if (page === undefined) return badRequest();
    // この偽サーバーにチャンネルは 1 つしか無い。ほかのチャンネル ID は実サーバーと同じ 404。
    if (request.path !== messagesPath || !isMember(actorOf(request))) return notFound();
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
    if (request.path !== messagesPath || !isMember(memberId)) return notFound();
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

  const llm: { mode: LlmMode } = { mode: "live" };
  const bot = { working: 0 };
  const serve = async (request: RecordedRequest): Promise<Response> => {
    if (request.path === "/v1/server/status") {
      return request.method === "GET" ? json(200, { status: "ready", llm: llm.mode }) : methodNotAllowed();
    }
    if (/^\/v1\/workspaces\/[^/]+\/channels$/.test(request.path)) {
      if (request.method !== "GET") return methodNotAllowed();
      const actor = actorOf(request);
      if (actor === undefined) return badRequest();
      // 無い workspace のチャンネル一覧は 200 の空配列（実サーバーと同じ）。
      return json(200, request.path === channelsPath && isMember(actor) ? [joined()] : []);
    }
    if (/^\/v1\/workspaces\/[^/]+\/inbox$/.test(request.path)) {
      const actor = actorOf(request);
      if (request.method !== "GET") return methodNotAllowed();
      return actor === undefined ? badRequest() : listInbox(actor);
    }
    if (request.path === `/v1/workspaces/${DEMO_WORKSPACE_ID}/decisions` && request.method === "GET") {
      const actor = actorOf(request);
      if (actor === undefined) return badRequest();
      return json(200, actor === DECIDER ? board.pending(clock) : []);
    }
    const decide = /^\/v1\/decisions\/([^/]+)\/decide$/.exec(request.path);
    if (decide !== null) return serveDecide(request, decodeURIComponent(decide[1] ?? ""));
    const handover = /^\/v1\/approvals\/([^/]+)\/(assignee|handover)$/.exec(request.path);
    if (handover !== null) {
      const cardId = decodeURIComponent(handover[1] ?? "");
      return handover[2] === "assignee" ? serveAssignee(request, cardId) : serveHandover(request, cardId);
    }
    const approval = /^\/v1\/approvals\/([^/]+)(?:\/(revise|approve|outcome))?$/.exec(request.path);
    if (approval !== null) return serveApproval(request, decodeURIComponent(approval[1] ?? ""), approval[2]);
    const listed = /^\/v1\/channels\/([^/]+)\/approvals$/.exec(request.path);
    if (listed !== null) {
      if (request.method !== "GET") return methodNotAllowed();
      const actor = actorOf(request);
      if (actor === undefined) return badRequest();
      const channelId = decodeURIComponent(listed[1] ?? "");
      if (channelId !== DEMO_CHANNEL_ID || !isMember(actor)) return notFound();
      const inChannel = [...cards.values()].filter((card) => card.channel_id === channelId);
      return json(200, inChannel.map((card) => card.card_id).sort());
    }
    const botStatus = /^\/v1\/channels\/([^/]+)\/bot-status$/.exec(request.path);
    if (botStatus !== null) {
      if (request.method !== "GET") return methodNotAllowed();
      const actor = actorOf(request);
      if (actor === undefined) return badRequest();
      if (decodeURIComponent(botStatus[1] ?? "") !== DEMO_CHANNEL_ID || !isMember(actor)) return notFound();
      const waitingCards = [...cards.values()].filter(({ state }) =>
        ["awaiting_send_approval", "outcome_unknown"].includes(state),
      );
      const waiting = board.pending(clock).length + waitingCards.length;
      const bots = channel.members.filter(({ member_kind }) => member_kind === "bot");
      return json(
        200,
        bots.map(({ member_id }) => ({ member_id, working: bot.working, waiting })),
      );
    }
    if (isChannelPath(request.path)) {
      if (request.method !== "GET") return methodNotAllowed();
      const actor = actorOf(request);
      if (actor === undefined) return badRequest();
      return request.path === `/v1/channels/${DEMO_CHANNEL_ID}` && isMember(actor) ? json(200, joined()) : notFound();
    }
    if (isMessagesPath(request.path)) {
      if (request.method === "GET") return listMessages(request);
      if (request.method === "POST") return postMessage(request);
      return methodNotAllowed();
    }
    return notFound();
  };

  const fetch: FetchLike = async (input, init) => {
    // 実サーバーの read_request は本文を読む前に Content-Length で上限を判定し、経路の処理より先に 413 を返す。
    // 偽サーバーも上限を超えた本文は、ワイヤへの変換・JSON の解析・要求履歴への保持をせずに 413 を返す。
    if (typeof init?.body === "string" && utf8LengthExceeds(init.body, MAX_BODY_BYTES)) return payloadTooLarge();
    const url = new URL(input);
    const rawBody = typeof init?.body === "string" ? toWireBody(init.body) : null;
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
    get sendRoute() {
      return mail.sendRoute;
    },
    set sendRoute(value: SendRoute) {
      mail.sendRoute = value;
    },
    get mailResult() {
      return mail.mailResult;
    },
    set mailResult(value: SendResult) {
      mail.mailResult = value;
    },
    get llmMode() {
      return llm.mode;
    },
    set llmMode(value: LlmMode) {
      llm.mode = value;
    },
    get botWorking() {
      return bot.working;
    },
    set botWorking(value: number) {
      bot.working = value;
    },
    addMessage,
    cards,
    sends,
    addCard,
    assigneeChanges,
    addDecision,
  };
}
