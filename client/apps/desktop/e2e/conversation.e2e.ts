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
