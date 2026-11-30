import { describe, expect, test } from "bun:test";
import { messages, text, type MessageKey } from "./index";

describe("i18n", () => {
  test("ja と en でキーの集合が一致する", () => {
    expect(Object.keys(messages.en).sort()).toEqual(Object.keys(messages.ja).sort());
  });

  test("「つながっていません」を ja と en の同じキーで引ける", () => {
    const key: MessageKey = "connection.offline";
    expect(text("ja", key)).toBe("つながっていません");
    expect(text("en", key)).not.toBe(key);
    expect(text("en", key)).not.toBe("");
  });
});
