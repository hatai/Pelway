// カタログの axe 検査で許す例外の唯一の一覧。例外を足すときは、なぜ違反ではないか・直せないかを reason に書く。
// 今は例外なし。部品カタログに当てはまらない page-has-heading-one だけは検査側で外し、それ以外はここに足す。
export type AxeException = {
  /** `client/test/ui-stories.test.ts` が作るストーリー名（`<ファイル> の <export 名>`）。 */
  story: string;
  /** axe-core の rule id（例: `button-name`）。 */
  rule: string;
  /** 例外にする理由。 */
  reason: string;
};

export const axeExceptions: readonly AxeException[] = [];

export function withoutAxeExceptions<T extends { id: string }>(
  violations: readonly T[],
  story: string,
  exceptions: readonly AxeException[] = axeExceptions,
): T[] {
  const allowed = new Set(
    exceptions.filter((exception) => exception.story === story).map((exception) => exception.rule),
  );
  return violations.filter(({ id }) => !allowed.has(id));
}

export function incompleteAxeExceptions(exceptions: readonly AxeException[]): AxeException[] {
  return exceptions.filter(
    (exception) => exception.story.trim() === "" || exception.rule.trim() === "" || exception.reason.trim() === "",
  );
}
