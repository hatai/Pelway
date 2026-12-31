/** @jsxImportSource octane */
import { message, type Locale, type MessageKey } from "@pelway/i18n";
import { Banner, Button, TextInput } from "@pelway/ui";
import type { KeyboardEvent } from "octane";
import { useId, useLayoutEffect, useRef, useState } from "octane";
import { OutcomeForm, type ConfirmOutcome } from "./OutcomeForm";

export interface ApprovalCardItem {
  id: string;
  version: number;
  /** この発言の後に置く。発言が一覧に無ければ最後に置く。 */
  afterMessageId: string | null;
  recipient: string;
  /** AI が書いた、この操作をする理由。無ければ null。 */
  reason: string | null;
  subject: string | null;
  body: string;
  /** 判断の期限（UNIX エポックからのミリ秒）。無ければ null。 */
  deadline: number | null;
  /** 承認者の表示名。 */
  decider: string;
  /** 表示ユーザーが承認者か。違えば操作のボタンを出さない。 */
  isDecider: boolean;
  /** `other` は、承認待ちでも送信の側でもない状態。 */
  status: "awaiting" | "sending" | "sent" | "unknown" | "other";
  /** 見せている内容を、どこへ送ったか。まだ送っていないか、記録に無くて分からなければ null。 */
  sentRoute: ApprovalCardItem["route"]["kind"] | null;
  /** 見せている内容が承認されていれば、その送信を始めた時刻。疑似送信のように記録が無ければ null。 */
  approvedAt: number | null;
  /** 今承認したときの送り方。サーバーが決める。 */
  route: { kind: "simulated" } | { kind: "loopback" | "live"; from: string };
  /** 前の送信が送られなかった理由の分類。この版より前の版の失敗は入れない。 */
  notSentReason: string | null;
  /** 前の送信の結果を、人が「未送信」と確定したところ。 */
  confirmedNotSent: boolean;
  /** この版の結果になった送信の、操作の ID。記録をまだ取れていなければ null。 */
  operationId: string | null;
  /** 見せている版を、承認することも直すこともできる。 */
  canAct: boolean;
  /** 承認の結果を待っている。 */
  checking: boolean;
  /** 見せている版は、もう承認できない。 */
  outdated: boolean;
  hasLatest: boolean;
  /** 見せている版と今の版で違うのは、送り方だけ。 */
  routeChanged: boolean;
  needsReapproval: boolean;
  problem: "cannot_check" | "refused" | keyof typeof CANNOT_SEND | null;
}

export interface ApprovalActions {
  onApprove: (id: string) => void;
  /** 直した本文がサーバーに保存されたら true。false なら書いた文を残す。 */
  onRevise: (id: string, body: string) => Promise<boolean>;
  onShowLatest: (id: string) => void;
  onConfirmOutcome: ConfirmOutcome;
}

export interface ApprovalCardProps extends ApprovalActions {
  locale: Locale;
  item: ApprovalCardItem;
}

/** 承認待ちの後の見出しで、宛先に添える状態。 */
const HEADINGS = {
  sending: "approval-sending",
  sent: "approval-sent",
  unknown: "approval-unknown",
  other: "approval-closed",
} as const satisfies Record<Exclude<ApprovalCardItem["status"], "awaiting">, MessageKey>;

/** サーバーが送る前に断った理由。 */
const CANNOT_SEND = {
  not_human: "approval-cannot-not-human",
  expired: "approval-cannot-expired",
  recipient_not_an_address: "approval-cannot-address",
  recipient_not_allowed: "approval-cannot-recipient",
  sender_mismatch: "approval-cannot-sender",
  mail_content_unsupported: "approval-cannot-content",
} as const satisfies Record<string, MessageKey>;

/** サーバーの設定が直れば、同じカードのまま送れる理由。 */
const FIXED_BY_SETTINGS: readonly ApprovalCardItem["problem"][] = ["recipient_not_allowed", "sender_mismatch"];

/**
 * メールの承認カード。見せている宛先・件名・本文が、そのまま承認の対象になる。
 * 上から読むだけで決められるように、題名、宛先、理由、注意、件名と本文、ボタンの順に並べる。
 */
