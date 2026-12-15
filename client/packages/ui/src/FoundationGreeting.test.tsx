import { afterEach, expect, test } from "bun:test";
import { cleanup, render, screen } from "@octanejs/testing-library";
import { FoundationGreeting } from "./FoundationGreeting";

afterEach(cleanup);

test.each([
  ["ja", "Electron と Octane の土台が動いています。"],
  ["en", "The Electron and Octane foundation is running."],
] as const)("土台の greeting を %s のカタログから出す", (locale, expected) => {
  render(FoundationGreeting, { props: { locale } });
  expect(screen.getByRole("heading", { level: 1 }).textContent).toBe("Pelway");
  expect(screen.getByText(expected)).toBeTruthy();
});
