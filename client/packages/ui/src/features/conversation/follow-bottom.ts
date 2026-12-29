/** @jsxImportSource octane */
import { useEffect, useLayoutEffect, useRef } from "octane";
import type { UIEvent } from "octane";

/** 下端からこの距離（px）までなら、下端を見ているとみなす。 */
const BOTTOM_TOLERANCE = 24;

/** スクロールする一覧を、下端を見ている間と自分が発言したときは、新しい発言に合わせて下端へ動かす。 */
export function useFollowBottom(last: { id: string; authorId: string } | undefined, viewerId: string) {
  const scrollerRef = useRef<HTMLDivElement | null>(null);
  const listRef = useRef<HTMLOListElement | null>(null);
  const isAtBottom = useRef(true);
  const lastTop = useRef(0);
  const lastHeight = useRef(0);
  const scrollToBottom = () => {
    const scroller = scrollerRef.current;
    if (scroller === null) return;
    scroller.scrollTop = scroller.scrollHeight;
    lastTop.current = scroller.scrollTop;
    lastHeight.current = scroller.scrollHeight;
  };

  useLayoutEffect(() => {
    if (last?.authorId === viewerId) isAtBottom.current = true;
    if (isAtBottom.current) scrollToBottom();
  }, [last?.id]);

  // 入力欄やカードが伸びたときと、窓の大きさが変わったときも、見ていた下端を保つ。
  useEffect(() => {
    const scroller = scrollerRef.current;
    if (scroller === null) return;
    const observer = new ResizeObserver(() => {
      if (isAtBottom.current) scrollToBottom();
      // 開いても画面に収まっていれば、スクロールの通知が来ないので、ここで追従に戻す。隠れている間は高さが 0 になるので見ない。
      else if (scroller.clientHeight > 0)
        isAtBottom.current = scroller.scrollHeight - scroller.scrollTop - scroller.clientHeight <= BOTTOM_TOLERANCE;
    });
    // 畳んだ内容を開いて下端へ動かすと、開いた人が読む初めの部分が画面の外へ出る。
    const stayWhereOpened = (event: MouseEvent) => {
      if (event.target instanceof Element && event.target.closest("summary") !== null) isAtBottom.current = false;
    };
    scroller.addEventListener("click", stayWhereOpened);
    observer.observe(scroller);
    if (listRef.current !== null) observer.observe(listRef.current);
    return () => {
      observer.disconnect();
      scroller.removeEventListener("click", stayWhereOpened);
    };
  }, []);

  const onScroll = (event: UIEvent<HTMLDivElement>) => {
    const { scrollHeight, scrollTop, clientHeight } = event.currentTarget;
    const reachesBottom = scrollHeight - scrollTop - clientHeight <= BOTTOM_TOLERANCE;
    // カードの高さが変わると、ブラウザが見えている位置を保とうとして動かす。高さが同じまま上へ動いたときだけ、読み返しとみなす。
    const isReadingBack = scrollTop < lastTop.current && scrollHeight === lastHeight.current;
    if (reachesBottom || isReadingBack) isAtBottom.current = reachesBottom;
    lastTop.current = scrollTop;
    lastHeight.current = scrollHeight;
  };
  /** 一覧の中の要素の先頭を見せる。下端まで届かない位置なら、新しい発言が来ても動かさない。 */
  const showItem = (item: HTMLElement) => {
    const scroller = scrollerRef.current;
    if (scroller === null) return;
    // scrollIntoView は外側のページまで動かし、低い窓では上のデモの印が隠れる。
    scroller.scrollTop += item.getBoundingClientRect().top - scroller.getBoundingClientRect().top;
    const { scrollHeight, scrollTop, clientHeight } = scroller;
    isAtBottom.current = scrollHeight - scrollTop - clientHeight <= BOTTOM_TOLERANCE;
    lastTop.current = scrollTop;
    lastHeight.current = scrollHeight;
  };
  return { scrollerRef, listRef, onScroll, showItem };
}
