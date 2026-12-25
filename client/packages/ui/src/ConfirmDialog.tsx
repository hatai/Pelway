import { useEffect, useId, useRef } from "octane";
import { Button } from "./Button";

export interface ConfirmDialogProps {
  open: boolean;
  title: string;
  confirmLabel: string;
  cancelLabel: string;
  onConfirm: () => void;
  onCancel: () => void;
  description?: string;
  danger?: boolean;
}

// 開いている順。最後が最前面で、キーを受けるのは最前面だけにする。
const openDialogs: HTMLDialogElement[] = [];

export function ConfirmDialog({
  open,
  title,
  confirmLabel,
  cancelLabel,
  onConfirm,
  onCancel,
  description,
  danger = false,
}: ConfirmDialogProps) {
  const dialogRef = useRef<HTMLDialogElement | null>(null);
  const titleId = useId();
  const descriptionId = `${titleId}-description`;

  useEffect(() => {
    const dialog = dialogRef.current;
    if (!open || dialog === null) return;
    const opener = document.activeElement;
    dialog.showModal();
    openDialogs.push(dialog);
    const initialFocus = danger
      ? dialog.querySelector<HTMLElement>(".pw-dialog-actions .pw-button-secondary")
      : dialog.querySelector<HTMLElement>(".pw-dialog-actions .pw-button:last-of-type");
    initialFocus?.focus();
    return () => {
      const index = openDialogs.indexOf(dialog);
      if (index >= 0) openDialogs.splice(index, 1);
      if (dialog.open) dialog.close();
      const restoreFocus = () => {
        if (!(opener instanceof HTMLElement) || !document.contains(opener)) return;
        const top = openDialogs.at(-1);
        if (top !== undefined && !top.contains(opener)) return;
        opener.focus();
      };
      restoreFocus();
      // top layer から外れるまで focus が効かないことがあるため、直後に再度試す。
      setTimeout(restoreFocus, 0);
    };
  }, [open]);

  // フォーカスがダイアログの外（body）に移ってもキーを受け取れるように、document で受ける。
  useEffect(() => {
    if (!open) return;
    const onKeyDown = (event: KeyboardEvent) => {
      // 上のダイアログが同じキーで閉じた直後に、下が続けて処理しないよう defaultPrevented も見る。
      if (event.defaultPrevented || openDialogs.at(-1) !== dialogRef.current) return;
      if (event.key !== "Escape" && event.key !== "Tab") return;
      event.preventDefault();
      if (event.key === "Escape") return onCancel();
      const buttons = Array.from(dialogRef.current?.querySelectorAll("button") ?? []);
      const current = buttons.findIndex((button) => button === document.activeElement);
      const next = event.shiftKey ? (current <= 0 ? buttons.length : current) - 1 : (current + 1) % buttons.length;
      buttons[next]?.focus();
    };
    document.addEventListener("keydown", onKeyDown);
    return () => document.removeEventListener("keydown", onKeyDown);
  }, [open, onCancel]);

  if (!open) return null;

  return (
    <dialog
      class="pw-dialog"
      aria-modal="true"
      aria-labelledby={titleId}
      aria-describedby={description === undefined ? undefined : descriptionId}
      tabindex={-1}
      ref={dialogRef}
      onCancel={(event) => event.preventDefault()}
    >
      <h2 class="pw-dialog-title" id={titleId}>
        {title}
      </h2>
      {description === undefined ? null : (
        <div class="pw-dialog-description" id={descriptionId}>
          {description}
        </div>
      )}
      <div class="pw-dialog-actions">
        <Button variant="secondary" onClick={onCancel}>
          {cancelLabel}
        </Button>
        <Button variant={danger ? "danger" : "primary"} onClick={onConfirm}>
          {confirmLabel}
        </Button>
      </div>
    </dialog>
  );
}
