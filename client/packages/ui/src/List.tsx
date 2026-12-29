/** @jsxImportSource octane */
import { useState } from "octane";
import type { KeyboardEvent, MouseEvent } from "octane";

export interface ListItem {
  id: string;
  label: string;
  disabled?: boolean;
}

export interface ListProps {
  label: string;
  items: readonly ListItem[];
  selectedId?: string;
  onSelect?: (id: string) => void;
}

export function List({ label, items, selectedId, onSelect }: ListProps) {
  const [activeId, setActiveId] = useState<string | undefined>(undefined);
  const enabled = items.filter((item) => item.disabled !== true);
  const findEnabled = (id: string | undefined) => enabled.find((item) => item.id === id);
  // Tab の入口。現在の項目が消えるか無効になったら、選択済みか最初の有効な項目に移す。
  const entry = findEnabled(activeId) ?? findEnabled(selectedId) ?? enabled[0];

  const onKeyDown = (item: ListItem) => (event: KeyboardEvent<HTMLLIElement>) => {
    const delta = event.key === "ArrowDown" ? 1 : event.key === "ArrowUp" ? -1 : 0;
    if (delta === 0 && event.key !== "Enter" && event.key !== " ") return;
    event.preventDefault();
    const position = enabled.indexOf(item);
    if (delta === 0) return position < 0 ? undefined : onSelect?.(item.id);
    const next = position < 0 ? entry : enabled[(position + delta + enabled.length) % enabled.length];
    const options = event.currentTarget.parentElement?.querySelectorAll<HTMLElement>('[role="option"]');
    if (next !== undefined) options?.[items.indexOf(next)]?.focus();
  };
  const onClick = (item: ListItem) => (event: MouseEvent<HTMLLIElement>) => {
    if (item.disabled === true) return;
    event.currentTarget.focus();
    onSelect?.(item.id);
  };

  return (
    <ul class="pw-list" role="listbox" aria-label={label}>
      {items.map((item) => (
        <li
          key={item.id}
          class={["pw-list-option", { "pw-list-option-disabled": item.disabled === true }]}
          role="option"
          aria-selected={item.id === selectedId}
          aria-disabled={item.disabled === true ? "true" : undefined}
          tabindex={item === entry ? 0 : -1}
          onFocus={(event) => {
            setActiveId(item.id);
            // Tab で入った項目が端で切れているとき、Firefox はスクロールしない。矢印で移したときと同じに見えるようにする。
            event.currentTarget.scrollIntoView({ block: "nearest" });
          }}
          onKeyDown={onKeyDown(item)}
          onClick={onClick(item)}
        >
          <span class="pw-list-label">{item.label}</span>
        </li>
      ))}
    </ul>
  );
}
