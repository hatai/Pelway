// 承認カードの通信（`LiveSession` の approve・revise・showLatest と取り直し）の試験。
import { beforeEach, describe, expect, test } from "bun:test";
import { createFakePelwayServer, type FakePelwayServer } from "../../../test/fake-pelway-server";
import type { ApprovalView } from "./approval-desk";
import { LiveSession } from "./live";

const CARD = "card-msg-1";
const APPROVE = `/v1/approvals/${CARD}/approve`;
let server: FakePelwayServer;
let now: number;

async function open(actorId = "m-yamamoto") {
  const session = new LiveSession({
    serverUrl: "http://127.0.0.1:8787",
    workspaceId: "ws-demo-01",
    actorId,
    fetch: server.fetch,
    nowMs: () => now,
  });
  await session.refresh();
  return session;
}
const view = (session: LiveSession): ApprovalView => {
  const found = session.getSnapshot().approvals[0];
  if (found === undefined) throw new Error("カードが無い");
  return found;
};
const approvals = () => server.requests.filter((r) => r.path === APPROVE);
const keys = () => new Set(approvals().map((r) => (r.body as { idempotency_key: string }).idempotency_key));
/** 要求はサーバーに届くが、応答は届かない。 */
const loseResponses = () => {
  server.responder = async (request, serve) => {
    await serve(request);
    throw new Error("connection reset");
  };
};

const refuse =
  (code: string): NonNullable<FakePelwayServer["responder"]> =>
  (request, serve) =>
    request.path === APPROVE ? Response.json({ code }, { status: 422 }) : serve(request);

beforeEach(() => {
  server = createFakePelwayServer();
  server.addCard(CARD, "納期を2週間延ばしたいです。");
  now = 0;
});

describe("取得", () => {
  test("承認者にも依頼者にもカードを出し、見つけたときの最後の発言の後に置く", async () => {
    for (const actor of ["m-yamamoto", "m-tanaka"]) {
      const session = await open(actor);
      expect(view(session).card).toEqual({
        ...server.addCard(CARD, "納期を2週間延ばしたいです。"),
        send_route: server.sendRoute,
      });
      expect(view(session).afterMessageId).toBe("msg-3");
      server.addMessage("m-sato", "human", "後の発言");
      await session.refresh();
      expect(view(session).afterMessageId).toBe("msg-3");
      server.messages.pop();
    }
  });

  test("ほかのチャンネルのカードと、メールでないカードは出さない", async () => {
    server.cards.set("other", { ...server.addCard("other", "x"), channel_id: "ch-other" });
    const handoff = server.addCard("handoff", "x");
    handoff.payload.action_kind = "agent_handoff";
    expect((await open()).getSnapshot().approvals.map((a) => a.card.card_id)).toEqual([CARD]);
  });

  test("承認の後に開き直しても、誰として開いても、同じカードを出す", async () => {
    server.addCard("card-msg-2", "まだ承認していない");
    await (await open()).approve(CARD);
    for (const actor of ["m-yamamoto", "m-tanaka", "m-sato"]) {
      const cards = (await open(actor)).getSnapshot().approvals.map(({ card }) => [card.card_id, card.state]);
      expect(cards).toEqual([
        [CARD, "sent_awaiting_reply"],
        ["card-msg-2", "awaiting_send_approval"],
      ]);
    }
  });

  test("カードの見え方は、表示ユーザーを切り替えた順番で変わらない", async () => {
    server.addCard("card-msg-2", "まだ承認していない");
    await (await open()).approve(CARD);
    const shown: unknown[] = [];
    for (const order of [
      ["m-sato", "m-tanaka", "m-yamamoto"],
      ["m-tanaka", "m-yamamoto", "m-sato"],
    ]) {
      const session = await open(order[0]);
      for (const actor of order) {
        session.switchActor(actor);
        await session.refresh();
        shown.push(session.getSnapshot().approvals);
      }
    }
    expect(shown[0]).toHaveLength(2);
    for (const approvals of shown) expect(approvals).toEqual(shown[0]);
  });

  test("サーバーから無くなったカードは消す", async () => {
    const session = await open();
    server.cards.clear();
    await session.refresh();
    expect(session.getSnapshot()).toMatchObject({ connection: "connected", approvals: [] });
  });

  test.each([undefined, null, { kind: "other" }, { kind: "live" }])(
    "送り方が読めないカード（%j）は、疑似送信とみなさずに受け入れない",
    async (route) => {
      server.sendRoute = route as never;
      await expect(open()).rejects.toThrow("live session: response");
    },
  );

  test.each([{ card_version: "1" }, { state: "approved" }, { payload: {} }])(
    "契約の形でないカード %j は受け入れない",
    async (broken) => {
      Object.assign(server.addCard(CARD, "x"), broken);
      if ("payload" in broken) {
        const mail = { recipient: "x", action_kind: "customer_send", state: "awaiting_send_approval" };
        const listed = { card_id: CARD, channel_id: "ch-demo-anken-b", ...mail };
        server.responder = async (request, serve) =>
          request.path.endsWith("/inbox")
            ? Response.json({ needs_my_decision: [listed], my_requests: [] })
            : serve(request);
      } else if ("state" in broken) {
        (server.cards.get(CARD) as { requester: string }).requester = "m-yamamoto";
      }
      await expect(open()).rejects.toThrow("live session: response");
    },
  );
});

