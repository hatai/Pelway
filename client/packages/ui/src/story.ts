// ストーリーの型。Storybook に Octane 用の型が無いので、ここで決める。
import type { ElementDescriptor, OctaneNode } from "octane";
import type { Args, ComponentAnnotations, StoryAnnotations, WebRenderer } from "storybook/internal/types";

export interface OctaneRenderer extends WebRenderer {
  component: (props: this["T"]) => OctaneNode;
  storyResult: ElementDescriptor;
}

/** ストーリーのファイルの default export。`component` に、見せる部品をそのまま渡す。 */
export type StoryMeta<Props = Args> = ComponentAnnotations<OctaneRenderer, Props>;
export type Story<Props = Args> = StoryAnnotations<OctaneRenderer, Props, Partial<Props>>;
/** props の型に名前が無い部品から、props の型を取り出す。 */
export type ComponentProps<Component> = Component extends (props: infer Props) => unknown ? Props : never;
