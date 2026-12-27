import { describe, expect, test } from "bun:test";
import type { ApproveError, ApproveOutcome, ApproveRequest, CommentError, TaskState } from "@pelway/contracts";
import { ApprovalMachine, type CardView, type Effect, type Notice, type ReloadReason } from "./approval";
import { err, ok, type Result } from "./contract";

const keys = () => {
  let issued = 0;
  return { freshKey: () => `test-key-${String(++issued).padStart(7, "0")}` };
};
const clock = () => {
  let now = 0;
  return {
    nowMs: () => now,
    advance: (ms: number) => {
      now += ms;
    },
  };
};
const cardV3 = (): CardView => ({
  card_id: "card-1",
  card_version: 3,
  snapshot_hash: "snap-a",
  send_route: "live",
  state: "awaiting_send_approval",
});
const cardWithState = (state: TaskState): CardView => ({ ...cardV3(), state });
const make = (card = cardV3()) => {
  const c = clock();
  return { c, m: new ApprovalMachine(card, keys(), c) };
};
const approveReqOf = (effect: Effect | null): ApproveRequest => {
  if (effect?.type !== "approve") throw new Error(`expected approve effect, got ${JSON.stringify(effect)}`);
  return effect.request;
};
const success: ApproveOutcome = {
  card_id: "card-1",
  card_version: 4,
  state: "sent_awaiting_reply",
  simulated_send_id: "send-1",
  recipient: "customer@example.invalid",
  body: "合成データの本文",
};
const inProgress: Result<ApproveOutcome, ApproveError> = err({ code: "approval_in_progress" });
const noticeEffect = (notice: Notice): Effect => ({ type: "notice", notice });
const needsReload = (reason: ReloadReason) => noticeEffect({ kind: "needs_reload", reason });
const locked = { type: "reject", notice: { kind: "comment_locked" } } as const;
const notAwaitingStates: TaskState[] = [
  "requested",
  "working",
  "awaiting_decision",
  "sending",
  "sent_awaiting_reply",
  "outcome_unknown",
  "stopped",
  "done",
];
const expectNoRetry = (m: ApprovalMachine) => {
  expect(m.pressApprove()).toBeNull();
  expect(m.poll()).toBeNull();
};

