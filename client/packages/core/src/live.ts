// 実サーバーとの通信層。チャンネルとメッセージの取得、投稿、表示ユーザーの切り替え、接続状態を持つ。
// fetch は外から受け取り、画面へは書き換えない値（LiveSnapshot）で渡す。取り直す間隔は呼び出し側が決める。
//
// 失敗の内容は LiveError の種別とステータスだけで表し、本文・応答・client_msg_id は載せない
// （エラーがそのままログへ渡っても、会話が漏れないようにするため）。
import type {
  Channel,
  ChannelMember,
  FetchLike,
  MemberKind,
  PostMessageRequest,
  StoredMessage,
} from "@pelway/contracts";

/** 1 回の要求で取るメッセージの件数。続きは `after_seq` で取る。 */
export const MESSAGE_PAGE_LIMIT = 200;
/** 応答しないサーバーを「つながっていない」と判断するまでの時間。 */
const REQUEST_TIMEOUT_MS = 10_000;

export type ConnectionState = "connecting" | "connected" | "offline";

export interface LiveSnapshot {
  readonly connection: ConnectionState;
  /** 表示中のチャンネル。取得前と、チャンネルが 1 つも無いときは null。 */
  readonly channel: Channel | null;
  /** 表示中のチャンネルのメッセージ（seq の昇順）。切断中は最後に取れた分を残す。最初の取得では channel より後に入る。 */
  readonly messages: readonly StoredMessage[];
  /** 表示ユーザーの member_id。GET の `actor` と、投稿のヘッダーに使う。 */
  readonly actorId: string;
  /** 表示中のチャンネルの履歴を一度でも取れたか。取れるまでは投稿させない（投稿の成功が、履歴の失敗を隠すため）。 */
  readonly canPost: boolean;
}

/**
 * 送る投稿。宛先と名義を作った時点で固定するので、応答を受け取れずに送り直すまでの間に表示ユーザーが
 * 変わっても、同じ `client_msg_id` が別の人の投稿としてサーバーに保存されない。
 */
export interface PendingPost {
  readonly clientMsgId: string;
  readonly body: string;
  readonly channelId: string;
  readonly author: ChannelMember;
}

/** `network` は接続できない・応答が来ない、`status` は成功でない応答、`response` は契約の形でない応答。 */
export type LiveErrorKind = "network" | "status" | "response";

export class LiveError extends Error {
  constructor(
    readonly kind: LiveErrorKind,
    readonly status: number | null = null,
  ) {
    super(status === null ? `live session: ${kind}` : `live session: ${kind} ${status}`);
    this.name = "LiveError";
  }
}

export interface LiveSessionOptions {
  /** `http://127.0.0.1:<port>`。末尾に `/` を付けない。 */
  serverUrl: string;
  workspaceId: string;
  /** 最初の表示ユーザー。チャンネルの人のメンバーに居なければ、先頭の人に替わる。 */
  actorId: string;
  fetch: FetchLike;
  requestTimeoutMs?: number;
}

export class LiveSession {
  readonly #options: LiveSessionOptions;
  readonly #listeners = new Set<() => void>();
  #snapshot: LiveSnapshot;
  /** 取り直しと投稿を 1 つずつ進める列。投稿の前に始めた取得が、投稿を足した一覧を古い内容で上書きしない。 */
  #queue: Promise<unknown> = Promise.resolve();

