import { afterEach, expect, test } from "bun:test";
import { cleanup, render, screen } from "@octanejs/testing-library";
import { FoundationGreeting } from "./FoundationGreeting";

afterEach(cleanup);

test.each(["ja", "en"] as const)("土台の greeting を %s のカタログから出す", (locale) => {
  const expected = {
    ja: { title: "Pelway", message: "Electron と Octane の土台が動いています。" },
    en: { title: "Pelway", message: "The Electron and Octane foundation is running." },
  }[locale];
  render(FoundationGreeting, { props: { locale } });
  const text = screen.getByText(expected.message);
  expect(screen.getByRole("heading", { level: 1 }).textContent).toBe(expected.title);
  expect(text).toBeTruthy();
  expect(text.closest("[lang]")?.getAttribute("lang")).toBe(locale);
});
