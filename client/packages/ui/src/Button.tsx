/** @jsxImportSource octane */
import type { MouseEvent, OctaneNode, Ref } from "octane";

export interface ButtonProps {
  children?: OctaneNode;
  variant?: "primary" | "secondary" | "danger";
  type?: "button" | "submit" | "reset";
  disabled?: boolean;
  onClick?: (event: MouseEvent<HTMLButtonElement>) => void;
  ref?: Ref<HTMLButtonElement>;
}

export function Button({
  children,
  variant = "primary",
  type = "button",
  disabled = false,
  onClick,
  ref,
}: ButtonProps) {
  return (
    <button ref={ref} class={["pw-button", `pw-button-${variant}`]} type={type} disabled={disabled} onClick={onClick}>
      {variant === "danger" ? <span class="pw-shape pw-shape-octagon" aria-hidden="true" /> : null}
      {children}
    </button>
  );
}
