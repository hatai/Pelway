import { useEffect, useId, useRef } from "octane";
import type { KeyboardEvent } from "octane";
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

const focusableSelector = "button:not([disabled])";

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
  const dialogRef = useRef<HTMLDivElement | null>(null);
  const restoreFocusRef = useRef<HTMLElement | null>(null);
  const titleId = useId();
  const descriptionId = `${titleId}-description`;

  useEffect(() => {
    if (!open) return;
    restoreFocusRef.current = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const dialog = dialogRef.current;
    const initial = dialog?.querySelector<HTMLElement>(".pw-dialog-actions .pw-button:last-of-type") ?? dialog;
    initial?.focus();
    return () => restoreFocusRef.current?.focus();
  }, [open]);

  if (!open) return null;

  const onKeyDown = (event: KeyboardEvent<HTMLDivElement>) => {
    if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      onCancel();
      return;
    }
    if (event.key !== "Tab") return;
    event.preventDefault();
    const dialog = dialogRef.current;
    if (dialog === null) return;
    const focusable = Array.from(dialog.querySelectorAll<HTMLElement>(focusableSelector));
    if (focusable.length === 0) {
      dialog.focus();
      return;
    }
    const current = focusable.findIndex((element) => element === document.activeElement);
    const last = focusable.length - 1;
    const next = event.shiftKey
      ? current <= 0
        ? last
        : current - 1
      : current < 0 || current === last
        ? 0
        : current + 1;
    focusable[next]?.focus();
  };

  return (
    <div class="pw-dialog-backdrop">
      <div
        class="pw-dialog"
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        aria-describedby={description === undefined ? undefined : descriptionId}
        tabindex={-1}
        ref={dialogRef}
        onKeyDown={onKeyDown}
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
      </div>
    </div>
  );
}
