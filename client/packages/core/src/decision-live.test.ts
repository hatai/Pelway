// 判断待ちの通信（`LiveSession` の decide と取り直し）の試験。
import { beforeEach, expect, test } from "bun:test";
import { createFakePelwayServer, type FakePelwayServer } from "../../../test/fake-pelway-server";
import type { DecisionView } from "./decision-desk";
import { LiveSession } from "./live";

let server: FakePelwayServer;
let id: string;

async function open(actorId = "m-yamamoto") {
  const session = new LiveSession({
    serverUrl: "http://127.0.0.1:8787",
    workspaceId: "ws-demo-01",
    actorId,
    fetch: (input, init) => server.fetch(input, init),
  });
  await session.refresh();
  return session;
}
const view = (session: LiveSession): DecisionView => {
  const found = session.getSnapshot().decisions[0];
  if (found === undefined) throw new Error("判断待ちが無い");
  return found;
};
const decides = () => server.requests.filter((r) => r.path.endsWith("/decide"));
/** 応答だけが届かない。`reaches` が false なら、要求も届かない。 */
const loseDecide = (reaches: boolean) => {
  server.responder = async (request, serve) => {
    if (!request.path.endsWith("/decide")) return serve(request);
    if (reaches) await serve(request);
    throw new Error("connection reset");
  };
};
/** ほかの画面から決める。 */
const decideElsewhere = (option_id: string) =>
  server.fetch(`http://127.0.0.1:8787/v1/decisions/${id}/decide`, {
    method: "POST",
    headers: { "x-pelway-member-id": "m-yamamoto", "x-pelway-member-kind": "human" },
    body: JSON.stringify({ decision_id: id, version: 1, option_id }),
  });

beforeEach(() => {
  server = createFakePelwayServer();
  id = server.addDecision("納期をどうするか", "延ばす", "分けて納品する").decision_id;
});

test("決定者にだけ判断待ちを出し、見つけたときの最後の発言の後に置く", async () => {
  expect((await open("m-tanaka")).getSnapshot().decisions).toEqual([]);
  const session = await open();
  expect(view(session)).toMatchObject({ item: { decision_id: id, version: 1 }, afterMessageId: "msg-3" });
  server.addMessage("m-sato", "human", "後の発言");
  await session.refresh();
  expect(view(session).afterMessageId).toBe("msg-3");
});

test("連打しても、別の案を続けて押しても、決定は 1 回だけ送り、結果は一覧から外れた後も残る", async () => {
  const session = await open();
  await Promise.all([session.decide(id, "b"), session.decide(id, "b"), session.decide(id, "a")]);
  await session.decide(id, "a");
  await session.refresh();
  expect(decides().map((r) => [r.body, r.headers.get("x-pelway-member-id")])).toEqual([
    [{ decision_id: id, version: 1, option_id: "b" }, "m-yamamoto"],
  ]);
  const decided = { deciding: false, closed: false, outcome: { selected: { option_id: "b" }, decider: "m-yamamoto" } };
  expect(view(session)).toMatchObject(decided);
  session.switchActor("m-tanaka");
  await session.refresh();
  expect(view(session)).toMatchObject(decided);
});

test("決定者でない人の画面からは、何も送らない", async () => {
  const session = await open();
  session.switchActor("m-tanaka");
  await session.decide(id, "a");
  expect(decides()).toEqual([]);
});

test("決まったのに応答が届かなければ、取り直しで同じ決定を送って結果を受け取る", async () => {
  const session = await open();
  loseDecide(true);
  await session.decide(id, "a");
  expect(view(session)).toMatchObject({ deciding: true, outcome: null });
  await session.decide(id, "b");
  server.responder = null;
  await session.refresh();
  expect(view(session)).toMatchObject({ deciding: false, outcome: { selected: { option_id: "a" } } });
  expect(new Set(decides().map((r) => JSON.stringify(r.body))).size).toBe(1);
});

test("決定が届いていなければ、まだ待っていると分かった時点で、もう一度選べる", async () => {
  const session = await open();
  loseDecide(false);
  await session.decide(id, "a");
  await session.refresh();
  expect(view(session)).toMatchObject({ deciding: false, failed: true, outcome: null });
  expect(decides()).toHaveLength(1);
  server.responder = null;
  await session.decide(id, "b");
  expect(view(session)).toMatchObject({ failed: false, outcome: { selected: { option_id: "b" } } });
});

