import { expect } from "e2e";
import { test } from "./fixtures";

test("起動すると、チャンネルの会話が出る", async ({ screen }) => {
  await expect(screen.getByRole("heading", "案件B")).toBeVisible();
  await expect(screen.getByText("案件B、顧客から納期延長の相談が来ています")).toBeVisible();
});

test("候補から選んだハルへのメンションを、Enter で投稿できる", async ({ electron, screen, server }) => {
  const composer = screen.getByRole("textbox", "メッセージ");
  await composer.tap();
  await electron.keyboard.type("@ハ");
  await expect(screen.getByRole("option", /ハル/)).toBeVisible();
  await electron.keyboard.press("Enter");
  await electron.keyboard.type("返信案をください");
  await electron.keyboard.press("Enter");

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
