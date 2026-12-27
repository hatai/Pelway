import { expect } from "e2e";
import { test } from "./fixtures";

test("起動すると、チャンネルの会話が出る", async ({ screen }) => {
  await expect(screen.getByRole("heading", "案件B")).toBeVisible();
  await expect(screen.getByText("案件B、顧客から納期延長の相談が来ています")).toBeVisible();
});

test("候補から選んだハルへのメンションを、Enter で投稿できる", async ({ keyboard, screen, server }) => {
  const composer = screen.getByRole("textbox", "メッセージ");
  await composer.tap();
  await keyboard.type("@ハ");
  await expect(screen.getByRole("option", /ハル/)).toBeVisible();
  await keyboard.press("Enter");
  await keyboard.type("返信案をください");
  await keyboard.press("Enter");

  await expect(composer).toHaveValue("");
  await expect(screen.getByText("@ハル 返信案をください")).toBeVisible();
  expect(server.messages.at(-1)).toMatchObject({ body: "@ハル 返信案をください", member_kind: "human" });
});

test("ほかの人の新しい発言が、操作しなくても出る", async ({ screen, server }) => {
  // 最初の一覧が出てから足す。その前に足すと、自動の更新が壊れていても最初の一覧に入って合格する。
  await expect(screen.getByText("了解です。資料を確認しておきます")).toBeVisible();
  server.addMessage("m-hal", "bot", "延長の案を 2 つ用意しました");
  await expect(screen.getByText("延長の案を 2 つ用意しました")).toBeVisible();
});

test("サーバーが止まると、つながっていないと出る", async ({ screen, server }) => {
  await expect(screen.getByRole("heading", "案件B")).toBeVisible();
  await server.stop();
  await expect(screen.getByText("つながっていません")).toBeVisible();
});

test("承認カードを、キーボードだけで続けて直せる。Enter を続けて押しても承認にならない", async ({
  keyboard,
  screen,
  server,
}) => {
  server.addCard("card-e2e", "納期を2週間延ばしたいです。");
  await screen.getByRole("option", "山本").tap();
  const fix = screen.getByRole("button", "直す");
  const editor = screen.getByRole("textbox", "本文を直す");
  await fix.focus();
  await keyboard.press("Enter");
  await expect(editor).toBeFocused();
  // 「直す」を押した Enter が、編集欄に改行として入らない。
  await expect(editor).toHaveValue("納期を2週間延ばしたいです。");

  await keyboard.press("Tab");
  await expect(screen.getByRole("button", "やめる")).toBeFocused();
  await keyboard.press("Enter");
  await expect(fix).toBeFocused();
  await keyboard.press("Enter");
  await expect(editor).toBeFocused();

  await keyboard.type("至急です。");
  await keyboard.press("Tab");
  await expect(screen.getByRole("button", "直した本文を保存")).toBeFocused();
  await keyboard.press("Enter");
  await expect(fix).toBeFocused();
  expect(server.cards.get("card-e2e")).toMatchObject({ card_version: 2, state: "awaiting_send_approval" });
  expect(server.sends).toEqual([]);
});

test("承認カードのボタンで Enter を押し続けても、編集欄に改行が入らず、承認にもならない", async ({
  keyboard,
  screen,
  server,
}) => {
  const body = "納期を2週間延ばしたいです。";
  server.addCard("card-e2e", body);
  await screen.getByRole("option", "山本").tap();
  const fix = screen.getByRole("button", "直す");
  const editor = screen.getByRole("textbox", "本文を直す");
  /** Enter を押し、フォーカスが `next` に移った後も押し続けてから離す。 */
  const hold = async (next: typeof fix) => {
    await keyboard.down("Enter");
    await expect(next).toBeFocused();
    for (let i = 0; i < 5; i++) await keyboard.down("Enter");
    await keyboard.up("Enter");
    await expect(next).toBeFocused();
  };
  await fix.focus();
  await hold(editor);
  await expect(editor).toHaveValue(body);

  await screen.getByRole("button", "やめる").focus();
  await hold(fix);

  await keyboard.press("Enter");
  await expect(editor).toBeFocused();
  await keyboard.type("至急です。");
  await screen.getByRole("button", "直した本文を保存").focus();
  await hold(fix);
  expect(server.cards.get("card-e2e")?.payload.body).toContain("至急です。");
  expect(server.cards.get("card-e2e")?.payload.body).not.toContain("\n");
  expect(server.sends).toEqual([]);
});

