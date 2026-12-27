// ストーリーを Octane で描く。Storybook の素の HTML 用の描画を、render と renderToCanvas の 2 つで置き換える。
import { createRoot, type Root } from "octane";
import type { ArgsStoryFn, RenderContext } from "storybook/internal/types";
import type { OctaneRenderer } from "../src/story";
import "./preview.css";

document.documentElement.dataset["pwTheme"] = "light";
document.documentElement.dataset["pwPlatform"] = "desktop";

const roots = new WeakMap<HTMLElement, Root>();

export const render: ArgsStoryFn<OctaneRenderer> = (args, { component: Component }) => {
  if (Component === undefined) throw new Error("ストーリーの meta に component がありません");
  return <Component {...args} />;
};

export function renderToCanvas(
  { storyFn, showMain, forceRemount }: RenderContext<OctaneRenderer>,
  canvas: HTMLElement,
): () => void {
  const unmount = () => {
    roots.get(canvas)?.unmount();
    roots.delete(canvas);
  };
  if (forceRemount) unmount();
  // 操作パネルで props を変えたときは同じ root に描き、部品の状態を残す。
  const root = roots.get(canvas) ?? createRoot(canvas);
  roots.set(canvas, root);
  root.render(storyFn());
  showMain();
  return unmount;
}
