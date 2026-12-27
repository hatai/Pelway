/** @jsxImportSource octane */
import type { MouseEvent, OctaneNode } from "octane";

export interface ButtonProps {
  children?: OctaneNode;
  variant?: "primary" | "secondary" | "danger";
  type?: "button" | "submit" | "reset";
  disabled?: boolean;
  onClick?: (event: MouseEvent<HTMLButtonElement>) => void;
}

export function Button({ children, variant = "primary", type = "button", disabled = false, onClick }: ButtonProps) {
  return (
    <button class={["pw-button", `pw-button-${variant}`]} type={type} disabled={disabled} onClick={onClick}>
      {variant === "danger" ? <span class="pw-shape pw-shape-octagon" aria-hidden="true" /> : null}
      {children}
    </button>
  );
}
