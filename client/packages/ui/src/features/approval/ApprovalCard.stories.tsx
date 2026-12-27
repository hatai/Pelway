import { fn } from "storybook/test";
import { asReact, type Story, type StoryMeta } from "../../story";
import { APPROVAL_ITEM } from "../../story-fixtures";
import { ApprovalCard, type ApprovalCardItem, type ApprovalCardProps } from "./ApprovalCard";

export default {
  component: asReact(ApprovalCard),
  args: {
    locale: "ja",
    item: APPROVAL_ITEM,
    onApprove: fn(),
    onRevise: fn(async () => true),
    onShowLatest: fn(),
    onConfirmOutcome: fn(async () => "confirmed" as const),
  },
} satisfies StoryMeta<ApprovalCardProps>;

const withItem = (item: Partial<ApprovalCardItem>): Story<ApprovalCardProps> => ({
  args: { item: { ...APPROVAL_ITEM, ...item } },
});

export const Awaiting = withItem({});
export const AwaitingLiveSend = withItem({ route: { kind: "live", from: "agent@example.com" } });
export const AwaitingLoopback = withItem({ route: { kind: "loopback", from: "agent@example.com" } });
export const AwaitingOtherDecider = withItem({ isDecider: false });
export const Checking = withItem({ checking: true, canAct: false });
export const Outdated = withItem({ outdated: true, hasLatest: true, canAct: false });
export const NeedsReapproval = withItem({ needsReapproval: true });
export const CannotCheck = withItem({ problem: "cannot_check", canAct: false });
export const RouteChanged = withItem({ outdated: true, hasLatest: true, routeChanged: true, canAct: false });
export const CannotSend = withItem({ problem: "expired", canAct: false });
export const CannotSendYet = withItem({
  problem: "recipient_not_allowed",
  route: { kind: "live", from: "agent@example.com" },
});
export const NotSent = withItem({ notSentReason: "connect_failed" });
export const ConfirmedNotSent = withItem({ confirmedNotSent: true });
export const Sending = withItem({ status: "sending", canAct: false });
export const Sent = withItem({ status: "sent", canAct: false });
export const SentSimulated = withItem({ status: "sent", simulated: true, canAct: false });
export const Unknown = withItem({ status: "unknown", operationId: "op-1", canAct: false });
export const Closed = withItem({ status: "other", canAct: false });
