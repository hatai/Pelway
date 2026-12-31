// 実サーバーとの通信層。チャンネル・メッセージ・承認カード・判断待ちの取得、投稿、カードの改訂と承認、判断の決定、担当の変更、
// 表示ユーザーの切り替え、接続状態を持つ。
// fetch は外から受け取り、画面へは書き換えない値（LiveSnapshot）で渡す。取り直す間隔は呼び出し側が決める。
//
// 失敗の内容は LiveError の種別とステータスだけで表し、本文・応答・client_msg_id は載せない
// （エラーがそのままログへ渡っても、会話が漏れないようにするため）。
import type {
  ApprovalCardDetail,
  ApproveError,
  ApproveOutcome,
  ApproveRequest,
  AssigneeChange,
  BotStatus,
  CardId,
  Channel,
  ChannelMember,
  ChangeAssigneeRequest,
  ConfirmedResult,
  ConfirmOutcomeRequest,
  DecideRequest,
  DecisionError,
  DecisionId,
  DecisionListItem,
  DecisionOutcome,
  FetchLike,
  Handover,
  Inbox,
  InboxItem,
  LlmMode,
  MemberKind,
  OptionId,
  PostMessageRequest,
  ReviseError,
  ReviseOutcome,
  ReviseRequest,
  SendAttempt,
  SendRoute,
  SendRouteKind,
  SentContent,
  ServerStatus,
  StoredMessage,
  TaskState,
  WaitingOn,
} from "@pelway/contracts";
import { ApprovalDesk, type ApprovalView } from "./approval-desk";
import {
  approvePath,
  assigneePath,
  cardPath,
  channelApprovalsPath,
  channelBotStatusPath,
  decidePath,
  decisionsPath,
  err,
  handoverPath,
  isSendSide,
  ok,
  outcomePath,
  revisePath,
  SERVER_STATUS_PATH,
} from "./contract";
import { DecisionDesk, type DecisionView } from "./decision-desk";
import { HandoverDesk, type HandoverView } from "./handover-desk";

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
  /** 表示中のチャンネルの、メールの承認カード。表示ユーザーと、カードの状態では絞らない。 */
  readonly approvals: readonly ApprovalView[];
  /** 一度でも送信を始めた承認カードの、引き継ぎ欄。 */
  readonly handovers: readonly HandoverView[];
  /** この画面で見つけた判断（待ち始めた順）。表示中でないチャンネルのものと、前の表示ユーザーのものも残る。 */
  readonly decisions: readonly DecisionView[];
  /** 表示ユーザーの、承認カードの一覧。チャンネルでは絞らない。今の表示ユーザーの分をまだ取れていなければ null。 */
  readonly inbox: Inbox | null;
  /** 表示ユーザーの member_id。GET の `actor` と、投稿のヘッダーに使う。 */
  readonly actorId: string;
  /** 表示中のチャンネルの履歴を一度でも取れたか。取れるまでは投稿させない（投稿の成功が、履歴の失敗を隠すため）。 */
  readonly canPost: boolean;
  /** AI Bot の応答の出どころ。まだ取れていないときと、サーバーが AI Bot を動かしていないときは null。切断中は最後に取れた値を残す。 */
  readonly llmMode: LlmMode | null;
  /** 表示中のチャンネルの AI Bot の状態。表示ユーザーでは変わらない。切断中は最後に取れた値を残す。 */
  readonly botStatuses: readonly BotStatus[];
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
  /** スレッドへの返信なら、その最初の発言の id。 */
  readonly threadRoot: string | null;
}

/** `network` は接続できない、`timeout` は期限までに応答が終わらない、`status` は成功でない応答、`response` は契約の形でない応答。 */
export type LiveErrorKind = "network" | "timeout" | "status" | "response";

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
  /** 最初の表示ユーザー。チャンネルに参加している必要がある。人でなければ、先頭の人に替わる。 */
  actorId: string;
  fetch: FetchLike;
  requestTimeoutMs?: number;
  /** 承認を押してからの時間を測る時計。試験で差し替える。 */
  nowMs?: () => number;
}

