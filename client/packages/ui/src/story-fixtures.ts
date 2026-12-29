// ストーリーで使う承認カードと会話の見本。架空のデータだけを書く。
import type { ApprovalCardItem } from "./features/approval/ApprovalCard";
import type { DecisionCardItem } from "./features/decision/DecisionCard";
import type { HandoverItem } from "./features/handover/HandoverCard";
import type { MentionMember } from "./features/conversation/mention";
import type { TimelineMessage } from "./features/conversation/MessageRow";
import type { TodayMail } from "./features/decision/TodayView";

export const APPROVAL_ITEM: ApprovalCardItem = {
  id: "approval-1",
  version: 1,
  afterMessageId: "message-2",
  recipient: "suzuki@example.com",
  reason: null,
  subject: "納期のご相談",
  body: "鈴木様\n\nお世話になっております。\n納期を1週間延ばしていただくことは可能でしょうか。",
  deadline: null,
  decider: "田中",
  isDecider: true,
  status: "awaiting",
  simulated: false,
  loopback: false,
  approvedAt: null,
  route: { kind: "simulated" },
  notSentReason: null,
  confirmedNotSent: false,
  operationId: null,
  canAct: true,
  checking: false,
  outdated: false,
  hasLatest: false,
  routeChanged: false,
  needsReapproval: false,
  problem: null,
};

export const DECISION_ITEM: DecisionCardItem = {
  id: "decision-1",
  afterMessageId: "message-2",
  question: "@営業アシスタント 鈴木様へ、納期の延長をどう頼むか案を出して。",
  options: [
    { id: "a", body: "納期を1週間延ばし、全機能をまとめて納品する。" },
    { id: "b", body: "納期は変えず、主要機能を先に納品する。" },
  ],
  requester: "佐藤",
  waitMs: 65 * 60_000,
  deciding: false,
  outcome: null,
  closed: false,
  failed: false,
};
const BY_TANAKA = { decider: "田中", decidedAt: Date.UTC(2026, 0, 5, 1, 5) };
export const DECIDED = { optionId: "b", ...BY_TANAKA };

export const HANDOVER_ITEM: HandoverItem = {
  cardId: "approval-1",
  assignee: "田中",
  changes: [],
  decisions: [{ id: "decision-1", label: "A", body: "納期を1週間延ばし、全機能をまとめて納品する。", ...BY_TANAKA }],
  sent: [{ recipient: APPROVAL_ITEM.recipient, subject: "納期のご相談", body: APPROVAL_ITEM.body, simulated: true }],
  status: "sent",
  waitingOn: { kind: "recipient", name: APPROVAL_ITEM.recipient },
  candidates: [
    { id: "sato", name: "佐藤" },
    { id: "yamamoto", name: "山本" },
  ],
  changing: false,
  problem: null,
};

export const MAIL: TodayMail = {
  id: "approval-1",
  recipient: "suzuki@example.com",
  decider: "田中",
  status: "awaiting",
  simulated: false,
  loopback: false,
};

export const MEMBERS: readonly MentionMember[] = [
  { id: "tanaka", name: "田中", isAi: false },
  { id: "sato", name: "佐藤", isAi: false },
  { id: "agent", name: "営業アシスタント", isAi: true },
];

const said = (body: string): Pick<TimelineMessage, "body" | "content"> => ({
  body,
  content: [{ kind: "text", text: body }],
});

export const MESSAGES: readonly TimelineMessage[] = [
  {
    id: "message-1",
    authorId: "tanaka",
    author: "田中",
    isAi: false,
    ...said("@営業アシスタント 鈴木様へ、納期を1週間延ばせるか聞くメールを書いて。"),
    createdAt: Date.UTC(2026, 0, 5, 1, 0),
    threadRootId: null,
  },
  {
    id: "message-2",
    authorId: "agent",
    author: "営業アシスタント",
    isAi: true,
    ...said("下書きを作りました。内容を確かめて、よければ送ってください。"),
    createdAt: Date.UTC(2026, 0, 5, 1, 1),
    threadRootId: null,
  },
];

export const REPLIES: readonly TimelineMessage[] = [
  {
    id: "reply-1",
    authorId: "sato",
    author: "佐藤",
    isAi: false,
    ...said("先方の窓口は、先週から鈴木様に替わっています。"),
    createdAt: Date.UTC(2026, 0, 5, 1, 2),
    threadRootId: "message-1",
  },
  {
    id: "reply-2",
    authorId: "tanaka",
    author: "田中",
    isAi: false,
    ...said("ありがとうございます。宛先を確かめます。"),
    createdAt: Date.UTC(2026, 0, 5, 1, 3),
    threadRootId: "message-1",
  },
];
