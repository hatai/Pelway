import { expect } from "e2e";
import { test } from "./fixtures";

// 人がデモで通す台本（docs/testing/windows-client-dev.md の「台本を通す」）と同じ順に、画面だけで操作する。
// 偽のサーバーに AI Bot は居ないので、ハルの返事・判断待ち・承認カードは、画面に前の段の結果が出てから試験が足す。
// サーバーの側の同じ流れは、crates/pelway-http/tests/runner_mention.rs が確かめる。
test("デモの台本を、依頼の投稿から担当の引き継ぎまで通せる", async ({ keyboard, screen, server }) => {
  const today = (waiting: string) => screen.getByRole("option", `今日${waiting}`, { exact: true });

  // 田中が、依頼文の候補を選んでハルに頼む。
  await screen.getByRole("button", "@ハル 納期延長の案を2つ作って").tap();
  await expect(screen.getByRole("textbox", "メッセージ")).toHaveValue("@ハル 納期延長の案を2つ作って");
  expect(server.messages.at(-1)?.body).not.toContain("納期延長の案を2つ作って");
  await keyboard.press("Enter");
  // 同じ文が候補のボタンにもあるので、会話の中だけを見る。
  await expect(screen.getByRole("listitem").filter({ hasText: "@ハル 納期延長の案を2つ作って" })).toBeVisible();
  expect(server.messages.at(-1)).toMatchObject({ author_id: "m-tanaka", body: "@ハル 納期延長の案を2つ作って" });

  // ハルが案を出し、山本が案 A に決める。
  server.addMessage("m-hal", "bot", "案を 2 つ用意しました。");
  server.addDecision("納期延長の案を2つ作って", "納期を10日延ばす", "先に半分を納める");
  await expect(screen.getByText("案を 2 つ用意しました。")).toBeVisible();
  await screen.getByRole("option", "山本").tap();
  await expect(today(" 1")).toBeVisible();
  await screen.getByRole("button", "案Aに決める").tap();
  await expect(screen.getByText(/◆ 決定 · 山本/)).toBeVisible();
  await expect(today("")).toBeVisible();

  // 決定を受けた下書きの承認カードが、操作しなくても出る。山本が本文を直す。
  server.addCard("card-demo", "納期を10日延ばしたいです。");
  await expect(today(" 1")).toBeVisible();
  await screen.getByRole("button", "直す").tap();
  await screen.getByRole("textbox", "本文を直す").fill("納期を10日延ばしたく、ご相談です。");
  await screen.getByRole("button", "直した本文を保存").tap();
  await expect(screen.getByText("前の版への承認は使えません。この版の再承認が要ります。")).toBeVisible();
  expect(server.sends).toEqual([]);

  // 山本が送る。送ったのは直した本文の 1 通だけで、疑似送信だと画面に出る。
  await screen.getByRole("button", "送る").tap();
  // 同じ文が、少し後に出る引き継ぎ欄にもあるので、承認カードの中だけを見る。
  const card = screen.getByRole("region", "B社 ご担当者へのメール：✓ 送信済み・顧客回答待ち");
  await expect(card.getByText("疑似送信です。実際のメールは送っていません。")).toBeVisible();
  expect(server.sends).toEqual([{ recipient: "B社 ご担当者", body: "納期を10日延ばしたく、ご相談です。" }]);

  // 田中が佐藤に引き継ぐ。引き継ぎ欄に、決めた案、送った本文、待ち先が出る。
  await screen.getByRole("option", "田中").tap();
  await screen.getByRole("button", "佐藤さんに引き継ぐ").tap();
  await screen.getByRole("button", "担当を変える").tap();
  // 人の名前や件名と同じ段に並ぶ文は、ブラウザでは文だけの一致で見つからないので、部分の一致で探す。
  const handover = screen.getByRole("region", "引き継ぎ");
  await expect(handover.getByText(/田中 → 佐藤/)).toBeVisible();
  await expect(handover.getByText(/案A\s*納期を10日延ばす/)).toBeVisible();
  await expect(handover.getByText(/納期を10日延ばしたく、ご相談です。/)).toBeVisible();
  await expect(handover.getByText("B社 ご担当者の回答")).toBeVisible();
  expect(server.assigneeChanges.get("card-demo")).toMatchObject([{ from: "m-tanaka", to: "m-sato" }]);
  expect(server.sends).toHaveLength(1);
});