/** 結果不明の確定の結果。`refused` はサーバーが断ったとき、`failed` は確定されたか分からないとき。 */
export type ConfirmReply = "confirmed" | "basis_too_long" | "refused" | "failed";

/** 1 回の取り直しで得たもの。 */
interface Loaded extends Pick<LiveSnapshot, "channel" | "messages" | "actorId" | "llmMode" | "botStatuses"> {
  cards: ApprovalCardDetail[];
  handovers: Handover[];
  waiting: DecisionListItem[];
  inbox: Inbox;
}

export class LiveSession {
  readonly #options: LiveSessionOptions;
  readonly #listeners = new Set<() => void>();
  readonly #desk: ApprovalDesk;
  readonly #decisions = new DecisionDesk();
  readonly #handovers = new HandoverDesk();
  #snapshot: LiveSnapshot;
  /** 取り直しと投稿を 1 つずつ進める列。投稿の前に始めた取得が、投稿を足した一覧を古い内容で上書きしない。 */
  #queue: Promise<unknown> = Promise.resolve();

  constructor(options: LiveSessionOptions) {
    this.#options = options;
    this.#desk = new ApprovalDesk(
      { freshKey: () => crypto.randomUUID() },
      // performance.now() は PC のスリープ中に進まないことがあり、長く眠った後に古い承認を送ってしまう。
      { nowMs: options.nowMs ?? (() => Date.now()) },
    );
    this.#snapshot = {
      connection: "connecting",
      channel: null,
      messages: [],
      approvals: [],
      handovers: [],
      decisions: [],
      inbox: null,
      actorId: options.actorId,
      canPost: false,
      llmMode: null,
      botStatuses: [],
    };
  }

  readonly getSnapshot = (): LiveSnapshot => this.#snapshot;

  readonly subscribe = (listener: () => void): (() => void) => {
    this.#listeners.add(listener);
    return () => this.#listeners.delete(listener);
  };

  /**
   * チャンネル・メッセージ・承認カード・判断待ちを取り直して、一覧を置き換える。差分ではなく全件を取るのは、サーバーが再起動して
   * seq を振り直しても、古い一覧と新しい一覧が混ざらないようにするため。失敗したら `offline` にして投げる。
   */
  refresh(): Promise<void> {
    return this.#enqueue(async () => {
      let next: Loaded;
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
      const { cards, handovers, waiting, ...rest } = next;
      const lastMessageId = rest.messages.at(-1)?.message_id ?? null;
      this.#desk.sync(cards, lastMessageId);
      this.#handovers.sync(handovers);
      this.#decisions.sync(waiting, rest.actorId, lastMessageId);
      if (rest.channel !== null) {
        this.#decisions.prune(rest.channel.channel_id, new Set(rest.messages.map((m) => m.message_id)));
      }
      this.#update({
        connection: "connected",
        ...rest,
        canPost: rest.channel !== null,
        approvals: this.#desk.views(),
        handovers: this.#handovers.views(),
        decisions: this.#decisions.views(),
      });
      for (const request of this.#decisions.dueReplays(rest.actorId)) await this.#sendDecide(request, rest.actorId);
      for (const { request, operatorId } of this.#desk.dueRechecks()) await this.#sendApprove(request, operatorId);
    });
  }

  /**
   * 見せている版を承認する。送るのは押した時点の版で、結果は `approvals` に出る。
   * 承認されたか分からないときは、取り直しのたびに同じ冪等キーで確かめ直す。押してから時間がたったら、もう一度押すのを待つ。
   */
  async approve(cardId: CardId): Promise<void> {
    const { actorId } = this.#snapshot;
    const request = this.#desk.pressApprove(cardId, actorId);
    if (request === null) return;
    this.#publishApprovals();
    await this.#enqueue(() => this.#sendApprove(request, actorId));
  }

  /** 見せている版の本文を差し替える。サーバーに保存されたら true。 */
  async revise(cardId: CardId, body: string): Promise<boolean> {
    const { actorId } = this.#snapshot;
    const card = this.#desk.startRevise(cardId, actorId);
    if (card === null) return false;
    this.#publishApprovals();
    const request: ReviseRequest = { card_id: cardId, card_version: card.card_version, body };
    return this.#enqueue(async () => {
      const reply = await this.#operate(revisePath(encodeURIComponent(cardId)), actorId, request, parseReviseOutcome);
      if (reply.kind === "ok") this.#desk.finishRevise(cardId, { outcome: reply.value, body });
      else this.#desk.finishRevise(cardId, isReviseConflict(reply) ? "conflict" : "failed");
      this.#publishApprovals();
      return reply.kind === "ok";
    });
  }

  /** 結果が分からない送信を、承認者が確かめた結果で確定する。同じ確定を送り直しても、記録は 1 つになる。 */
  async confirmOutcome(cardId: CardId, result: ConfirmedResult, basis: string): Promise<ConfirmReply> {
    const { actorId } = this.#snapshot;
    const card = this.#desk.confirmable(cardId, actorId);
    if (card === null) return "failed";
    const request: ConfirmOutcomeRequest = { card_id: cardId, card_version: card.card_version, result, basis };
    return this.#enqueue(async () => {
      const path = outcomePath(encodeURIComponent(cardId));
      const reply = await this.#operate(path, actorId, request, () => null);
      if (reply.kind === "unknown") return "failed";
      if (reply.kind === "rejected" && reply.code === "basis_too_long") return "basis_too_long";
      // 断られたのは、別の画面での確定などで、見せている状態が古いとき。
      await this.#reloadCard(cardId, actorId);
      return reply.kind === "ok" ? "confirmed" : "refused";
    });
  }

  /** 判断待ちを、選んだ案に決める。結果は `decisions` に出る。結果を待つ間と、決まった後は送らない。 */
  async decide(decisionId: DecisionId, optionId: OptionId): Promise<void> {
    const { actorId } = this.#snapshot;
    const request = this.#decisions.pressDecide(decisionId, optionId, actorId);
    if (request === null) return;
    this.#publishDecisions();
    await this.#enqueue(() => this.#sendDecide(request, actorId));
  }

  /** 業務の担当を、表示ユーザーから `to` へ変える。結果は `handovers` に出る。今の担当でなければ送らない。 */
  async changeAssignee(cardId: CardId, to: string): Promise<void> {
    const { actorId } = this.#snapshot;
    const request = this.#handovers.start(cardId, to, actorId);
    if (request === null) return;
    this.#publishHandovers();
    await this.#enqueue(async () => {
      const path = assigneePath(encodeURIComponent(cardId));
      const reply = await this.#operate(path, actorId, request, (value) => parseAssigneeChange(value, request));
      // 応答が届かなかった変更を押し直すと、もう頼んだ人が担当なので断られる。次の取り直しで担当が分かるので、断られたとは見せない。
      const isRefused = reply.kind === "rejected" && reply.current !== to;
      const failure = isRefused ? "refused" : "cannot_check";
      this.#handovers.finish(request, actorId, reply.kind === "ok" ? reply.value : failure);
      this.#publishHandovers();
    });
  }

  /** 版が変わって承認できなくなったカードを、今の版に替えて見せる。 */
  showLatest(cardId: CardId): void {
    this.#desk.showLatest(cardId);
    this.#publishApprovals();
  }

  /** 表示ユーザーを替える。表示中のチャンネルの人のメンバーでなければ替えずに false を返す。 */
  switchActor(memberId: string): boolean {
    if (findHuman(this.#snapshot.channel, memberId) === undefined) return false;
    if (memberId !== this.#snapshot.actorId) this.#update({ actorId: memberId, inbox: null });
    return true;
  }

  /** 今の表示ユーザーとチャンネルに宛てた投稿を作る。チャンネルが無いか、履歴をまだ取れていなければ null。送り直すときは同じ値を `post` に渡す。 */
  createPost(body: string, threadRoot: string | null = null): PendingPost | null {
    const { channel, actorId, canPost } = this.#snapshot;
    const author = findHuman(channel, actorId);
    if (channel === null || author === undefined || !canPost) return null;
    return { clientMsgId: crypto.randomUUID(), body, channelId: channel.channel_id, author, threadRoot };
  }

  /**
   * 投稿を送り、保存されたメッセージを一覧に足す。同じ `PendingPost` は何度送ってもサーバーで 1 件になる。
   * 4xx はサーバーが応えて断ったものなので、接続状態は変えない。
   */
  post(pending: PendingPost): Promise<StoredMessage> {
    return this.#enqueue(async () => {
      const request: PostMessageRequest = {
        client_msg_id: pending.clientMsgId,
        body: pending.body,
        thread_root: pending.threadRoot,
      };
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

  async #sendApprove(request: ApproveRequest, operatorId: string): Promise<void> {
    if (this.#desk.giveUpIfExpired(request)) {
      this.#publishApprovals();
      return;
    }
    const reply = await this.#operate(
      approvePath(encodeURIComponent(request.card_id)),
      operatorId,
      request,
      parseApproveOutcome,
    );
    if (reply.kind === "ok") {
      this.#desk.onApproveResult(request, ok(reply.value));
      // 送信の記録（断られた理由、操作の ID）は承認の応答に入っていない。
      if (reply.value.simulated_send_id === null) await this.#reloadCard(request.card_id, operatorId);
    } else {
      const known = reply.kind === "rejected" && isApproveErrorCode(reply.code);
      // 応答が無い・5xx・読めない応答では、承認されたかどうかが分からない。
      const error = known ? ({ code: reply.code } as ApproveError) : { code: "approval_in_progress" as const };
      this.#desk.onApproveResult(request, err(error));
      // 今の送り方を、次の取り直しを待たずに見せられるようにする。
      if (error.code === "send_route_mismatch") await this.#reloadCard(request.card_id, operatorId);
    }
    this.#publishApprovals();
  }

  async #sendDecide(request: DecideRequest, operatorId: string): Promise<void> {
    // 送る順番を待つ間に、サーバーが作り直されて同じ ID の別の判断に替わっていれば、前の判断への選択を送らない。
    if (!this.#decisions.isAwaiting(request)) return;
    const path = decidePath(encodeURIComponent(request.decision_id));
    const reply = await this.#operate(path, operatorId, request, (value) => parseDecisionOutcome(value, request));
    if (reply.kind === "ok") this.#decisions.onResult(request, reply.value);
    else if (reply.kind === "unknown") this.#decisions.onResult(request, "unknown");
    else this.#decisions.onResult(request, CLOSED_CODES.includes(reply.code) ? "closed" : "refused");
    this.#publishDecisions();
  }

  /** 操作の後のカードを取り直して見せる。取れなければ、次の取り直しに任せる。 */
  async #reloadCard(cardId: CardId, actorId: string): Promise<void> {
    const card = await this.#loadCard(cardId, actorId).catch(() => null);
    if (card !== null) this.#desk.update(card);
    this.#publishApprovals();
  }

  /** カードへの操作を 1 回送る。4xx は `rejected`、サーバーが応えたか分からないときは `unknown`。 */
  async #operate<T>(path: string, operatorId: string, body: object, parse: (value: unknown) => T): Promise<Reply<T>> {
    try {
      const headers = {
        "content-type": "application/json",
        "x-pelway-member-id": operatorId,
        "x-pelway-member-kind": "human",
      };
      const { status, text } = await this.#send(path, { method: "POST", headers, body: JSON.stringify(body) });
      if (status >= 400 && status < 500) {
        this.#update({ connection: "connected" });
        const { code, current } = fields(parseJson(text));
        return { kind: "rejected", code, current };
      }
      if (status !== 200) throw new LiveError("status", status);
      const value = parse(parseJson(text));
      this.#update({ connection: "connected" });
      return { kind: "ok", value };
    } catch {
      this.#update({ connection: "offline" });
      return { kind: "unknown" };
    }
  }

  async #load(actorId: string): Promise<Loaded> {
    const workspace = encodeURIComponent(this.#options.workspaceId);
    // サーバーは起動し直すとモードが変わりうるので、毎回取る。
    const status = parseServerStatus(await this.#request(SERVER_STATUS_PATH, { method: "GET" }));
    const llmMode = status.status === "ready" ? status.llm : null;
    const listed = parseArray(await this.#get(`/v1/workspaces/${workspace}/channels`, actorId), parseJoinedChannel);
    const channels = listed.filter((c) => c !== null);
    const selected = this.#snapshot.channel?.channel_id;
    const channel = channels.find((c) => c.channel_id === selected) ?? channels[0] ?? null;
    if (channel === null) {
      return {
        channel: null,
        messages: [],
        cards: [],
        handovers: [],
        waiting: [],
        inbox: { needs_my_decision: [], my_requests: [] },
        actorId,
        llmMode,
        botStatuses: [],
      };
    }
    const viewer = findHuman(channel, actorId) ?? channel.members.find((m) => m.member_kind === "human");
    const viewerId = viewer?.member_id ?? actorId;
    // 最初の取得では、残りを待つ間と取れなかったときに、どちらの一覧の状態かを画面が分けられるようにする。
    if (this.#snapshot.channel === null && this.#snapshot.connection !== "connected") {
      this.#update({ channel, actorId: viewerId, canPost: false, llmMode });
    }
    // カードは下書きの投稿より先に、判断待ちは案の投稿より後に作られる。一覧を先に取ると、どちらの投稿も発言に入っている。
    const inbox = parseInbox(await this.#get(`/v1/workspaces/${workspace}/inbox`, viewerId));
    const ids = parseArray(
      await this.#get(channelApprovalsPath(encodeURIComponent(channel.channel_id)), viewerId),
      parseCardId,
    );
    const waiting = parseArray(await this.#get(decisionsPath(workspace), viewerId), parseDecision);
    const messages = await this.#loadMessages(channel.channel_id, viewerId);
    const cards = await Promise.all(ids.map((id) => this.#loadCard(id, viewerId)));
    const shown = cards.filter((card) => card?.payload.action_kind === "customer_send") as ApprovalCardDetail[];
    const started = shown.filter((card) => isSendSide(card.state) || card.send_attempts.length > 0);
    const loaded = await Promise.all(started.map((card) => this.#loadHandover(card.card_id, viewerId)));
    const handovers = loaded.filter((handover) => handover !== null);
    const statusPath = channelBotStatusPath(encodeURIComponent(channel.channel_id));
    const parseStatuses = (value: unknown) => parseArray(value, parseBotStatus);
    // 読み込みの途中でチャンネルから外れると 404 になる。
    const botStatuses = (await this.#getOrNull(statusPath, viewerId, parseStatuses)) ?? [];
    return { channel, messages, cards: shown, handovers, waiting, inbox, actorId: viewerId, llmMode, botStatuses };
  }

  /** サーバーが作り直されるなどして無くなったカードは null。 */
  async #loadCard(cardId: CardId, actorId: string): Promise<ApprovalCardDetail | null> {
    return this.#getOrNull(cardPath(encodeURIComponent(cardId)), actorId, parseCard);
  }

  async #loadHandover(cardId: CardId, actorId: string): Promise<Handover | null> {
    return this.#getOrNull(handoverPath(encodeURIComponent(cardId)), actorId, parseHandover);
  }

  /** 404 なら null。 */
  async #getOrNull<T>(path: string, actorId: string, parse: (value: unknown) => T): Promise<T | null> {
    try {
      return parse(await this.#get(path, actorId));
    } catch (error) {
      if (error instanceof LiveError && error.status === 404) return null;
      throw error;
    }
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
    const { ok: succeeded, status, text } = await this.#send(path, init);
    if (!succeeded) throw new LiveError("status", status);
    return parseJson(text);
  }

  async #send(path: string, init: RequestInit): Promise<{ ok: boolean; status: number; text: string }> {
    // ブラウザの fetch は、オブジェクトのメソッドとして呼ぶと Illegal invocation になる。変数に取り出して呼ぶ。
    const { fetch, serverUrl, requestTimeoutMs = REQUEST_TIMEOUT_MS } = this.#options;
    const signal = AbortSignal.timeout(requestTimeoutMs);
    try {
      const response = await fetch(`${serverUrl}${path}`, { ...init, cache: "no-store", signal });
      return { ok: response.ok, status: response.status, text: await response.text() };
    } catch {
      throw new LiveError(signal.aborted ? "timeout" : "network");
    }
  }

  #enqueue<T>(run: () => Promise<T>): Promise<T> {
    const result = this.#queue.then(run);
    this.#queue = result.catch(() => undefined);
    return result;
  }

  #publishApprovals(): void {
    this.#update({ approvals: this.#desk.views() });
  }

  #publishHandovers(): void {
    this.#update({ handovers: this.#handovers.views() });
  }

  #publishDecisions(): void {
    this.#update({ decisions: this.#decisions.views() });
  }

  #update(change: Partial<LiveSnapshot>): void {
    this.#snapshot = { ...this.#snapshot, ...change };
    for (const listener of this.#listeners) listener();
  }
}

/** `current` は、担当変更が断られたときの今の担当。ほかの断りでは undefined。 */
type Reply<T> = { kind: "ok"; value: T } | { kind: "rejected"; code: unknown; current: unknown } | { kind: "unknown" };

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

function parseJson(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    // JSON.parse のエラー文は応答の一部を含むことがあるので、引き継がない。
    throw new LiveError("response");
  }
}

