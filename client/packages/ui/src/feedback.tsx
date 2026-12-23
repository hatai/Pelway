import type { OctaneNode } from "octane";

export type Tone = "neutral" | "info" | "success" | "warning" | "danger";

export interface ToneProps {
  tone?: Tone;
  toneLabel?: string;
  children?: OctaneNode;
}

function shapeClass(tone: Tone): string | undefined {
  if (tone === "danger") return "pw-shape-octagon";
  if (tone === "warning") return "pw-shape-triangle";
  return undefined;
}

function TonePrefix({ tone = "neutral", toneLabel }: { tone?: Tone | undefined; toneLabel?: string | undefined }) {
  const shape = shapeClass(tone);
  if (shape === undefined && toneLabel === undefined) return null;
  return (
    <span class="pw-tone-prefix">
      {shape === undefined ? null : <span class={["pw-shape", shape]} aria-hidden="true" />}
      {toneLabel === undefined ? null : <span class="pw-tone-label">{toneLabel}</span>}
    </span>
  );
}

export function Badge({ tone = "neutral", toneLabel, children }: ToneProps) {
  return (
    <span class={["pw-badge", `pw-tone-${tone}`]}>
      <TonePrefix tone={tone} toneLabel={toneLabel} />
      <span class="pw-badge-content">{children}</span>
    </span>
  );
}

export function Banner({ tone = "info", toneLabel, children }: ToneProps) {
  return (
    <div class={["pw-banner", `pw-tone-${tone}`]} role={tone === "danger" ? "alert" : "status"}>
      <TonePrefix tone={tone} toneLabel={toneLabel} />
      <div class="pw-banner-content">{children}</div>
    </div>
  );
}

export interface ToastProps extends ToneProps {
  dismissLabel: string;
  onDismiss: () => void;
}

export function Toast({ tone = "info", toneLabel, children, dismissLabel, onDismiss }: ToastProps) {
  return (
    <div class={["pw-toast", `pw-tone-${tone}`]} role={tone === "danger" ? "alert" : "status"}>
      <TonePrefix tone={tone} toneLabel={toneLabel} />
      <div class="pw-toast-content">{children}</div>
      <button class="pw-toast-dismiss" type="button" onClick={onDismiss}>
        {dismissLabel}
      </button>
    </div>
  );
}
