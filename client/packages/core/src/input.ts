export const Focus = {
  CommentBox: "comment_box",
  ApproveButton: "approve_button",
  DecisionButton: "decision_button",
  MessageInput: "message_input",
} as const;
export type Focus = (typeof Focus)[keyof typeof Focus];
export const Key = { Enter: "enter", Space: "space", Escape: "escape" } as const;
export type Key = (typeof Key)[keyof typeof Key];
export const ImeState = { Composing: "composing", NotComposing: "not_composing" } as const;
export type ImeState = (typeof ImeState)[keyof typeof ImeState];
export const Action = {
  None: "none",
  InsertNewline: "insert_newline",
  Approve: "approve",
  Decide: "decide",
  AcceptMention: "accept_mention",
  DismissMentionList: "dismiss_mention_list",
  Send: "send",
} as const;
export type Action = (typeof Action)[keyof typeof Action];

export interface Modifiers {
  ctrlOrCmd: boolean;
  shift: boolean;
}
export interface InputContext {
  focus: Focus;
  ime: ImeState;
  mentionListOpen: boolean;
}

export function onKey(ctx: InputContext, key: Key, mods: Modifiers): Action {
  if (ctx.mentionListOpen && ctx.focus === Focus.MessageInput) {
    if (key === Key.Enter) return Action.AcceptMention;
    if (key === Key.Escape) return Action.DismissMentionList;
    return Action.None;
  }
  if (ctx.ime === ImeState.Composing) return Action.None;
  const plain = !mods.ctrlOrCmd && !mods.shift;
  switch (ctx.focus) {
    case Focus.CommentBox:
      return key === Key.Enter ? Action.InsertNewline : Action.None;
    case Focus.ApproveButton:
      return plain && (key === Key.Enter || key === Key.Space) ? Action.Approve : Action.None;
    case Focus.DecisionButton:
      return plain && (key === Key.Enter || key === Key.Space) ? Action.Decide : Action.None;
    case Focus.MessageInput:
      return plain && key === Key.Enter ? Action.Send : Action.None;
  }
}
