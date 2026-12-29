/** @jsxImportSource octane */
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
import type { OctaneNode } from "octane";
import { subscribeTopDialog, topDialog } from "./dialog-stack";
import { Toast, type Tone } from "./feedback";

/** トーストを出しておく時間。ポインターかフォーカスが載っている間は止め、外れたら残りから数える。 */
export const TOAST_DURATION_MS = 5000;

export interface ToastNotice {
  tone: Tone;
  text: string;
  toneLabel?: string;
  /** 時間では消さず、利用者が閉じるまで出しておく。 */
  isPersistent?: boolean;
}
export interface ToastEntry extends ToastNotice {
  id: number;
}

/** 出しているトーストの一覧。`show` で足して `dismiss` に渡す id を受け取り、`Toasts` に渡して表示する。 */
export function useToasts() {
  const [toasts, setToasts] = useState<readonly ToastEntry[]>([]);
  const nextId = useRef(0);
  const show = useCallback((notice: ToastNotice) => {
    const id = nextId.current++;
    setToasts((current) => [...current, { ...notice, id }]);
    return id;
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
export function Toasts({ lang, toasts, dismissLabel, onDismiss }: ToastsProps) {
  const dialog = useSyncExternalStore(subscribeTopDialog, topDialog);
  const [hoveredId, setHoveredId] = useState<number | null>(null);
  const [focusedId, setFocusedId] = useState<number | null>(null);
  const releaseAll = useCallback(() => {
    setHoveredId(null);
    setFocusedId(null);
  }, []);
  if (toasts.length === 0) return null;
  const surface = (
    <ToastSurface lang={lang} onRemove={releaseAll}>
      {toasts.map(({ id, tone, toneLabel, text }) => (
        <div
          key={id}
          class="pw-toast-item"
          onMouseEnter={() => setHoveredId(id)}
          onMouseLeave={() => setHoveredId(null)}
          onFocus={() => setFocusedId(id)}
          onBlur={() => setFocusedId(null)}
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
      ))}
    </ToastSurface>
  );
  return (
    <>
      {toasts
        .filter(({ isPersistent }) => isPersistent !== true)
        .map(({ id }) => (
          <ToastTimer key={id} isHeld={id === hoveredId || id === focusedId} onExpire={() => onDismiss(id)} />
        ))}
      {createPortal(surface, dialog ?? document.body)}
    </>
  );
}

interface ToastSurfaceProps {
  lang: string;
  children: OctaneNode;
  onRemove: () => void;
}

/** 置き場所が変わるたびに作り直される。要素が消えるときは leave や blur が届かないことがあるので、onRemove で知らせる。 */
function ToastSurface({ lang, children, onRemove }: ToastSurfaceProps) {
  const surfaceRef = useRef<HTMLDivElement | null>(null);
  useLayoutEffect(() => {
    surfaceRef.current?.showPopover();
    return onRemove;
  }, []);
  return (
    <div ref={surfaceRef} class="pw-toasts" popover="manual" lang={lang}>
      {children}
    </div>
  );
}

/** トースト 1 件の残り時間。portal の外に置き、ダイアログの開閉で時間が最初に戻らないようにする。 */
function ToastTimer({ isHeld, onExpire }: { isHeld: boolean; onExpire: () => void }) {
  const remaining = useRef(TOAST_DURATION_MS);
  const expire = useEffectEvent(onExpire);
  useEffect(() => {
    if (isHeld) return;
    const startedAt = performance.now();
    const timer = setTimeout(() => expire(), remaining.current);
    return () => {
      clearTimeout(timer);
      remaining.current -= performance.now() - startedAt;
    };
  }, [isHeld]);
  return null;
}
