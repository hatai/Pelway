import { afterEach, expect, mock, test } from "bun:test";
import { cleanup, fireEvent, render, screen } from "@octanejs/testing-library";
import { Badge, Banner, Button, Card, List, TextInput, Toast } from "./index";

afterEach(cleanup);

test("ボタンは props の表示と callback を持ち、button role で操作できる", () => {
  const onClick = mock(() => {});
  render(Button, { props: { children: "保存", onClick, variant: "primary" } });
  const button = screen.getByRole("button", { name: "保存" });
  expect(button.getAttribute("type")).toBe("button");
  fireEvent.click(button);
  expect(onClick).toHaveBeenCalledTimes(1);

  cleanup();
  render(Button, { props: { children: "送信", variant: "danger" } });
  expect(screen.getByRole("button", { name: "送信" }).querySelector(".pw-shape-octagon")).toBeTruthy();
});

test("テキスト入力は label と入力値を結び付け、1 行と複数行で変更を callback に返す", () => {
  const singleChange = mock((_value: string) => {});
  const multiChange = mock((_value: string) => {});
  render(TextInput, {
    props: { id: "title", label: "件名", value: "", onValueChange: singleChange, placeholder: "件名を入力" },
  });
  const input = screen.getByLabelText("件名");
  expect(input.tagName).toBe("INPUT");
  expect(input.getAttribute("aria-invalid")).toBeNull();
  fireEvent.input(input, { target: { value: "見積もり" } });
  expect(singleChange).toHaveBeenCalledWith("見積もり");

  cleanup();
  render(TextInput, {
    props: { id: "body", label: "本文", value: "下書き", multiline: true, invalid: true, onValueChange: multiChange },
  });
  const textarea = screen.getByLabelText("本文");
  expect(textarea.tagName).toBe("TEXTAREA");
  expect(textarea.getAttribute("aria-invalid")).toBe("true");
  fireEvent.input(textarea, { target: { value: "直した本文" } });
  expect(multiChange).toHaveBeenCalledWith("直した本文");
});

test("一覧は矢印キーで項目へ移動し Enter で選ぶ", () => {
  const onSelect = mock((_id: string) => {});
  render(List, {
    props: {
      label: "担当者",
      selectedId: "a",
      onSelect,
      items: [
        { id: "a", label: "Alice" },
        { id: "b", label: "Bob" },
        { id: "c", label: "Carol", disabled: true },
      ],
    },
  });
  screen.getByRole("listbox", { name: "担当者" });
  const first = screen.getByRole("option", { name: "Alice", selected: true });
  const second = screen.getByRole("option", { name: "Bob", selected: false });
  expect(screen.getByRole("option", { name: "Carol" }).getAttribute("aria-disabled")).toBe("true");
  expect(first.getAttribute("tabindex")).toBe("0");
  expect(second.getAttribute("tabindex")).toBe("-1");
  first.focus();
  fireEvent.keyDown(first, { key: "ArrowDown" });
  expect(document.activeElement).toBe(second);
  fireEvent.keyDown(second, { key: "ArrowDown" });
  expect(document.activeElement).toBe(first);
  fireEvent.keyDown(first, { key: "Enter" });
  expect(onSelect).toHaveBeenCalledWith("a");
});

test("一覧は現在の項目が消えるか無効になると、選択済みか最初の有効な項目を Tab の入口にする", () => {
  const item = (id: string, disabled = false) => ({ id, label: id, disabled });
  const entries = () => screen.getAllByRole("option").filter((option) => option.getAttribute("tabindex") === "0");
  const { rerender } = render(List, { props: { label: "担当者", items: [item("a"), item("b"), item("c")] } });
  fireEvent.keyDown(screen.getByRole("option", { name: "a" }), { key: "ArrowDown" });
  expect(entries().map((option) => option.textContent)).toEqual(["b"]);
  for (const [items, selectedId, expected] of [
    [[item("a")], undefined, "a"],
    [[item("a"), item("b", true), item("c")], "c", "c"],
    [[item("a", true), item("c")], "a", "c"],
  ] as const) {
    rerender({ props: { label: "担当者", items, selectedId } });
    expect(entries().map((option) => option.textContent)).toEqual([expected]);
  }
});

test("カードは見出しで名前を持ち、内容を入れられる", () => {
  render(Card, { props: { title: "承認内容", children: <p>本文を確認する</p> } });
  const card = screen.getByRole("region", { name: "承認内容" });
  expect(card.textContent).toContain("本文を確認する");
});

test("バッジと常時バナーは危険・注意を文字と形で示せる", () => {
  render(Badge, { props: { tone: "danger", toneLabel: "危険", children: "送信停止" } });
  const badge = screen.getByText("送信停止").closest(".pw-badge");
  expect(badge?.textContent).toContain("危険");
  expect(badge?.querySelector(".pw-shape-octagon")).toBeTruthy();

  cleanup();
  render(Banner, { props: { tone: "warning", toneLabel: "注意", children: "再承認が必要です" } });
  const banner = screen.getByRole("status");
  expect(banner.textContent).toContain("注意");
  expect(banner.querySelector(".pw-shape-triangle")).toBeTruthy();
});

test("トーストは状態を通知し、閉じる操作をキーボード操作可能なボタンで持つ", () => {
  const onDismiss = mock(() => {});
  render(Toast, {
    props: { tone: "warning", toneLabel: "注意", children: "承認が失効しました", dismissLabel: "閉じる", onDismiss },
  });
  const toast = screen.getByRole("status");
  expect(toast.textContent).toContain("承認が失効しました");
  expect(toast.textContent).toContain("注意");
  expect(toast.querySelector(".pw-shape-triangle")).toBeTruthy();
  fireEvent.click(screen.getByRole("button", { name: "閉じる" }));
  expect(onDismiss).toHaveBeenCalledTimes(1);
});
