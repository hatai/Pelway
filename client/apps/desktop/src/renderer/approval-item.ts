import type { TaskState } from "@pelway/contracts";
import type { ApprovalView } from "@pelway/core";
import type { ApprovalCardItem } from "@pelway/ui";

/** 承認カードの状態を、画面の部品の分け方にする。 */
export const mailStatus = (state: TaskState): ApprovalCardItem["status"] => STATUSES[state] ?? "other";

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
  const status = mailStatus(card.state);
  const attempt = card.send_attempts.at(-1);
  // 結果の記録と確定は、どちらも版を 1 つ上げる。その後に直した版には、前の送信の話を出さない。
  const isLatestResult = attempt !== undefined && attempt.card_version_approved + 1 === card.card_version;
  const confirmation = attempt?.confirmation;
  return {
    ...rest,
    id: card.card_id,
    version: card.card_version,
    recipient: card.payload.recipient,
    subject: card.payload.subject ?? null,
    body: card.payload.body,
    decider: nameOf(card.decider),
    isDecider: card.decider === viewerId,
    status,
    simulated: status === "sent" && card.simulated_send_id !== null,
    route: card.send_route,
    notSentReason: isLatestResult && attempt.result?.kind === "not_sent" ? attempt.result.reason : null,
    confirmedNotSent: confirmation?.result === "not_sent" && confirmation.card_version + 1 === card.card_version,
    operationId: isLatestResult ? attempt.operation_id : null,
  };
}
