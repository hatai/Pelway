// 引き継ぎ欄と担当変更の通信（`LiveSession` の changeAssignee と取り直し）の試験。
import { beforeEach, describe, expect, test } from "bun:test";
import { createFakePelwayServer, type FakePelwayServer } from "../../../test/fake-pelway-server";
import type { HandoverView } from "./handover-desk";
import { LiveSession } from "./live";

const CARD = "card-msg-1";
const TO = "B社 ご担当者";
let server: FakePelwayServer;

async function open(actorId = "m-tanaka") {
  const session = new LiveSession({
    serverUrl: "http://127.0.0.1:8787",
    workspaceId: "ws-demo-01",
    actorId,
    fetch: (input, init) => server.fetch(input, init),
  });
  await session.refresh();
  return session;
}
const view = (session: LiveSession): HandoverView => {
  const found = session.getSnapshot().handovers[0];
  if (found === undefined) throw new Error("引き継ぎ欄が無い");
  return found;
};
const changes = () => server.requests.filter((r) => r.path.endsWith("/assignee"));
const loseChange = (reaches: boolean) => {
  server.responder = async (request, serve) => {
    if (!request.path.endsWith("/assignee")) return serve(request);
    if (reaches) await serve(request);
    throw new Error("connection reset");
  };
};

beforeEach(() => {
  server = createFakePelwayServer();
  const card = server.addCard(CARD, "納期を2週間延ばしたいです。");
  Object.assign(card, { state: "sent_awaiting_reply", simulated_send_id: "send-1", card_version: 2 });
});

test("送信を始めていない承認カードの引き継ぎ欄は、取りに行かない", async () => {
  server.addCard("waiting", "まだ送っていない");
  const session = await open();
  expect(session.getSnapshot().approvals).toHaveLength(2);
  expect(session.getSnapshot().handovers.map(({ handover }) => handover.card_id)).toEqual([CARD]);
  expect(server.requests.some((r) => r.path === "/v1/approvals/waiting/handover")).toBe(false);
});

test("田中から佐藤へ 1 回だけ送り、取り直しても、待ち先と送った内容は変わらない", async () => {
  const session = await open();
  const before = view(session).handover;
  expect(before).toMatchObject({ assignee: "m-tanaka", waiting_on: { kind: "recipient", recipient: TO } });
  await Promise.all([session.changeAssignee(CARD, "m-sato"), session.changeAssignee(CARD, "m-yamamoto")]);
  expect(changes().map((r) => [r.body, r.headers.get("x-pelway-member-id")])).toEqual([
    [{ card_id: CARD, to: "m-sato" }, "m-tanaka"],
  ]);
  const shown = view(session);
  expect(shown).toMatchObject({ changing: false, problem: null });
  await session.refresh();
  expect(view(session)).toEqual(shown);
  expect(shown.handover).toEqual({
    ...before,
    assignee: "m-sato",
    assignee_changes: [{ from: "m-tanaka", to: "m-sato", changed_at: expect.any(Number) }],
  });
});

test("担当を引き継いだ人が開き直しても、カードと引き継ぎ欄が出て、次の人へ渡せる", async () => {
  await (await open()).changeAssignee(CARD, "m-sato");
  const session = await open("m-sato");
  expect(session.getSnapshot().approvals.map(({ card }) => card.card_id)).toEqual([CARD]);
  expect(view(session).handover.assignee).toBe("m-sato");
  await session.changeAssignee(CARD, "m-yamamoto");
  expect(view(session).handover.assignee).toBe("m-yamamoto");
});

test("今の担当でない人からは送らない", async () => {
  const session = await open("m-yamamoto");
  await session.changeAssignee(CARD, "m-sato");
  expect(changes()).toEqual([]);
});

test("ほかの画面で担当が変わった後の変更は断られ、今の担当が分かった後も断られたことが残る", async () => {
  const session = await open();
  server.assigneeChanges.set(CARD, [{ from: "m-tanaka", to: "m-yamamoto", changed_at: 1 }]);
  await session.changeAssignee(CARD, "m-sato");
  await session.refresh();
  expect(view(session)).toMatchObject({
    handover: { assignee: "m-yamamoto" },
    problem: { kind: "refused", operatorId: "m-tanaka" },
  });
});

test.each([
  { reaches: true, assignee: "m-sato", problem: null },
  { reaches: false, assignee: "m-tanaka", problem: { kind: "cannot_check" } },
])("応答が届かなければ分からないと出し、取り直しで今の担当に合わせる（$reaches）", async (expected) => {
  const session = await open();
  loseChange(expected.reaches);
  await session.changeAssignee(CARD, "m-sato");
  expect(view(session)).toMatchObject({ changing: false, problem: { kind: "cannot_check" } });
  await session.refresh();
  expect(view(session).handover.assignee).toBe(expected.assignee);
  if (expected.problem === null) expect(view(session).problem).toBeNull();
  else expect(view(session).problem).toMatchObject(expected.problem);
});

