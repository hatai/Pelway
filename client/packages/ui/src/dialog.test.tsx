import { afterEach, expect, mock, spyOn, test } from "bun:test";
import { useState } from "octane";
import { cleanup, fireEvent, render, screen } from "@octanejs/testing-library";
import { ConfirmDialog } from "./index";

afterEach(cleanup);

interface HarnessProps {
  onCancel: (title: string) => void;
  onConfirm: () => void;
}

function Harness({ onCancel, onConfirm }: HarnessProps) {
  const [depth, setDepth] = useState(0);
  return (
    <div>
      <button type="button" onClick={() => setDepth(1)}>
        ダイアログを開く
      </button>
      {["送信の確認", "最後の確認"].map((title, index) => (
        <ConfirmDialog
          key={title}
          open={depth > index}
          title={title}
          description="この操作を実行しますか。"
          confirmLabel="実行する"
          cancelLabel="やめる"
          danger
          onConfirm={() => {
            onConfirm();
            setDepth(index + 2);
          }}
          onCancel={() => {
            onCancel(title);
            setDepth(index);
          }}
        />
      ))}
    </div>
  );
}

function openDialog(props: HarnessProps) {
  render(Harness, { props });
  const opener = screen.getByRole("button", { name: "ダイアログを開く" });
  opener.focus();
  fireEvent.click(opener);
  return opener;
}

test("確認ダイアログは aria modal を持ち、フォーカスを閉じ込め Esc と確認ボタンを処理する", () => {
  const onCancel = mock((_title: string) => {});
  const onConfirm = mock(() => {});
  const opener = openDialog({ onCancel, onConfirm });

  const dialog = screen.getByRole("dialog", { name: "送信の確認", description: "この操作を実行しますか。" });
  expect(dialog.getAttribute("aria-modal")).toBe("true");
  expect(dialog.textContent).toContain("この操作を実行しますか。");
  const confirm = screen.getByRole("button", { name: "実行する" });
  const cancel = screen.getByRole("button", { name: "やめる" });
  expect(document.activeElement).toBe(cancel);
  expect(confirm.querySelector(".pw-shape-octagon")).toBeTruthy();

  fireEvent.keyDown(dialog, { key: "Tab" });
  expect(document.activeElement).toBe(confirm);
  fireEvent.keyDown(dialog, { key: "Tab" });
  expect(document.activeElement).toBe(cancel);
  fireEvent.keyDown(dialog, { key: "Tab", shiftKey: true });
  expect(document.activeElement).toBe(confirm);

  const cancelEvent = new Event("cancel", { cancelable: true });
  dialog.dispatchEvent(cancelEvent);
  expect(cancelEvent.defaultPrevented).toBe(true);

  fireEvent.keyDown(dialog, { key: "Escape" });
  expect(onCancel).toHaveBeenCalledTimes(1);
  expect(screen.queryByRole("dialog")).toBeNull();
  expect(document.activeElement).toBe(opener);
  expect(onConfirm).not.toHaveBeenCalled();

  fireEvent.click(opener);
  fireEvent.click(screen.getByRole("button", { name: "実行する" }));
  expect(onConfirm).toHaveBeenCalledTimes(1);
});

test("背景のクリックなどでフォーカスが body に外れても、Tab はダイアログに戻り Esc で閉じる", () => {
  const showModal = spyOn(HTMLDialogElement.prototype, "showModal");
  const onCancel = mock((_title: string) => {});
  const opener = openDialog({ onCancel, onConfirm: () => {} });
  // 背後を操作不可にするのはブラウザの showModal。happy-dom は open を付けるだけなので、呼んだことを確かめる。
  expect(showModal).toHaveBeenCalledTimes(1);
  const blur = () => (document.activeElement as HTMLElement).blur();
  for (const [shiftKey, name] of [
    [false, "やめる"],
    [true, "実行する"],
  ] as const) {
    blur();
    expect(document.activeElement).toBe(document.body);
    fireEvent.keyDown(document.body, { key: "Tab", shiftKey });
    expect(document.activeElement).toBe(screen.getByRole("button", { name }));
  }
  blur();
  fireEvent.keyDown(document.body, { key: "Escape" });
  expect(onCancel).toHaveBeenCalledTimes(1);
  expect(screen.queryByRole("dialog")).toBeNull();
  expect(document.activeElement).toBe(opener);
});

test("重ねて開くと最前面だけが Tab と Esc を受け、閉じると開いたボタンにフォーカスを戻す", () => {
  const onCancel = mock((_title: string) => {});
  openDialog({ onCancel, onConfirm: () => {} });
  const next = screen.getByRole("button", { name: "実行する" });
  next.focus();
  fireEvent.click(next);
  const [below, top] = screen.getAllByRole("dialog");
  const topButtons = Array.from(top?.querySelectorAll("button") ?? []);
  fireEvent.keyDown(document.body, { key: "Tab" });
  expect(document.activeElement).toBe(topButtons[1] ?? null);
  fireEvent.keyDown(document.body, { key: "Escape" });
  expect(onCancel.mock.calls).toEqual([["最後の確認"]]);
  expect(screen.getByRole("dialog")).toBe(below as HTMLElement);
  expect(document.activeElement).toBe(next);
});

test("収まらない説明は Tab の順に入り、キーボードで読める", () => {
  openDialog({ onCancel: () => {}, onConfirm: () => {} });
  const description = document.querySelector(".pw-dialog-description") as HTMLElement;
  Object.defineProperty(description, "scrollHeight", { value: 500 });
  Object.defineProperty(description, "clientHeight", { value: 100 });
  const [cancel, confirm] = ["やめる", "実行する"].map((name) => screen.getByRole("button", { name }));
  for (const stop of [confirm, description, cancel]) {
    fireEvent.keyDown(document.activeElement ?? document.body, { key: "Tab" });
    expect(document.activeElement).toBe(stop ?? null);
  }
  fireEvent.keyDown(document.body, { key: "Tab", shiftKey: true });
  expect(document.activeElement).toBe(description);
});
