import { afterEach, expect, test } from "bun:test";
import { cleanup, render, screen } from "@octanejs/testing-library";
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
