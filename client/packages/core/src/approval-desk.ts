// 表示中のチャンネルの承認カードを並べて持つ。カードごとの承認の可否と連打の防止は ApprovalMachine に任せ、
// ここは「どの版を見せているか」と「サーバーの今の版」の差を持つ。通信はしない（`live.ts` が行う）。
import type {
  ApprovalCardDetail,
  ApproveError,
  ApproveOutcome,
  ApproveRequest,
  CardId,
  ReviseOutcome,
} from "@pelway/contracts";
import { ApprovalMachine, type CannotSendCode, type CardView, type Clock, type KeySource } from "./approval";
import type { Result } from "./contract";

/**
 * `cannot_check` はもう一度押すと同じ冪等キーで確かめる。`refused` はこの版のままでは承認できない。
 * それ以外は、サーバーが送る前に断った理由。設定で直る理由なら、`canAct` のまま残る。
 */
export type ApprovalProblem = "cannot_check" | "refused" | CannotSendCode;

export interface ApprovalView {
  /** 見せている版。サーバーの今の版とは限らない（`outdated`）。 */
  readonly card: ApprovalCardDetail;
  /** このカードを最初に見つけたときの、最後の発言。カードはこの発言の後に置く。 */
  readonly afterMessageId: string | null;
  /** 承認も改訂もできる。承認者かどうかは見ない。 */
  readonly canAct: boolean;
  /** 承認を送り、結果を待っている。 */
  readonly checking: boolean;
  /** 見せている版がもう承認できない。`hasLatest` なら `showLatest` で今の版に替えられる。 */
  readonly outdated: boolean;
  readonly hasLatest: boolean;
  /** 今の版と違うのは送り方だけ。 */
  readonly routeChanged: boolean;
  /** 一度改訂されたか、送られずに戻ってきた版なので、承認し直しが要る。 */
  readonly needsReapproval: boolean;
  readonly problem: ApprovalProblem | null;
}

interface Entry {
  card: ApprovalCardDetail;
  latest: ApprovalCardDetail;
  readonly machine: ApprovalMachine;
  readonly afterMessageId: string | null;
  /** 結果を待っている承認の冪等キー。 */
  pendingKey: string | null;
  revising: boolean;
  stale: boolean;
  problem: ApprovalProblem | null;
}

/** 作られたばかりのカードの版。改訂と状態の変化のたびに増える。 */
const FIRST_VERSION = 1;

const viewOf = ({ card_id, card_version, snapshot_hash, send_route, state }: ApprovalCardDetail): CardView => ({
  card_id,
  card_version,
  snapshot_hash,
  send_route: send_route.kind,
  state,
});
const isAwaiting = (card: ApprovalCardDetail) => card.state === "awaiting_send_approval";
const fromOf = ({ send_route }: ApprovalCardDetail) => (send_route.kind === "simulated" ? null : send_route.from);
const isSameRoute = (a: ApprovalCardDetail, b: ApprovalCardDetail) =>
  a.send_route.kind === b.send_route.kind && fromOf(a) === fromOf(b);
/** 送信を始めたときは、版を上げずに状態だけが変わる。 */
const isSameVersion = (a: ApprovalCardDetail, b: ApprovalCardDetail) =>
  a.card_version === b.card_version && a.snapshot_hash === b.snapshot_hash && a.state === b.state;
/** 承認の対象、状態、送り方が同じか。 */
const isSame = (a: ApprovalCardDetail, b: ApprovalCardDetail) => isSameVersion(a, b) && isSameRoute(a, b);

export class ApprovalDesk {
  #entries = new Map<CardId, Entry>();

  constructor(
    private readonly keys: KeySource,
    private readonly clock: Clock,
  ) {}

