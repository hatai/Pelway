import { afterEach, expect, mock, spyOn, test } from "bun:test";
import { useState } from "octane";
import { cleanup, fireEvent, render, screen } from "@octanejs/testing-library";
import { ConfirmDialog } from "./index";

afterEach(cleanup);

interface HarnessProps {
  onCancel: () => void;
  onConfirm: () => void;
}

function Harness({ onCancel, onConfirm }: HarnessProps) {
  const [open, setOpen] = useState(false);
  return (
    <div>
      <button type="button" onClick={() => setOpen(true)}>
        ダイアログを開く
      </button>
      <ConfirmDialog
        open={open}
        title="送信の確認"
        description="この操作を実行しますか。"
        confirmLabel="実行する"
        cancelLabel="やめる"
        danger
        onConfirm={onConfirm}
        onCancel={() => {
          onCancel();
          setOpen(false);
        }}
      />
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
  const onCancel = mock(() => {});
  const onConfirm = mock(() => {});
  const opener = openDialog({ onCancel, onConfirm });

  const dialog = screen.getByRole("dialog", { name: "送信の確認" });
  expect(dialog.getAttribute("aria-modal")).toBe("true");
  expect(dialog.textContent).toContain("この操作を実行しますか。");
  const confirm = screen.getByRole("button", { name: "実行する" });
  const cancel = screen.getByRole("button", { name: "やめる" });
  expect(document.activeElement).toBe(confirm);
  expect(confirm.querySelector(".pw-shape-octagon")).toBeTruthy();

  fireEvent.keyDown(dialog, { key: "Tab" });
  expect(document.activeElement).toBe(cancel);
  fireEvent.keyDown(dialog, { key: "Tab" });
  expect(document.activeElement).toBe(confirm);
  fireEvent.keyDown(dialog, { key: "Tab", shiftKey: true });
  expect(document.activeElement).toBe(cancel);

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
  const onCancel = mock(() => {});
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