export function ApprovalCard(props: ApprovalCardProps) {
  const { locale, item, onApprove, onRevise, onShowLatest, onConfirmOutcome } = props;
  const { id, version, recipient, subject, body, decider, isDecider, status, canAct, route, sentRoute } = item;
  const headingId = useId();
  const editorId = useId();
  /** 直している途中の本文と、もとにした版。直していなければ null。 */
  const [draft, setDraft] = useState<{ version: number; body: string; failed: boolean } | null>(null);
  const [saving, setSaving] = useState(false);
  const cardRef = useRef<HTMLElement | null>(null);
  const titleRef = useRef<HTMLHeadingElement | null>(null);
  const editorRef = useRef<HTMLInputElement | HTMLTextAreaElement | null>(null);
  const fixRef = useRef<HTMLButtonElement | null>(null);
  /** 次の描画の後にフォーカスを移す先。 */
  const nextFocus = useRef<"editor" | "fix" | null>(null);
  const isAwaiting = status === "awaiting";
  const isApproved = !isAwaiting && status !== "other";
  // 承認した後は、送ったときの記録で決める。今の設定で決めると、設定を変えただけで、本物と模擬を取り違えて見せる。
  const isExternal = (isApproved ? sentRoute : route.kind) === "live";
  const canSendLater =
    item.problem === null || item.problem === "cannot_check" || FIXED_BY_SETTINGS.includes(item.problem);
  // 古い版をもとに書いた文は、版が変わったら捨てる。残すと、今の版への変更を気づかずに上書きできてしまう。
  const isEditing = draft?.version === version && isAwaiting && isDecider;

  const changeDraft = (next: typeof draft, focus: "editor" | "fix" | null) => {
    nextFocus.current = focus;
    setDraft(next);
  };

  const hasFocus = () => cardRef.current?.contains(document.activeElement) === true;
  // 描画の後では、消えた要素にあったフォーカスがカードの中だったのか分からないので、先に見ておく。
  const hadFocus = hasFocus();
  // フォーカスのある要素が消えるか無効になると、キーボードで続きを操作できなくなるので、カードの中へ移す。
  useLayoutEffect(() => {
    const next = nextFocus.current;
    nextFocus.current = null;
    if (next === null && (!hadFocus || (hasFocus() && !document.activeElement?.matches(":disabled")))) return;
    const target = next === "editor" ? editorRef.current : next === "fix" ? fixRef.current : null;
    if (target !== null && !target.disabled) target.focus();
    // 長いカードでは見出しが画面の外にある。そこまで動かすと、会話が下端への追従をやめる。
    else titleRef.current?.focus({ preventScroll: true });
  });

  /** 押し続けている Enter を、最初に受けた要素。 */
  const keyDownTarget = useRef<EventTarget | null>(null);
  // Enter を押し続けたままフォーカスが移ると、移った先で改行が入るか、ボタンが押される。
  const stopHeldEnter = (event: KeyboardEvent) => {
    if (!event.repeat) keyDownTarget.current = event.target;
    else if (event.key === "Enter" && event.target !== keyDownTarget.current) event.preventDefault();
  };

  const showLatest = () => {
    // 押したボタンは消える。替わった中身を初めから読めるように、見出しへ移す。
    titleRef.current?.focus();
    onShowLatest(id);
  };

  const save = async () => {
    if (draft === null) return;
    setSaving(true);
    // 押したボタンは無効になる。保存中も無効にならない編集欄へ移し、待つ間にカードの外へ移った人を見分ける。
    editorRef.current?.focus();
    const saved = await onRevise(id, draft.body);
    setSaving(false);
    // 「送る」へは移さない。続けて Enter を押すと、そのまま承認してしまう。
    changeDraft(saved ? null : { ...draft, failed: true }, hasFocus() ? (saved ? "fix" : "editor") : null);
  };

  return (
    // 無効になったボタンや本文をクリックしても、フォーカスをカードの外の一覧へ移さないように、カードが受ける。
    <section ref={cardRef} class="pw-approval" aria-labelledby={headingId} tabIndex={-1} onKeyDown={stopHeldEnter}>
      <div class="pw-approval-label">
        {isAwaiting ? message(locale, "ext-card-label", { name: decider }) : message(locale, "approval-label")}
      </div>
      <h2 ref={titleRef} class="pw-approval-title" id={headingId} tabIndex={-1}>
        {isAwaiting
          ? message(locale, "ext-card-question", { address: recipient })
          : message(locale, "approval-title", { address: recipient, state: message(locale, HEADINGS[status]) })}
      </h2>
      <div class="pw-approval-mail">
        <div class="pw-approval-meta">
          {message(locale, "ext-address-label")} {recipient}
        </div>
        {isAwaiting && item.deadline !== null ? (
          <div class="pw-approval-meta">
            {message(locale, "approval-deadline", { time: fullTime(locale, item.deadline) })}
          </div>
        ) : null}
        {isApproved ? (
          <div class="pw-approval-meta">{message(locale, "approval-approver", { name: decider })}</div>
        ) : null}
        {item.approvedAt === null ? null : (
          <div class="pw-approval-meta">
            {message(locale, "approval-started", { time: fullTime(locale, item.approvedAt) })}
          </div>
        )}
      </div>
      {item.reason === null ? null : (
        <div class="pw-approval-reason">
          <strong>{message(locale, "approval-ai-reason")}</strong>
          <div>{item.reason}</div>
        </div>
      )}
      {sentRoute === "simulated" ? <div class="pw-approval-label">{message(locale, "approval-simulated")}</div> : null}
      {sentRoute === "loopback" ? (
        <div class="pw-approval-label">{message(locale, "approval-sent-loopback")}</div>
      ) : null}
      {isExternal ? (
        <div class="pw-approval-boundary">
          <strong>{message(locale, "boundary-selected-external")}</strong>
          <div>{message(locale, "boundary-selected-external-desc")}</div>
          <div>{message(locale, "approval-provider")}</div>
          {isAwaiting ? <div>{message(locale, "approval-responsibility")}</div> : null}
        </div>
      ) : null}
      {isAwaiting && canSendLater ? <Route locale={locale} route={route} /> : null}
      {status === "sent" ? (
        <details class="pw-approval-sent">
          <summary>{message(locale, "approval-content")}</summary>
          <Mail locale={locale} subject={subject} body={body} />
        </details>
      ) : (
        <Mail locale={locale} subject={subject} body={body} />
      )}
      <Notice locale={locale} item={item} onShowLatest={showLatest} />
      {status === "unknown" ? (
        <OutcomeForm key={version} locale={locale} item={item} onConfirmOutcome={onConfirmOutcome} />
      ) : null}
      {isEditing ? (
        <div class="pw-approval-editor">
          <TextInput
            id={editorId}
            label={message(locale, "approval-revise-label")}
            value={draft.body}
            onValueChange={(next) => setDraft({ ...draft, body: next })}
            multiline
            readOnly={saving}
            ref={(element) => {
              editorRef.current = element;
            }}
          />
          {draft.failed ? (
            <Banner tone="warning" toneLabel={message(locale, "tone-warning")}>
              {message(locale, "approval-revise-failed")}
            </Banner>
          ) : null}
          <div class="pw-approval-actions">
            <div class="pw-approval-choices">
              <Button disabled={!canAct || draft.body.trim() === "" || draft.body === body} onClick={() => void save()}>
                {message(locale, "approval-revise-save")}
              </Button>
              <Button variant="secondary" disabled={saving} onClick={() => changeDraft(null, "fix")}>
                {message(locale, "approval-revise-cancel")}
              </Button>
            </div>
          </div>
        </div>
      ) : null}
      {isAwaiting && isDecider && !isEditing ? (
        <div class="pw-approval-actions">
          <span class="pw-approval-label">{message(locale, "ext-lock-note", { name: decider })}</span>
          <Button
            ref={fixRef}
            variant="secondary"
            disabled={!canAct}
            onClick={() => changeDraft({ version, body, failed: false }, "editor")}
          >
            {message(locale, "ext-fix")}
          </Button>
          {/* ほかのボタンは左に寄せる。入れ替わりに出た「送る」を、続けて押したつもりのクリックで押させないため。 */}
          <div class="pw-approval-send">
            <Button
              disabled={!canAct}
              onClick={(event) => {
                // 位置を分けきれないほど窓が狭くても、ダブルクリックの 2 打目では承認しない。
                if (event.detail <= 1) onApprove(id);
              }}
            >
              {message(locale, "ext-send")}
            </Button>
          </div>
        </div>
      ) : null}
    </section>
  );
}