test("記録されたが応答が届かなかった変更を押し直しても、断られたとは見せない", async () => {
  const session = await open();
  loseChange(true);
  await session.changeAssignee(CARD, "m-sato");
  server.responder = null;
  await session.changeAssignee(CARD, "m-sato");
  expect(changes()).toHaveLength(2);
  expect(view(session).problem).toMatchObject({ kind: "cannot_check" });
  await session.refresh();
  expect(view(session)).toMatchObject({ handover: { assignee: "m-sato" }, problem: null });
});

test("取り直しの途中で押し直し、その間に担当が分かったら、分からないとは残さない", async () => {
  const session = await open();
  loseChange(true);
  await session.changeAssignee(CARD, "m-sato");
  server.responder = null;
  const refreshing = session.refresh();
  await Promise.all([refreshing, session.changeAssignee(CARD, "m-sato")]);
  expect(changes()).toHaveLength(2);
  expect(view(session)).toMatchObject({ handover: { assignee: "m-sato" }, changing: false, problem: null });
});

test("送れずに承認待ちへ戻ったカードの引き継ぎ欄も取る", async () => {
  server.sendRoute = { kind: "live", from: "hal@example.com" };
  server.mailResult = { kind: "not_sent", reason: "bounced" };
  server.addCard(CARD, "本文");
  const session = await open("m-yamamoto");
  expect(session.getSnapshot().handovers).toEqual([]);
  await session.approve(CARD);
  await session.refresh();
  expect(view(session).handover).toMatchObject({ current_state: "awaiting_send_approval", sent: [] });
});

test("頼んだ人と違う人への変更が返ったら、担当が変わったとみなさない", async () => {
  const session = await open();
  server.responder = (request, serve) =>
    request.path.endsWith("/assignee")
      ? Response.json({ from: "m-tanaka", to: "m-yamamoto", changed_at: 1 })
      : serve(request);
  await session.changeAssignee(CARD, "m-sato");
  expect(view(session)).toMatchObject({ handover: { assignee: "m-tanaka" }, problem: { kind: "cannot_check" } });
});

test.each([
  { assignee: 1 },
  { waiting_on: { kind: "other" } },
  { sent: [{ simulated: "yes", payload: { recipient: "x", body: "x" }, started_at: null }] },
  { decisions: [{}] },
  { assignee_changes: [{ from: "m-tanaka" }] },
  { current_state: "approved" },
])("契約の形でない引き継ぎ欄 %j は受け入れない", async (broken) => {
  server.responder = async (request, serve) => {
    const reply = await serve(request);
    return request.path.endsWith("/handover")
      ? Response.json({ ...((await reply.json()) as object), ...broken })
      : reply;
  };
  await expect(open()).rejects.toThrow("live session: response");
});

test("引き継ぎ欄の経路が 404 なら、ほかの表示を止めずに引き継ぎ欄だけを出さない", async () => {
  server.responder = (request, serve) =>
    request.path.endsWith("/handover") ? Response.json({ code: "card_not_found" }, { status: 404 }) : serve(request);
  const { connection, approvals, handovers } = (await open()).getSnapshot();
  expect({ connection, cards: approvals.length, handovers }).toEqual({
    connection: "connected",
    cards: 1,
    handovers: [],
  });
});

test("引き継ぎ欄が 5xx のときは、カードの取得と同じく切断とみなし、前の表示を残す", async () => {
  const session = await open();
  const before = view(session);
  server.responder = (request, serve) =>
    request.path.endsWith("/handover") ? new Response(null, { status: 503 }) : serve(request);
  await expect(session.refresh()).rejects.toThrow("live session: status 503");
  expect(session.getSnapshot().connection).toBe("offline");
  expect(view(session)).toEqual(before);
});

describe("送り先の種類", () => {
  const sentOver = (route: unknown) => {
    server.responder = async (request, serve) => {
      const reply = await serve(request);
      if (!request.path.endsWith("/handover")) return reply;
      const handover = (await reply.json()) as { sent: object[] };
      return Response.json({ ...handover, sent: handover.sent.map((content) => ({ ...content, route })) });
    };
  };

  test("前の版のサーバーが返さなくても引き継ぎ欄を出し、分からないとする", async () => {
    sentOver(undefined);
    expect(view(await open()).handover.sent).toMatchObject([{ simulated: true, route: null }]);
  });

  test("知らない種類は受け入れない", async () => {
    sentOver("other");
    await expect(open()).rejects.toThrow("live session: response");
  });
});
