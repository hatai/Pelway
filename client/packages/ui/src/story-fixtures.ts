// ストーリーで使う承認カードと会話の見本。架空のデータだけを書く。
import type { ApprovalCardItem } from "./features/approval/ApprovalCard";
import type { MentionMember } from "./features/conversation/mention";
import type { TimelineMessage } from "./features/conversation/Timeline";

export const APPROVAL_ITEM: ApprovalCardItem = {
  id: "approval-1",
  version: 1,
  afterMessageId: "message-2",
  recipient: "suzuki@example.com",
  subject: "納期のご相談",
  body: "鈴木様\n\nお世話になっております。\n納期を1週間延ばしていただくことは可能でしょうか。",
  decider: "田中",
  isDecider: true,
  status: "awaiting",
  simulated: false,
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

export const MEMBERS: readonly MentionMember[] = [
  { id: "tanaka", name: "田中", isAi: false },
  { id: "sato", name: "佐藤", isAi: false },
  { id: "agent", name: "営業アシスタント", isAi: true },
];

export const MESSAGES: readonly TimelineMessage[] = [
  {
    id: "message-1",
    authorId: "tanaka",
    author: "田中",
    isAi: false,
    body: "@営業アシスタント 鈴木様へ、納期を1週間延ばせるか聞くメールを書いて。",
    createdAt: Date.UTC(2026, 0, 5, 1, 0),
  },
  {
    id: "message-2",
    authorId: "agent",
    author: "営業アシスタント",
    isAi: true,
    body: "下書きを作りました。内容を確かめて、よければ送ってください。",
    createdAt: Date.UTC(2026, 0, 5, 1, 1),
  },
];
