import { describe, expect, test } from "bun:test";
import { Action, Focus, ImeState, Key, onKey, type InputContext, type Modifiers } from "./input";

const no: Modifiers = { ctrlOrCmd: false, shift: false };
const ctrl: Modifiers = { ctrlOrCmd: true, shift: false };
const shift: Modifiers = { ctrlOrCmd: false, shift: true };
const composing = ImeState.Composing;
const notComposing = ImeState.NotComposing;
const ctx = (focus: Focus, ime: ImeState, mentionListOpen = false): InputContext => ({ focus, ime, mentionListOpen });
const act = (focus: Focus, ime: ImeState, key: Key, mods: Modifiers = no, open = false) =>
  onKey(ctx(focus, ime, open), key, mods);

describe("on_key", () => {
  test("コメント欄は Enter だけを改行にし、承認にも送信にもしない", () => {
    for (const ime of [composing, notComposing]) {
      for (const mods of [no, ctrl, shift]) {
        expect(act(Focus.CommentBox, ime, Key.Enter, mods)).toBe(
          ime === composing ? Action.None : Action.InsertNewline,
        );
      }
      for (const key of [Key.Space, Key.Escape]) expect(act(Focus.CommentBox, ime, key)).toBe(Action.None);
    }
  });

  test("承認・決定ボタンは修飾なしの Enter・Space だけを 1 回の操作にする", () => {
    for (const [focus, action] of [
      [Focus.ApproveButton, Action.Approve],
      [Focus.DecisionButton, Action.Decide],
    ] as const) {
      for (const key of [Key.Enter, Key.Space]) expect(act(focus, notComposing, key)).toBe(action);
      for (const key of [Key.Enter, Key.Space]) {
        for (const mods of [ctrl, shift]) expect(act(focus, notComposing, key, mods)).toBe(Action.None);
        expect(act(focus, composing, key)).toBe(Action.None);
      }
      expect(act(focus, notComposing, Key.Escape)).toBe(Action.None);
      expect(act(focus, composing, Key.Escape)).toBe(Action.None);
    }
  });

  test("開いているメンション一覧の Enter と Esc は変換中でも一覧への操作になる", () => {
    for (const ime of [composing, notComposing]) {
      for (const mods of [no, ctrl])
        expect(act(Focus.MessageInput, ime, Key.Enter, mods, true)).toBe(Action.AcceptMention);
      expect(act(Focus.MessageInput, ime, Key.Escape, no, true)).toBe(Action.DismissMentionList);
      expect(act(Focus.MessageInput, ime, Key.Space, no, true)).toBe(Action.None);
    }
  });

  test("メンション一覧が閉じているとき、変換中の Enter・Esc は送らず確定後の Enter は送る", () => {
    expect(act(Focus.MessageInput, composing, Key.Enter)).toBe(Action.None);
    expect(act(Focus.MessageInput, composing, Key.Escape)).toBe(Action.None);
    expect(act(Focus.MessageInput, notComposing, Key.Enter)).toBe(Action.Send);
    expect(act(Focus.MessageInput, notComposing, Key.Enter, ctrl)).toBe(Action.None);
    expect(act(Focus.MessageInput, notComposing, Key.Enter, shift)).toBe(Action.None);
    expect(act(Focus.MessageInput, notComposing, Key.Space)).toBe(Action.None);
    expect(act(Focus.MessageInput, notComposing, Key.Escape)).toBe(Action.None);
  });

  test("候補確定で一覧を閉じたあとの Enter は送信 1 回に戻る", () => {
    const context = ctx(Focus.MessageInput, notComposing, true);
    expect(onKey(context, Key.Enter, no)).toBe(Action.AcceptMention);
    context.mentionListOpen = false;
    expect(onKey(context, Key.Enter, no)).toBe(Action.Send);
    expect(onKey(context, Key.Enter, no)).toBe(Action.Send);
  });
});
