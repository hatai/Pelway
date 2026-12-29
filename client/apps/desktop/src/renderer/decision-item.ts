import type { InboxItem } from "@pelway/contracts";
import type { ApprovalView, DecisionView } from "@pelway/core";
import type { DecisionCardItem, TodayMail } from "@pelway/ui";
import { currentAttempt, mailStatus } from "./approval-item";

type NameOf = (memberId: string) => string;

/** 通信層の判断待ちを、画面の部品が受け取る形にする。 */
export function decisionItem(view: DecisionView, nameOf: NameOf): DecisionCardItem {
  const { item, afterMessageId, deciding, outcome, closed, failed } = view;
  return {
    id: item.decision_id,
    afterMessageId,
    question: item.question,
    options: item.options.map(({ option_id, body }) => ({ id: option_id, body })),
    requester: nameOf(item.requester),
    waitMs: item.wait_ms,
    deciding,
    outcome: outcome && {
      optionId: outcome.selected.option_id,
      decider: nameOf(outcome.decider),
      decidedAt: outcome.decided_at,
    },
    closed,
    failed,
  };
}

/** 社外へのメールの項目だけを、一覧の形にする。引き継ぎなどはメールではない。 */
export const todayMails = (
  items: readonly InboxItem[],
  approvals: readonly ApprovalView[],
  nameOf: NameOf,
): TodayMail[] =>
  items.filter(({ action_kind }) => action_kind === "customer_send").map((item) => todayMail(item, approvals, nameOf));

/** 一覧の項目には疑似送信かどうかが無いので、承認カードで補う。送信済みのカードが手元に無ければ、疑似送信かどうかが分からないと出す。 */
function todayMail(item: InboxItem, approvals: readonly ApprovalView[], nameOf: NameOf): TodayMail {
  const status = mailStatus(item.state);
  const known = approvals.find(({ card }) => card.card_id === item.card_id && card.state === item.state)?.card;
  return {
    id: item.card_id,
    recipient: item.recipient,
    decider: nameOf(item.decider),
    status: status === "sent" && known === undefined ? "sent-unchecked" : status,
    simulated: status === "sent" && known !== undefined && known.simulated_send_id !== null,
    loopback: known !== undefined && currentAttempt(known)?.route === "loopback",
  };
}
