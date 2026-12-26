/** 開いているモーダルなダイアログ。最後が最前面で、キーを受けるのもトーストを出すのも最前面だけにする。 */
const openDialogs: HTMLDialogElement[] = [];
const listeners = new Set<() => void>();
const notify = () => {
  for (const listener of listeners) listener();
};

export const topDialog = (): HTMLDialogElement | null => openDialogs.at(-1) ?? null;

export function subscribeTopDialog(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

/** 開いたダイアログを最前面に足す。戻り値を呼ぶと外す。 */
export function pushDialog(dialog: HTMLDialogElement): () => void {
  openDialogs.push(dialog);
  notify();
  return () => {
    const index = openDialogs.indexOf(dialog);
    if (index < 0) return;
    openDialogs.splice(index, 1);
    notify();
  };
}
