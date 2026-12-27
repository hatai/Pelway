import type { InboxItem } from "@pelway/contracts";
import type { DecisionView } from "@pelway/core";
import type { DecisionCardItem, TodayMail } from "@pelway/ui";
import { mailStatus } from "./approval-item";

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

export const todayMail = (item: InboxItem, nameOf: NameOf): TodayMail => ({
  id: item.card_id,
  recipient: item.recipient,
  decider: nameOf(item.decider),
  status: mailStatus(item.state),
});
