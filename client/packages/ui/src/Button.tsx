/** @jsxImportSource octane */
import type { MouseEvent, OctaneNode, Ref } from "octane";

export interface ButtonProps {
  children?: OctaneNode;
  variant?: "primary" | "secondary" | "danger" | "quiet";
  type?: "button" | "submit" | "reset";
  disabled?: boolean;
  /** 今は使えないと見せるが、押すと `onClick` を呼ぶ。`disabled` と違い、押してもフォーカスがページへ逃げない。 */
  ariaDisabled?: boolean;
  onClick?: (event: MouseEvent<HTMLButtonElement>) => void;
  /** 開け閉めするものの id と、今開いているか。 */
  controls?: { id: string; expanded: boolean };
  id?: string;
  ref?: Ref<HTMLButtonElement>;
}

export function Button({
  children,
  variant = "primary",
  type = "button",
  disabled = false,
  ariaDisabled,
  onClick,
  controls,
  id,
  ref,
}: ButtonProps) {
  return (
    <button
      ref={ref}
      id={id}
      class={["pw-button", `pw-button-${variant}`]}
      type={type}
      disabled={disabled}
      aria-disabled={ariaDisabled}
      aria-controls={controls?.id}
      aria-expanded={controls?.expanded}
      onClick={onClick}
    >
      {variant === "danger" ? <span class="pw-shape pw-shape-octagon" aria-hidden="true" /> : null}
      {children}
    </button>
  );
}
