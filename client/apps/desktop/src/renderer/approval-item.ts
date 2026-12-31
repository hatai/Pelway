import type { SendAttempt, TaskState } from "@pelway/contracts";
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

/** 今の状態になった、外部への送信の記録。疑似送信と、送られなかった送信は含まない。 */
export function currentAttempt(card: ApprovalView["card"]): SendAttempt | null {
  const status = mailStatus(card.state);
  const attempt = card.send_attempts.at(-1);
  if (attempt === undefined || status === "awaiting" || status === "other") return null;
  if (status === "sent" && card.simulated_send_id !== null) return null;
  // 送られなかった送信の記録も残っている。
  return attempt.result?.kind === "not_sent" || attempt.confirmation?.result === "not_sent" ? null : attempt;
}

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
  const simulated = status === "sent" && card.simulated_send_id !== null;
  const current = currentAttempt(card);
  return {
    ...rest,
    id: card.card_id,
    version: card.card_version,
    recipient: card.payload.recipient,
    // サーバーのカードには、まだ理由の欄が無い。
    reason: null,
    subject: card.payload.subject ?? null,
    body: card.payload.body,
    deadline: card.deadline,
    decider: nameOf(card.decider),
    isDecider: card.decider === viewerId,
    status,
    sentRoute: simulated ? "simulated" : (current?.route ?? null),
    approvedAt: current?.started_at ?? null,
    route: card.send_route,
    notSentReason: isLatestResult && attempt.result?.kind === "not_sent" ? attempt.result.reason : null,
    confirmedNotSent: confirmation?.result === "not_sent" && confirmation.card_version + 1 === card.card_version,
    operationId: isLatestResult ? attempt.operation_id : null,
  };
}
