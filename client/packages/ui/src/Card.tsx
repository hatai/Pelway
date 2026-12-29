/** @jsxImportSource octane */
import { useId } from "octane";
import type { OctaneNode } from "octane";

export interface CardProps {
  title: string;
  children?: OctaneNode;
}

export function Card({ title, children }: CardProps) {
  const titleId = useId();
  return (
    <section class="pw-card" aria-labelledby={titleId}>
      <h2 class="pw-card-title" id={titleId}>
        {title}
      </h2>
      <div class="pw-card-body">{children}</div>
    </section>
  );
}
