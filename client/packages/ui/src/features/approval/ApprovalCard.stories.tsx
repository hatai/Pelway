import { message, type MessageKey } from "@pelway/i18n";
import { expect, fn, waitFor } from "storybook/test";
import { asReact, localeFromGlobals, type Story, type StoryMeta } from "../../story";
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

const press = (globals: Record<string, unknown>, key: MessageKey) => ({
  name: message(localeFromGlobals(globals), key),
});

export const Awaiting = withItem({});
/** 「直す」を押した後。フォーカスは編集欄にある。 */
export const Revising: Story<ApprovalCardProps> = {
  play: async ({ canvas, userEvent, globals }) => {
    await userEvent.click(canvas.getByRole("button", press(globals, "ext-fix")));
    await canvas.findByRole("textbox");
  },
};
/** キーボードで「やめる」を押した後。フォーカスは「直す」に戻る。 */
export const RevisionCancelled: Story<ApprovalCardProps> = {
  play: async ({ canvas, userEvent, globals }) => {
    canvas.getByRole("button", press(globals, "ext-fix")).focus();
    await userEvent.keyboard("{Enter}");
    (await canvas.findByRole("button", press(globals, "approval-revise-cancel"))).focus();
    await userEvent.keyboard("{Enter}");
    await canvas.findByRole("button", press(globals, "ext-fix"));
  },
};
/** キーボードで「送る」へ移ったところ。枠とボタンの間に、地の色が見える。 */
export const SendFocused: Story<ApprovalCardProps> = {
  play: async ({ canvas, userEvent, globals }) => {
    await userEvent.tab();
    await userEvent.tab();
    await waitFor(() => expect(canvas.getByRole("button", press(globals, "ext-send"))).toHaveFocus());
  },
};
/** キーボードで「最新の版を見る」を押した後。フォーカスは見出しにある。 */
export const LatestRequested: Story<ApprovalCardProps> = {
  args: { item: { ...APPROVAL_ITEM, outdated: true, hasLatest: true, canAct: false } },
  play: async ({ canvas, userEvent, globals }) => {
    canvas.getByRole("button", press(globals, "approval-show-latest")).focus();
    await userEvent.keyboard("{Enter}");
    await waitFor(() => expect(canvas.getByRole("heading")).toHaveFocus());
  },
};
export const RevisionFailed: Story<ApprovalCardProps> = {
  args: { onRevise: fn(async () => false) },
  play: async ({ canvas, userEvent, globals }) => {
    await userEvent.click(canvas.getByRole("button", press(globals, "ext-fix")));
    await userEvent.type(await canvas.findByRole("textbox"), "\nよろしくお願いいたします。");
    await userEvent.click(canvas.getByRole("button", press(globals, "approval-revise-save")));
    await canvas.findByText(message(localeFromGlobals(globals), "approval-revise-failed"));
  },
};
export const AwaitingLiveSend = withItem({ route: { kind: "live", from: "agent@example.com" } });
export const AwaitingLoopback = withItem({ route: { kind: "loopback", from: "agent@example.com" } });
/** 理由と期限があるカード。 */
export const AwaitingWithReason = withItem({
  reason:
    "鈴木様から、当初の納期では検収の時間が取れないと連絡がありました。\n1週間延ばすと、全機能をまとめて納品できます。",
  deadline: Date.UTC(2026, 11, 28, 9, 30),
  route: { kind: "live", from: "agent@example.com" },
});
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
/** 「承認した内容」を開いたところ。 */
export const SentOpened: Story<ApprovalCardProps> = {
  args: {
    item: {
      ...APPROVAL_ITEM,
      status: "sent",
      route: { kind: "live", from: "agent@example.com" },
      approvedAt: Date.UTC(2026, 11, 28, 1, 5),
      canAct: false,
    },
  },
  play: async ({ canvas, userEvent, globals }) => {
    await userEvent.click(canvas.getByText(message(localeFromGlobals(globals), "approval-content")));
    await waitFor(() => expect(canvas.getByText(APPROVAL_ITEM.body, { normalizer: (text) => text })).toBeVisible());
  },
};
export const SentSimulated = withItem({ status: "sent", simulated: true, canAct: false });
export const SentLoopback = withItem({ status: "sent", loopback: true, canAct: false });
export const Unknown = withItem({ status: "unknown", operationId: "op-1", canAct: false });
export const Closed = withItem({ status: "other", canAct: false });