test("ほかの画面で決まった判断は、選べないようにする", async () => {
  const [pressed, refreshed] = [await open(), await open()];
  await decideElsewhere("a");
  await pressed.decide(id, "b");
  await refreshed.refresh();
  for (const session of [pressed, refreshed]) {
    expect(view(session)).toMatchObject({ deciding: false, closed: true, outcome: null });
    server.requests.length = 0;
    await session.decide(id, "b");
    expect(decides()).toEqual([]);
  }
});

test("サーバーが断ったら、もう一度選べる", async () => {
  const session = await open();
  server.responder = async (request, serve) =>
    request.path.endsWith("/decide") ? Response.json({ code: "bad_request" }, { status: 400 }) : serve(request);
  await session.decide(id, "a");
  expect(view(session)).toMatchObject({ deciding: false, failed: true });
  expect(session.getSnapshot().connection).toBe("connected");
});

test("送った案と違う決定が返っても、決まったと見せない", async () => {
  const session = await open();
  server.responder = async (request, serve) => {
    const reply = await serve(request);
    if (!request.path.endsWith("/decide")) return reply;
    const outcome = (await reply.json()) as object;
    return Response.json({ ...outcome, selected: { option_id: "b", body: "分けて納品する" } });
  };
  await session.decide(id, "a");
  expect(view(session)).toMatchObject({ deciding: true, outcome: null });
});

/** 記憶を失って作り直されたサーバーに替え、依頼の発言を `requests` 件入れる。 */
const restart = (requests: number) => {
  server = createFakePelwayServer();
  for (let i = 0; i < requests; i++) server.addMessage("m-tanaka", "human", "作り直した後の依頼");
};

test("サーバーが作り直されて依頼の発言が無くなったら、前の決定を消す", async () => {
  server.addMessage("m-tanaka", "human", "依頼");
  id = server.addDecision("発言の後の判断", "x", "y").decision_id;
  const session = await open();
  await session.decide(id, "a");
  restart(0);
  await session.refresh();
  expect(session.getSnapshot().decisions.map(({ item, closed }) => [item.question, closed])).toEqual([
    ["納期をどうするか", true],
  ]);
});

test("作り直されたサーバーが同じ ID を振った判断待ちを、前の決定で決まったと見せない", async () => {
  const session = await open();
  await session.decide(id, "a");
  restart(1);
  const again = server.addDecision("新しい判断", "x", "y");
  const waitingSince = again.waiting_since + 60_000;
  server.responder = async (request, serve) => {
    const reply = await serve(request);
    if (!request.path.endsWith("/decisions")) return reply;
    return Response.json(((await reply.json()) as object[]).map((item) => ({ ...item, waiting_since: waitingSince })));
  };
  await session.refresh();
  expect(again.decision_id).toBe(id);
  expect(view(session)).toMatchObject({ item: { question: "新しい判断" }, outcome: null, closed: false });
});

test("取り直しの間に押した決定は、同じ ID の別の判断に替わっていたら送らない", async () => {
  const session = await open();
  restart(1);
  server.addDecision("新しい判断", "x", "y");
  let pressed: Promise<void> | undefined;
  server.responder = async (request, serve) => {
    const reply = await serve(request);
    if (!request.path.endsWith("/decisions")) return reply;
    // 一覧の応答が届く前に、まだ画面に出ている前の判断を押す。
    pressed ??= session.decide(id, "a");
    const items = (await reply.json()) as { waiting_since: number }[];
    return Response.json(items.map((item) => ({ ...item, waiting_since: item.waiting_since + 60_000 })));
  };
  await session.refresh();
  await pressed;
  expect(pressed).toBeDefined();
  expect(decides()).toEqual([]);
  expect(view(session)).toMatchObject({ item: { question: "新しい判断" }, deciding: false, outcome: null });
});

test("応答が届かないままサーバーから無くなった判断は、選べないようにする", async () => {
  const session = await open();
  loseDecide(false);
  await session.decide(id, "a");
  restart(0);
  await session.refresh();
  expect(decides()).toHaveLength(1);
  expect(view(session)).toMatchObject({ deciding: false, closed: true, failed: false });
});

test.each([{ options: [{ option_id: "a" }] }, { wait_ms: "1" }, { decider: null }])(
  "契約の形でない判断待ち %j は受け入れない",
  async (broken) => {
    server.responder = async (request, serve) => {
      const reply = await serve(request);
      if (!request.path.endsWith("/decisions")) return reply;
      return Response.json(((await reply.json()) as object[]).map((item) => ({ ...item, ...broken })));
    };
    await expect(open()).rejects.toThrow("live session: response");
  },
);
