import type { CardId, CommentError, DecisionId, IdempotencyKey, TaskState, WorkspaceId } from "@pelway/contracts";
import { isRustWhitespaceOnly } from "./rust-whitespace";

export type { ApproveError, CardId, CommentError, CommentSaved, IdempotencyKey, TaskState } from "@pelway/contracts";

export type TsMs = number;
export type Result<T, E> = { ok: true; value: T } | { ok: false; error: E };
export const ok = <T>(value: T): Result<T, never> => ({ ok: true, value });
export const err = <E>(error: E): Result<never, E> => ({ ok: false, error });

export const COMMENT_MAX_CHARS = 4000;
const COMMENTS_PATH = "/v1/approvals/{card_id}/comments";
const APPROVE_PATH = "/v1/approvals/{card_id}/approve";
const REVISE_PATH = "/v1/approvals/{card_id}/revise";
const OUTCOME_PATH = "/v1/approvals/{card_id}/outcome";
const CARD_PATH = "/v1/approvals/{card_id}";
const CHANNEL_APPROVALS_PATH = "/v1/channels/{channel_id}/approvals";
const CHANNEL_BOT_STATUS_PATH = "/v1/channels/{channel_id}/bot-status";
const ASSIGNEE_PATH = "/v1/approvals/{card_id}/assignee";
const HANDOVER_PATH = "/v1/approvals/{card_id}/handover";
const DECISIONS_PATH = "/v1/workspaces/{workspace_id}/decisions";
const DECIDE_PATH = "/v1/decisions/{decision_id}/decide";
export const SERVER_STATUS_PATH = "/v1/server/status";
export const decisionsPath = (id: WorkspaceId) => DECISIONS_PATH.replace("{workspace_id}", () => id);
export const decidePath = (id: DecisionId) => DECIDE_PATH.replace("{decision_id}", () => id);
export const commentsPath = (cardId: CardId) => COMMENTS_PATH.replace("{card_id}", () => cardId);
export const approvePath = (cardId: CardId) => APPROVE_PATH.replace("{card_id}", () => cardId);
export const revisePath = (cardId: CardId) => REVISE_PATH.replace("{card_id}", () => cardId);
export const outcomePath = (cardId: CardId) => OUTCOME_PATH.replace("{card_id}", () => cardId);
export const cardPath = (cardId: CardId) => CARD_PATH.replace("{card_id}", () => cardId);
export const channelApprovalsPath = (channelId: string) =>
  CHANNEL_APPROVALS_PATH.replace("{channel_id}", () => channelId);
export const channelBotStatusPath = (channelId: string) =>
  CHANNEL_BOT_STATUS_PATH.replace("{channel_id}", () => channelId);
export const assigneePath = (cardId: CardId) => ASSIGNEE_PATH.replace("{card_id}", () => cardId);
export const handoverPath = (cardId: CardId) => HANDOVER_PATH.replace("{card_id}", () => cardId);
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
