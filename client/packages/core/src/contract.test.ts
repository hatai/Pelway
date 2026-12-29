import { describe, expect, test } from "bun:test";
import type {
  CardId as GeneratedCardId,
  CommentSaved as GeneratedCommentSaved,
  TaskState as GeneratedTaskState,
} from "@pelway/contracts";
import {
  COMMENT_MAX_CHARS,
  approvePath,
  channelApprovalsPath,
  commentLen,
  commentsPath,
  isSendSide,
  parseIdempotencyKey,
  validateComment,
  type ApproveError,
  type CardId,
  type CommentError,
  type CommentSaved,
  type TaskState,
} from "./contract";

const flags = (count: number) => "🇯🇵".repeat(count);
const tooLong = { ok: false, error: { code: "too_long", max_chars: COMMENT_MAX_CHARS } } as const;

describe("contract types", () => {
  test("ts-rs の契約型を core から使える", () => {
    const cardId: CardId = "card-1";
    const state: TaskState = "awaiting_send_approval";
    const saved: CommentSaved = {
      card_id: cardId,
      comment_id: "cmt-1",
      card_version: 1,
      snapshot_hash: "sha256:abc",
      state,
    };
    const generatedCardId: GeneratedCardId = cardId;
    const generatedSaved: GeneratedCommentSaved = saved;
    const generatedState: GeneratedTaskState = state;
    const reexportedCardId: CardId = generatedCardId;
    const reexportedSaved: CommentSaved = generatedSaved;
    const reexportedState: TaskState = generatedState;
    expect(reexportedSaved.card_version).toBe(1);
    expect(isSendSide(reexportedState)).toBe(false);
    expect(reexportedCardId).toBe("card-1");
    expect(String(reexportedCardId)).toBe("card-1");
  });

  test("経路は、置換記号を含む ID でもそのまま挿入する", () => {
    for (const cardId of ["card-1", "card$&", "card$'tail", "card$`tail", "card$$end"]) {
      expect(commentsPath(cardId)).toBe(`/v1/approvals/${cardId}/comments`);
      expect(approvePath(cardId)).toBe(`/v1/approvals/${cardId}/approve`);
      expect(channelApprovalsPath(cardId)).toBe(`/v1/channels/${cardId}/approvals`);
    }
  });

  test("commentLen は結合文字や国旗もコードポイント数で数える", () => {
    const cases: Array<[string, number]> = [
      ["", 0],
      ["abc", 3],
      ["合成データ", 5],
      ["😀", 1],
      ["é", 2],
      ["1行目\n2行目", 7],
      ["🇯🇵", 2],
      ["👨‍👩‍👧", 5],
    ];
    for (const [value, len] of cases) expect(commentLen(value)).toBe(len);
  });

  test("validateComment は 4000 コードポイントちょうどを通し 4001 を拒否する", () => {
    const exactFlags = flags(COMMENT_MAX_CHARS / 2);
    const exactEmoji = "😀".repeat(COMMENT_MAX_CHARS);
    for (const value of [exactFlags, exactEmoji]) {
      expect(commentLen(value)).toBe(COMMENT_MAX_CHARS);
      expect(new TextEncoder().encode(value).length).toBe(COMMENT_MAX_CHARS * 4);
      expect(validateComment(value)).toEqual({ ok: true, value: null });
    }
    expect(commentLen(`${exactFlags}́`)).toBe(COMMENT_MAX_CHARS + 1);
    expect(validateComment(`${exactFlags}́`)).toEqual(tooLong);
    expect(validateComment(`${exactEmoji}😀`)).toEqual(tooLong);
  });

  test("validateComment は空白だけの本文を拒否する", () => {
    for (const blank of ["", " ", "\n", " \n\t ", "　", "\u0085"]) {
      expect(validateComment(blank)).toEqual({ ok: false, error: { code: "empty_body" } });
    }
    expect(validateComment("\n了解\n")).toEqual({ ok: true, value: null });
    expect(validateComment("\uFEFF")).toEqual({ ok: true, value: null });
  });

  test("ApproveError の code と payload が契約どおり", () => {
    const cases: Array<[ApproveError, string]> = [
      [{ code: "version_conflict", current_version: 3 }, '{"code":"version_conflict","current_version":3}'],
      [{ code: "snapshot_mismatch" }, '{"code":"snapshot_mismatch"}'],
      [
        { code: "not_awaiting_approval", state: "sent_awaiting_reply" },
        '{"code":"not_awaiting_approval","state":"sent_awaiting_reply"}',
      ],
      [{ code: "approval_in_progress" }, '{"code":"approval_in_progress"}'],
      [{ code: "idempotency_key_reused" }, '{"code":"idempotency_key_reused"}'],
      [{ code: "card_id_mismatch" }, '{"code":"card_id_mismatch"}'],
      [{ code: "card_not_found" }, '{"code":"card_not_found"}'],
    ];
    for (const [value, json] of cases) expect(JSON.stringify(value)).toBe(json);
  });

  test("CommentError の code と payload が契約どおり", () => {
    const cases: Array<[CommentError, string]> = [
      [{ code: "not_awaiting_approval", state: "sending" }, '{"code":"not_awaiting_approval","state":"sending"}'],
      [{ code: "empty_body" }, '{"code":"empty_body"}'],
      [{ code: "too_long", max_chars: 4000 }, '{"code":"too_long","max_chars":4000}'],
      [{ code: "card_not_found" }, '{"code":"card_not_found"}'],
    ];
    for (const [value, json] of cases) expect(JSON.stringify(value)).toBe(json);
  });

  test("idempotency key は 16〜128 文字の ASCII 英数・-・_ だけを受け付ける", () => {
    expect(parseIdempotencyKey("3f1c2a9e-7b4d-4e21-9a0f-1c2d3e4f5a6b")).toBe("3f1c2a9e-7b4d-4e21-9a0f-1c2d3e4f5a6b");
    for (const value of ["short", "a".repeat(129), "has space in the key!!", ""]) {
      expect(parseIdempotencyKey(value)).toBeNull();
    }
  });

  test("TaskState の送信側判定が契約と同じ", () => {
    const cases: Array<[TaskState, boolean]> = [
      ["awaiting_send_approval", false],
      ["sending", true],
      ["sent_awaiting_reply", true],
      ["outcome_unknown", true],
      ["done", false],
    ];
    for (const [state, expected] of cases) expect(isSendSide(state)).toBe(expected);
  });
});
