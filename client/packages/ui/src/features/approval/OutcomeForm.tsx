/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import { Banner, Button, TextInput } from "@pelway/ui";
import { useId, useState } from "octane";
import type { ApprovalCardItem } from "./ApprovalCard";

/** `basis_too_long` は根拠が長すぎて断られたとき。`failed` なら書いた根拠を残す。 */
export type ConfirmOutcome = (
  id: string,
  result: "sent" | "not_sent",
  basis: string,
) => Promise<"confirmed" | "basis_too_long" | "failed">;

export interface OutcomeFormProps {
  locale: Locale;
  item: ApprovalCardItem;
  onConfirmOutcome: ConfirmOutcome;
}

/** 結果が分からない送信の確かめ方と、承認者が確定する欄。 */
export function OutcomeForm({ locale, item, onConfirmOutcome }: OutcomeFormProps) {
  const basisId = useId();
  const [basis, setBasis] = useState("");
  const [saving, setSaving] = useState(false);
  const [problem, setProblem] = useState<"basis_too_long" | "failed" | null>(null);

  const confirm = async (result: "sent" | "not_sent") => {
    setSaving(true);
    const reply = await onConfirmOutcome(item.id, result, basis);
    setSaving(false);
    setProblem(reply === "confirmed" ? null : reply);
  };
  const disabled = saving || basis.trim() === "";

  return (
    <div class="pw-approval-editor">
      <div class="pw-approval-meta">{message(locale, "approval-check-guide")}</div>
      {item.operationId === null ? null : (
        <div class="pw-approval-meta">{message(locale, "approval-operation-id", { id: item.operationId })}</div>
      )}
      <Banner tone="warning" toneLabel={message(locale, "tone-warning")}>
        {message(locale, "approval-check-warning")}
      </Banner>
      {item.isDecider ? (
        <>
          <TextInput
            id={basisId}
            label={message(locale, "approval-confirm-basis")}
            value={basis}
            onValueChange={setBasis}
            multiline
            disabled={saving}
          />
          {problem === null ? null : (
            <Banner tone="warning" toneLabel={message(locale, "tone-warning")}>
              {problem === "failed"
                ? message(locale, "approval-confirm-failed")
                : message(locale, "approval-confirm-too-long")}
            </Banner>
          )}
          <div class="pw-approval-actions">
            <Button disabled={disabled} onClick={() => void confirm("sent")}>
              {message(locale, "approval-confirm-sent")}
            </Button>
            <Button variant="secondary" disabled={disabled} onClick={() => void confirm("not_sent")}>
              {message(locale, "approval-confirm-not-sent")}
            </Button>
          </div>
        </>
      ) : (
        <div class="pw-approval-label">{message(locale, "approval-confirm-by", { name: item.decider })}</div>
      )}
    </div>
  );
}
