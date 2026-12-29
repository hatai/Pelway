/** @jsxImportSource octane */
import { message, type Locale, type MessageKey } from "@pelway/i18n";
import { Banner, Button, DecisionCard, type Decide, type DecisionCardItem } from "@pelway/ui";
import { useId } from "octane";
import type { OctaneNode } from "octane";

/** 一覧に出す、社外へのメールの承認カード。中身の確認と操作は、チャンネルのカードで行う。 */
export interface TodayMail {
  id: string;
  recipient: string;
  /** 承認者の表示名。 */
  decider: string;
  /** `sent-unchecked` は、送信済みだが、疑似送信かどうかが手元で分からない。 */
  status: "awaiting" | "sending" | "sent" | "sent-unchecked" | "unknown" | "other";
  /** 疑似送信で送信済みになった。 */
  simulated: boolean;
  /** 送信が、手元の模擬サーバーへのものだった。 */
  loopback: boolean;
}

export interface TodayViewProps {
  locale: Locale;
  /** `loading` の間と `failed` のときは、一覧を出さない。 */
  status: "loading" | "failed" | "ready";
  /** 表示ユーザーが決める判断。決まったものも残す。 */
  decisions: readonly DecisionCardItem[];
  /** 表示ユーザーの承認か確定を待っているメール。 */
  mails: readonly TodayMail[];
  /** 表示ユーザーが依頼したメール。 */
  requests: readonly TodayMail[];
  onDecide: Decide;
  /** 会話の中にそのカードがあり、開けるか。 */
  canOpen: (kind: TodayItemKind, id: string) => boolean;
  /** 会話の中のカードを開く。 */
  onOpen: (kind: TodayItemKind, id: string) => void;
}

/** 一覧の項目の種類。`approval` は社外へのメール。 */
export type TodayItemKind = "decision" | "approval";

const STATUS_KEYS = {
  sending: "approval-sending",
  sent: "approval-sent",
  "sent-unchecked": "today-mail-sent-unchecked",
  unknown: "approval-unknown",
  other: "approval-closed",
} as const satisfies Record<Exclude<TodayMail["status"], "awaiting">, MessageKey>;

const HEADING_KEYS = {
  mine: "today-section-mine",
  requests: "today-section-requests",
} as const satisfies Record<string, MessageKey>;

/** まだ待っている判断の数と、待っているメールの数。 */
export const countWaiting = ({ decisions, mails }: Pick<TodayViewProps, "decisions" | "mails">): number =>
  decisions.filter(({ outcome, closed }) => outcome === null && !closed).length + mails.length;

/** 「今日」の画面。表示ユーザーの判断待ちと、表示ユーザーの依頼を並べる。 */
export function TodayView(props: TodayViewProps) {
  const { locale, status, decisions, mails, requests, onDecide, canOpen, onOpen } = props;
  if (status === "failed") return <Banner tone="danger">{message(locale, "today-failed")}</Banner>;
  if (status === "loading") {
    return (
      <p class="pw-list-status" role="status">
        {message(locale, "today-loading")}
      </p>
    );
  }
  const waiting = countWaiting({ decisions, mails });
  const openButton = (kind: TodayItemKind, id: string) =>
    canOpen(kind, id) ? (
      <div class="pw-today-open">
        <Button variant="secondary" onClick={() => onOpen(kind, id)}>
          {message(locale, "today-open")}
        </Button>
      </div>
    ) : null;
  return (
    <div class="pw-today">
      {waiting === 0 ? <p class="pw-list-status">{message(locale, "today-quiet")}</p> : null}
      <Section
        locale={locale}
        heading={HEADING_KEYS.mine}
        count={waiting}
        rows={[
          ...decisions.map((item) => (
            <li key={`decision-${item.id}`}>
              <DecisionCard locale={locale} item={item} onDecide={onDecide} />
              {openButton("decision", item.id)}
            </li>
          )),
          ...mails.map((mail) => (
            <MailRow key={`mail-${mail.id}`} locale={locale} mail={mail}>
              {openButton("approval", mail.id)}
            </MailRow>
          )),
        ]}
      />
      <Section
        locale={locale}
        heading={HEADING_KEYS.requests}
        count={requests.length}
        rows={requests.map((mail) => (
          <MailRow key={mail.id} locale={locale} mail={mail}>
            {openButton("approval", mail.id)}
          </MailRow>
        ))}
      />
    </div>
  );
}

interface SectionProps {
  locale: Locale;
  heading: MessageKey;
  count: number;
  rows: readonly OctaneNode[];
}

function Section({ locale, heading, count, rows }: SectionProps) {
  const headingId = useId();
  return (
    <section class="pw-today-section" aria-labelledby={headingId}>
      <h2 class="pw-today-heading">
        <span id={headingId}>{message(locale, heading)}</span>
        {count === 0 ? null : <span class="pw-today-count">{count}</span>}
      </h2>
      {rows.length === 0 ? (
        <p class="pw-list-status">{message(locale, "today-section-empty")}</p>
      ) : (
        <ul class="pw-today-items">{rows}</ul>
      )}
    </section>
  );
}

function MailRow({ locale, mail, children }: { locale: Locale; mail: TodayMail; children: OctaneNode }) {
  const { recipient, decider, status, simulated, loopback } = mail;
  return (
    <li class="pw-today-mail">
      <div class="pw-today-mail-title">{message(locale, "today-mail", { address: recipient })}</div>
      <div class="pw-decision-meta">
        {status === "awaiting"
          ? message(locale, "today-mail-awaiting", { name: decider })
          : message(locale, STATUS_KEYS[status])}
      </div>
      {simulated ? <div class="pw-decision-meta">{message(locale, "approval-simulated")}</div> : null}
      {loopback ? <div class="pw-decision-meta">{message(locale, "approval-sent-loopback")}</div> : null}
      {children}
    </li>
  );
}