describe("approval machine", () => {
  test("新規押下は新しい冪等キーと表示中の版・snapshot を使い、通信中と成功後は再押下しない", () => {
    const { m } = make();
    expect(m.approveButtonEnabled()).toBe(true);
    expect(m.commentEditable()).toBe(true);
    expect(approveReqOf(m.pressApprove())).toEqual({
      card_id: "card-1",
      card_version: 3,
      snapshot_hash: "snap-a",
      send_route: "live",
      idempotency_key: "test-key-0000001",
    });
    expect(m.approveButtonEnabled()).toBe(false);
    expect(m.commentEditable()).toBe(true);
    expect(m.pressApprove()).toBeNull();
    expect(m.onApproveResponse(ok(success))).toBeNull();
    expect(m.card().state).toBe("sent_awaiting_reply");
    expect(m.commentEditable()).toBe(false);
    expectNoRetry(m);
  });

  test("承認待ちでないカードでは押せず冪等キーを消費しない", () => {
    for (const state of notAwaitingStates) {
      const { m } = make(cardWithState(state));
      expect(m.approveButtonEnabled()).toBe(false);
      expect(m.pressApprove()).toBeNull();
      m.reload(cardWithState(state));
      expect(m.approveButtonEnabled()).toBe(false);
      expect(m.pressApprove()).toBeNull();
      m.reload(cardV3());
      expect(approveReqOf(m.pressApprove()).idempotency_key).toBe("test-key-0000001");
    }
  });

  test("approval_in_progress は同じキーで 1 秒・2 秒・4 秒に確認し 3 回であきらめる", () => {
    const { c, m } = make();
    const first = approveReqOf(m.pressApprove());
    expect(m.onApproveResponse(inProgress)).toBeNull();
    for (const [index, delay] of [1000, 2000, 4000].entries()) {
      c.advance(delay - 1);
      expect(m.poll()).toBeNull();
      c.advance(1);
      expect(approveReqOf(m.poll()).idempotency_key).toBe(first.idempotency_key);
      const response = m.onApproveResponse(inProgress);
      if (index < 2) expect(response).toBeNull();
      else expect(response).toEqual(noticeEffect({ kind: "cannot_check_approval" }));
    }
    expect(m.poll()).toBeNull();
    expect(m.approveButtonEnabled()).toBe(true);
    expect(m.commentEditable()).toBe(true);
  });

  test("後の確認で承認が決まれば予約を消す", () => {
    const { c, m } = make();
    m.pressApprove();
    m.onApproveResponse(inProgress);
    c.advance(1000);
    m.poll();
    expect(m.onApproveResponse(ok(success))).toBeNull();
    expect(m.approveButtonEnabled()).toBe(false);
    expectNoRetry(m);
  });

  test("確認あきらめ後の再押下は同じキーで確認し直す", () => {
    const { c, m } = make();
    const first = approveReqOf(m.pressApprove());
    for (const delay of [1000, 2000, 4000]) {
      m.onApproveResponse(inProgress);
      c.advance(delay);
      approveReqOf(m.poll());
    }
    expect(m.onApproveResponse(inProgress)).toEqual(noticeEffect({ kind: "cannot_check_approval" }));
    const again = approveReqOf(m.pressApprove());
    expect(again).toEqual({ ...first, idempotency_key: first.idempotency_key });
    m.onApproveResponse(inProgress);
    c.advance(1000);
    expect(approveReqOf(m.poll()).idempotency_key).toBe(first.idempotency_key);
  });

  test("409・422・404・not_decider は読み直しを求め自動再送しない", () => {
    const cases: Array<[ApproveError, ReloadReason]> = [
      [
        { code: "version_conflict", current_version: 5 },
        { kind: "version_conflict", current_version: 5 },
      ],
      [{ code: "snapshot_mismatch" }, { kind: "snapshot_mismatch" }],
      [{ code: "send_route_mismatch" }, { kind: "send_route_mismatch" }],
      [
        { code: "not_awaiting_approval", state: "done" },
        { kind: "not_awaiting_approval", state: "done" },
      ],
      [{ code: "card_not_found" }, { kind: "card_not_found" }],
      [{ code: "not_decider" }, { kind: "not_decider" }],
      [{ code: "expired" }, { kind: "cannot_send", code: "expired" }],
      [{ code: "mail_content_unsupported" }, { kind: "cannot_send", code: "mail_content_unsupported" }],
    ];
    for (const [error, reason] of cases) {
      const { m } = make();
      m.pressApprove();
      expect(m.onApproveResponse(err(error))).toEqual(needsReload(reason));
      expect(m.approveButtonEnabled()).toBe(false);
      expect(m.commentEditable()).toBe(false);
      expectNoRetry(m);
    }
  });

  test("設定で直る理由で断られたら、自動では送らず、新しい冪等キーで押し直せる", () => {
    for (const code of ["recipient_not_allowed", "sender_mismatch"] as const) {
      const { m, c } = make();
      const first = approveReqOf(m.pressApprove());
      expect(m.onApproveResponse(err({ code }))).toEqual(needsReload({ kind: "cannot_send", code }));
      c.advance(60_000);
      expect(m.poll()).toBeNull();
      expect(approveReqOf(m.pressApprove()).idempotency_key).not.toBe(first.idempotency_key);
    }
  });

  test("not_awaiting_approval の読み直し後は新しい冪等キーを使う", () => {
    const { m } = make();
    const first = approveReqOf(m.pressApprove());
    m.onApproveResponse(err({ code: "not_awaiting_approval", state: "done" }));
    m.reload(cardV3());
    expect(approveReqOf(m.pressApprove()).idempotency_key).not.toBe(first.idempotency_key);
  });

  test("読み直し後の承認は新しい版・snapshot・送り方・冪等キーを使う", () => {
    const { m } = make();
    const first = approveReqOf(m.pressApprove());
    m.onApproveResponse(err({ code: "version_conflict", current_version: 5 }));
    m.reload({
      card_id: "card-1",
      card_version: 5,
      snapshot_hash: "snap-b",
      send_route: "loopback",
      state: "awaiting_send_approval",
    });
    expect(m.approveButtonEnabled()).toBe(true);
    expect(m.commentEditable()).toBe(true);
    const second = approveReqOf(m.pressApprove());
    expect(second.card_version).toBe(5);
    expect(second.snapshot_hash).toBe("snap-b");
    expect([first.send_route, second.send_route]).toEqual(["live", "loopback"]);
    expect(second.idempotency_key).not.toBe(first.idempotency_key);
  });

  test("idempotency_key_reused と card_id_mismatch はクライアントの不具合として再送しない", () => {
    for (const error of [{ code: "idempotency_key_reused" }, { code: "card_id_mismatch" }] satisfies ApproveError[]) {
      const { m } = make();
      m.pressApprove();
      expect(m.onApproveResponse(err(error))).toEqual(noticeEffect({ kind: "client_bug", reason: error.code }));
      expect(m.approveButtonEnabled()).toBe(false);
      expectNoRetry(m);
      m.reload(cardV3());
      expect(m.approveButtonEnabled()).toBe(true);
    }
  });

  test("空白と 4001 コードポイントのコメントは API を呼ばず拒否し、4000 は送る", () => {
    const { m } = make();
    for (const blank of ["", " ", "\n", "　", "\u0085"]) {
      expect(m.requestSaveComment(blank)).toEqual({ type: "reject", notice: { kind: "comment_blank" } });
    }
    expect(m.requestSaveComment("\uFEFF").type).toBe("send");
    expect(m.requestSaveComment("🇯🇵".repeat(2000)).type).toBe("send");
    expect(m.requestSaveComment(`${"🇯🇵".repeat(2000)}́`)).toEqual({
      type: "reject",
      notice: { kind: "comment_too_long", max_chars: 4000 },
    });
  });

  test("コメント保存で snapshot_hash を差し替え、表示中の版は保つ", () => {
    const { m } = make();
    const attempt = m.requestSaveComment("了解");
    if (attempt.type !== "send") throw new Error("expected send");
    expect(attempt.request).toEqual({ card_id: "card-1", body: "了解" });
    m.onCommentSaved({
      card_id: "card-1",
      comment_id: "cmt-1",
      card_version: 3,
      snapshot_hash: "snap-b",
      state: "awaiting_send_approval",
    });
    expect(m.card().snapshot_hash).toBe("snap-b");
    expect(m.card().card_version).toBe(3);
    const req = approveReqOf(m.pressApprove());
    expect(req.snapshot_hash).toBe("snap-b");
    expect(req.card_version).toBe(3);
  });

  test("コメント欄はカードが承認待ちのときだけ書ける", () => {
    for (const state of [...notAwaitingStates, "awaiting_send_approval"] as TaskState[]) {
      const { m } = make(cardWithState(state));
      const editable = state === "awaiting_send_approval";
      expect(m.commentEditable()).toBe(editable);
      const attempt = m.requestSaveComment("了解");
      if (editable) expect(attempt.type).toBe("send");
      else expect(attempt).toEqual(locked);
    }
  });

  test("承認の通信中でもカードが承認待ちならコメントを書ける", () => {
    const { c, m } = make();
    m.pressApprove();
    expect(m.commentEditable()).toBe(true);
    expect(m.requestSaveComment("承認の通信中のメモ").type).toBe("send");
    m.onApproveResponse(inProgress);
    c.advance(1000);
    m.poll();
    expect(m.commentEditable()).toBe(true);
  });

  test("承認成功後や承認待ちでない再読み込み後はコメント欄を読み取り専用にする", () => {
    const { m } = make();
    m.reload(cardWithState("sent_awaiting_reply"));
    expect(m.commentEditable()).toBe(false);
    expect(m.approveButtonEnabled()).toBe(false);
    m.reload(cardV3());
    expect(m.commentEditable()).toBe(true);
    expect(m.approveButtonEnabled()).toBe(true);
    m.pressApprove();
    m.onApproveResponse(ok(success));
    expect(m.commentEditable()).toBe(false);
    expect(m.requestSaveComment("送信後のメモ")).toEqual(locked);
  });

  test("コメント保存のエラー応答を処理する", () => {
    const { m } = make();
    expect(m.requestSaveComment("了解").type).toBe("send");
    expect(m.onCommentError({ code: "not_awaiting_approval", state: "sent_awaiting_reply" })).toEqual(
      needsReload({ kind: "not_awaiting_approval", state: "sent_awaiting_reply" }),
    );
    expect(m.card().snapshot_hash).toBe("snap-a");
    expect(m.card().card_version).toBe(3);
    expect(m.commentEditable()).toBe(false);
    expect(m.requestSaveComment("もう一度")).toEqual(locked);
    expect(m.pressApprove()).toBeNull();
    m.reload(cardV3());
    expect(m.commentEditable()).toBe(true);
    expect(m.approveButtonEnabled()).toBe(true);
    const afterReload = approveReqOf(m.pressApprove());
    expect(afterReload.snapshot_hash).toBe("snap-a");
    expect(afterReload.card_version).toBe(3);
    const { m: missing } = make();
    missing.requestSaveComment("了解");
    expect(missing.onCommentError({ code: "card_not_found" })).toEqual(needsReload({ kind: "card_not_found" }));
    expect(missing.card().snapshot_hash).toBe("snap-a");
    for (const error of [{ code: "empty_body" }, { code: "too_long", max_chars: 4000 }] satisfies CommentError[]) {
      expect(missing.onCommentError(error)).toBeNull();
    }
  });

  test("承認応答待ちでないときに届いた応答は無視する", () => {
    const { m } = make();
    m.pressApprove();
    m.onApproveResponse(ok(success));
    expect(m.onApproveResponse(inProgress)).toBeNull();
    expect(m.approveButtonEnabled()).toBe(false);
  });
});
