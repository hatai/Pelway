import {
  createPortal,
  useCallback,
  useEffect,
  useEffectEvent,
  useLayoutEffect,
  useRef,
  useState,
  useSyncExternalStore,
} from "octane";
import { subscribeTopDialog, topDialog } from "./dialog-stack";
import { Toast, type Tone } from "./feedback";

/** トーストを出しておく時間。ポインターかフォーカスが載っている間は数えない。 */
export const TOAST_DURATION_MS = 5000;

export interface ToastNotice {
  tone: Tone;
  text: string;
  toneLabel?: string;
}
export interface ToastEntry extends ToastNotice {
  id: number;
}

/** 出しているトーストの一覧。`show` で足し、`Toasts` に渡して表示する。 */
export function useToasts() {
  const [toasts, setToasts] = useState<readonly ToastEntry[]>([]);
  const nextId = useRef(0);
  const show = useCallback((notice: ToastNotice) => {
    const id = nextId.current++;
    setToasts((current) => [...current, { ...notice, id }]);
  }, []);
  const dismiss = useCallback((id: number) => setToasts((current) => current.filter((toast) => toast.id !== id)), []);
  return { toasts, show, dismiss };
}

export interface ToastsProps {
  /** `<main lang>` の外に出るので、文言の言語をここでも示す。 */
  lang: string;
  toasts: readonly ToastEntry[];
  dismissLabel: string;
  onDismiss: (id: number) => void;
}

/**
 * トーストの置き場所。モーダルなダイアログは top layer に載り、その外は操作できなくなるので、z-index では上に
 * 出せない。popover で top layer に載せ、ダイアログが開いている間は最前面のダイアログの中に置く。
 */
export function Toasts(props: ToastsProps) {
  const dialog = useSyncExternalStore(subscribeTopDialog, topDialog);
  if (props.toasts.length === 0) return null;
  return createPortal(<ToastSurface {...props} />, dialog ?? document.body);
}

function ToastSurface({ lang, toasts, dismissLabel, onDismiss }: ToastsProps) {
  const surfaceRef = useRef<HTMLDivElement | null>(null);
  useLayoutEffect(() => surfaceRef.current?.showPopover(), []);
  return (
    <div ref={surfaceRef} class="pw-toasts" popover="manual" lang={lang}>
      {toasts.map((toast) => (
        <ToastItem key={toast.id} toast={toast} dismissLabel={dismissLabel} onDismiss={onDismiss} />
      ))}
    </div>
  );
}

interface ToastItemProps extends Pick<ToastsProps, "dismissLabel" | "onDismiss"> {
  toast: ToastEntry;
}

function ToastItem({ toast, dismissLabel, onDismiss }: ToastItemProps) {
  const { id, tone, toneLabel, text } = toast;
  const [isHovered, setHovered] = useState(false);
  const [isFocused, setFocused] = useState(false);
  const isHeld = isHovered || isFocused;
  const dismiss = useEffectEvent(() => onDismiss(id));
  useEffect(() => {
    if (isHeld) return;
    const timer = setTimeout(() => dismiss(), TOAST_DURATION_MS);
    return () => clearTimeout(timer);
  }, [isHeld]);
  return (
    <div
      class="pw-toast-item"
      onMouseEnter={() => setHovered(true)}
      onMouseLeave={() => setHovered(false)}
      onFocus={() => setFocused(true)}
      onBlur={() => setFocused(false)}
    >
      <Toast
        tone={tone}
        {...(toneLabel === undefined ? {} : { toneLabel })}
        dismissLabel={dismissLabel}
        onDismiss={() => onDismiss(id)}
      >
        {text}
      </Toast>
    </div>
  );
}