describe("承認", () => {
  test("連打しても 1 回だけ送り、送信の後も承認者の画面に残る", async () => {
    const session = await open();
    await Promise.all([session.approve(CARD), session.approve(CARD), session.approve(CARD)]);
    expect(approvals()).toHaveLength(1);
    expect(server.sends).toEqual([{ recipient: "B社 ご担当者", body: "納期を2週間延ばしたいです。" }]);
    await session.approve(CARD);
    await session.refresh();
    expect(server.sends).toHaveLength(1);
    expect(view(session)).toMatchObject({
      card: { state: "sent_awaiting_reply", simulated_send_id: "send-1" },
      canAct: false,
      checking: false,
    });
  });

  test("承認者でない人の画面からは、何も送らない", async () => {
    const session = await open("m-tanaka");
    await session.approve(CARD);
    expect(await session.revise(CARD, "書き換え")).toBe(false);
    expect(server.requests.filter((r) => r.method === "POST")).toEqual([]);
  });

  test("応答を受け取れなくても、取り直しで送信済みと分かり、二重に送らない", async () => {
    const session = await open();
    loseResponses();
    await session.approve(CARD);
    expect(session.getSnapshot().connection).toBe("offline");
    expect(view(session)).toMatchObject({ checking: true, canAct: false });
    server.responder = null;
    now = 1000;
    await session.refresh();
    expect(view(session)).toMatchObject({ card: { state: "sent_awaiting_reply" }, checking: false });
    expect(server.sends).toHaveLength(1);
  });

  test("サーバーが失敗し続けたら同じキーで 3 回確かめて止め、もう一度押しても同じキーを使う", async () => {
    const session = await open();
    server.responder = (request, serve) =>
      request.path === APPROVE ? new Response("{}", { status: 500 }) : serve(request);
    await session.approve(CARD);
    for (const wait of [1000, 2000, 4000]) {
      await session.refresh();
      const before = approvals().length;
      now += wait;
      await session.refresh();
      expect(approvals()).toHaveLength(before + 1);
    }
    expect(view(session)).toMatchObject({ problem: "cannot_check", canAct: true, checking: false });
    now += 60_000;
    await session.refresh();
    expect(approvals()).toHaveLength(4);
    server.responder = null;
    await session.approve(CARD);
    expect(keys().size).toBe(1);
    expect(server.sends).toHaveLength(1);
    expect(view(session)).toMatchObject({ card: { state: "sent_awaiting_reply" }, problem: null });
  });

  test.each([
    ["60 秒たった", 60_000],
    ["時計が戻った", -1],
  ])("届かなかった承認は、サーバーが戻る前に%sら自動で送らず、押し直すと同じキーで 1 回だけ送る", async (_, later) => {
    const session = await open();
    server.responder = () => Promise.reject(new Error("refused"));
    await session.approve(CARD);
    await expect(session.refresh()).rejects.toThrow();
    server.responder = null;
    now = later;
    await session.refresh();
    now += 10_000;
    await session.refresh();
    expect(approvals()).toHaveLength(1);
    expect(server.sends).toEqual([]);
    expect(view(session)).toMatchObject({ problem: "cannot_check", canAct: true, checking: false });
    await session.approve(CARD);
    await session.refresh();
    expect(approvals()).toHaveLength(2);
    expect(keys().size).toBe(1);
    expect(server.sends).toHaveLength(1);
    expect(view(session)).toMatchObject({ card: { state: "sent_awaiting_reply" }, problem: null });
  });

  test("届かなかった承認は、60 秒たつ前にサーバーが戻れば自動で送る", async () => {
    const session = await open();
    server.responder = () => Promise.reject(new Error("refused"));
    await session.approve(CARD);
    server.responder = null;
    now = 59_999;
    await session.refresh();
    expect(server.sends).toHaveLength(1);
  });

  test("取り直しを待つ間に 60 秒たったら、最初の 1 回も送らない", async () => {
    const session = await open();
    const refreshing = session.refresh();
    const approving = session.approve(CARD);
    now = 60_000;
    await Promise.all([refreshing, approving]);
    expect(approvals()).toEqual([]);
    expect(view(session)).toMatchObject({ problem: "cannot_check", canAct: true, checking: false });
  });

  test("60 秒たつ間に実は届いていた承認は、押し直さなくても送信済みと分かる", async () => {
    const session = await open();
    loseResponses();
    await session.approve(CARD);
    server.responder = null;
    now = 60_000;
    await session.refresh();
    expect(view(session)).toMatchObject({ card: { state: "sent_awaiting_reply" }, problem: null, checking: false });
    expect(server.sends).toHaveLength(1);
  });

  test("送れない内容と断られたら、取り直しても知らせを残し、押せないままにする", async () => {
    const session = await open();
    server.responder = refuse("expired");
    await session.approve(CARD);
    await session.refresh();
    expect(view(session)).toMatchObject({ problem: "expired", canAct: false, outdated: false });
  });

  test("サーバーの設定が原因で断られたら、知らせを残したまま、設定が直った後に押し直せる", async () => {
    const session = await open();
    server.responder = refuse("recipient_not_allowed");
    await session.approve(CARD);
    await session.refresh();
    expect(view(session)).toMatchObject({ problem: "recipient_not_allowed", canAct: true, outdated: false });
    expect(approvals()).toHaveLength(1);
    server.responder = null;
    await session.approve(CARD);
    expect(view(session)).toMatchObject({ card: { state: "sent_awaiting_reply" }, problem: null });
    expect(server.sends).toHaveLength(1);
  });

  test("送信中に変わったカードは、版が同じでも押せなくする", async () => {
    const session = await open();
    Object.assign(server.cards.get(CARD) ?? {}, { state: "sending", requester: "m-yamamoto" });
    await session.refresh();
    expect(view(session)).toMatchObject({ card: { state: "sending" }, canAct: false, outdated: false });
  });

  test("承認が送られずに戻ってきたら、新しい承認として押し直せる", async () => {
    const session = await open();
    const card = server.cards.get(CARD);
    if (card === undefined) throw new Error("カードが無い");
    const back = { card_version: 2, state: "awaiting_send_approval", simulated_send_id: null };
    server.responder = (request, serve) => {
      if (request.path !== APPROVE) return serve(request);
      server.cards.set(CARD, { ...card, card_version: 2 });
      return Response.json({ card_id: CARD, ...back, recipient: card.payload.recipient, body: card.payload.body });
    };
    await session.approve(CARD);
    expect(view(session)).toMatchObject({ canAct: true, needsReapproval: true });
    server.responder = null;
    await session.approve(CARD);
    expect(keys().size).toBe(2);
    expect(server.sends).toHaveLength(1);
  });
});

