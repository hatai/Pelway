import type {
  ApproveError,
  ApproveOutcome,
  ApproveRequest,
  CardId,
  CommentError,
  CommentSaved,
  IdempotencyKey,
  SaveCommentRequest,
  SendRouteKind,
  TaskState,
} from "@pelway/contracts";
import { COMMENT_MAX_CHARS, parseCommentBody, parseIdempotencyKey, type Result } from "./contract";

export interface KeySource {
  freshKey(): IdempotencyKey;
}
export interface Clock {
  nowMs(): number;
}
export interface CardView {
  card_id: CardId;
  card_version: number;
  snapshot_hash: string;
  /** 見せている送り方。 */
  send_route: SendRouteKind;
  state: TaskState;
}
export type ReloadReason =
  | { kind: "version_conflict"; current_version: number }
  | { kind: "snapshot_mismatch" }
  | { kind: "send_route_mismatch" }
  | { kind: "not_awaiting_approval"; state: TaskState }
  | { kind: "card_not_found" }
  | { kind: "not_decider" }
  | { kind: "cannot_send"; code: CannotSendCode };
/** 今の内容か操作者では外部へ送れない理由。カードは変わっていない。 */
export type CannotSendCode = Extract<
  ApproveError["code"],
  | "not_human"
  | "expired"
  | "recipient_not_an_address"
  | "recipient_not_allowed"
  | "sender_mismatch"
  | "mail_content_unsupported"
>;
export type BugReason = "idempotency_key_reused" | "card_id_mismatch";
export type Notice =
  | { kind: "cannot_check_approval" }
  | { kind: "needs_reload"; reason: ReloadReason }
  | { kind: "client_bug"; reason: BugReason }
  | { kind: "comment_blank" }
  | { kind: "comment_too_long"; max_chars: number }
  | { kind: "comment_locked" };
export type CommentAttempt = { type: "send"; request: SaveCommentRequest } | { type: "reject"; notice: Notice };
export type Effect =
  | { type: "approve"; request: ApproveRequest }
  | { type: "save_comment"; request: SaveCommentRequest }
  | { type: "notice"; notice: Notice };

type Phase =
  | { name: "idle" }
  | { name: "awaiting_response"; key: IdempotencyKey; checks: number; pressedAtMs: number }
  | { name: "recheck_scheduled"; key: IdempotencyKey; checks: number; pressedAtMs: number; runAtMs: number }
  | { name: "cannot_check"; key: IdempotencyKey }
  | { name: "needs_reload"; reason: ReloadReason }
  | { name: "client_bug"; reason: BugReason }
  | { name: "approved" };

const RECHECK_DELAYS_MS = [1000, 2000, 4000] as const;
/** 承認を押してから、もう一度押さなくても送ってよい時間。 */
export const APPROVE_WINDOW_MS = 60_000;

export class ApprovalMachine {
  private cardView: CardView;
  private phase: Phase = { name: "idle" };

  constructor(
    card: CardView,
    private readonly keys: KeySource,
    private readonly clock: Clock,
  ) {
    this.cardView = { ...card };
  }

  card(): Readonly<CardView> {
    return { ...this.cardView };
  }
  commentEditable(): boolean {
    return (
      this.cardView.state === "awaiting_send_approval" &&
      this.phase.name !== "needs_reload" &&
      this.phase.name !== "client_bug" &&
      this.phase.name !== "approved"
    );
  }
  approveButtonEnabled(): boolean {
    return (
      (this.phase.name === "idle" || this.phase.name === "cannot_check") &&
      this.cardView.state === "awaiting_send_approval"
    );
  }

  pressApprove(): Effect | null {
    if (this.cardView.state !== "awaiting_send_approval") return null;
    let key: IdempotencyKey;
    if (this.phase.name === "idle") {
      const fresh = parseIdempotencyKey(this.keys.freshKey());
      if (fresh === null) throw new Error("KeySource returned an invalid idempotency key");
      key = fresh;
    } else if (this.phase.name === "cannot_check") key = this.phase.key;
    else return null;
    const request = this.approveRequest(key);
    this.phase = { name: "awaiting_response", key, checks: 0, pressedAtMs: this.clock.nowMs() };
    return { type: "approve", request };
  }

  poll(): Effect | null {
    if (this.phase.name !== "recheck_scheduled") return null;
    const { key, checks, pressedAtMs, runAtMs } = this.phase;
    if (this.clock.nowMs() < runAtMs && !this.isExpired(pressedAtMs)) return null;
    const request = this.approveRequest(key);
    this.phase = { name: "awaiting_response", key, checks: checks + 1, pressedAtMs };
    return { type: "approve", request };
  }

