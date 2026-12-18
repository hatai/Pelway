import { expect, test } from "bun:test";
import { devLocaleOverride } from "./dev-locale";

test("開発版では PELWAY_UI_LOCALE の ja・en を Chromium の言語へ使う", () => {
  expect(devLocaleOverride({ PELWAY_UI_LOCALE: "ja" }, false)).toBe("ja");
  expect(devLocaleOverride({ PELWAY_UI_LOCALE: "en" }, false)).toBe("en");
  expect(devLocaleOverride({ PELWAY_UI_LOCALE: "en-US" }, false)).toBe("en-US");
});

test("パッケージ済みアプリと不正な値では言語を上書きしない", () => {
  expect(devLocaleOverride({ PELWAY_UI_LOCALE: "en" }, true)).toBeUndefined();
  expect(devLocaleOverride({ PELWAY_UI_LOCALE: "fr" }, false)).toBeUndefined();
  expect(devLocaleOverride({}, false)).toBeUndefined();
});
