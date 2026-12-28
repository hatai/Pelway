import type { Inbox, InboxItem } from "@pelway/contracts";
import type { ApprovalView, DecisionView } from "@pelway/core";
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

/** 一覧の項目には疑似送信かどうかが無いので、承認カードで補う。送信済みのカードが手元に無ければ、送信済みと言い切らない。 */
export function todayMail(item: InboxItem, approvals: readonly ApprovalView[], nameOf: NameOf): TodayMail {
  const status = mailStatus(item.state);
  const sent = approvals.find(({ card }) => card.card_id === item.card_id && card.state === item.state)?.card;
  return {
    id: item.card_id,
    recipient: item.recipient,
    decider: nameOf(item.decider),
    status: status === "sent" && sent === undefined ? "other" : status,
    simulated: status === "sent" && sent !== undefined && sent.simulated_send_id !== null,
  };
}

/**
 * チャンネルで AI Bot が待っている判断のうち、表示ユーザーに見えるものの数。A/B 案の判断は決める人にだけ、
 * メールは承認者と依頼した人に見える。
 */
export function countAiWaiting(
  { decisions, inbox, actorId }: { decisions: readonly DecisionView[]; inbox: Inbox | null; actorId: string },
  channelId: string,
): number {
  const choices = decisions.filter(
    ({ item, outcome, closed }) =>
      item.channel_id === channelId && item.decider === actorId && outcome === null && !closed,
  );
  const mails = [
    ...(inbox?.needs_my_decision ?? []),
    ...(inbox?.my_requests ?? []).filter(({ state }) => ["awaiting", "unknown"].includes(mailStatus(state))),
  ].filter((item) => item.channel_id === channelId);
  return choices.length + new Set(mails.map(({ card_id }) => card_id)).size;
}