function parseArray<T>(value: unknown, parse: (item: unknown) => T): T[] {
  if (!Array.isArray(value)) throw new LiveError("response");
  return value.map(parse);
}

function parseCardId(value: unknown): CardId {
  if (!isString(value)) throw new LiveError("response");
  return value;
}

function parseMember(value: unknown): ChannelMember {
  const { member_id, display_name, member_kind } = fields(value);
  if (!isString(member_id) || !isString(display_name) || !isMemberKind(member_kind)) throw new LiveError("response");
  return { member_id, display_name, member_kind };
}

/** 参加していない公開チャンネルは null。まだ画面に出す場所が無い。 */
function parseJoinedChannel(value: unknown): Channel | null {
  const { membership, workspace_id, channel_id, name, visibility, description, members } = fields(value);
  if (membership === "not_joined") return null;
  const valid =
    membership === "joined" &&
    isString(workspace_id) &&
    isString(channel_id) &&
    isString(name) &&
    isString(description);
  if (!valid || (visibility !== "public" && visibility !== "private")) throw new LiveError("response");
  return { workspace_id, channel_id, name, visibility, description, members: parseArray(members, parseMember) };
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

const TASK_STATES: Record<TaskState, true> = {
  requested: true,
  working: true,
  awaiting_decision: true,
  awaiting_send_approval: true,
  sending: true,
  sent_awaiting_reply: true,
  outcome_unknown: true,
  stopped: true,
  done: true,
};
const APPROVE_ERROR_CODES: Record<ApproveError["code"], true> = {
  card_not_found: true,
  card_id_mismatch: true,
  not_decider: true,
  version_conflict: true,
  snapshot_mismatch: true,
  send_route_mismatch: true,
  not_awaiting_approval: true,
  approval_in_progress: true,
  idempotency_key_reused: true,
  not_human: true,
  expired: true,
  recipient_not_an_address: true,
  recipient_not_allowed: true,
  sender_mismatch: true,
  mail_content_unsupported: true,
};
const isTaskState = (value: unknown): value is TaskState => isString(value) && Object.hasOwn(TASK_STATES, value);
const isApproveErrorCode = (value: unknown): value is ApproveError["code"] =>
  isString(value) && Object.hasOwn(APPROVE_ERROR_CODES, value);
const REVISE_CONFLICTS: readonly unknown[] = [
  "version_conflict",
  "not_awaiting_approval",
] satisfies ReviseError["code"][];
const isReviseConflict = (reply: Reply<unknown>) => reply.kind === "rejected" && REVISE_CONFLICTS.includes(reply.code);

/** モードが読めない応答は受け入れない。台本モードを、見せないまま進めないため。 */
function parseServerStatus(value: unknown): ServerStatus {
  const { status, llm } = fields(value);
  const valid = status === "safe_mode" || (status === "ready" && (llm === null || llm === "script" || llm === "live"));
  if (!valid) throw new LiveError("response");
  return value as ServerStatus;
}

function parseBotStatus(value: unknown): BotStatus {
  const { member_id, working, waiting } = fields(value);
  if (!isString(member_id) || !Number.isSafeInteger(working) || !Number.isSafeInteger(waiting)) {
    throw new LiveError("response");
  }
  return value as BotStatus;
}

function parseInbox(value: unknown): Inbox {
  const { needs_my_decision, my_requests } = fields(value);
  const parseItem = (item: unknown): InboxItem => {
    const { card_id, channel_id, action_kind, recipient, state } = fields(item);
    if (![card_id, channel_id, action_kind, recipient].every(isString) || !isTaskState(state)) {
      throw new LiveError("response");
    }
    return item as InboxItem;
  };
  return {
    needs_my_decision: parseArray(needs_my_decision, parseItem),
    my_requests: parseArray(my_requests, parseItem),
  };
}

/** 決定が断られた理由のうち、もう決まっているか、判断が無くなっていて、選び直せないもの。版は決定でしか上がらない。 */
const CLOSED_CODES: readonly unknown[] = [
  "already_decided",
  "version_conflict",
  "decision_not_found",
] satisfies DecisionError["code"][];

const isOption = (value: unknown) => {
  const { option_id, body } = fields(value);
  return isString(option_id) && isString(body);
};

function parseDecision(value: unknown): DecisionListItem {
  const { decision_id, channel_id, request_message_id, question, requester, decider, ...rest } = fields(value);
  const valid =
    [decision_id, channel_id, request_message_id, question, requester, decider].every(isString) &&
    [rest["waiting_since"], rest["wait_ms"], rest["version"]].every(Number.isSafeInteger) &&
    parseArray(rest["options"], isOption).every(Boolean);
  if (!valid) throw new LiveError("response");
  return value as DecisionListItem;
}

function isDecisionOutcome(value: unknown): value is DecisionOutcome {
  const { decision_id, selected, decider, decided_at } = fields(value);
  return isString(decision_id) && isOption(selected) && isString(decider) && Number.isSafeInteger(decided_at);
}

/** 送った案と違う決定を受け入れると、選んでいない案に決めたと見せてしまう。 */
function parseDecisionOutcome(value: unknown, request: DecideRequest): DecisionOutcome {
  const valid =
    isDecisionOutcome(value) &&
    value.decision_id === request.decision_id &&
    value.selected.option_id === request.option_id;
  if (!valid) throw new LiveError("response");
  return value;
}

function isAssigneeChange(value: unknown): value is AssigneeChange {
  const { from, to, changed_at } = fields(value);
  return isString(from) && isString(to) && Number.isSafeInteger(changed_at);
}

/** 頼んだ人と違う人への変更を受け入れると、担当でない人を担当と見せてしまう。 */
function parseAssigneeChange(value: unknown, request: ChangeAssigneeRequest): AssigneeChange {
  if (!isAssigneeChange(value) || value.to !== request.to) throw new LiveError("response");
  return value;
}

function isSentContent(value: unknown): value is SentContent {
  const { simulated, route, payload, started_at } = fields(value);
  const { recipient, body, subject } = fields(payload);
  return (
    typeof simulated === "boolean" &&
    isRecordedRoute(route) &&
    isString(recipient) &&
    isString(body) &&
    (subject === undefined || isString(subject)) &&
    (started_at === null || Number.isSafeInteger(started_at))
  );
}

function isWaitingOn(value: unknown): value is WaitingOn {
  const { kind, member_id, recipient } = fields(value);
  return (kind === "member" && isString(member_id)) || (kind === "recipient" && isString(recipient));
}

function parseHandover(value: unknown): Handover {
  const { card_id, assignee, assignee_changes, decisions, sent, current_state, waiting_on } = fields(value);
  const valid =
    isString(card_id) &&
    isString(assignee) &&
    parseArray(assignee_changes, isAssigneeChange).every(Boolean) &&
    parseArray(decisions, isDecisionOutcome).every(Boolean) &&
    parseArray(sent, isSentContent).every(Boolean) &&
    isTaskState(current_state) &&
    (waiting_on === null || isWaitingOn(waiting_on));
  if (!valid) throw new LiveError("response");
  return { ...(value as Handover), sent: (sent as SentContent[]).map(withRoute) };
}

/** 送り方が読めないカードは受け入れない。本物の送信を、疑似送信として見せないため。 */
function isSendRoute(value: unknown): value is SendRoute {
  const { kind, from } = fields(value);
  return kind === "simulated" || ((kind === "loopback" || kind === "live") && isString(from));
}

const SEND_ROUTE_KINDS: readonly unknown[] = ["simulated", "loopback", "live"] satisfies SendRouteKind[];
/** 送信の記録にある送り先。この欄を返さない前の版のサーバーにもつながるように、欄が無くても受け入れる。 */
const isRecordedRoute = (route: unknown) => route === undefined || route === null || SEND_ROUTE_KINDS.includes(route);
/** 欄が無い記録を、送り先が分からない記録（null）にそろえる。 */
const withRoute = <T extends { route: SendRouteKind | null }>(record: T): T => ({
  ...record,
  route: record.route ?? null,
});

function isSendAttempt(value: unknown): value is SendAttempt {
  const { operation_id, card_version_approved, route, result, confirmation } = fields(value);
  return (
    isRecordedRoute(route) &&
    isString(operation_id) &&
    Number.isSafeInteger(card_version_approved) &&
    (result === null || isSendResult(fields(result))) &&
    (confirmation === null || isConfirmation(fields(confirmation)))
  );
}
const isSendResult = ({ kind, reason }: Record<string, unknown>) =>
  kind === "sent" || ((kind === "not_sent" || kind === "unknown") && isString(reason));
const isConfirmation = ({ card_version, result }: Record<string, unknown>) =>
  Number.isSafeInteger(card_version) && (result === "sent" || result === "not_sent");

function parseCard(value: unknown): ApprovalCardDetail {
  const card = fields(value);
  const { card_id, channel_id, snapshot_hash, decider, card_version, state, simulated_send_id } = card;
  const { send_route, send_attempts } = card;
  const { recipient, body, subject } = fields(card["payload"]);
  const valid =
    [card_id, channel_id, snapshot_hash, decider, recipient, body].every(isString) &&
    (subject === undefined || isString(subject)) &&
    (simulated_send_id === null || isString(simulated_send_id)) &&
    Number.isSafeInteger(card_version) &&
    isTaskState(state) &&
    isSendRoute(send_route) &&
    Array.isArray(send_attempts) &&
    send_attempts.every(isSendAttempt);
  if (!valid) throw new LiveError("response");
  return { ...(value as ApprovalCardDetail), send_attempts: send_attempts.map(withRoute) };
}

function parseApproveOutcome(value: unknown): ApproveOutcome {
  const { card_version, state, simulated_send_id, recipient, body } = fields(value);
  const valid =
    Number.isSafeInteger(card_version) &&
    isTaskState(state) &&
    (simulated_send_id === null || isString(simulated_send_id)) &&
    isString(recipient) &&
    isString(body);
  if (!valid) throw new LiveError("response");
  return value as ApproveOutcome;
}

function parseReviseOutcome(value: unknown): ReviseOutcome {
  const { card_version, snapshot_hash, state } = fields(value);
  if (!Number.isSafeInteger(card_version) || !isString(snapshot_hash) || !isTaskState(state)) {
    throw new LiveError("response");
  }
  return value as ReviseOutcome;
}