  views(): ApprovalView[] {
    return [...this.#entries.values()].map((entry) => {
      const hasLatest = !isSame(entry.card, entry.latest);
      const outdated = entry.stale || hasLatest;
      return {
        card: entry.card,
        afterMessageId: entry.afterMessageId,
        canAct: canAct(entry),
        checking: entry.pendingKey !== null,
        outdated,
        hasLatest,
        routeChanged: hasLatest && isSameVersion(entry.card, entry.latest),
        needsReapproval: isAwaiting(entry.card) && entry.card.card_version > FIRST_VERSION,
        problem: entry.problem,
      };
    });
  }

  /**
   * サーバーから取り直したカードに合わせる。一覧に無いカードは消す。
   */
  sync(cards: readonly ApprovalCardDetail[], lastMessageId: string | null): void {
    const next = new Map<CardId, Entry>();
    for (const latest of cards) {
      const entry = this.#entries.get(latest.card_id) ?? this.#create(latest, lastMessageId);
      receive(entry, latest);
      next.set(latest.card_id, entry);
    }
    this.#entries = next;
  }

  showLatest(cardId: CardId): void {
    const entry = this.#entries.get(cardId);
    if (entry !== undefined && !isSame(entry.card, entry.latest)) adopt(entry);
  }

  /** 操作の直後に取り直した 1 枚に合わせる。 */
  update(card: ApprovalCardDetail): void {
    const entry = this.#entries.get(card.card_id);
    if (entry !== undefined) receive(entry, card);
  }

  /** 結果不明を確定できるカード。確定できない状態のときと、操作する人が承認者でないときは null。 */
  confirmable(cardId: CardId, operatorId: string): ApprovalCardDetail | null {
    const card = this.#entries.get(cardId)?.card;
    return card?.state === "outcome_unknown" && card.decider === operatorId ? card : null;
  }

  /** 承認ボタン。押せないときと、操作する人が承認者でないときは null。 */
  pressApprove(cardId: CardId, operatorId: string): ApproveRequest | null {
    const entry = this.#actable(cardId, operatorId);
    const effect = entry?.machine.pressApprove();
    if (entry === undefined || effect?.type !== "approve") return null;
    entry.pendingKey = effect.request.idempotency_key;
    entry.problem = null;
    return effect.request;
  }

  /** 結果が分からなかった承認のうち、もう一度確かめる時刻になったもの。同じ冪等キーで送る。 */
  dueRechecks(): { request: ApproveRequest; operatorId: string }[] {
    return [...this.#entries.values()].flatMap(({ machine, card }) => {
      const effect = machine.poll();
      return effect?.type === "approve" ? [{ request: effect.request, operatorId: card.decider }] : [];
    });
  }

  /** 承認を送る直前に呼ぶ。押してから時間がたち過ぎていれば、もう一度押すのを待つ状態にして true を返す。 */
  giveUpIfExpired(request: ApproveRequest): boolean {
    const entry = this.#entries.get(request.card_id);
    if (entry?.pendingKey !== request.idempotency_key || !entry.machine.giveUpIfExpired()) return false;
    entry.pendingKey = null;
    entry.problem = "cannot_check";
    return true;
  }

  /** 応答が無いなど、承認されたか分からないときは `approval_in_progress` を渡す。 */
  onApproveResult(request: ApproveRequest, result: Result<ApproveOutcome, ApproveError>): void {
    const entry = this.#entries.get(request.card_id);
    // 待っている間に今の版へ替わったカードには、前の承認の結果を当てはめない。
    if (entry === undefined || entry.pendingKey !== request.idempotency_key) return;
    const effect = entry.machine.onApproveResponse(result);
    if (result.ok) {
      const { card_version, state, simulated_send_id, recipient, body } = result.value;
      const payload = { ...entry.card.payload, recipient, body };
      entry.latest = { ...entry.card, card_version, state, simulated_send_id, payload };
      adopt(entry);
      return;
    }
    // 状態機械が知らせを出さない失敗は、間を置いて確かめ直す予約をしたもの。
    if (effect?.type !== "notice") return;
    entry.pendingKey = null;
    const { notice } = effect;
    if (notice.kind === "cannot_check_approval") entry.problem = "cannot_check";
    else if (notice.kind === "needs_reload" && isStaleReason(notice.reason.kind)) entry.stale = true;
    else if (notice.kind === "needs_reload" && notice.reason.kind === "cannot_send") entry.problem = notice.reason.code;
    else entry.problem = "refused";
  }

  /** 改訂を始める。見せている版を返し、`finishRevise` までは承認も改訂も止める。 */
  startRevise(cardId: CardId, operatorId: string): ApprovalCardDetail | null {
    const entry = this.#actable(cardId, operatorId);
    if (entry === undefined) return null;
    entry.revising = true;
    return entry.card;
  }

  /** 改訂の結果。`conflict` は、見せている版がもう今の版でないとき。 */
  finishRevise(cardId: CardId, result: { outcome: ReviseOutcome; body: string } | "conflict" | "failed"): void {
    const entry = this.#entries.get(cardId);
    if (entry === undefined) return;
    entry.revising = false;
    if (result === "conflict") entry.stale = true;
    if (typeof result === "string") return;
    const { card_version, snapshot_hash, state } = result.outcome;
    const payload = { ...entry.card.payload, body: result.body };
    entry.latest = { ...entry.card, card_version, snapshot_hash, state, payload };
    adopt(entry);
  }

  #actable(cardId: CardId, operatorId: string): Entry | undefined {
    const entry = this.#entries.get(cardId);
    return entry !== undefined && canAct(entry) && entry.card.decider === operatorId ? entry : undefined;
  }

  #create(card: ApprovalCardDetail, afterMessageId: string | null): Entry {
    const machine = new ApprovalMachine(viewOf(card), this.keys, this.clock);
    return {
      card,
      latest: card,
      machine,
      afterMessageId,
      pendingKey: null,
      revising: false,
      stale: false,
      problem: null,
    };
  }
}

const canAct = (entry: Entry) =>
  entry.machine.approveButtonEnabled() && !entry.revising && !entry.stale && isSame(entry.card, entry.latest);

const isStaleReason = (kind: string) =>
  ["version_conflict", "snapshot_mismatch", "send_route_mismatch", "not_awaiting_approval"].includes(kind);

/**
 * サーバーの今のカードを受け取る。
 *
 * 承認待ちのまま中身か送り方が変わったカードは、見せている版を残して承認だけ止める。読んでいない
 * 内容に差し替わった直後のボタンを、前の内容のつもりで押させないため。
 */
function receive(entry: Entry, latest: ApprovalCardDetail): void {
  const deciderChanged = entry.card.decider !== latest.decider;
  const isChanged = entry.card.snapshot_hash !== latest.snapshot_hash || !isSameRoute(entry.card, latest);
  const isUnread = isAwaiting(entry.card) && isAwaiting(latest) && isChanged;
  entry.latest = latest;
  if (isSame(entry.card, latest)) {
    entry.card = latest;
    if (entry.stale || deciderChanged) adopt(entry);
  } else if (!isUnread) adopt(entry);
}

/** サーバーの今の版を見せ、承認の途中の状態を捨てる。 */
function adopt(entry: Entry): void {
  entry.card = entry.latest;
  entry.machine.reload(viewOf(entry.latest));
  entry.pendingKey = null;
  entry.stale = false;
  entry.problem = null;
}