  /**
   * 承認を送る直前に呼ぶ。押してから時間がたち過ぎていれば、送るのをやめて押し直しを待つ状態に移り、true を返す。
   */
  giveUpIfExpired(): boolean {
    if (this.phase.name !== "awaiting_response") return false;
    if (!this.isExpired(this.phase.pressedAtMs)) return false;
    this.phase = { name: "cannot_check", key: this.phase.key };
    return true;
  }

  onApproveResponse(result: Result<ApproveOutcome, ApproveError>): Effect | null {
    if (this.phase.name !== "awaiting_response") return null;
    const { key, checks, pressedAtMs } = this.phase;
    if (result.ok) {
      this.cardView = { ...this.cardView, state: result.value.state };
      this.phase = { name: "approved" };
      return null;
    }
    const error = result.error;
    switch (error.code) {
      case "approval_in_progress": {
        const delay = RECHECK_DELAYS_MS[checks];
        if (delay === undefined) {
          this.phase = { name: "cannot_check", key };
          return { type: "notice", notice: { kind: "cannot_check_approval" } };
        }
        this.phase = { name: "recheck_scheduled", key, checks, pressedAtMs, runAtMs: this.clock.nowMs() + delay };
        return null;
      }
      case "version_conflict":
        return this.enterNeedsReload({ kind: "version_conflict", current_version: error.current_version });
      case "snapshot_mismatch":
        return this.enterNeedsReload({ kind: "snapshot_mismatch" });
      case "send_route_mismatch":
        return this.enterNeedsReload({ kind: "send_route_mismatch" });
      case "not_awaiting_approval":
        return this.enterNeedsReload({ kind: "not_awaiting_approval", state: error.state });
      case "card_not_found":
        return this.enterNeedsReload({ kind: "card_not_found" });
      case "not_decider":
        return this.enterNeedsReload({ kind: "not_decider" });
      case "recipient_not_allowed":
      case "sender_mismatch":
        // カードはそのままで、サーバーの設定が直れば送れる。もう一度押すまでは送らない。
        this.phase = { name: "idle" };
        return { type: "notice", notice: { kind: "needs_reload", reason: { kind: "cannot_send", code: error.code } } };
      case "not_human":
      case "expired":
      case "recipient_not_an_address":
      case "mail_content_unsupported":
        return this.enterNeedsReload({ kind: "cannot_send", code: error.code });
      case "idempotency_key_reused":
      case "card_id_mismatch":
        this.phase = { name: "client_bug", reason: error.code };
        return { type: "notice", notice: { kind: "client_bug", reason: error.code } };
    }
  }

  requestSaveComment(body: string): CommentAttempt {
    if (!this.commentEditable()) return { type: "reject", notice: { kind: "comment_locked" } };
    const parsed = parseCommentBody(body);
    if (!parsed.ok) {
      switch (parsed.error.code) {
        case "empty_body":
          return { type: "reject", notice: { kind: "comment_blank" } };
        case "too_long":
          return { type: "reject", notice: { kind: "comment_too_long", max_chars: COMMENT_MAX_CHARS } };
        case "card_not_found":
        case "not_awaiting_approval":
          throw new Error(`client-side comment validation cannot produce ${parsed.error.code}`);
      }
    }
    return { type: "send", request: { card_id: this.cardView.card_id, body: parsed.value } };
  }

  onCommentSaved(saved: CommentSaved): void {
    if (saved.card_id === this.cardView.card_id) {
      this.cardView = { ...this.cardView, snapshot_hash: saved.snapshot_hash };
    }
  }
  onCommentError(error: CommentError): Effect | null {
    switch (error.code) {
      case "not_awaiting_approval":
        return this.enterNeedsReload({ kind: "not_awaiting_approval", state: error.state });
      case "card_not_found":
        return this.enterNeedsReload({ kind: "card_not_found" });
      case "empty_body":
      case "too_long":
        return null;
    }
  }
  reload(card: CardView): void {
    this.cardView = { ...card };
    this.phase = { name: "idle" };
  }

  /** 時計が押した時刻より前に戻ったときは、たった時間が分からないので、過ぎたとみなす。 */
  private isExpired(pressedAtMs: number): boolean {
    const elapsed = this.clock.nowMs() - pressedAtMs;
    return elapsed < 0 || elapsed >= APPROVE_WINDOW_MS;
  }

  private approveRequest(key: IdempotencyKey): ApproveRequest {
    return {
      card_id: this.cardView.card_id,
      card_version: this.cardView.card_version,
      snapshot_hash: this.cardView.snapshot_hash,
      send_route: this.cardView.send_route,
      idempotency_key: key,
    };
  }
  private enterNeedsReload(reason: ReloadReason): Effect {
    this.phase = { name: "needs_reload", reason };
    return { type: "notice", notice: { kind: "needs_reload", reason } };
  }
}
