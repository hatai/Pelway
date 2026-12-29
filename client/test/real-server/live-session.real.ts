// 通信層（packages/core の LiveSession）を、ビルドした本物のデモサーバーにつないで確かめる。
// ほかの試験は偽のサーバーを使うので、サーバーの契約とのずれはここでだけ見つかる。
import { afterEach, expect, test } from "bun:test";
import { LiveSession } from "../../packages/core/src/live";
import { type DemoServer, startDemoServer } from "./demo-server";

// scripts/client-real-server が渡す。PELWAY_ で始まる名前は hermetic.ts が消すので使えない。
const binary = process.env["DEMO_SERVER_BINARY"];

let server: DemoServer | undefined;
afterEach(async () => {
  await server?.stop();
  server = undefined;
});

async function connect(): Promise<LiveSession> {
  if (binary === undefined) throw new Error("mise run client:real-server で動かす");
  server = await startDemoServer(binary);
  return new LiveSession({ serverUrl: server.url, workspaceId: "ws-demo-01", actorId: "m-tanaka", fetch });
}

test("最初の会話を読み、投稿が取り直した後も残る", async () => {
  const session = await connect();
  await session.refresh();
  const seeded = session.getSnapshot();
  expect(seeded.connection).toBe("connected");
  expect(seeded.channel).not.toBeNull();
  expect(seeded.messages.length).toBeGreaterThan(0);

  const post = session.createPost("本物のサーバーへの投稿");
  if (post === null) throw new Error("チャンネルを取得していない");
  await session.post(post);
  await session.refresh();
  expect(session.getSnapshot().connection).toBe("connected");
  expect(session.getSnapshot().messages.map((message) => message.body)).toEqual([
    ...seeded.messages.map((message) => message.body),
    "本物のサーバーへの投稿",
  ]);
});

test("同じ投稿を送り直しても、1 件のまま", async () => {
  const session = await connect();
  await session.refresh();
  const before = session.getSnapshot().messages.length;
  const post = session.createPost("送り直す投稿");
  if (post === null) throw new Error("チャンネルを取得していない");
  await session.post(post);
  await session.post(post);
  await session.refresh();
  expect(session.getSnapshot().messages).toHaveLength(before + 1);
});
