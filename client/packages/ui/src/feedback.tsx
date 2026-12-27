/** @jsxImportSource octane */
import type { OctaneNode } from "octane";
import { Button } from "./Button";

export type Tone = "neutral" | "info" | "success" | "warning" | "danger";

export interface ToneProps {
  tone?: Tone;
  toneLabel?: string;
  children?: OctaneNode;
}

const shapes: Partial<Record<Tone, string>> = { danger: "pw-shape-octagon", warning: "pw-shape-triangle" };

function TonePrefix({ tone = "neutral", toneLabel }: { tone?: Tone | undefined; toneLabel?: string | undefined }) {
  const shape = shapes[tone];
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

export function Toast({ tone = "neutral", toneLabel, children, dismissLabel, onDismiss }: ToastProps) {
  return (
    <div class={["pw-toast", `pw-tone-${tone}`]} role={tone === "danger" ? "alert" : "status"}>
      <TonePrefix tone={tone} toneLabel={toneLabel} />
      <div class="pw-toast-content">{children}</div>
      <Button variant="secondary" onClick={onDismiss}>
        {dismissLabel}
      </Button>
    </div>
  );
}
