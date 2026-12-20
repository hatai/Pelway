import { expect, test } from "bun:test";
import { initialLocale, locales, message, messages, text, type MessageKey } from "./index";

test("ja と en の文言をキーで引け、キーの集合が一致する", () => {
  expect(locales).toEqual(["ja", "en"]);
  expect(Object.keys(messages.ja).sort()).toEqual(Object.keys(messages.en).sort());
  expect(message("ja", "rail-today")).toBe("今日");
  expect(message("en", "rail-today")).toBe("Today");
});

test("Fluent と同じ形の変数を文言へ入れる", () => {
  expect(message("ja", "rail-viewing-as", { name: "濱田" })).toBe("濱田として表示");
  expect(message("en", "ext-card-question", { address: "csv-support@b-sha.example" })).toBe(
    "Send an email to csv-support@b-sha.example?",
  );
});

test("変数が足りない文言は例外にする", () => {
  expect(() => message("ja", "rail-viewing-as")).toThrow("rail-viewing-as");
  expect(() => message("ja", "rail-viewing-as")).toThrow("name");
});

test("英語カタログに用語集の AI Bot の表記が入っている", () => {
  expect(messages.en["ai-bot-label"]).toBe("AI Bot");
  expect(messages.en["rail-dm-ai"]).toBe("DMs · AI Bot");
});

test("ja・en カタログに GLOSSARY.md の禁止表記が含まれない", () => {
  const forbidden = [
    "AI社員",
    "AI 社員",
    "AIボット",
    "AI ボット",
    "AIbot",
    "AIBot",
    "AI bot",
    "審査ゲート",
    "検査フィルタ",
  ];
  for (const locale of locales) {
    for (const [key, value] of Object.entries(messages[locale])) {
      for (const term of forbidden) {
        expect(value, `${locale}.${key} に禁止表記「${term}」が含まれている`).not.toContain(term);
      }
    }
  }
});

test("「つながっていません」を ja と en の同じキーで引ける", () => {
  const key: MessageKey = "connection.offline";
  expect(text("ja", key)).toBe("つながっていません");
  expect(text("en", key)).not.toBe(key);
  expect(text("en", key)).not.toBe("");
});

test("OS・ブラウザの言語が日本語なら ja、それ以外は en を返す", () => {
  for (const lang of ["ja", "ja-JP", "ja_jp", "JA"]) {
    expect(initialLocale(lang)).toBe("ja");
  }
  for (const lang of ["en", "en-US", "fr-FR", "zh_CN", ""]) {
    expect(initialLocale(lang)).toBe("en");
  }
});
