import type { TimelineMessage } from "./MessageRow";

export interface Threads {
  /** 会話に並べる発言。返信先が見つからない返信も、見えなくならないように並べる。 */
  roots: readonly TimelineMessage[];
  /** スレッドの最初の発言の id ごとの返信。返信への返信も、同じ 1 段に入れる。 */
  replies: ReadonlyMap<string, readonly TimelineMessage[]>;
  /** 発言の id から、会話の中でその発言の所か直前にある `roots` の id を引く。返信の後に出すカードを置く場所に使う。 */
  anchors: ReadonlyMap<string, string>;
}

/** 時刻の順の発言を、会話に並べるものと返信に分ける。 */
export function groupThreads(messages: readonly TimelineMessage[]): Threads {
  const roots: TimelineMessage[] = [];
  const replies = new Map<string, TimelineMessage[]>();
  const anchors = new Map<string, string>();
  const rootOf = new Map<string, string>();
  for (const message of messages) {
    const root = message.threadRootId === null ? undefined : rootOf.get(message.threadRootId);
    rootOf.set(message.id, root ?? message.id);
    if (root === undefined) {
      roots.push(message);
    } else {
      // 配列を作り直すと、返信の多いスレッドで返信数の 2 乗の時間がかかる。
      const siblings = replies.get(root);
      if (siblings === undefined) replies.set(root, [message]);
      else siblings.push(message);
    }
    anchors.set(message.id, roots.at(-1)?.id ?? message.id);
  }
  return { roots, replies, anchors };
}
