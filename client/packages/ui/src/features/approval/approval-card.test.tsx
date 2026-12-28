import { afterEach, expect, test } from "bun:test";
import { cleanup, render, screen } from "@octanejs/testing-library";
import { message, type Locale } from "@pelway/i18n";
import { ApprovalCard, type ApprovalCardItem } from "@pelway/ui";
import { APPROVAL_ITEM } from "../../story-fixtures";

afterEach(cleanup);

/** カードを出して、上から読んだ文を返す。 */
function read(item: Partial<ApprovalCardItem>, locale: Locale = "ja"): string {
  const props = {
    locale,
    item: { ...APPROVAL_ITEM, ...item },
    onApprove: () => {},
    onRevise: async () => true,
    onShowLatest: () => {},
    onConfirmOutcome: async () => "confirmed" as const,
  };
  render(ApprovalCard, { props });
  return screen.getByRole("region").textContent;
}

// 理由は、サーバーのカードにまだ欄が無いので、部品に渡して確かめる。
test.each(["ja", "en"] as const)("理由は AI が書いたと分かる形で、全文を宛先の後、注意の前に出す（%s）", (locale) => {
  const reason = "先方の検収の時間が取れないため。\n".repeat(20);
  const text = read({ reason }, locale);
  const at = [
    `${message(locale, "ext-address-label")} ${APPROVAL_ITEM.recipient}`,
    message(locale, "approval-ai-reason") + reason,
    message(locale, "approval-route-simulated"),
    APPROVAL_ITEM.body,
  ].map((part) => text.indexOf(part));
  expect(at).not.toContain(-1);
  expect(at).toEqual(at.toSorted((left, right) => left - right));
});

test("理由が無ければ、欄ごと出さない", () => {
  expect(read({ reason: null })).not.toContain(message("ja", "approval-ai-reason"));
});

test("期限は承認待ちの間だけ、日時で出す", () => {
  const deadline = Date.UTC(2026, 11, 28, 9, 30);
  expect(read({ deadline }, "en")).toContain("Approve by: December 28, 2026 at 9:30");
  cleanup();
  expect(read({ deadline, status: "sent" }, "en")).not.toContain("Approve by");
});

test.each(["sending", "sent", "unknown"] as const)("承認の後は、承認した人と承認した本文が残る（%s）", (status) => {
  const text = read({ status });
  expect(text).toContain(message("ja", "approval-approver", { name: APPROVAL_ITEM.decider }));
  expect(text).toContain(APPROVAL_ITEM.body);
});

test("承認待ちでも送信済みでもないカードを、承認されたとは見せない", () => {
  const text = read({ status: "other" });
  expect(text).toContain(message("ja", "approval-closed"));
  expect(text).not.toContain("承認した");
});
