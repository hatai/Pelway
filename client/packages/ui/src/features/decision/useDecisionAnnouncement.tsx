/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import { useEffect, useRef, useState } from "octane";
import { clockText, labelOf, type DecisionCardItem } from "./DecisionCard";

/**
 * この画面から送った決定が保存されたときに、決まった案、決定者、時刻を 1 回だけ読み上げる領域を返す。
 * 領域は、画面を切り替えても外れず、隠れない所に置く。
 */
export function useDecisionAnnouncement(locale: Locale, items: readonly DecisionCardItem[]) {
  const deciding = useRef(new Set<string>());
  const [saved, setSaved] = useState<{ id: string; text: string } | null>(null);
  useEffect(() => {
    for (const { id, deciding: isDeciding, options, outcome } of items) {
      if (isDeciding) deciding.current.add(id);
      else if (deciding.current.delete(id) && outcome !== null) {
        const index = options.findIndex((option) => option.id === outcome.optionId);
        const values = {
          label: labelOf(index),
          body: options[index]?.body ?? "",
          name: outcome.decider,
          time: clockText(locale, outcome.decidedAt),
        };
        setSaved({ id, text: message(locale, "decision-saved", values) });
      }
    }
  });
  return (
    <div class="pw-visually-hidden" role="status">
      {/* 続けて同じ文になっても読まれるように、判断ごとに要素を替える。 */}
      {saved === null ? null : <p key={saved.id}>{saved.text}</p>}
    </div>
  );
}