  constructor(options: LiveSessionOptions) {
    this.#options = options;
    this.#snapshot = {
      connection: "connecting",
      channel: null,
      messages: [],
      actorId: options.actorId,
      canPost: false,
    };
  }

  readonly getSnapshot = (): LiveSnapshot => this.#snapshot;

  readonly subscribe = (listener: () => void): (() => void) => {
    this.#listeners.add(listener);
    return () => this.#listeners.delete(listener);
  };

  /**
   * チャンネルとメッセージを取り直して、一覧を置き換える。差分ではなく全件を取るのは、サーバーが再起動して
   * seq を振り直しても、古い一覧と新しい一覧が混ざらないようにするため。失敗したら `offline` にして投げる。
   */
  refresh(): Promise<void> {
    return this.#enqueue(async () => {
      let next: Pick<LiveSnapshot, "channel" | "messages" | "actorId">;
      let startedAs: string;
      let isStale: boolean;
      try {
        do {
          startedAs = this.#snapshot.actorId;
          next = await this.#load(startedAs);
          // 取得の途中で表示ユーザーが切り替わったら、前のユーザーとして取った結果は使わない。
          const { actorId } = this.#snapshot;
          isStale = actorId !== startedAs && actorId !== next.actorId;
        } while (isStale);
      } catch (error) {
        this.#update({ connection: "offline" });
        throw error;
      }
      this.#update({ connection: "connected", ...next, canPost: next.channel !== null });
    });
  }

  /** 表示ユーザーを替える。表示中のチャンネルの人のメンバーでなければ替えずに false を返す。 */
  switchActor(memberId: string): boolean {
    if (findHuman(this.#snapshot.channel, memberId) === undefined) return false;
    this.#update({ actorId: memberId });
    return true;
  }

  /** 今の表示ユーザーとチャンネルに宛てた投稿を作る。チャンネルが無いか、履歴をまだ取れていなければ null。送り直すときは同じ値を `post` に渡す。 */
  createPost(body: string): PendingPost | null {
    const { channel, actorId, canPost } = this.#snapshot;
    const author = findHuman(channel, actorId);
    if (channel === null || author === undefined || !canPost) return null;
    return { clientMsgId: crypto.randomUUID(), body, channelId: channel.channel_id, author };
  }

  /**
   * 投稿を送り、保存されたメッセージを一覧に足す。同じ `PendingPost` は何度送ってもサーバーで 1 件になる。
   * 4xx はサーバーが応えて断ったものなので、接続状態は変えない。
   */
  post(pending: PendingPost): Promise<StoredMessage> {
    return this.#enqueue(async () => {
      const request: PostMessageRequest = { client_msg_id: pending.clientMsgId, body: pending.body, thread_root: null };
      let saved: StoredMessage;
      try {
        const path = `/v1/channels/${encodeURIComponent(pending.channelId)}/messages`;
        saved = parseMessage(
          await this.#request(path, {
            method: "POST",
            headers: {
              "content-type": "application/json",
              "x-pelway-member-id": pending.author.member_id,
              "x-pelway-member-kind": pending.author.member_kind,
            },
            body: JSON.stringify(request),
          }),
        );
      } catch (error) {
        const rejected = error instanceof LiveError && error.status !== null && error.status < 500;
        if (!rejected) this.#update({ connection: "offline" });
        throw error;
      }
      const { channel, messages } = this.#snapshot;
      const isNew =
        channel?.channel_id === saved.channel_id && !messages.some((m) => m.message_id === saved.message_id);
      this.#update({
        connection: "connected",
        messages: isNew ? [...messages, saved].sort((x, y) => x.seq - y.seq) : messages,
      });
      return saved;
    });
  }

  async #load(actorId: string): Promise<Pick<LiveSnapshot, "channel" | "messages" | "actorId">> {
    const workspace = encodeURIComponent(this.#options.workspaceId);
    const channels = parseArray(await this.#get(`/v1/workspaces/${workspace}/channels`, actorId), parseChannel);
    const selected = this.#snapshot.channel?.channel_id;
    const channel = channels.find((c) => c.channel_id === selected) ?? channels[0] ?? null;
    if (channel === null) return { channel: null, messages: [], actorId };
    const viewer = findHuman(channel, actorId) ?? channel.members.find((m) => m.member_kind === "human");
    const viewerId = viewer?.member_id ?? actorId;
    // 最初の取得では、メッセージを待つ間と取れなかったときに、どちらの一覧の状態かを画面が分けられるようにする。
    if (this.#snapshot.channel === null && this.#snapshot.connection !== "connected") {
      this.#update({ channel, actorId: viewerId, canPost: false });
    }
    return { channel, messages: await this.#loadMessages(channel.channel_id, viewerId), actorId: viewerId };
  }

  async #loadMessages(channelId: string, actorId: string): Promise<StoredMessage[]> {
    const path = `/v1/channels/${encodeURIComponent(channelId)}/messages`;
    const messages: StoredMessage[] = [];
    for (;;) {
      const after = messages.at(-1)?.seq;
      const query = `&limit=${MESSAGE_PAGE_LIMIT}${after === undefined ? "" : `&after_seq=${after}`}`;
      const page = parseArray(await this.#get(path, actorId, query), parseMessage);
      // 昇順でない・カーソルより前を返す応答を受け入れると、同じページを取り続けて終わらない。
      let previous = after ?? -1;
      for (const message of page) {
        if (message.seq <= previous) throw new LiveError("response");
        previous = message.seq;
      }
      messages.push(...page);
      if (page.length < MESSAGE_PAGE_LIMIT) return messages;
    }
  }

  // `actor` は URLSearchParams で組まない。空白を `+` にするが、サーバーは `+` をデコードしない。
  #get(path: string, actorId: string, query = ""): Promise<unknown> {
    return this.#request(`${path}?actor=${encodeURIComponent(actorId)}${query}`, { method: "GET" });
  }

  async #request(path: string, init: RequestInit): Promise<unknown> {
    // ブラウザの fetch は、オブジェクトのメソッドとして呼ぶと Illegal invocation になる。変数に取り出して呼ぶ。
    const { fetch, serverUrl, requestTimeoutMs = REQUEST_TIMEOUT_MS } = this.#options;
    const signal = AbortSignal.timeout(requestTimeoutMs);
    let response: Response;
    let text: string;
    try {
      response = await fetch(`${serverUrl}${path}`, { ...init, cache: "no-store", signal });
      text = await response.text();
    } catch {
      throw new LiveError("network");
    }
    if (!response.ok) throw new LiveError("status", response.status);
    try {
      return JSON.parse(text);
    } catch {
      // JSON.parse のエラー文は応答の一部を含むことがあるので、引き継がない。
      throw new LiveError("response");
    }
  }

  #enqueue<T>(run: () => Promise<T>): Promise<T> {
    const result = this.#queue.then(run);
    this.#queue = result.catch(() => undefined);
    return result;
  }

  #update(change: Partial<LiveSnapshot>): void {
    this.#snapshot = { ...this.#snapshot, ...change };
    for (const listener of this.#listeners) listener();
  }
}