const fullTime = (locale: Locale, time: number) =>
  new Intl.DateTimeFormat(locale, { dateStyle: "long", timeStyle: "short" }).format(time);

/** 件名と本文。省略したまま承認できないように、いつも全文を出す。 */
function Mail({
  locale,
  subject,
  body,
}: Pick<ApprovalCardProps, "locale"> & Pick<ApprovalCardItem, "subject" | "body">) {
  return (
    <div class="pw-approval-mail">
      {subject === null ? null : (
        <div class="pw-approval-meta">
          {message(locale, "ext-subject-label")} {subject}
        </div>
      )}
      <div class="pw-approval-body">{body}</div>
    </div>
  );
}

/** 承認すると本当に送られるのかを、承認の前に知らせる。 */
function Route({ locale, route }: Pick<ApprovalCardProps, "locale"> & Pick<ApprovalCardItem, "route">) {
  if (route.kind === "simulated") return <Banner tone="info">{message(locale, "approval-route-simulated")}</Banner>;
  if (route.kind === "loopback") {
    return <Banner tone="info">{message(locale, "approval-route-loopback", { address: route.from })}</Banner>;
  }
  return (
    <Banner tone="warning" toneLabel={message(locale, "tone-warning")}>
      {message(locale, "approval-route-live", { address: route.from })}
    </Banner>
  );
}

