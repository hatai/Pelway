import { useInvokeState } from "@octanejs/electron";
import { SERVER_CONFIG_CHANNEL, type FetchLike, type MemberKind, type ServerConfigReply } from "@pelway/contracts";
import { initialLocale, message, type Locale } from "@pelway/i18n";
import { ChannelView, Toasts, useToasts } from "@pelway/ui";
import { toUserError, userErrorMessage } from "@pelway/user-errors";
import { useEffect, useRef } from "octane";
import { approvalItem } from "./approval-item";
import { decideComposerKey } from "./composer-keys";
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
  const members = live.channel?.members ?? [];
  const nameOf = (id: string) => members.find((member) => member.member_id === id)?.display_name ?? id;
  const isAi = (kind: MemberKind) => kind !== "human";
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
        messages={live.messages.map(({ message_id, author_id, member_kind, body, created_at }) => ({
          id: message_id,
          authorId: author_id,
          author: nameOf(author_id),
          isAi: isAi(member_kind),
          body,
          createdAt: created_at,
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
        onConfirmOutcome={live.confirmOutcome}
        decideKey={decideComposerKey}
        onSelectViewer={live.switchActor}
        onPost={live.post}
      />
      <Toasts lang={locale} toasts={toasts} dismissLabel={message(locale, "toast.dismiss")} onDismiss={dismiss} />
    </>
  );
}
