import { afterEach, beforeEach, expect, jest, spyOn, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { act, cleanup, fireEvent, render, screen } from "@octanejs/testing-library";
import { useState } from "octane";
import { ConfirmDialog, TOAST_DURATION_MS, Toasts, useToasts, type Tone } from "./index";

const TEXT = "つながりました";
let showPopover: ReturnType<typeof spyOn<HTMLElement, "showPopover">>;

beforeEach(() => {
  jest.useFakeTimers();
  showPopover = spyOn(HTMLElement.prototype, "showPopover");
});
afterEach(() => {
  cleanup();
  jest.useRealTimers();
  showPopover.mockRestore();
});

function Harness({ tone = "success" }: { tone?: Tone }) {
  const { toasts, show, dismiss } = useToasts();
  const [depth, setDepth] = useState(0);
  return (
    <div>
      <button type="button" onClick={() => show({ tone, text: TEXT })}>
        知らせる
      </button>
      <button type="button" onClick={() => show({ tone, text: TEXT, isPersistent: true })}>
        残す
      </button>
      <button type="button" onClick={() => setDepth(depth + 1)}>
        開く
      </button>
      {["一つ目", "二つ目"].map((title, index) => (
        <ConfirmDialog
          key={title}
          open={depth > index}
          title={title}
          confirmLabel="実行"
          cancelLabel="やめる"
          onConfirm={() => undefined}
          onCancel={() => setDepth(index)}
        />
      ))}
      <Toasts lang="ja" toasts={toasts} dismissLabel="閉じる" onDismiss={dismiss} />
    </div>
  );
}

const click = (name: string) => fireEvent.click(screen.getByText(name, { selector: "button" }));
const shown = () => screen.queryAllByText(TEXT).length;
const advance = (ms: number) => act(() => void jest.advanceTimersByTime(ms));
const item = () => screen.getByRole("status").parentElement as HTMLElement;
const dismissButton = () => screen.getByRole("button", { name: "閉じる" });
const surface = () => (screen.queryByText(TEXT)?.closest("[popover]") as HTMLElement | null) ?? null;

test("残すトーストは時間では消えず、閉じると消える", async () => {
  render(Harness);
  click("残す");
  await advance(TOAST_DURATION_MS * 10);
  expect(shown()).toBe(1);
  fireEvent.click(dismissButton());
  expect(shown()).toBe(0);
});

test("トーストは短い時間のあと消え、重なったときは 1 件ずつ消える", async () => {
  expect(TOAST_DURATION_MS).toBeLessThanOrEqual(10_000);
  render(Harness);
  expect(surface()).toBeNull();
  click("知らせる");
  await advance(TOAST_DURATION_MS - 1000);
  click("知らせる");
  expect(shown()).toBe(2);
  await advance(1000);
  expect(shown()).toBe(1);
  await advance(TOAST_DURATION_MS);
  expect(shown()).toBe(0);
});

test("閉じるボタンですぐ消える", () => {
  render(Harness);
  click("知らせる");
  click("閉じる");
  expect(shown()).toBe(0);
});

test.each([
  ["ポインター", () => fireEvent.mouseEnter(item()), () => fireEvent.mouseLeave(item())],
  ["フォーカス", () => dismissButton().focus(), () => dismissButton().blur()],
] as const)("%sが載っている間は消えず、外れたら消える", async (_name, enter, leave) => {
  render(Harness);
  click("知らせる");
  await act(() => void enter());
  await advance(TOAST_DURATION_MS * 2);
  expect(shown()).toBe(1);
  await act(() => void leave());
  await advance(TOAST_DURATION_MS);
  expect(shown()).toBe(0);
});

test("載っていた時間を除いた残りの時間で消える", async () => {
  render(Harness);
  click("知らせる");
  await advance(TOAST_DURATION_MS - 1000);
  await act(() => void fireEvent.mouseEnter(item()));
  await advance(TOAST_DURATION_MS);
  await act(() => void fireEvent.mouseLeave(item()));
  await advance(900);
  expect(shown()).toBe(1);
  await advance(100);
  expect(shown()).toBe(0);
});

test("ダイアログを開閉しても、元の期限で消える", async () => {
  render(Harness);
  click("知らせる");
  await advance(2000);
  click("開く");
  await advance(2000);
  click("やめる");
  expect(shown()).toBe(1);
  await advance(TOAST_DURATION_MS - 4000);
  expect(shown()).toBe(0);
});

test("ポインターが載ったままダイアログの中へ移っても、時間が来れば消える", async () => {
  render(Harness);
  click("知らせる");
  await act(() => void fireEvent.mouseEnter(item()));
  click("開く");
  await advance(TOAST_DURATION_MS);
  expect(shown()).toBe(0);
});

test("モーダルなダイアログが開いている間は、最前面のダイアログの中で top layer に出し直す", () => {
  render(Harness);
  click("知らせる");
  expect(surface()?.closest("dialog")).toBeNull();
  expect(surface()?.getAttribute("popover")).toBe("manual");
  expect(surface()?.getAttribute("lang")).toBe("ja");
  for (const title of ["一つ目", "二つ目"]) {
    click("開く");
    const dialog = screen.getByText(title).closest("dialog");
    expect(surface()?.closest("dialog")).toBe(dialog);
    expect(showPopover.mock.contexts.at(-1)).toBe(surface() as HTMLElement);
  }
  expect(showPopover).toHaveBeenCalledTimes(3);
  // 上のダイアログを閉じると、下のダイアログへ戻る。
  const [, upper] = screen.getAllByText("やめる");
  fireEvent.click(upper as HTMLElement);
  expect(surface()?.closest("dialog")).toBe(screen.getByText("一つ目").closest("dialog"));
  click("閉じる");
  expect(shown()).toBe(0);
  expect(screen.getByText("一つ目")).toBeTruthy();
});

test.each(["neutral", "info", "success", "warning", "danger"] as const)(
  "トーストはどの種別でも toast-bg / toast-fg の色で出す（%s）",
  (tone) => {
    const style = document.createElement("style");
    style.textContent = `:root { --pw-toast-bg: rgb(1, 1, 1); --pw-toast-fg: rgb(2, 2, 2); }
      ${readFileSync(join(import.meta.dir, "components.css"), "utf8")}`;
    document.head.append(style);
    try {
      render(Harness, { props: { tone } });
      click("知らせる");
      const toast = screen.getByRole(tone === "danger" ? "alert" : "status");
      const colors = getComputedStyle(toast);
      expect([colors.backgroundColor, colors.color]).toEqual(["rgb(1, 1, 1)", "rgb(2, 2, 2)"]);
      const shape = toast.querySelector('[aria-hidden="true"]');
      expect(shape !== null).toBe(tone === "danger" || tone === "warning");
      if (shape !== null) expect(getComputedStyle(shape).backgroundColor).toBe("rgb(2, 2, 2)");
    } finally {
      style.remove();
    }
  },
);
