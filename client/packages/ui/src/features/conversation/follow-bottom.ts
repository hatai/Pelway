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
  const scrollToBottom = () => {
    const scroller = scrollerRef.current;
    if (scroller === null) return;
    scroller.scrollTop = scroller.scrollHeight;
    lastTop.current = scroller.scrollTop;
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
    });
    observer.observe(scroller);
    if (listRef.current !== null) observer.observe(listRef.current);
    return () => observer.disconnect();
  }, []);

  const onScroll = (event: UIEvent<HTMLDivElement>) => {
    const { scrollHeight, scrollTop, clientHeight } = event.currentTarget;
    const reachesBottom = scrollHeight - scrollTop - clientHeight <= BOTTOM_TOLERANCE;
    // カードが伸びると、ブラウザが見えている位置を保とうとして下へ動かす。上へ動いたときだけ、読み返しとみなす。
    if (reachesBottom || scrollTop < lastTop.current) isAtBottom.current = reachesBottom;
    lastTop.current = scrollTop;
  };
  return { scrollerRef, listRef, onScroll };
}
