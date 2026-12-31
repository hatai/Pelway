import type { ChannelMember } from "@pelway/contracts";
import type { HandoverView } from "@pelway/core";
import type { HandoverItem } from "@pelway/ui";
import { mailStatus } from "./approval-item";

/** 案の呼び名。ハルの案の ID は `a`・`b` なので、判断カードの「案A」「案B」と同じになる。それ以外の ID は出さない。 */
const labelOf = (optionId: string) => (/^[a-z]$/.test(optionId) ? optionId.toUpperCase() : null);

/** 通信層の引き継ぎ欄を、画面の部品が受け取る形にする。引き継ぐ相手は、表示ユーザーが今の担当のときだけ渡す。 */
export function handoverItem(view: HandoverView, viewerId: string, members: readonly ChannelMember[]): HandoverItem {
  const { handover, changing, problem } = view;
  const { assignee, waiting_on } = handover;
  const nameOf = (id: string) => members.find((member) => member.member_id === id)?.display_name ?? id;
  const others = members.filter((member) => member.member_kind === "human" && member.member_id !== assignee);
  return {
    cardId: handover.card_id,
    assignee: nameOf(assignee),
    changes: handover.assignee_changes.map(({ from, to, changed_at }) => ({
      from: nameOf(from),
      to: nameOf(to),
      changedAt: changed_at,
    })),
    decisions: handover.decisions.map(({ decision_id, selected, decider, decided_at }) => ({
      id: decision_id,
      label: labelOf(selected.option_id),
      body: selected.body,
      decider: nameOf(decider),
      decidedAt: decided_at,
    })),
    sent: handover.sent.map(({ simulated, route, payload }) => ({
      recipient: payload.recipient,
      subject: payload.subject ?? null,
      body: payload.body,
      route: simulated ? "simulated" : route,
    })),
    status: mailStatus(handover.current_state),
    waitingOn:
      waiting_on === null
        ? null
        : waiting_on.kind === "member"
          ? { kind: "member", name: nameOf(waiting_on.member_id) }
          : { kind: "recipient", name: waiting_on.recipient },
    candidates:
      assignee === viewerId ? others.map(({ member_id, display_name }) => ({ id: member_id, name: display_name })) : [],
    changing,
    problem: problem?.operatorId === viewerId ? problem.kind : null,
  };
}
