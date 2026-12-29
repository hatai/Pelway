import { expect, test } from "bun:test";
import { groupThreads } from "./thread";

const said = (id: string, threadRootId: string | null = null) => ({
  id,
  authorId: "m-tanaka",
  author: "田中",
  isAi: false,
  body: id,
  content: [],
  createdAt: 0,
  threadRootId,
});
const ids = (messages: readonly { id: string }[] = []) => messages.map(({ id }) => id);

test("返信を返信先ごとに分け、返信への返信も同じ 1 段に入れる", () => {
  const { roots, replies } = groupThreads([said("a"), said("b"), said("a1", "a"), said("b1", "b"), said("a2", "a1")]);
  expect(ids(roots)).toEqual(["a", "b"]);
  expect(ids(replies.get("a"))).toEqual(["a1", "a2"]);
  expect(ids(replies.get("b"))).toEqual(["b1"]);
});

test("返信先が一覧に無い返信は、会話に並べる", () => {
  const { roots, replies } = groupThreads([said("a"), said("lost", "gone"), said("lost-1", "lost")]);
  expect(ids(roots)).toEqual(["a", "lost"]);
  expect(ids(replies.get("lost"))).toEqual(["lost-1"]);
});

test("返信の後に出すカードは、会話の中で直前にある発言に付く", () => {
  const { anchors } = groupThreads([said("a"), said("b"), said("a1", "a"), said("c")]);
  expect(Object.fromEntries(anchors)).toEqual({ a: "a", b: "b", a1: "b", c: "c" });
});