describe("改訂と失効", () => {
  test("自分で直すと新しい版に替わり、再承認が要る版として承認できる", async () => {
    const session = await open();
    expect(view(session).needsReapproval).toBe(false);
    expect(await session.revise(CARD, "納期を1週間延ばしたいです。")).toBe(true);
    expect(view(session)).toMatchObject({
      card: { card_version: 2, payload: { body: "納期を1週間延ばしたいです。" } },
      needsReapproval: true,
      canAct: true,
    });
    await session.approve(CARD);
    expect(server.sends.map((s) => s.body)).toEqual(["納期を1週間延ばしたいです。"]);
  });

  test("保存を待つ間は、承認も 2 回目の保存もできない", async () => {
    const session = await open();
    const [first, second] = await Promise.all([
      session.revise(CARD, "1 回目"),
      session.revise(CARD, "2 回目"),
      session.approve(CARD),
    ]);
    expect([first, second]).toEqual([true, false]);
    expect(server.cards.get(CARD)).toMatchObject({ card_version: 2, payload: { body: "1 回目" } });
    expect(server.sends).toEqual([]);
  });

  test("ほかの画面で直されたら旧版を見せたまま止め、最新の版を見てから承認できる", async () => {
    const [mine, other] = [await open(), await open()];
    await other.revise(CARD, "別の画面で直した本文");
    // 取り直しの前に押しても、旧版の承認はサーバーが断る。
    await mine.approve(CARD);
    expect(view(mine)).toMatchObject({ outdated: true, hasLatest: false, canAct: false });
    await mine.refresh();
    expect(view(mine)).toMatchObject({ outdated: true, hasLatest: true, canAct: false, card: { card_version: 1 } });
    await mine.approve(CARD);
    expect(server.sends).toEqual([]);
    mine.showLatest(CARD);
    expect(view(mine)).toMatchObject({
      card: { card_version: 2, payload: { body: "別の画面で直した本文" } },
      outdated: false,
      needsReapproval: true,
      canAct: true,
    });
    await mine.approve(CARD);
    expect(server.sends.map((s) => s.body)).toEqual(["別の画面で直した本文"]);
  });

  test("旧版からの改訂は保存せず、失敗として返す", async () => {
    const [mine, other] = [await open(), await open()];
    await other.revise(CARD, "先に直した本文");
    expect(await mine.revise(CARD, "後から直した本文")).toBe(false);
    expect(view(mine).outdated).toBe(true);
    expect(server.cards.get(CARD)?.payload.body).toBe("先に直した本文");
  });
});

