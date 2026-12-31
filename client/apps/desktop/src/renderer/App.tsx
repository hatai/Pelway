import { useInvokeState } from "@octanejs/electron";
import {
  PREVIOUS_EXIT_CHANNEL,
  SERVER_CONFIG_CHANNEL,
  UPDATE_CHANNEL,
  type FetchLike,
  type MemberKind,
  type PreviousExit,
  type ServerConfigReply,
  type UpdateReply,
} from "@pelway/contracts";
import { messageContents } from "@pelway/core";
import { initialLocale, message, type Locale } from "@pelway/i18n";
import { ChannelView, type ChannelViewName, Toasts, useToasts } from "@pelway/ui";
import { toUserError, userErrorMessage } from "@pelway/user-errors";
import { useEffect, useMemo, useRef, useState } from "octane";
import { approvalItem } from "./approval-item";
import { decideComposerKey } from "./composer-keys";
import { decisionItem, todayMails } from "./decision-item";
import { handoverItem } from "./handover-item";
import { openLink } from "./open-link";
import { useLiveSession } from "./useLiveSession";

export interface AppProps {
  locale?: Locale;
  /** 試験で偽のサーバーにつなぐときに渡す。 */
  fetch?: FetchLike;
}

const browserFetch: FetchLike = (input, init) => globalThis.fetch(input, init);

export function App({ locale = initialLocale(navigator.language), fetch = browserFetch }: AppProps = {}) {
  const config = useInvokeState<ServerConfigReply>(SERVER_CONFIG_CHANNEL);
  const reply = config.status === "error" ? { error: toUserError(config.error) } : config.data;
  const configError = reply !== undefined && "error" in reply ? reply.error : null;
  const live = useLiveSession(reply !== undefined && "serverUrl" in reply ? reply.serverUrl : null, fetch);
  const { toasts, show, dismiss } = useToasts();
  const wasOffline = useRef(false);
  const restoredToast = useRef<number | null>(null);
  useEffect(() => {
    if (live.connection === "connected" && wasOffline.current) {
      restoredToast.current = show({ tone: "success", text: message(locale, "connection.restored") });
    }
    // 出している間にまた切れたら、「つながっていません」と食い違うので消す。
    if (live.connection === "offline" && restoredToast.current !== null) dismiss(restoredToast.current);
    wasOffline.current = live.connection === "offline";
  }, [live.connection]);
  const isPreviousExitUnclean = useInvokeState<PreviousExit>(PREVIOUS_EXIT_CHANNEL).data?.isUnclean === true;
  useEffect(() => {
    if (isPreviousExitUnclean) {
      show({ tone: "warning", text: message(locale, "previous-exit-unclean"), isPersistent: true });
    }
  }, [isPreviousExitUnclean]);
  const update = useInvokeState<UpdateReply>(UPDATE_CHANNEL).data;
  useEffect(() => {
    if (update === undefined) return;
    if ("error" in update) {
      const text = message(locale, "update-failed", { reason: userErrorMessage(locale, update.error) });
      show({ tone: "warning", text, isPersistent: true });
    } else if (update.readyVersion !== null) {
      const text = message(locale, "update-ready", { version: update.readyVersion });
      show({ tone: "info", text, isPersistent: true });
    }
  }, [update]);
  /** 失敗の理由には URL などが入りうるので、画面にもログにも出さない。 */
  const open = async (href: string) => {
    try {
      await openLink(href);
    } catch {
      show({ tone: "danger", text: message(locale, "message-link-failed") });
    }
  };
  const copy = async (text: string) => {
    try {
      await navigator.clipboard.writeText(text);
      show({ tone: "success", text: message(locale, "message-copied") });
    } catch {
      show({ tone: "danger", text: message(locale, "message-copy-failed") });
    }
  };
  const [view, setView] = useState<ChannelViewName>("channel");
  const members = live.channel?.members ?? [];
  const mentionable = JSON.stringify(members.flatMap(({ member_id, display_name }) => [member_id, display_name]));
  const contentOf = useMemo(() => messageContents(new Set<string>(JSON.parse(mentionable))), [mentionable]);
  const nameOf = (id: string) => members.find((member) => member.member_id === id)?.display_name ?? id;
  const isAi = (kind: MemberKind) => kind !== "human";
  const { actorId, inbox } = live;
  // ほかの人の判断待ちは、サーバーが一覧に出さず、今も待っているか分からないので見せない。決まったものは残す。
  const inChannel = live.decisions.filter(
    ({ item, outcome }) =>
      item.channel_id === live.channel?.channel_id && (outcome !== null || item.decider === actorId),
  );
  const mine = live.decisions.filter(({ item }) => item.decider === actorId);
  return (
    <>
      <ChannelView
        locale={locale}
        connection={configError === null ? live.connection : "offline"}
        offlineReason={configError === null ? null : userErrorMessage(locale, configError)}
        channelName={live.channel?.name ?? null}
        canPost={live.canPost}
        viewers={members
          .filter((member) => member.member_kind === "human")
          .map((member) => ({ id: member.member_id, name: member.display_name }))}
        viewerId={live.actorId}
        messages={live.messages.map(({ message_id, author_id, member_kind, body, created_at, thread_root }) => ({
          id: message_id,
          authorId: author_id,
          author: nameOf(author_id),
          isAi: isAi(member_kind),
          body,
          content: contentOf(body),
          createdAt: created_at,
          threadRootId: thread_root,
        }))}
        members={members.map(({ member_id, display_name, member_kind }) => ({
          id: member_id,
          name: display_name,
          isAi: isAi(member_kind),
        }))}
        approvals={live.approvals.map((view) => approvalItem(view, live.actorId, nameOf))}
        onApprove={live.approve}
        onRevise={live.revise}
        onShowLatest={live.showLatest}
        handovers={live.handovers.map((view) => handoverItem(view, live.actorId, members))}
        onChangeAssignee={live.changeAssignee}
        decisions={inChannel.map((view) => decisionItem(view, nameOf))}
        onDecide={live.decide}
        view={view}
        onSelectView={setView}
        today={{
          status: inbox !== null ? "ready" : live.connection === "offline" ? "failed" : "loading",
          decisions: inbox === null ? [] : mine.map((view) => decisionItem(view, nameOf)),
          mails: todayMails(inbox?.needs_my_decision ?? [], live.approvals, nameOf),
          requests: todayMails(inbox?.my_requests ?? [], live.approvals, nameOf),
        }}
        aiStatuses={live.botStatuses.map(({ member_id, ...counts }) => ({ memberId: member_id, ...counts }))}
        isScriptMode={live.llmMode === "script"}
        onConfirmOutcome={live.confirmOutcome}
        decideKey={decideComposerKey}
        onSelectViewer={live.switchActor}
        onPost={live.post}
        onOpenLink={(href) => void open(href)}
        onCopy={(text) => void copy(text)}
      />
      <Toasts lang={locale} toasts={toasts} dismissLabel={message(locale, "toast.dismiss")} onDismiss={dismiss} />
    </>
  );
}