/** 送られなかった理由の文。知らない分類は、記録された名前のまま出す。 */
function notSentText(locale: Locale, reason: string): string {
  if (reason === "connect_failed") return message(locale, "approval-reason-connect");
  if (reason === "bounced") return message(locale, "approval-reason-bounced");
  if (reason === "suppressed") return message(locale, "approval-reason-suppressed");
  if (reason.startsWith("rejected_")) return message(locale, "approval-reason-rejected", { code: reason });
  return reason;
}

/** 今の版の承認について、利用者が知るべきことを 1 つだけ出す。 */
function Notice({
  locale,
  item,
  onShowLatest,
}: Pick<ApprovalCardProps, "locale" | "item"> & { onShowLatest: () => void }) {
  if (item.status !== "awaiting") return null;
  if (item.checking) return <Banner tone="info">{message(locale, "approval-checking")}</Banner>;
  const text = noticeText(locale, item);
  if (text === null) return null;
  return (
    <Banner tone="warning" toneLabel={message(locale, "tone-warning")}>
      <div>{text}</div>
      {item.outdated && item.hasLatest ? (
        <Button variant="secondary" onClick={onShowLatest}>
          {message(locale, item.routeChanged ? "approval-show-route" : "approval-show-latest")}
        </Button>
      ) : null}
    </Banner>
  );
}

function noticeText(locale: Locale, item: ApprovalCardItem): string | null {
  const { outdated, problem, notSentReason, confirmedNotSent, needsReapproval } = item;
  if (outdated) return message(locale, item.routeChanged ? "approval-route-changed" : "approval-outdated");
  if (problem === "cannot_check") return message(locale, "approval-cannot-check");
  if (problem === "refused") return message(locale, "approval-refused");
  if (problem !== null) {
    const key = FIXED_BY_SETTINGS.includes(problem) ? "approval-cannot-send-yet" : "approval-cannot-send";
    return message(locale, key, { reason: message(locale, CANNOT_SEND[problem]) });
  }
  if (notSentReason !== null) {
    return message(locale, "approval-not-sent", { reason: notSentText(locale, notSentReason) });
  }
  if (confirmedNotSent) return message(locale, "approval-confirmed-not-sent");
  return needsReapproval ? message(locale, "approval-reapproval") : null;
}
