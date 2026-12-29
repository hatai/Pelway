/** @jsxImportSource octane */
// 発言のリンクとコピーを、偽の Pelway サーバーにつないだ画面で試す。
import { afterEach, beforeEach, expect, test } from "bun:test";
import { clearElectronBridge, installElectronBridge } from "@octanejs/electron";
import { OPEN_LINK_CHANNEL } from "@pelway/contracts";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@octanejs/testing-library";
import { createFakePelwayServer, type FakePelwayServer } from "../../../../test/fake-pelway-server";
import { App } from "./App";

const LINK_URL = "https://example.com/a?b=1";
let server: FakePelwayServer;
let opened: string[];
let copied: string[];
let isBroken: boolean;
const clipboard = Object.getOwnPropertyDescriptor(navigator, "clipboard");

beforeEach(() => {
  server = createFakePelwayServer();
  opened = [];
  copied = [];
  isBroken = false;
  const record = (list: string[]) => async (value: string) => {
    if (isBroken) throw new Error(`failed: ${value}`);
    list.push(value);
  };
  installElectronBridge({
    invoke: (channel: string, value: string) =>
      channel === OPEN_LINK_CHANNEL ? record(opened)(value) : Promise.resolve({ serverUrl: "http://127.0.0.1:8787" }),
    on: () => () => undefined,
  } as unknown as Parameters<typeof installElectronBridge>[0]);
  Object.defineProperty(navigator, "clipboard", { configurable: true, value: { writeText: record(copied) } });
});
afterEach(() => {
  cleanup();
  clearElectronBridge();
  if (clipboard === undefined) Reflect.deleteProperty(navigator, "clipboard");
  else Object.defineProperty(navigator, "clipboard", clipboard);
});

const pressLink = async () => {
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  const link = await screen.findByRole("link", { name: "資料" });
  link.focus();
  fireEvent.click(link);
};
const dialog = () => within(screen.getByRole("dialog"));

test("人の発言のリンクは、確認なしで OS のブラウザに渡す", async () => {
  server.addMessage("m-sato", "human", `[資料](${LINK_URL})`);
  await pressLink();
  await waitFor(() => expect(opened).toEqual([LINK_URL]));
  expect(screen.queryByRole("dialog")).toBeNull();
});

test("AI の発言のリンクは、開く先の全体を見せて、確かめてから開く", async () => {
  server.addMessage("m-hal", "bot", `[資料](${LINK_URL})`);
  await pressLink();
  expect(dialog().getByText("example.com を開きますか")).toBeDefined();
  expect(dialog().getByText(LINK_URL)).toBeDefined();
  fireEvent.click(dialog().getByRole("button", { name: "やめる" }));
  await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
  expect(opened).toEqual([]);

  fireEvent.click(screen.getByRole("link", { name: "資料" }));
  // ダブルクリックの 2 打目が確認のボタンに当たっても、開かない。
  fireEvent.click(dialog().getByRole("button", { name: "ブラウザで開く" }), { detail: 2 });
  expect(opened).toEqual([]);
  fireEvent.click(dialog().getByRole("button", { name: "ブラウザで開く" }), { detail: 1 });
  await waitFor(() => expect(opened).toEqual([LINK_URL]));
  expect(screen.queryByRole("dialog")).toBeNull();
});

test("押したままの Enter の繰り返しでは、リンクも確認もコピーも実行しない", async () => {
  server.addMessage("m-hal", "bot", `[資料](${LINK_URL})`);
  await pressLink();
  // fireEvent は既定の動作が止められると false を返す。止まれば、ブラウザはボタンやリンクを押さない。
  const held = (element: HTMLElement) => fireEvent.keyDown(element, { key: "Enter", repeat: true });
  const row = within(screen.getByRole("link", { name: "資料" }).closest("li") as HTMLElement);
  expect(held(dialog().getByRole("button", { name: "ブラウザで開く" }))).toBe(false);
  expect(held(row.getByRole("link", { name: "資料" }))).toBe(false);
  expect(held(row.getByRole("button", { name: "コピー" }))).toBe(false);
  expect(fireEvent.keyDown(row.getByRole("link", { name: "資料" }), { key: "Enter" })).toBe(true);
});

test("スレッドの中の確認を Esc で取り消しても、スレッドは閉じない", async () => {
  server.addMessage("m-hal", "bot", `[資料](${LINK_URL})`);
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  const row = (await screen.findByRole("link", { name: "資料" })).closest("li") as HTMLElement;
  fireEvent.click(within(row).getByRole("button", { name: "スレッドに返信" }));
  const pane = within(document.querySelector<HTMLElement>(".pw-thread:not([hidden])") as HTMLElement);
  fireEvent.click(pane.getByRole("link", { name: "資料" }));
  fireEvent.keyDown(dialog().getByRole("button", { name: "ブラウザで開く" }), { key: "Escape" });
  await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
  expect(document.querySelector(".pw-thread:not([hidden])")).not.toBeNull();
  expect(opened).toEqual([]);
});

test("発言のコピーは、書式の記号も含めた元の文を書き、結果を知らせる", async () => {
  const body = "**至急** 1\n- 一";
  server.addMessage("m-sato", "human", body);
  render(App, { props: { locale: "ja", fetch: server.fetch } });
  const row = within((await screen.findByText("至急")).closest("li") as HTMLElement);
  fireEvent.click(row.getByRole("button", { name: "コピー" }));
  await screen.findByText("コピーしました");
  expect(copied).toEqual([body]);

  isBroken = true;
  fireEvent.click(row.getByRole("button", { name: "コピー" }));
  await screen.findByText("コピーできませんでした");
});

test("リンクを開けなければ、理由の中身は出さずに知らせる", async () => {
  isBroken = true;
  server.addMessage("m-sato", "human", `[資料](${LINK_URL})`);
  await pressLink();
  await screen.findByText("リンクを開けませんでした");
  expect(document.body.textContent).not.toContain("failed:");
});