const findHuman = (channel: Channel | null, memberId: string): ChannelMember | undefined =>
  channel?.members.find((m) => m.member_id === memberId && m.member_kind === "human");

// 応答の検査。契約の型は実行時には残らないので、画面が使う前に形を確かめる。
const MEMBER_KINDS: readonly unknown[] = ["human", "bot", "external_agent", "external_tool"] satisfies MemberKind[];
const isString = (value: unknown): value is string => typeof value === "string";
const isMemberKind = (value: unknown): value is MemberKind => MEMBER_KINDS.includes(value);

function fields(value: unknown): Record<string, unknown> {
  if (typeof value !== "object" || value === null || Array.isArray(value)) throw new LiveError("response");
  return value as Record<string, unknown>;
}

function parseArray<T>(value: unknown, parse: (item: unknown) => T): T[] {
  if (!Array.isArray(value)) throw new LiveError("response");
  return value.map(parse);
}

function parseMember(value: unknown): ChannelMember {
  const { member_id, display_name, member_kind } = fields(value);
  if (!isString(member_id) || !isString(display_name) || !isMemberKind(member_kind)) throw new LiveError("response");
  return { member_id, display_name, member_kind };
}

function parseChannel(value: unknown): Channel {
  const { workspace_id, channel_id, name, members } = fields(value);
  if (!isString(workspace_id) || !isString(channel_id) || !isString(name)) throw new LiveError("response");
  return { workspace_id, channel_id, name, members: parseArray(members, parseMember) };
}

function parseMessage(value: unknown): StoredMessage {
  const message = fields(value);
  const { message_id, workspace_id, channel_id, author_id, purpose_id, body } = message;
  const { member_kind, thread_root, client_msg_id, seq, created_at } = message;
  const valid =
    [message_id, workspace_id, channel_id, author_id, purpose_id, body].every(isString) &&
    isMemberKind(member_kind) &&
    (thread_root === null || isString(thread_root)) &&
    (client_msg_id === undefined || isString(client_msg_id)) &&
    Number.isSafeInteger(seq) &&
    Number.isSafeInteger(created_at);
  if (!valid) throw new LiveError("response");
  return message as unknown as StoredMessage;
}
