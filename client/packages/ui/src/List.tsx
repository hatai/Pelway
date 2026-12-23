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

function nextEnabledIndex(items: readonly ListItem[], current: number, delta: number): number {
  const enabled = items.flatMap((item, index) => (item.disabled === true ? [] : [index]));
  if (enabled.length === 0) return current;
  const position = enabled.indexOf(current);
  return enabled[position < 0 ? 0 : (position + delta + enabled.length) % enabled.length] ?? current;
}

export function List({ label, items, selectedId, onSelect }: ListProps) {
  const firstEnabled = items.findIndex((item) => item.disabled !== true);
  const [activeIndex, setActiveIndex] = useState(firstEnabled < 0 ? 0 : firstEnabled);

  const optionElements = (list: HTMLElement) => Array.from(list.querySelectorAll<HTMLElement>('[role="option"]'));
  const focusedIndex = (list: HTMLElement) =>
    optionElements(list).findIndex((element) => element === document.activeElement);
  const select = (index: number) => {
    const item = items[index];
    if (item !== undefined && item.disabled !== true) onSelect?.(item.id);
  };
  const move = (list: HTMLElement, delta: number) => {
    const base = focusedIndex(list);
    const next = nextEnabledIndex(items, base < 0 ? activeIndex : base, delta);
    setActiveIndex(next);
    optionElements(list)[next]?.focus();
  };
  const onKeyDown = (event: KeyboardEvent<HTMLUListElement>) => {
    if (event.key !== "ArrowDown" && event.key !== "ArrowUp" && event.key !== "Enter" && event.key !== " ") return;
    event.preventDefault();
    const list = event.currentTarget;
    if (event.key === "ArrowDown") move(list, 1);
    if (event.key === "ArrowUp") move(list, -1);
    if (event.key === "Enter" || event.key === " ") {
      const index = focusedIndex(list);
      select(index < 0 ? activeIndex : index);
    }
  };
  const clickItem = (index: number) => (event: MouseEvent<HTMLLIElement>) => {
    if (items[index]?.disabled === true) return;
    setActiveIndex(index);
    event.currentTarget.focus();
    select(index);
  };

  return (
    <ul class="pw-list" role="listbox" aria-label={label} onKeyDown={onKeyDown}>
      {items.map((item, index) => (
        <li
          key={item.id}
          class={["pw-list-option", { "pw-list-option-disabled": item.disabled === true }]}
          role="option"
          aria-selected={item.id === selectedId}
          aria-disabled={item.disabled === true ? "true" : undefined}
          tabindex={index === activeIndex && item.disabled !== true ? 0 : -1}
          onFocus={() => item.disabled !== true && setActiveIndex(index)}
          onClick={clickItem(index)}
        >
          <span class="pw-list-label">{item.label}</span>
        </li>
      ))}
    </ul>
  );
}
