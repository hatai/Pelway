import type { CardId, CommentError, IdempotencyKey, TaskState } from "@pelway/contracts";
import { isRustWhitespaceOnly } from "./rust-whitespace";

export type {
  ApproveError,
  ApproveOutcome,
  ApproveRequest,
  CardId,
  ChannelId,
  CommentError,
  CommentId,
  CommentSaved,
  CreateDecisionError,
  CreateDecisionRequest,
  DecideRequest,
  DecisionCard,
  DecisionError,
  DecisionId,
  DecisionListItem,
  DecisionOption,
  DecisionOutcome,
  IdempotencyKey,
  MemberId,
  MessageId,
  OptionId,
  SaveCommentRequest,
  SimulatedSendId,
  TaskState,
  WorkspaceId,
} from "@pelway/contracts";

export type TsMs = number;
export type Result<T, E> = { ok: true; value: T } | { ok: false; error: E };
export const ok = <T>(value: T): Result<T, never> => ({ ok: true, value });
export const err = <E>(error: E): Result<never, E> => ({ ok: false, error });

export const COMMENT_MAX_CHARS = 4000;
export const COMMENTS_PATH = "/v1/approvals/{card_id}/comments";
export const APPROVE_PATH = "/v1/approvals/{card_id}/approve";
export const REVISE_PATH = "/v1/approvals/{card_id}/revise";
export const OUTCOME_PATH = "/v1/approvals/{card_id}/outcome";
export const CARD_PATH = "/v1/approvals/{card_id}";
export const commentsPath = (cardId: CardId) => COMMENTS_PATH.replace("{card_id}", () => cardId);
export const approvePath = (cardId: CardId) => APPROVE_PATH.replace("{card_id}", () => cardId);
export const revisePath = (cardId: CardId) => REVISE_PATH.replace("{card_id}", () => cardId);
export const outcomePath = (cardId: CardId) => OUTCOME_PATH.replace("{card_id}", () => cardId);
export const cardPath = (cardId: CardId) => CARD_PATH.replace("{card_id}", () => cardId);
export const commentLen = (value: string) => [...value].length;
export function validateComment(body: string): Result<null, CommentError> {
  if (isRustWhitespaceOnly(body)) return { ok: false, error: { code: "empty_body" } };
  if (commentLen(body) > COMMENT_MAX_CHARS) {
    return { ok: false, error: { code: "too_long", max_chars: COMMENT_MAX_CHARS } };
  }
  return { ok: true, value: null };
}

export function parseCommentBody(body: string): Result<string, CommentError> {
  const valid = validateComment(body);
  return valid.ok ? ok(body) : valid;
}

export function parseIdempotencyKey(value: string): IdempotencyKey | null {
  return value.length >= 16 && value.length <= 128 && /^[A-Za-z0-9_-]+$/.test(value) ? value : null;
}

export const isSendSide = (state: TaskState) =>
  state === "sending" || state === "sent_awaiting_reply" || state === "outcome_unknown";