describe("外部への送信", () => {
  const confirms = () => server.requests.filter((r) => r.path.endsWith("/outcome"));
  beforeEach(() => {
    server.sendRoute = { kind: "live", from: "sender@example.invalid" };
  });

  test("承認の直後に、次の取り直しを待たずに送信の記録を出す", async () => {
    server.mailResult = { kind: "unknown", reason: "no_response" };
    const session = await open();
    await session.approve(CARD);
    expect(view(session).card).toMatchObject({ state: "outcome_unknown", send_attempts: [{ operation_id: "op-1" }] });
  });

  test("送り先の種類を返さない前の版のサーバーでも、会話とほかのカードを出し、送り先は分からないとする", async () => {
    await (await open()).approve(CARD);
    server.addCard("card-msg-2", "ほかの下書き");
    server.responder = async (request, serve) => {
      const reply = await serve(request);
      if (request.path !== `/v1/approvals/${CARD}`) return reply;
      return new Response((await reply.text()).replaceAll('"route":"live",', ""));
    };
    const session = await open();
    const { connection, messages, approvals } = session.getSnapshot();
    expect(connection).toBe("connected");
    expect(messages).toHaveLength(server.messages.length);
    expect(approvals.map(({ card }) => [card.card_id, card.send_attempts.map((a) => a.route)])).toEqual([
      [CARD, [null]],
      ["card-msg-2", []],
    ]);
  });

  test("送信の記録を取れなければ状態だけを出し、次の取り直しで記録を出す", async () => {
    server.mailResult = { kind: "not_sent", reason: "bounced" };
    const session = await open();
    server.responder = async (request, serve) =>
      request.method === "GET" ? new Response("", { status: 500 }) : serve(request);
    await session.approve(CARD);
    expect(view(session).card).toMatchObject({ state: "awaiting_send_approval", card_version: 2, send_attempts: [] });
    server.responder = null;
    await session.refresh();
    expect(view(session).card.send_attempts).toHaveLength(1);
  });

  test("承認を確かめ直す間に本文が直されていたら、読んでいない本文には替えずに承認を止める", async () => {
    server.mailResult = { kind: "not_sent", reason: "bounced" };
    const session = await open();
    loseResponses();
    await session.approve(CARD);
    server.responder = null;
    const { card } = view(session);
    const sent = server.cards.get(CARD);
    if (sent === undefined) throw new Error("カードが無い");
    const payload = { ...sent.payload, body: "別の画面で直した本文" };
    server.cards.set(CARD, { ...sent, payload, card_version: 3, snapshot_hash: "sha256:other" });
    now = 10_000;
    await session.refresh();
    expect(view(session)).toMatchObject({ outdated: true, canAct: false });
    expect(view(session).card.payload.body).toBe(card.payload.body);
    session.showLatest(CARD);
    expect(view(session).card.payload.body).toBe("別の画面で直した本文");
  });

  test("見ていた送り方と違うと断られたら、すぐに取り直し、今の送り方を見せてから承認し直せる", async () => {
    server.sendRoute = { kind: "simulated" };
    const session = await open();
    server.sendRoute = { kind: "live", from: "sender@example.invalid" };
    await session.approve(CARD);
    expect(server.sends).toEqual([]);
    expect(view(session)).toMatchObject({
      card: { send_route: { kind: "simulated" } },
      canAct: false,
      outdated: true,
      hasLatest: true,
      routeChanged: true,
    });
    session.showLatest(CARD);
    expect(view(session)).toMatchObject({
      card: { send_route: { kind: "live" } },
      canAct: true,
      outdated: false,
      routeChanged: false,
    });
    await session.approve(CARD);
    expect(server.sends).toHaveLength(1);
    expect(keys().size).toBe(2);
  });

  test("サーバーに届かなかった承認の確かめ直しは、送り方が変わっていたら送信にならない", async () => {
    server.sendRoute = { kind: "simulated" };
    const session = await open();
    server.responder = () => Promise.reject(new Error("refused"));
    await session.approve(CARD);
    server.responder = null;
    server.sendRoute = { kind: "live", from: "sender@example.invalid" };
    now = 1000;
    await session.refresh();
    expect(approvals().map((r) => (r.body as { send_route: string }).send_route)).toEqual(["simulated", "simulated"]);
    expect(server.sends).toEqual([]);
    expect(view(session)).toMatchObject({ checking: false, canAct: false, routeChanged: true });
  });

  test.each([
    ["送り方の種類", { kind: "loopback", from: "sender@example.invalid" }],
    ["送信元", { kind: "live", from: "other@example.invalid" }],
  ] as const)("見ている間に%sが変わったら、見せてから承認し直させる", async (_, route) => {
    const session = await open();
    server.sendRoute = route;
    await session.refresh();
    expect(view(session)).toMatchObject({ canAct: false, routeChanged: true });
    session.showLatest(CARD);
    expect(view(session)).toMatchObject({ card: { send_route: route }, canAct: true });
  });

  test("別の画面で確定済みで断られたら、カードを取り直して今の状態を出す", async () => {
    server.mailResult = { kind: "unknown", reason: "no_response" };
    const session = await open();
    await session.approve(CARD);
    const other = await open("m-tanaka");
    other.switchActor("m-yamamoto");
    expect(await other.confirmOutcome(CARD, "sent", "管理画面で一致")).toBe("confirmed");
    expect(view(session).card.state).toBe("outcome_unknown");
    expect(await session.confirmOutcome(CARD, "not_sent", "見つからない")).toBe("refused");
    expect(view(session).card.state).toBe("sent_awaiting_reply");
  });

  test("結果不明を確定すると、見ていた版と根拠を承認者として送り、確定の後のカードを出す", async () => {
    server.mailResult = { kind: "unknown", reason: "no_response" };
    const session = await open();
    await session.approve(CARD);
    expect(await session.confirmOutcome(CARD, "not_sent", "受信者に確認")).toBe("confirmed");
    expect(confirms()[0]?.body).toEqual({ card_id: CARD, card_version: 2, result: "not_sent", basis: "受信者に確認" });
    expect(confirms()[0]?.headers.get("x-pelway-member-id")).toBe("m-yamamoto");
    expect(view(session).card).toMatchObject({ state: "awaiting_send_approval", card_version: 3 });
    expect(server.sends).toHaveLength(1);
  });

  test("承認者でない人と、結果不明でないカードでは、確定を送らない", async () => {
    server.mailResult = { kind: "unknown", reason: "no_response" };
    const session = await open();
    expect(await session.confirmOutcome(CARD, "sent", "根拠")).toBe("failed");
    await session.approve(CARD);
    session.switchActor("m-tanaka");
    await session.refresh();
    expect(await session.confirmOutcome(CARD, "sent", "根拠")).toBe("failed");
    expect(confirms()).toEqual([]);
  });

  test("確定の応答が届かなくても、同じ確定を送り直せる。長すぎる根拠は分けて返す", async () => {
    server.mailResult = { kind: "unknown", reason: "no_response" };
    const session = await open();
    await session.approve(CARD);
    expect(await session.confirmOutcome(CARD, "sent", "あ".repeat(1001))).toBe("basis_too_long");
    loseResponses();
    expect(await session.confirmOutcome(CARD, "sent", "根拠")).toBe("failed");
    server.responder = null;
    expect(await session.confirmOutcome(CARD, "sent", "根拠")).toBe("confirmed");
    expect(view(session).card.state).toBe("sent_awaiting_reply");
  });
});
