import { afterEach, expect, test } from "bun:test";
import { cleanup, render, screen } from "@octanejs/testing-library";
import { message } from "@pelway/i18n";
import { FoundationGreeting } from "./FoundationGreeting";

afterEach(cleanup);

test.each(["ja", "en"] as const)("土台の greeting を %s のカタログから出す", (locale) => {
  render(FoundationGreeting, { props: { locale } });
  const expected = message(locale, "app-foundation-ready");
  const text = screen.getByText(expected);
  expect(screen.getByRole("heading", { level: 1 }).textContent).toBe(message(locale, "app-name"));
  expect(text).toBeTruthy();
  expect(text.closest("[lang]")?.getAttribute("lang")).toBe(locale);
});
