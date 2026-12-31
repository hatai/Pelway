/** @jsxImportSource octane */
import { message, type Locale, type MessageKey } from "@pelway/i18n";
import { Banner, Button, ConfirmDialog, DecisionMark, type ApprovalCardItem } from "@pelway/ui";
import { useEffect, useId, useRef, useState } from "octane";
import type { OctaneNode } from "octane";

export interface HandoverItem {
  /** どの承認カードの引き継ぎか。 */
  cardId: string;
  /** 今の担当の表示名。承認者とは別の人のことがある。 */
  assignee: string;
  /** 担当変更の記録（古い順）。人は表示名、時刻は UNIX エポックからのミリ秒。 */
  changes: readonly { from: string; to: string; changedAt: number }[];
  /** 決まった案。`label` は案の呼び名（A、B、…）で、分からなければ null。 */
  decisions: readonly { id: string; label: string | null; body: string; decider: string; decidedAt: number }[];
  /** 送ったと分かっている内容（古い順）。どこへ送ったか分からなければ、`route` は null。 */
  sent: readonly {
    recipient: string;
    subject: string | null;
    body: string;
    route: ApprovalCardItem["sentRoute"];
  }[];
  status: ApprovalCardItem["status"];
  waitingOn: { kind: "member" | "recipient"; name: string } | null;
  /** 引き継ぐ相手に選べる人。表示ユーザーが担当を変えられないときは空。 */
  candidates: readonly { id: string; name: string }[];
  /** 担当変更を送り、結果を待っている。 */
  changing: boolean;
  problem: keyof typeof PROBLEMS | null;
}

export type ChangeAssignee = (cardId: string, to: string) => void;

export interface HandoverCardProps {
  locale: Locale;
  item: HandoverItem;
  onChangeAssignee: ChangeAssignee;
}

const PROBLEMS = {
  refused: "handover-refused",
  cannot_check: "handover-cannot-check",
} as const satisfies Record<string, MessageKey>;

const STATES = {
  awaiting: "handover-state-awaiting",
  sending: "approval-sending",
  sent: "approval-sent",
  unknown: "approval-unknown",
  other: "approval-closed",
} as const satisfies Record<HandoverItem["status"], MessageKey>;

const WAITING = {
  member: "handover-waiting-member",
  recipient: "handover-waiting-recipient",
} as const satisfies Record<NonNullable<HandoverItem["waitingOn"]>["kind"], MessageKey>;

