// カタログの axe 検査で許す例外の唯一の一覧。例外を足すときは、なぜ違反ではないか・直せないかを reason に書く。
// 今は例外なし。テスト側で rule や story を直接除外せず、必ずここに足す。
export type AxeException = {
  /** `client/test/ui-stories.test.ts` が作るストーリー名（`<ファイル> の <export 名>`）。 */
  story: string;
  /** axe-core の rule id（例: `button-name`）。 */
  rule: string;
  /** 例外にする理由。 */
  reason: string;
};

export const axeExceptions: readonly AxeException[] = [];
