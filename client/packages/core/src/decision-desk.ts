// 見つけた判断待ちを並べて持つ。サーバーは決定の前の判断待ちしか一覧に出さないので、決定の結果はここに残す。
// 通信はしない（`live.ts` が行う）。
import type {
  DecideRequest,
  DecisionId,
  DecisionListItem,
  DecisionOutcome,
  MemberId,
  OptionId,
} from "@pelway/contracts";

export interface DecisionView {
  readonly item: DecisionListItem;
  /** この判断待ちを最初に見つけたときの、最後の発言。カードはこの発言の後に置く。 */
  readonly afterMessageId: string | null;
  /** 決定を送り、結果を待っている。 */
  readonly deciding: boolean;
  /** この画面から決めた結果。 */
  readonly outcome: DecisionOutcome | null;
  /** この画面から決めていないのに、待っている一覧から外れた。何に決まったかはサーバーから読めない。 */
  readonly closed: boolean;
  /** 前に送った決定が、サーバーに残らなかった。もう一度決められる。 */
  readonly failed: boolean;
}

interface Entry extends DecisionView {
  /** 送った決定。結果が分かるまで持つ。 */
  readonly request: DecideRequest | null;
  /** 応答が届かず、決まったか分からない。 */
  readonly unconfirmed: boolean;
}

const IDLE = { deciding: false, outcome: null, closed: false, failed: false, request: null, unconfirmed: false };

export class DecisionDesk {
  #entries = new Map<DecisionId, Entry>();

  /** 待ち始めた順。 */
  views(): DecisionView[] {
    return [...this.#entries.values()].sort(
      (a, b) => a.item.waiting_since - b.item.waiting_since || a.item.decision_id.localeCompare(b.item.decision_id),
    );
  }

  /** `viewerId` の判断待ちの一覧に合わせる。ほかの人の判断待ちは、この一覧からは分からないので変えない。 */
  sync(items: readonly DecisionListItem[], viewerId: MemberId, lastMessageId: string | null): void {
    const listed = new Set(items.map((item) => item.decision_id));
    for (const item of items) {
      const known = this.#entries.get(item.decision_id);
      // 決まった判断は待ちに戻らない。戻ったように見えるのは、サーバーが作り直されて同じ ID を振ったとき。
      const isSame = known?.item.waiting_since === item.waiting_since && known.outcome === null && !known.closed;
      if (!isSame) this.#entries.set(item.decision_id, { ...IDLE, item, afterMessageId: lastMessageId });
      // まだ待っているなら、応答の届かなかった決定は残っていない。
      else if (known.unconfirmed) this.#entries.set(item.decision_id, { ...known, ...IDLE, item, failed: true });
      else this.#entries.set(item.decision_id, { ...known, item });
    }
    for (const [id, entry] of this.#entries) {
      const isGone = entry.item.decider === viewerId && !listed.has(id);
      if (isGone && entry.outcome === null && entry.request === null) this.#close(entry);
    }
  }

  /** 済んだ判断のうち、依頼の発言が無くなったものを消す。サーバーが作り直されたときに、前の判断を残さないため。 */
  prune(channelId: string, messageIds: ReadonlySet<string>): void {
    for (const [id, { item, outcome, closed }] of this.#entries) {
      const isOver = outcome !== null || closed;
      if (isOver && item.channel_id === channelId && !messageIds.has(item.request_message_id)) this.#entries.delete(id);
    }
  }

  /** 決定ボタン。押せないときと、操作する人が決定者でないときは null。 */
  pressDecide(decisionId: DecisionId, optionId: OptionId, operatorId: MemberId): DecideRequest | null {
    const entry = this.#entries.get(decisionId);
    if (entry === undefined || entry.item.decider !== operatorId) return null;
    if (entry.request !== null || entry.outcome !== null || entry.closed) return null;
    const request = { decision_id: decisionId, version: entry.item.version, option_id: optionId };
    this.#entries.set(decisionId, { ...entry, ...IDLE, deciding: true, request });
    return request;
  }

  /**
   * 応答が届かなかった決定のうち、待っている一覧から外れたもの。決まっているので、同じ内容を送ると結果が返る。
   * `sync` の直後に呼ぶ。
   */
  dueReplays(viewerId: MemberId): DecideRequest[] {
    return [...this.#entries.values()].flatMap(({ unconfirmed, request, item }) =>
      unconfirmed && request !== null && item.decider === viewerId ? [request] : [],
    );
  }

  /** この決定の結果をまだ待っているか。`sync` で別の判断に替わると false になる。 */
  isAwaiting(request: DecideRequest): boolean {
    return this.#entries.get(request.decision_id)?.request === request;
  }

  /** `closed` は、もう決まっているか、判断が無くなっていて、選び直せないとき。`unknown` は、決まったか分からないとき。 */
  onResult(request: DecideRequest, result: DecisionOutcome | "closed" | "refused" | "unknown"): void {
    const entry = this.#entries.get(request.decision_id);
    if (entry === undefined || entry.request !== request) return;
    if (result === "closed") this.#close(entry);
    else if (result === "unknown") this.#entries.set(request.decision_id, { ...entry, unconfirmed: true });
    else if (result === "refused") this.#entries.set(request.decision_id, { ...entry, ...IDLE, failed: true });
    else this.#entries.set(request.decision_id, { ...entry, ...IDLE, outcome: result });
  }

  #close(entry: Entry): void {
    this.#entries.set(entry.item.decision_id, { ...entry, ...IDLE, closed: true });
  }
}
