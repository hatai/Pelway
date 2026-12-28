import type { ConfirmedResult, FetchLike } from "@pelway/contracts";
import { LiveSession, type ConfirmReply, type LiveSnapshot, type PendingPost } from "@pelway/core";
import { useCallback, useEffect, useMemo, useRef, useSyncExternalStore } from "octane";

/** 取り直しが終わってから、次に取り直すまでの間隔。 */
export const POLL_INTERVAL_MS = 1500;
// デモの seed（`crates/pelway-contract` の `new_demo_seeded`）の workspace と、最初の表示ユーザー（田中）。
const DEMO_WORKSPACE_ID = "ws-demo-01";
const DEMO_ACTOR_ID = "m-tanaka";

export interface LiveSessionView extends LiveSnapshot {
  switchActor: (memberId: string) => void;
  /** 保存されたら true。失敗した投稿と同じ本文・同じ宛先・同じ名義なら、同じ投稿として送り直す。 */
  post: (body: string, threadRoot?: string) => Promise<boolean>;
  approve: (cardId: string) => void;
  /** 直した本文が保存されたら true。 */
  revise: (cardId: string, body: string) => Promise<boolean>;
  showLatest: (cardId: string) => void;
  decide: (decisionId: string, optionId: string) => void;
  changeAssignee: (cardId: string, to: string) => void;
  confirmOutcome: (cardId: string, result: ConfirmedResult, basis: string) => Promise<ConfirmReply>;
}

/** `serverUrl` のサーバーにつなぎ、画面が出ている間は取り直し続ける。null の間は何も取りに行かない。 */
export function useLiveSession(serverUrl: string | null, fetch: FetchLike): LiveSessionView {
  const session = useMemo(
    () =>
      new LiveSession({ serverUrl: serverUrl ?? "", workspaceId: DEMO_WORKSPACE_ID, actorId: DEMO_ACTOR_ID, fetch }),
    [serverUrl, fetch],
  );
  const snapshot = useSyncExternalStore(session.subscribe, session.getSnapshot);
  /** 送り終えていない投稿。会話（null）とスレッドごとに 1 つ持つ。 */
  const unsent = useRef(new Map<string | null, PendingPost>());

  useEffect(() => {
    if (serverUrl === null) return;
    let timer: ReturnType<typeof setTimeout> | undefined;
    let stopped = false;
    const poll = async () => {
      // 失敗は session が接続状態として持つので、ここでは次の取り直しまで待つだけにする。
      await session.refresh().catch(() => undefined);
      if (!stopped) timer = setTimeout(poll, POLL_INTERVAL_MS);
    };
    void poll();
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [session, serverUrl]);

  const switchActor = useCallback((memberId: string) => void session.switchActor(memberId), [session]);
  const post = useCallback(
    async (body: string, threadRoot: string | null = null) => {
      const next = session.createPost(body, threadRoot);
      if (next === null) return false;
      const last = unsent.current.get(threadRoot);
      const isRetry =
        last?.body === body && last.channelId === next.channelId && last.author.member_id === next.author.member_id;
      const pending = isRetry ? last : next;
      unsent.current.set(threadRoot, pending);
      try {
        await session.post(pending);
      } catch {
        return false;
      }
      unsent.current.delete(threadRoot);
      return true;
    },
    [session],
  );
  const approve = useCallback((cardId: string) => void session.approve(cardId), [session]);
  const revise = useCallback((cardId: string, body: string) => session.revise(cardId, body), [session]);
  const showLatest = useCallback((cardId: string) => session.showLatest(cardId), [session]);
  const decide = useCallback((id: string, optionId: string) => void session.decide(id, optionId), [session]);
  const changeAssignee = useCallback((id: string, to: string) => void session.changeAssignee(id, to), [session]);
  const confirmOutcome = useCallback(
    (cardId: string, result: ConfirmedResult, basis: string) => session.confirmOutcome(cardId, result, basis),
    [session],
  );
  return { ...snapshot, switchActor, post, approve, revise, showLatest, decide, changeAssignee, confirmOutcome };
}
