import { describe, expect, test } from "bun:test";
import type { CreateDecisionError, CreateDecisionRequest, DecisionOption } from "@pelway/contracts";
import { DecisionBoard } from "./decision";

const board = () => new DecisionBoard("w-1", "u-me");
const request = (
  requester: string,
  decider: string,
  question: string,
  options: Array<[string, string]>,
): CreateDecisionRequest => ({
  channel_id: "ch-1",
  request_message_id: "m-1",
  requester,
  decider,
  question,
  options: options.map(([option_id, body]): DecisionOption => ({ option_id, body })),
});
const ab = (question = "論点", decider = "u-me") =>
  request("u-ai", decider, question, [
    ["a", "案A"],
    ["b", "案B"],
  ]);
const seed = (b: DecisionBoard, req = ab(), now = 1000) => {
  const result = b.seed(req, now);
  if (!result.ok) throw new Error(`seed failed: ${JSON.stringify(result.error)}`);
  return result.value;
};

describe("DecisionBoard", () => {
  test("自分の未確定だけを待ち開始が早い順に出す", () => {
    const b = board();
    seed(b, ab("後に来た論点"), 10_000);
    seed(b, ab("先に来た論点"), 5_000);
    seed(b, ab("他人の論点", "u-other"), 1_000);
    const items = b.pending(60_000);
    expect(items.map((item) => item.question)).toEqual(["先に来た論点", "後に来た論点"]);
    expect(items[0]?.wait_ms).toBe(55_000);
    expect(items[0]?.version).toBe(1);
    expect(items[0]?.requester).toBe("u-ai");
  });

  test("確定は版を上げ、結果を固定し、一覧から消す", () => {
    const b = board();
    const card = seed(b, ab("どちらにするか"), 1000);
    const result = b.decide(card.decision_id, "a", 1, 2000);
    expect(result.ok).toBe(true);
    if (!result.ok) return;
    expect(result.value.selected.body).toBe("案A");
    expect(result.value.decider).toBe("u-me");
    expect(result.value.version).toBe(2);
    expect(result.value.decided_at).toBe(2000);
    expect(b.pending(3000)).toEqual([]);
    expect(b.card(card.decision_id)?.version).toBe(2);
    expect(b.card(card.decision_id)?.outcome?.selected.body).toBe("案A");
  });

  test("確定要求に画面で見ていた版を記録する", () => {
    const b = board();
    const card = seed(b);
    expect(b.decide(card.decision_id, "b", 1, 2000).ok).toBe(true);
    expect(b.lastDecideRequest()).toEqual({ decision_id: card.decision_id, version: 1, option_id: "b" });
    expect(b.decideRequestCount()).toBe(1);
  });

  test("同じ選択の再送は冪等リプレイ", () => {
    const b = board();
    const card = seed(b);
    const first = b.decide(card.decision_id, "a", 1, 2000);
    const replay = b.decide(card.decision_id, "a", 1, 3000);
    expect(first.ok).toBe(true);
    expect(replay.ok).toBe(true);
    expect(replay).toEqual(first);
    expect(b.card(card.decision_id)?.version).toBe(2);
  });

  test("確定後の別の選択を拒否する", () => {
    const b = board();
    const card = seed(b);
    expect(b.decide(card.decision_id, "a", 1, 2000).ok).toBe(true);
    expect(b.decide(card.decision_id, "b", 2, 3000)).toEqual({ ok: false, error: { code: "already_decided" } });
  });

  test("古い版を拒否し一覧に残す", () => {
    const b = board();
    const card = seed(b);
    expect(b.decide(card.decision_id, "a", 99, 2000)).toEqual({
      ok: false,
      error: { code: "version_conflict", current_version: 1 },
    });
    expect(b.pending(3000)).toHaveLength(1);
  });

  test("決定者でない操作を拒否する", () => {
    const b = board();
    const card = seed(b, ab("論点", "u-other"));
    expect(b.decide(card.decision_id, "a", 1, 2000)).toEqual({ ok: false, error: { code: "not_decider" } });
  });

  test("未知の選択肢を拒否する", () => {
    const b = board();
    const card = seed(b);
    expect(b.decide(card.decision_id, "c", 1, 2000)).toEqual({
      ok: false,
      error: { code: "unknown_option", option_id: "c" },
    });
  });

  test("台帳に無い決定を拒否し要求回数を記録する", () => {
    const b = board();
    expect(b.decide("dec-missing", "a", 1, 2000)).toEqual({
      ok: false,
      error: { code: "decision_not_found" },
    });
    expect(b.decideRequestCount()).toBe(1);
  });

  test("channelOf は元のチャットのチャンネルを返す", () => {
    const b = board();
    const card = seed(b);
    expect(b.channelOf(card.decision_id)).toBe("ch-1");
  });

  test("wait_ms は未来の待ち開始で負にせず 0 にする", () => {
    const b = board();
    seed(b, ab(), 5_000);
    expect(b.pending(1_000)[0]?.wait_ms).toBe(0);
  });

  test("作成入力の空白判定は Rust の Unicode White_Space に合わせる", () => {
    const invalidCases: Array<[CreateDecisionRequest, CreateDecisionError]> = [
      [ab("\u0085"), { code: "empty_question" }],
      [
        request("u-ai", "u-me", "論点", [
          ["a", "案A"],
          ["b", "\u0085"],
        ]),
        { code: "empty_option_body", option_id: "b" },
      ],
    ];
    for (const [req, error] of invalidCases) {
      const b = board();
      expect(b.seed(req, 1000)).toEqual({ ok: false, error });
      expect(b.pending(2000)).toEqual([]);
    }
    for (const req of [
      ab("\uFEFF"),
      request("u-ai", "u-me", "論点", [
        ["a", "案A"],
        ["b", "\uFEFF"],
      ]),
    ]) {
      const b = board();
      expect(b.seed(req, 1000).ok).toBe(true);
      expect(b.pending(2000)).toHaveLength(1);
    }
  });

  test("作成入力の検査は Rust と同じ失敗を返し台帳を変えない", () => {
    const cases: Array<[CreateDecisionRequest, CreateDecisionError]> = [
      [ab(" "), { code: "empty_question" }],
      [request("u-ai", "u-me", " ", [["a", "案A"]]), { code: "empty_question" }],
      [request("u-ai", "u-me", "論点", [["a", "案A"]]), { code: "too_few_options", options: 1 }],
      [
        request("u-ai", "u-me", "論点", [
          ["", "案A"],
          ["b", "案B"],
        ]),
        { code: "invalid_option_id", option_id: "" },
      ],
      [
        request("u-ai", "u-me", "論点", [
          ["a", "案A"],
          ["a", "案B"],
        ]),
        { code: "invalid_option_id", option_id: "a" },
      ],
      [
        request("u-ai", "u-me", "論点", [
          ["a", "案A"],
          ["b", " "],
        ]),
        { code: "empty_option_body", option_id: "b" },
      ],
      [
        request("u-ai", "u-me", "論点", [
          ["a", "案A"],
          ["a", " "],
        ]),
        { code: "invalid_option_id", option_id: "a" },
      ],
    ];
    for (const [req, error] of cases) {
      const b = board();
      expect(b.seed(req, 1000)).toEqual({ ok: false, error });
      expect(b.pending(2000)).toEqual([]);
    }
  });
});
