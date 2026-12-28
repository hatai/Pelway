// 承認カードごとの引き継ぎ欄を持つ。中身はサーバーが組み立てたものをそのまま見せ、ここは担当変更の途中と失敗だけを足す。
// 通信はしない（`live.ts` が行う）。
import type { AssigneeChange, CardId, ChangeAssigneeRequest, Handover, MemberId } from "@pelway/contracts";

/** `refused` はサーバーが断った。`cannot_check` は、変わったかどうかが分からない。 */
export type AssigneeProblem = "refused" | "cannot_check";

export interface HandoverView {
  readonly handover: Handover;
  /** 担当変更を送り、結果を待っている。 */
  readonly changing: boolean;
  /** 最後の担当変更ができなかった理由と、その操作をした人。 */
  readonly problem: { readonly kind: AssigneeProblem; readonly operatorId: MemberId } | null;
}

export class HandoverDesk {
  #views = new Map<CardId, HandoverView>();

  views(): HandoverView[] {
    return [...this.#views.values()];
  }

  /** サーバーから取り直した引き継ぎ欄に合わせる。一覧に無いものは消す。 */
  sync(handovers: readonly Handover[]): void {
    this.#views = new Map(
      handovers.map((handover) => {
        const last = this.#views.get(handover.card_id);
        const isChanged = last !== undefined && last.handover.assignee !== handover.assignee;
        // 分からなかった結果は、担当が変わったのを見れば分かる。断られた理由は、変わった後の担当と並べて読めるように残す。
        const isSettled = isChanged && last.problem?.kind === "cannot_check";
        const problem = isSettled ? null : (last?.problem ?? null);
        return [handover.card_id, { handover, changing: last?.changing ?? false, problem }];
      }),
    );
  }

  /** 担当変更を始める。結果を待つ間と、操作する人が今の担当でないときは null。 */
  start(cardId: CardId, to: MemberId, operatorId: MemberId): ChangeAssigneeRequest | null {
    const view = this.#views.get(cardId);
    if (view === undefined || view.changing || view.handover.assignee !== operatorId || to === operatorId) return null;
    this.#views.set(cardId, { ...view, changing: true, problem: null });
    return { card_id: cardId, to };
  }

  finish(
    { card_id: cardId, to }: ChangeAssigneeRequest,
    operatorId: MemberId,
    result: AssigneeChange | AssigneeProblem,
  ): void {
    const view = this.#views.get(cardId);
    if (view === undefined) return;
    if (typeof result === "string") {
      // 結果を待つ間の取り直しで、頼んだ人が担当だと分かっていれば、知らせることは無い。
      const isDone = result === "cannot_check" && view.handover.assignee === to;
      this.#views.set(cardId, { ...view, changing: false, problem: isDone ? null : { kind: result, operatorId } });
      return;
    }
    const { handover } = view;
    const assignee_changes = [...handover.assignee_changes, result];
    this.#views.set(cardId, {
      handover: { ...handover, assignee: result.to, assignee_changes },
      changing: false,
      problem: null,
    });
  }
}
