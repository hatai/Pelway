import { afterEach, expect, test } from "bun:test";
import { cleanup, render, screen } from "@octanejs/testing-library";
import { createRoot, flushSync } from "octane";
import { foundationGreetingText } from "@pelway/ui";
import { App } from "./App";

afterEach(cleanup);

test.each(["ja", "en"] as const)("画面の入口の文言を %s のカタログから出す", (locale) => {
  render(App, { props: { locale } });
  const expected = foundationGreetingText(locale).message;
  const text = screen.getByText(expected);
  expect(screen.getByRole("heading", { level: 1 }).textContent).toBe(foundationGreetingText(locale).title);
  expect(text).toBeTruthy();
  expect(text.closest("[lang]")?.getAttribute("lang")).toBe(locale);
});

test("本番と同じ props なしの呼び方で画面を描画する", () => {
  const originalLanguage = navigator.language;
  Object.defineProperty(navigator, "language", { configurable: true, value: "en-US" });
  const container = document.createElement("div");
  document.body.appendChild(container);
  const root = createRoot(container);
  try {
    root.render(App);
    flushSync();
    expect(screen.getByRole("heading", { level: 1 }).textContent).toBe("Pelway");
    expect(screen.getByText("The Electron and Octane foundation is running.")).toBeTruthy();
  } finally {
    root.unmount();
    container.remove();
    Object.defineProperty(navigator, "language", { configurable: true, value: originalLanguage });
  }
});