/** 担当を引き継ぐ人が、経緯を読み返さずに続けられるようにする欄。今の担当だけが、担当を変えられる。 */
export function HandoverCard({ locale, item, onChangeAssignee }: HandoverCardProps) {
  const { cardId, assignee, changes, decisions, sent, status, waitingOn, candidates, changing, problem } = item;
  const headingId = useId();
  const titleRef = useRef<HTMLHeadingElement | null>(null);
  const [targetId, setTargetId] = useState<string | null>(null);
  const shouldFocusTitle = useRef(false);
  const target = candidates.find(({ id }) => id === targetId);

  // 確かめる窓を開いたボタンは、担当が変わると消える。窓がフォーカスを戻し終えてから、見出しへ移す。
  useEffect(() => {
    if (targetId !== null || !shouldFocusTitle.current) return;
    shouldFocusTitle.current = false;
    // 長い欄では見出しが画面の外にある。そこまで動かすと、会話が下端への追従をやめる。
    const timer = setTimeout(() => titleRef.current?.focus({ preventScroll: true }), 0);
    return () => clearTimeout(timer);
  }, [targetId]);

  // 確かめる間に選べなくなった相手を残すと、また選べるようになったときに、だれも押していない窓が開く。
  const isTargetGone = targetId !== null && target === undefined;
  useEffect(() => {
    if (!isTargetGone) return;
    shouldFocusTitle.current = true;
    setTargetId(null);
  }, [isTargetGone]);

  const confirm = () => {
    if (target === undefined) return;
    shouldFocusTitle.current = true;
    setTargetId(null);
    onChangeAssignee(cardId, target.id);
  };

  return (
    <section class="pw-card pw-handover" aria-labelledby={headingId}>
      <h2 ref={titleRef} class="pw-card-title pw-handover-title" id={headingId} tabIndex={-1}>
        {message(locale, "handover-title")}
      </h2>
      <dl class="pw-handover-facts">
        <Fact label={message(locale, "handover-assignee")}>
          <strong>{assignee}</strong>
          {changes.map((change) => (
            <Change key={change.changedAt} locale={locale} change={change} />
          ))}
        </Fact>
        <Fact label={message(locale, "handover-decided")}>
          {decisions.length === 0 ? message(locale, "handover-decided-none") : null}
          {decisions.map(({ id, label, body, decider, decidedAt }) => (
            <div key={id}>
              {label === null ? null : <strong>{message(locale, "decision-option", { label })} </strong>}
              {body}
              <div>
                <DecisionMark locale={locale} outcome={{ decider, decidedAt }} />
              </div>
            </div>
          ))}
        </Fact>
        <Fact label={message(locale, "handover-sent")}>
          {sent.length === 0 ? message(locale, "handover-sent-none") : null}
          {sent.map(({ recipient, subject, body, route }, index) => (
            <div key={index}>
              <div class="pw-handover-label">
                {message(locale, "ext-address-label")} {recipient}
              </div>
              {subject === null ? null : (
                <div class="pw-handover-label">
                  {message(locale, "ext-subject-label")} {subject}
                </div>
              )}
              {body}
              {route === "simulated" ? (
                <div class="pw-handover-label">{message(locale, "approval-simulated")}</div>
              ) : null}
              {route === "loopback" ? (
                <div class="pw-handover-label">{message(locale, "approval-sent-loopback")}</div>
              ) : null}
            </div>
          ))}
        </Fact>
        <Fact label={message(locale, "handover-state")}>{message(locale, STATES[status])}</Fact>
        <Fact label={message(locale, "handover-waiting")}>
          {waitingOn === null
            ? message(locale, "handover-waiting-none")
            : message(locale, WAITING[waitingOn.kind], { name: waitingOn.name })}
        </Fact>
      </dl>
      {changing ? <Banner tone="info">{message(locale, "handover-changing")}</Banner> : null}
      {problem === null ? null : (
        <Banner tone="warning" toneLabel={message(locale, "tone-warning")}>
          {message(locale, PROBLEMS[problem])}
        </Banner>
      )}
      {candidates.length === 0 ? null : (
        <div class="pw-handover-actions">
          {candidates.map(({ id, name }) => (
            <Button key={id} variant="secondary" disabled={changing} onClick={() => setTargetId(id)}>
              {message(locale, "handover-change-to", { name })}
            </Button>
          ))}
        </div>
      )}
      {target === undefined ? null : (
        <ConfirmDialog
          open
          title={message(locale, "handover-confirm-title", { name: target.name })}
          description={message(locale, "handover-confirm-note", { name: target.name })}
          confirmLabel={message(locale, "handover-confirm")}
          cancelLabel={message(locale, "approval-revise-cancel")}
          onConfirm={confirm}
          onCancel={() => setTargetId(null)}
        />
      )}
    </section>
  );
}

function Fact({ label, children }: { label: string; children?: OctaneNode }) {
  return (
    <div>
      <dt class="pw-handover-label">{label}</dt>
      <dd class="pw-handover-value">{children}</dd>
    </div>
  );
}

function Change({ locale, change }: { locale: Locale; change: HandoverItem["changes"][number] }) {
  const { from, to, changedAt } = change;
  const clock = new Intl.DateTimeFormat(locale, { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
  const full = new Intl.DateTimeFormat(locale, { dateStyle: "long", timeStyle: "short" });
  return (
    <time class="pw-handover-label" dateTime={new Date(changedAt).toISOString()} title={full.format(changedAt)}>
      {message(locale, "handover-changed", { from, to, time: clock.format(changedAt) })}
    </time>
  );
}
