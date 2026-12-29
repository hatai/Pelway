import { expect, test } from "bun:test";
import { filterMembers, findMentionToken, insertMention, type MentionMember } from "./mention";

const member = (id: string, name: string): MentionMember => ({ id, name, isAi: false });
const tanaka = member("m-tanaka", "田中");
const sato = member("m-sato", "佐藤");

test.each([
  ["@", 1, { start: 0, query: "" }],
  ["確認お願いします@ハ", 10, { start: 8, query: "ハ" }],
  ["改行の後\n＠m-s", 9, { start: 5, query: "m-s" }],
  ["@田中 と @佐", 3, { start: 0, query: "田中" }],
  ["@田中 ", 4, null],
  ["user@example", 12, null],
  ["@田中。", 4, null],
  ["youtube.com/@ハ", 14, null],
  ["日本語.jp/@ハ", 9, null],
  ["資料.pdf/@ハ", 9, null],
  ["Https://example.com/資料/@ハ", 25, null],
  ["https://example.com/資料/@ハ", 25, null],
  ["@田中/@佐", 6, { start: 4, query: "佐" }],
  ["example.com/資料/@ハ", 17, { start: 15, query: "ハ" }],
  ["example.com/資料（1）/@ハ", 20, { start: 18, query: "ハ" }],
  ["https://example.com/資料（1）/@ハ", 28, { start: 26, query: "ハ" }],
  ["https://ja.wikipedia.org/wiki/東京・大阪/@ハ", 38, { start: 36, query: "ハ" }],
  ["https://example.com/a @田中/@佐", 28, { start: 26, query: "佐" }],
  ["https://example.com/aを見て@田中/@佐", 30, { start: 28, query: "佐" }],
])("%j のカーソル %d の直前から、入力途中のメンションを見つける", (text, caret, expected) => {
  expect(findMentionToken(text, caret)).toEqual(expected);
});

test("候補は表示名か ID の前方一致で絞り込み、渡された参加者のほかは出さない", () => {
  const members = [tanaka, sato];
  expect(filterMembers(members, "")).toEqual(members);
  expect(filterMembers(members, "佐")).toEqual([sato]);
  expect(filterMembers(members, "M-TA")).toEqual([tanaka]);
  expect(filterMembers(members, "山本")).toEqual([]);
});

test("候補を入れると、前後の文を残して @名前 と空白に置き換え、その直後にカーソルを置く", () => {
  const insert = (text: string, caret: number, to: MentionMember, members: MentionMember[]) => {
    const token = findMentionToken(text, caret);
    if (token === null) throw new Error("no token");
    return insertMention(text, caret, token, to, members);
  };
  expect(insert("了解 ＠佐 お願いします", 5, sato, [tanaka, sato])).toEqual({
    text: "了解 @佐藤 お願いします",
    caret: 7,
  });
  // 名前の途中で確定しても、残りの文字が二重にならない。名前の続きでない文は残す。
  expect(insert("@佐藤 お願い", 2, sato, [sato])).toEqual({ text: "@佐藤 お願い", caret: 4 });
  expect(insert("@佐お願い", 2, sato, [sato]).text).toBe("@佐藤 お願い");
  expect(insert("@m-sato お願い", 4, sato, [sato]).text).toBe("@佐藤 お願い");
  // 残りは大文字と小文字を区別せず、名前と ID のうち本文に続いているほうを消す。
  const alice = member("m-alice", "Alice");
  expect(insert("@ALICE hi", 3, alice, [alice])).toEqual({ text: "@Alice hi", caret: 7 });
  expect(insert("@ALIBI hi", 3, alice, [alice]).text).toBe("@Alice IBI hi");
  // 英数字が続くときは別の語の途中なので消さない（m-1 と m-10）。
  const mari = member("m-mari", "Mari");
  const first = member("m-1", "Mari");
  expect(insert("@m-10 hi", 2, first, [first]).text).toBe("@Mari -10 hi");
  expect(insert("@m-mari hi", 2, mari, [mari]).text).toBe("@Mari hi");
  expect(insert("@mari hi", 2, mari, [mari]).text).toBe("@Mari hi");
  // サーバーが表示名の完全一致で 1 人に決められない名前は、ID で書く。
  const spaced = member("m-1", "山田 太郎");
  expect(insert("@", 1, spaced, [spaced]).text).toBe("@m-1 ");
  expect(insert("@", 1, tanaka, [tanaka, member("m-2", "田中")]).text).toBe("@m-tanaka ");
});