test("直した本文を保存するボタンをダブルクリックしても、承認にならない", async ({ screen, server }) => {
  server.addCard("card-e2e", "納期を2週間延ばしたいです。");
  await screen.getByRole("option", "山本").tap();
  await screen.getByRole("button", "直す").tap();
  await screen.getByRole("textbox", "本文を直す").fill("納期を1週間延ばしたいです。");
  await screen.getByRole("button", "直した本文を保存").doubleTap();
  await expect(screen.getByRole("button", "直す")).toBeVisible();
  expect(server.cards.get("card-e2e")).toMatchObject({ card_version: 2, state: "awaiting_send_approval" });
  expect(server.sends).toEqual([]);
});

test("画面に収まらない長いカードを送っても、会話は下端のままで、新しい発言を追う", async ({ screen, server }) => {
  server.addCard("card-e2e", Array.from({ length: 45 }, (_, i) => `${i + 1} 行目`).join("\n"));
  await screen.getByRole("option", "山本").tap();
  await screen.getByRole("button", "送る").tap();
  const title = screen.getByRole("heading", "✓ 送信済み・顧客回答待ち");
  await expect(title).toBeFocused();
  await expect(title).not.toBeInViewport();
  server.addMessage("m-tanaka", "human", "送信を確かめました。");
  await expect(screen.getByText("送信を確かめました。")).toBeInViewport();
});

test("「今日」の画面で判断待ちを決めると、会話のカードも決定済みになる", async ({ screen, server }) => {
  server.addDecision("納期の案を2つ出して", "延ばす", "分けて納品する");
  await screen.getByRole("option", "山本").tap();
  await screen.getByRole("option", "今日 1").tap();
  await screen.getByRole("button", "案Bに決める").tap();
  // 隠れている会話の側にも同じカードがあるので、「今日」の一覧の中だけを見る。
  await expect(screen.getByRole("region", "自分の判断待ち").getByText(/◆ 決定 · 山本/)).toBeVisible();
  await screen.getByRole("option", "案件B").tap();
  await expect(screen.getByText(/◆ 決定 · 山本/)).toBeVisible();
});

test("送信の後、田中から佐藤へ引き継ぐと、担当が変わり、待ち先はそのまま残る", async ({ keyboard, screen, server }) => {
  server.addCard("card-e2e", "納期を2週間延ばしたいです。");
  await screen.getByRole("option", "山本").tap();
  await screen.getByRole("button", "送る").tap();
  await screen.getByRole("option", "田中").tap();
  await screen.getByRole("button", "佐藤さんに引き継ぐ").focus();
  await keyboard.press("Enter");
  await expect(screen.getByRole("button", "担当を変える")).toBeFocused();
  await keyboard.press("Enter");

  await expect(screen.getByText(/田中 → 佐藤/)).toBeVisible();
  await expect(screen.getByRole("heading", "引き継ぎ")).toBeFocused();
  await expect(screen.getByText("B社 ご担当者の回答")).toBeVisible();
  expect(server.assigneeChanges.get("card-e2e")).toMatchObject([{ from: "m-tanaka", to: "m-sato" }]);
});

test("画面に収まらない長いメールの担当を変えても、会話は下端のままで、新しい発言を追う", async ({ screen, server }) => {
  server.addCard("card-e2e", Array.from({ length: 45 }, (_, i) => `${i + 1} 行目`).join("\n"));
  await screen.getByRole("option", "山本").tap();
  await screen.getByRole("button", "送る").tap();
  await screen.getByRole("option", "田中").tap();
  await screen.getByRole("button", "佐藤さんに引き継ぐ").tap();
  await screen.getByRole("button", "担当を変える").tap();
  const title = screen.getByRole("heading", "引き継ぎ");
  await expect(title).toBeFocused();
  await expect(title).not.toBeInViewport();
  server.addMessage("m-tanaka", "human", "引き継ぎを確かめました。");
  await expect(screen.getByText("引き継ぎを確かめました。")).toBeInViewport();
});
