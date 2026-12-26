import { Action, Focus, ImeState, onKey } from "@pelway/core";
import type { ComposerAction, ComposerKeyInput } from "@pelway/ui";

/** 入力欄のキーの判定を、共通の `onKey` に任せる（`packages/ui` は core を読まない。ADR 0014）。 */
export function decideComposerKey(input: ComposerKeyInput): ComposerAction {
  const context = {
    focus: Focus.MessageInput,
    ime: input.isComposing ? ImeState.Composing : ImeState.NotComposing,
    // `onKey` は候補が開いていると Shift を見ない。候補が出ていても Shift+Enter は改行にする。
    mentionListOpen: input.isMentionListOpen && !(input.key === "enter" && input.shift),
  };
  switch (onKey(context, input.key, { ctrlOrCmd: input.ctrlOrCmd, shift: input.shift })) {
    case Action.Send:
      return "send";
    case Action.AcceptMention:
      return "accept-mention";
    case Action.DismissMentionList:
      return "dismiss-mention-list";
    default:
      return null;
  }
}
