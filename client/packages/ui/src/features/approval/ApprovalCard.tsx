import { message, type Locale, type MessageKey } from "@pelway/i18n";
import { Banner, Button, TextInput } from "@pelway/ui";
import { useId, useState } from "octane";

export interface ApprovalCardItem {
  id: string;
  /** この発言の後に置く。発言が一覧に無ければ最後に置く。 */
  afterMessageId: string | null;
  recipient: string;
  subject: string | null;
  body: string;
  /** 承認者の表示名。 */
  decider: string;
  /** 表示ユーザーが承認者か。違えば操作のボタンを出さない。 */
  isDecider: boolean;
  /** `other` は、承認待ちでも送信の側でもない状態。 */
  status: "awaiting" | "sending" | "sent" | "unknown" | "other";
  /** 疑似送信で送信済みになった。 */
  simulated: boolean;
  /** 見せている版を、承認することも直すこともできる。 */
  canAct: boolean;
  /** 承認の結果を待っている。 */
  checking: boolean;
  /** 見せている版は、もう承認できない。 */
  outdated: boolean;
  hasLatest: boolean;
  needsReapproval: boolean;
  problem: "cannot_check" | "refused" | null;
}

export interface ApprovalActions {
  onApprove: (id: string) => void;
  /** 直した本文がサーバーに保存されたら true。false なら書いた文を残す。 */
  onRevise: (id: string, body: string) => Promise<boolean>;
  onShowLatest: (id: string) => void;
}

export interface ApprovalCardProps extends ApprovalActions {
  locale: Locale;
  item: ApprovalCardItem;
}

/** 状態ごとの見出し。承認待ちだけは宛先を入れた問いにする。 */
const HEADINGS = {
  sending: "approval-sending",
  sent: "approval-sent",
  unknown: "approval-unknown",
  other: "approval-closed",
} as const satisfies Record<Exclude<ApprovalCardItem["status"], "awaiting">, MessageKey>;

/** メールの承認カード。見せている宛先・件名・本文が、そのまま承認の対象になる。 */
export function ApprovalCard({ locale, item, onApprove, onRevise, onShowLatest }: ApprovalCardProps) {
  const { id, recipient, subject, body, decider, isDecider, status, canAct } = item;
  const headingId = useId();
  const editorId = useId();
  /** 直している途中の本文。直していなければ null。 */
  const [draft, setDraft] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [failed, setFailed] = useState(false);
  const isAwaiting = status === "awaiting";
  const isEditing = draft !== null && isAwaiting && isDecider;

  const save = async () => {
    if (draft === null) return;
    setSaving(true);
    const saved = await onRevise(id, draft);
    setSaving(false);
    setFailed(!saved);
    if (saved) setDraft(null);
  };
  const stopEditing = () => {
    setDraft(null);
    setFailed(false);
  };
  // 書いていた文は古い版をもとにしている。残すと、最新の版への変更を気づかずに上書きできてしまう。
  const showLatest = (cardId: string) => {
    stopEditing();
    onShowLatest(cardId);
  };

  return (
    <section class="pw-approval" aria-labelledby={headingId}>
      <div class="pw-approval-label">
        {isAwaiting ? message(locale, "ext-card-label", { name: decider }) : message(locale, "approval-label")}
      </div>
      <h2 class="pw-approval-title" id={headingId}>
        {isAwaiting ? message(locale, "ext-card-question", { address: recipient }) : message(locale, HEADINGS[status])}
      </h2>
      <div class="pw-approval-mail">
        <div class="pw-approval-meta">
          {message(locale, "ext-address-label")} {recipient}
        </div>
        {subject === null ? null : (
          <div class="pw-approval-meta">
            {message(locale, "ext-subject-label")} {subject}
          </div>
        )}
        <div class="pw-approval-body">{body}</div>
      </div>
      {item.simulated ? <div class="pw-approval-label">{message(locale, "approval-simulated")}</div> : null}
      <Notice locale={locale} item={item} onShowLatest={showLatest} />
      {isEditing ? (
        <div class="pw-approval-editor">
          <TextInput
            id={editorId}
            label={message(locale, "approval-revise-label")}
            value={draft}
            onValueChange={setDraft}
            multiline
            disabled={saving}
          />
          {failed ? (
            <Banner tone="warning" toneLabel={message(locale, "tone-warning")}>
              {message(locale, "approval-revise-failed")}
            </Banner>
          ) : null}
          <div class="pw-approval-actions">
            <Button disabled={!canAct || draft.trim() === "" || draft === body} onClick={() => void save()}>
              {message(locale, "approval-revise-save")}
            </Button>
            <Button variant="secondary" disabled={saving} onClick={stopEditing}>
              {message(locale, "approval-revise-cancel")}
            </Button>
          </div>
        </div>
      ) : null}
      {isAwaiting && isDecider && !isEditing ? (
        <div class="pw-approval-actions">
          <Button disabled={!canAct} onClick={() => onApprove(id)}>
            {message(locale, "ext-send")}
          </Button>
          <Button variant="secondary" disabled={!canAct} onClick={() => setDraft(body)}>
            {message(locale, "ext-fix")}
          </Button>
          <span class="pw-approval-label">{message(locale, "ext-lock-note", { name: decider })}</span>
        </div>
      ) : null}
    </section>
  );
}

/** 今の版の承認について、利用者が知るべきことを 1 つだけ出す。 */
function Notice({ locale, item, onShowLatest }: Pick<ApprovalCardProps, "locale" | "item" | "onShowLatest">) {
  if (item.status !== "awaiting") return null;
  if (item.checking) return <Banner tone="info">{message(locale, "approval-checking")}</Banner>;
  const key: MessageKey | null = item.outdated
    ? "approval-outdated"
    : item.problem === "cannot_check"
      ? "approval-cannot-check"
      : item.problem === "refused"
        ? "approval-refused"
        : item.needsReapproval
          ? "approval-reapproval"
          : null;
  if (key === null) return null;
  return (
    <Banner tone="warning" toneLabel={message(locale, "tone-warning")}>
      <div>{message(locale, key)}</div>
      {item.outdated && item.hasLatest ? (
        <Button variant="secondary" onClick={() => onShowLatest(item.id)}>
          {message(locale, "approval-show-latest")}
        </Button>
      ) : null}
    </Banner>
  );
}
