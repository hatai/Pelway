import { Action, Focus, ImeState, onKey } from "@pelway/core";
import type { ComposerAction, ComposerKeyInput } from "@pelway/ui";

/** 入力欄のキーの判定を、共通の `onKey` に任せる（`packages/ui` は core を読まない。ADR 0014）。 */
export function decideComposerKey(input: ComposerKeyInput): ComposerAction {
  const context = {
    focus: Focus.MessageInput,
    ime: input.isComposing ? ImeState.Composing : ImeState.NotComposing,
    mentionListOpen: input.isMentionListOpen,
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
