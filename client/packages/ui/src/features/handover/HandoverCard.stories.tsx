import { message } from "@pelway/i18n";
import { fn } from "storybook/test";
import { asReact, localeFromGlobals, type Story, type StoryMeta } from "../../story";
import { HANDOVER_ITEM } from "../../story-fixtures";
import { HandoverCard, type HandoverCardProps, type HandoverItem } from "./HandoverCard";

export default {
  component: asReact(HandoverCard),
  args: { locale: "ja", item: HANDOVER_ITEM, onChangeAssignee: fn() },
} satisfies StoryMeta<HandoverCardProps>;

const withItem = (item: Partial<HandoverItem>): Story<HandoverCardProps> => ({
  args: { item: { ...HANDOVER_ITEM, ...item } },
});
const CHANGED = {
  assignee: "佐藤",
  changes: [{ from: "田中", to: "佐藤", changedAt: Date.UTC(2026, 0, 5, 1, 20) }],
};

export const Assignee = withItem({});
/** 模擬サーバーへ送ったメール。 */
export const SentLoopback = withItem({ sent: HANDOVER_ITEM.sent.map((mail) => ({ ...mail, route: "loopback" })) });
export const Changed = withItem({ ...CHANGED, candidates: [] });
export const Changing = withItem({ changing: true });
export const Refused = withItem({ ...CHANGED, candidates: [], problem: "refused" });
export const CannotCheck = withItem({ problem: "cannot_check" });
export const OutcomeUnknown = withItem({
  decisions: [],
  sent: [],
  status: "unknown",
  waitingOn: { kind: "member", name: "山本" },
});
export const NoOneWaiting = withItem({ sent: [], status: "sending", waitingOn: null });
export const Confirming: Story<HandoverCardProps> = {
  play: async ({ canvas, userEvent, globals }) => {
    await userEvent.click(
      canvas.getByRole("button", { name: message(localeFromGlobals(globals), "handover-change-to", { name: "佐藤" }) }),
    );
    await canvas.findByRole("dialog");
  },
};
