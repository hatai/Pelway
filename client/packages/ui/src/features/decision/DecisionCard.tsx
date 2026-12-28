/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import { Banner, Button } from "@pelway/ui";
import { useId } from "octane";

export interface DecisionCardItem {
  id: string;
  /** この発言の後に置く。発言が一覧に無ければ最後に置く。 */
  afterMessageId: string | null;
  question: string;
  options: readonly { id: string; body: string }[];
  /** 依頼した人の表示名。 */
  requester: string;
  /** 待っている時間（ミリ秒）。 */
  waitMs: number;
  /** 決定を送り、結果を待っている。 */
  deciding: boolean;
  /** 決まった案と、決めた人の表示名と、決めた時刻（UNIX エポックからのミリ秒）。 */
  outcome: { optionId: string; decider: string; decidedAt: number } | null;
  /** もう待っていないが、何に決まったかは分からない。 */
  closed: boolean;
  /** 前に選んだ決定が保存されなかった。 */
  failed: boolean;
}

export type Decide = (id: string, optionId: string) => void;

export interface DecisionCardProps {
  locale: Locale;
  item: DecisionCardItem;
  onDecide: Decide;
}

/** 案の呼び名（A、B、…）。ハルの投稿の「案A」「案B」と同じ順にする。 */
const labelOf = (index: number) => String.fromCharCode("A".charCodeAt(0) + index);

/** 待ち時間を、大きいほうから 2 つの単位で出す。1 分に満たなければ 1 分とする。 */
function waitText(locale: Locale, waitMs: number): string {
  const minutes = Math.max(1, Math.floor(waitMs / 60_000));
  const parts = [
    { unit: "day", value: Math.floor(minutes / 1440) },
    { unit: "hour", value: Math.floor(minutes / 60) % 24 },
    { unit: "minute", value: minutes % 60 },
  ];
  const first = parts.findIndex(({ value }) => value > 0);
  return parts
    .slice(first, first + 2)
    .filter(({ value }) => value > 0)
    .map(({ unit, value }) =>
      new Intl.NumberFormat(locale, { style: "unit", unit, unitDisplay: "short" }).format(value),
    )
    .join(" ");
}

/** 判断カード。案を 1 つ選んで決める。決めた後は、選んだ案と決めた人と時刻だけを出す。 */
export function DecisionCard({ locale, item, onDecide }: DecisionCardProps) {
  const { id, question, options, requester, waitMs, deciding, outcome, closed, failed } = item;
  const headingId = useId();
  const isWaiting = outcome === null && !closed;
  const shown = options
    .map((option, index) => ({ ...option, label: labelOf(index) }))
    .filter((option) => outcome === null || option.id === outcome.optionId);

  return (
    <section class="pw-decision" aria-labelledby={headingId}>
      <div class="pw-decision-meta">
        <span>{message(locale, "decision-requested-by", { name: requester })}</span>
        {isWaiting ? (
          <span>
            {message(locale, "pending-wait")} {waitText(locale, waitMs)}
          </span>
        ) : null}
      </div>
      <h2 class="pw-decision-question" id={headingId}>
        {question}
      </h2>
      <ul class="pw-decision-options">
        {shown.map((option) => (
          <li key={option.id} class="pw-decision-option">
            <div class="pw-decision-body">
              <strong>{message(locale, "decision-option", { label: option.label })}</strong> {option.body}
            </div>
            {isWaiting ? (
              <Button
                disabled={deciding}
                onClick={(event) => {
                  // 「今日」の「会話で開く」をダブルクリックすると、2 打目が入れ替わりに出たここに当たることがある。
                  if (event.detail <= 1) onDecide(id, option.id);
                }}
              >
                {message(locale, "decision-choose-option", { label: option.label })}
              </Button>
            ) : null}
          </li>
        ))}
      </ul>
      {outcome === null ? null : <DecisionMark locale={locale} outcome={outcome} />}
      {deciding ? <Banner tone="info">{message(locale, "decision-deciding")}</Banner> : null}
      {closed ? <Banner tone="info">{message(locale, "decision-closed")}</Banner> : null}
      {failed ? (
        <Banner tone="warning" toneLabel={message(locale, "tone-warning")}>
          {message(locale, "decision-failed")}
        </Banner>
      ) : null}
    </section>
  );
}

export interface DecisionMarkProps {
  locale: Locale;
  outcome: Pick<NonNullable<DecisionCardItem["outcome"]>, "decider" | "decidedAt">;
}

/** 決めた人と時刻。 */
export function DecisionMark({ locale, outcome }: DecisionMarkProps) {
  const { decider, decidedAt } = outcome;
  const clock = new Intl.DateTimeFormat(locale, { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
  const full = new Intl.DateTimeFormat(locale, { dateStyle: "long", timeStyle: "short" });
  return (
    <time class="pw-decision-mark" dateTime={new Date(decidedAt).toISOString()} title={full.format(decidedAt)}>
      {message(locale, "decision-mark", { name: decider, time: clock.format(decidedAt) })}
    </time>
  );
}
