import type { TaskState } from "@pelway/contracts";
import type { ApprovalView } from "@pelway/core";
import type { ApprovalCardItem } from "@pelway/ui";

const STATUSES: Partial<Record<TaskState, ApprovalCardItem["status"]>> = {
  awaiting_send_approval: "awaiting",
  sending: "sending",
  sent_awaiting_reply: "sent",
  outcome_unknown: "unknown",
};

/** 通信層の承認カードを、画面の部品が受け取る形にする。 */
export function approvalItem(
  view: ApprovalView,
  viewerId: string,
  nameOf: (memberId: string) => string,
): ApprovalCardItem {
  const { card, ...rest } = view;
  const status = STATUSES[card.state] ?? "other";
  return {
    ...rest,
    id: card.card_id,
    recipient: card.payload.recipient,
    subject: card.payload.subject ?? null,
    body: card.payload.body,
    decider: nameOf(card.decider),
    isDecider: card.decider === viewerId,
    status,
    simulated: status === "sent" && card.simulated_send_id !== null,
  };
}
