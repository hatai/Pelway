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

test("依頼文の候補をダブルクリックしても、続けて Enter で 1 回だけ投稿できる", async ({ keyboard, screen, server }) => {
  const request = "@ハル 納期延長の案を2つ作って";
  const composer = screen.getByRole("textbox", "メッセージ");
  await screen.getByRole("button", request).doubleTap();
  await expect(composer).toBeFocused();
  await expect(composer).toHaveValue(request);
  await keyboard.press("Enter");
  await expect(composer).toHaveValue("");
  expect(server.messages.filter(({ body }) => body === request)).toHaveLength(1);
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

for (const layout of ["カードが会話の最後にある", "カードの下に発言が続く", "窓が狭い"]) {
  test(`「送る」は、入れ替わりに消えるどのボタンとも左右の範囲が重ならない: ${layout}`, async ({
    resize,
    screen,
    server,
  }) => {
    if (layout === "窓が狭い") await resize(560, 800);
    // 長い送信元は折り返せずにカードを広げ、狭い窓でもボタンが離れてしまうので、短くする。
    server.sendRoute = { kind: "live", from: "s@a.test" };
    server.mailResult = { kind: "unknown", reason: "no_response" };
    server.addCard("card-e2e", "納期を2週間延ばしたいです。");
    if (layout === "窓が狭い") await screen.getByRole("button", "サイドバー").tap();
    await screen.getByRole("option", "山本").tap();
    const send = screen.getByRole("button", "送る");
    await expect(send).toBeVisible();
    if (layout === "カードの下に発言が続く") {
      server.addMessage("m-tanaka", "human", "続きの発言");
      await expect(screen.getByText("続きの発言")).toBeVisible();
    }
    const recipient = screen.getByText(/^宛先：/);
    /** カードの宛先の行から測った左右の端。窓が狭いと会話が横にも動くので、画面の端からは測らない。 */
    const range = async (target: typeof send) => {
      const [box, base] = [await target.boundingBox(), await recipient.boundingBox()];
      if (box === null || base === null) throw new Error("ボタンか宛先が見えない");
      return { left: box.x - base.x, right: box.x - base.x + box.width };
    };
    /** 消えるボタンの右端が、入れ替わりに出た「送る」の左端より左にある。 */
    const expectApart = async (gone: { right: number }) => {
      await expect(send).toBeEnabled();
      expect(gone.right).toBeLessThan((await range(send)).left);
    };

    await screen.getByRole("button", "直す").tap();
    await screen.getByRole("textbox", "本文を直す").fill("納期を1週間延ばしたいです。");
    const save = screen.getByRole("button", "直した本文を保存");
    const [saved, cancelled] = [await range(save), await range(screen.getByRole("button", "やめる"))];
    await save.tap();
    await expectApart(saved);
    await expectApart(cancelled);

    server.addCard("card-e2e", "別の画面で直した本文").card_version = 3;
    const latest = screen.getByRole("button", "最新の版を見る");
    const shown = await range(latest);
    await latest.tap();
    await expectApart(shown);

    await send.tap();
    await screen.getByRole("textbox", "確かめた根拠").fill("受信者に確認");
    const notSent = screen.getByRole("button", "「未送信」に確定");
    const confirmed = await range(notSent);
    await notSent.tap();
    await expectApart(confirmed);
  });
}

test("保存中にカードの中をクリックするか、ボタンをもう一度押しても、フォーカスがカードの中に残る", async ({
  screen,
  server,
}) => {
  server.addCard("card-e2e", "元の本文");
  await screen.getByRole("option", "山本").tap();
  const fix = screen.getByRole("button", "直す");
  const save = screen.getByRole("button", "直した本文を保存");
  for (const [body, again] of [
    ["2 回押した本文", save],
    ["本文を押した本文", screen.getByText("2 回押した本文")],
  ] as const) {
    let release = () => {};
    const held = new Promise<void>((resolve) => (release = resolve));
    server.responder = async (request, serve) => {
      if (request.path.endsWith("/revise")) await held;
      return serve(request);
    };
    await fix.tap();
    await screen.getByRole("textbox", "本文を直す").fill(body);
    await save.tap();
    await expect(save).toBeDisabled();
    await again.tap({ position: { x: 5, y: 5 } });
    release();
    await expect(fix).toBeFocused();
  }
  const send = screen.getByRole("button", "送る");
  await send.doubleTap();
  await expect(screen.getByRole("region", "B社 ご担当者へのメール：✓ 送信済み・顧客回答待ち")).toBeFocused();
});

test("画面に収まらない長いカードを送っても、会話は下端のままで、新しい発言を追う", async ({ screen, server }) => {
  // 送信済みのカードは本文を畳むので、送った後も本文を出したままの、結果不明で確かめる。
  server.sendRoute = { kind: "live", from: "sender@example.invalid" };
  server.mailResult = { kind: "unknown", reason: "timeout" };
  server.addCard("card-e2e", Array.from({ length: 45 }, (_, i) => `${i + 1} 行目`).join("\n"));
  await screen.getByRole("option", "山本").tap();
  await screen.getByRole("button", "送る").tap();
  const title = screen.getByRole("heading", "B社 ご担当者へのメール：送信の結果が分かりません");
  await expect(title).toBeFocused();
  await expect(title).not.toBeInViewport();
  server.addMessage("m-tanaka", "human", "送信を確かめました。");
  await expect(screen.getByText("送信を確かめました。")).toBeInViewport();
});

test("下端で「承認した内容」を開いても、本文の初めが見えたままで、閉じると新しい発言を追う", async ({
  resize,
  screen,
  server,
}) => {
  await resize(1440, 900);
  server.addCard("card-e2e", Array.from({ length: 6 }, (_, i) => `${i + 1} 行目`).join("\n"));
  await screen.getByRole("option", "山本").tap();
  await screen.getByRole("button", "送る").tap();
  await expect(screen.getByRole("region", "引き継ぎ")).toBeInViewport();
  const card = screen.getByRole("region", "B社 ご担当者へのメール：✓ 送信済み・顧客回答待ち");
  const summary = card.getByText("承認した内容");
  await expect(summary).toBeInViewport();
  await summary.tap();
  await expect(card.getByText("件名： 納期のご相談")).toBeInViewport();
  await expect(summary).toBeInViewport();
  await summary.tap();
  await expect(screen.getByRole("region", "引き継ぎ")).toBeInViewport();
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

test("キーボードで決めると、フォーカスは同じカードに残る。保存されなければ、そのまま選び直せる", async ({
  keyboard,
  screen,
  server,
}) => {
  const question = "納期の案を2つ出して";
  server.addDecision(question, "延ばす", "分けて納品する");
  await screen.getByRole("option", "山本").tap();
  const choose = screen.getByRole("button", "案Bに決める");
  await expect(choose).toBeVisible();
  server.responder = async (request, serve) => {
    if (request.path.endsWith("/decide")) return new Response(null, { status: 503 });
    return serve(request);
  };
  await choose.focus();
  await keyboard.press("Enter");
  await expect(screen.getByText("決定は保存されていません。もう一度選んでください。")).toBeVisible();
  await expect(choose).toBeFocused();
  server.responder = null;
  await keyboard.press("Enter");
  await expect(screen.getByRole("heading", question)).toBeFocused();
});

test("「今日」の文をクリックした後も、PageDown で下へ読み進められる", async ({ keyboard, resize, screen, server }) => {
  await resize(960, 640);
  for (let count = 1; count <= 8; count += 1) server.addDecision(`${count} 件目の判断`, "延ばす", "分けて納品する");
  await screen.getByRole("button", "サイドバー").tap();
  await screen.getByRole("option", "山本").tap();
  await screen.getByRole("button", "サイドバー").tap();
  await screen.getByRole("option", "今日 8").tap();
  const heading = screen.getByRole("heading", /^自分の判断待ち/);
  await expect(heading).toBeInViewport();
  await heading.tap();
  await keyboard.press("PageDown");
  await expect(heading).not.toBeInViewport();
});

test("「今日」の項目から開くと、会話を読み返す位置にあるカードでも、見える所に出たままになる", async ({
  screen,
  server,
}) => {
  server.addCard("card-e2e", "納期を2週間延ばしたいです。");
  await screen.getByRole("option", "山本").tap();
  const card = screen.getByRole("button", "送る");
  await expect(card).toBeVisible();
  server.addMessage("m-tanaka", "human", Array.from({ length: 45 }, (_, i) => `${i + 1} 行目`).join("\n"));
  await expect(screen.getByText(/45 行目/)).toBeVisible();
  await expect(card).not.toBeInViewport();
  await screen.getByRole("option", "今日 1").tap();
  await screen.getByRole("button", "会話で開く").tap();
  await expect(card).toBeInViewport();
  // 開いた後に届いた発言で、下端へ戻されない。
  server.addMessage("m-tanaka", "human", "後から届いた発言");
  await expect(screen.getByText("後から届いた発言")).toBeVisible();
  await expect(card).toBeInViewport();
  expect(server.sends).toEqual([]);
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

/** 画面の中の位置。 */
const box = async (target: {
  boundingBox(): Promise<{ x: number; y: number; width: number; height: number } | null>;
}) => {
  const found = await target.boundingBox();
  if (found === null) throw new Error("見えていない");
  return found;
};

test("広い窓では 3 列が並び、どこを選んでもデモの印が見えている", async ({ keyboard, resize, screen }) => {
  await resize(1440, 900);
  const expectDemo = () => expect(screen.getByText("デモ・模擬応答")).toBeInViewport({ ratio: 1 });
  const [rail, main, info] = [
    await box(screen.getByRole("region", "サイドバー")),
    await box(screen.getByRole("textbox", "メッセージ")),
    await box(screen.getByRole("complementary", "情報")),
  ];
  expect(rail.x + rail.width).toBeLessThanOrEqual(main.x);
  expect(main.x + main.width).toBeLessThanOrEqual(info.x);
  expect(info.x + info.width).toBeLessThanOrEqual(1440);
  await expect(screen.getByRole("button", "サイドバー")).toBeHidden();
  await expect(screen.getByRole("button", "情報")).toBeHidden();
  const channel = screen.getByRole("option", "案件B");
  await channel.focus();
  await keyboard.press("ArrowUp");
  await keyboard.press("Enter");
  await expect(screen.getByRole("heading", "今日")).toBeVisible();
  await expectDemo();
  await keyboard.press("ArrowDown");
  await keyboard.press("Enter");
  await expect(screen.getByRole("heading", "案件B")).toBeVisible();
  await expectDemo();
});

for (const [width, height] of [
  [960, 640],
  [560, 380],
] as const) {
  test(`台本モードの間は、デモの印に並べて台本モードと出て、切り替わると消える: ${width}×${height}`, async ({
    resize,
    screen,
    server,
  }) => {
    await resize(width, height);
    await expect(screen.getByRole("heading", "案件B")).toBeVisible();
    const mark = screen.getByText("台本モード");
    await expect(mark).toBeHidden();
    server.llmMode = "script";
    await expect(mark).toBeInViewport({ ratio: 1 });
    await expect(screen.getByText("デモ・模擬応答")).toBeInViewport({ ratio: 1 });
    await expect(screen.getByRole("textbox", "メッセージ")).toBeInViewport({ ratio: 1 });
    server.llmMode = "live";
    await expect(mark).toBeHidden();
  });

  test(`窓が狭いと、左右の列をキーボードで重ねて出せて、デモの印と入力欄は見えたまま: ${width}×${height}`, async ({
    keyboard,
    resize,
    screen,
  }) => {
    await resize(width, height);
    const expectFixed = async () => {
      await expect(screen.getByText("デモ・模擬応答")).toBeInViewport({ ratio: 1 });
      await expect(screen.getByRole("textbox", "メッセージ")).toBeInViewport({ ratio: 1 });
    };
    const [rail, info] = [screen.getByRole("region", "サイドバー"), screen.getByRole("complementary", "情報")];
    await expect(rail).toBeHidden();
    await expect(info).toBeHidden();
    await expectFixed();
    const before = await box(screen.getByRole("textbox", "メッセージ"));
    await screen.getByRole("button", "情報").focus();
    await keyboard.press("Enter");
    await expect(info).toBeFocused();
    await expect(screen.getByText("ハル")).toBeInViewport({ ratio: 1 });
    expect(await box(screen.getByRole("textbox", "メッセージ"))).toEqual(before);
    await expectFixed();
    await keyboard.press("Escape");
    await expect(info).toBeHidden();
    await screen.getByRole("button", "サイドバー").focus();
    await keyboard.press("Enter");
    await expect(rail).toBeFocused();
    const last = screen.getByRole("option", "佐藤");
    await last.focus();
    await expect(last).toBeInViewport({ ratio: 1 });
    await expectFixed();
    await keyboard.press("Enter");
    await expect(rail).toBeHidden();
    await expect(screen.getByRole("button", "サイドバー")).toBeFocused();
  });
}

test("低い窓で左の列を一番下から一番上まで戻しても、選んでいる項目の名前が隠れない", async ({
  keyboard,
  resize,
  screen,
}) => {
  await resize(560, 380);
  await screen.getByRole("button", "サイドバー").tap();
  await screen.getByRole("option", "佐藤").focus();
  const expectShown = async (name: string) => {
    const option = screen.getByRole("option", name);
    await expect(option).toBeFocused();
    await expect(option).toBeInViewport({ ratio: 1 });
    const mark = await box(screen.getByText("デモ・模擬応答"));
    expect((await box(option)).y).toBeGreaterThanOrEqual(mark.y + mark.height);
  };
  for (const name of ["山本", "田中"]) {
    await keyboard.press("ArrowUp");
    await expectShown(name);
  }
  await keyboard.press("Shift+Tab");
  await expectShown("案件B");
  await keyboard.press("ArrowUp");
  await expectShown("今日");
});

for (const name of ["サイドバー", "情報"]) {
  test(`重ねた列を開いて上の帯の印をクリックしても、Esc で閉じる: ${name}`, async ({ keyboard, resize, screen }) => {
    await resize(960, 640);
    const toggle = screen.getByRole("button", name);
    await toggle.tap();
    const side = screen.getByRole(name === "情報" ? "complementary" : "region", name);
    await expect(side).toBeFocused();
    await screen.getByText("デモ・模擬応答").tap();
    await expect(side).toBeVisible();
    await keyboard.press("Escape");
    await expect(side).toBeHidden();
    await expect(toggle).toBeFocused();
  });
}

test("低い窓で長い文を書いても、会話が見える高さで残る", async ({ resize, screen }) => {
  await resize(560, 380);
  const input = screen.getByRole("textbox", "メッセージ");
  await input.fill(Array.from({ length: 12 }, (_, index) => `${index + 1} 行目`).join("\n"));
  await expect(input).toBeInViewport({ ratio: 1 });
  await expect(screen.getByText("了解です。資料を確認しておきます")).toBeInViewport({ ratio: 1 });
});

for (const key of ["Enter", "Space"]) {
  test(`重ねたサイドバーで ${key} を押し続けて選んでも、閉じたままになる`, async ({ keyboard, resize, screen }) => {
    await resize(960, 640);
    const toggle = screen.getByRole("button", "サイドバー");
    await toggle.tap();
    await screen.getByRole("option", "山本").focus();
    for (let count = 0; count < 5; count += 1) await keyboard.down(key);
    await keyboard.up(key);
    await expect(toggle).toBeFocused();
    await expect(screen.getByRole("region", "サイドバー")).toBeHidden();
    await keyboard.press(key);
    await expect(screen.getByRole("region", "サイドバー")).toBeVisible();
  });
}

test("Tab を押し続けても、フォーカスが上の帯のボタンで止まらない", async ({ keyboard, resize, screen }) => {
  await resize(960, 640);
  // 会話が出る前は Tab で移れる先が少なく、窓の先頭に戻って「サイドバー」に止まる。
  await expect(screen.getByText("了解です。資料を確認しておきます")).toBeVisible();
  await screen.getByRole("button", "サイドバー").focus();
  for (let count = 0; count < 3; count += 1) await keyboard.down("Tab");
  await keyboard.up("Tab");
  // 「サイドバー」の次は「情報」、その次は会話。
  await expect(screen.getByRole("button", "サイドバー")).not.toBeFocused();
  await expect(screen.getByRole("button", "情報")).not.toBeFocused();
});

for (const [width, height] of [
  [1440, 900],
  [960, 640],
  [560, 380],
] as const) {
  test(`スレッドをキーボードで開いて返信し、閉じられる: ${width}×${height}`, async ({
    keyboard,
    resize,
    screen,
    server,
  }) => {
    await resize(width, height);
    const root = server.messages.at(-1);
    server.addMessage("m-sato", "human", "佐藤の返信", undefined, root?.message_id);
    const open = screen.getByRole("button", "返信 1 件");
    await expect(open).toBeVisible();
    await open.focus();
    await keyboard.press("Enter");
    const pane = screen.getByRole("region", "スレッド");
    const reply = screen.getByRole("textbox", "スレッドに返信");
    await expect(reply).toBeFocused();
    await expect(reply).toHaveValue("");
    await expect(pane).toBeInViewport({ ratio: 1 });
    await expect(screen.getByText("デモ・模擬応答")).toBeInViewport({ ratio: 1 });
    if (width >= 960) {
      const [compose, side] = [await box(screen.getByRole("textbox", "メッセージ")), await box(pane)];
      expect(compose.x + compose.width).toBeLessThanOrEqual(side.x);
    }
    await expect(screen.getByRole("complementary", "情報")).toBeHidden();

    await keyboard.type("宛先を確かめます");
    await keyboard.press("Enter");
    await expect(pane.getByText("宛先を確かめます")).toBeInViewport();
    expect(server.messages.at(-1)).toMatchObject({ body: "宛先を確かめます", thread_root: root?.message_id });
    await expect(reply).toHaveValue("");

    await keyboard.press("Escape");
    await expect(pane).toBeHidden();
    await expect(screen.getByRole("button", "返信 2 件")).toBeFocused();
  });
}

test("Enter を押し続けてスレッドを開閉しても、書きかけの返信を送らず、開き直さない", async ({
  keyboard,
  screen,
  server,
}) => {
  const count = server.messages.length;
  const hold = async () => {
    for (let i = 0; i < 5; i += 1) await keyboard.down("Enter");
    await keyboard.up("Enter");
  };
  const open = screen.getByRole("button", "スレッドに返信").first();
  const reply = screen.getByRole("textbox", "スレッドに返信");
  await open.tap();
  await reply.fill("書きかけ");
  await screen.getByRole("button", "閉じる").focus();
  await hold();
  await expect(reply).toBeHidden();
  await expect(open).toBeFocused();
  await hold();
  await expect(reply).toBeFocused();
  await expect(reply).toHaveValue("書きかけ");
  expect(server.messages).toHaveLength(count);
});

test("AI の発言の長い URL は、確認の画面の中をキーボードだけで回って読める", async ({ keyboard, screen, server }) => {
  server.addMessage("m-hal", "bot", `[進行表](https://example.com/${"a1b2/".repeat(1200)})`);
  const link = screen.getByRole("link", "進行表");
  await link.focus();
  await keyboard.press("Enter");
  const dialog = screen.getByRole("dialog");
  const url = dialog.getByRole("group");
  const open = dialog.getByRole("button", "ブラウザで開く");
  await expect(open).toBeFocused();
  await keyboard.press("Tab");
  await expect(url).toBeFocused();
  await keyboard.press("End");
  await keyboard.press("Tab");
  await expect(dialog.getByRole("button", "やめる")).toBeFocused();
  await keyboard.press("Tab");
  await expect(open).toBeFocused();
  await keyboard.press("Escape");
  await expect(dialog).toBeHidden();
  await expect(link).toBeFocused();
});

test("Electron の窓は、960×640 より小さくできない", async ({ electron, platform }) => {
  if (platform === "web" || electron === undefined) return test.skip(true, "窓の大きさを決めるのは Electron だけ");
  const [width = 0, height = 0] = await electron.evaluate(
    ({ BrowserWindow }) => BrowserWindow.getAllWindows()[0]?.getMinimumSize() ?? [],
  );
  // 中身の大きさで決めているので、メニューや枠のある OS では、その分だけ大きい。
  expect(width).toBeGreaterThanOrEqual(960);
  expect(height).toBeGreaterThanOrEqual(640);
});
