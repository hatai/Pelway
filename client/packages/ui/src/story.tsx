/** @jsxImportSource react */
// ストーリーは React 用の Storybook が描く。Octane の部品は asReact で包んで渡す（ADR 0014 の、Storybook だけの例外）。
import type { Meta, StoryObj } from "@storybook/react-vite";
import { OctaneCompat, type OctaneHostedComponent } from "octane/react";
import type { ComponentType } from "react";

/** ストーリーのファイルの default export。`component` には、見せる部品を `asReact` で包んで渡す。 */
export type StoryMeta<Props> = Meta<ComponentType<Props>>;
export type Story<Props> = StoryObj<ComponentType<Props>>;

/** Octane の部品を React の部品にする。もとの部品は `hosted` に残し、ストーリーの有無の検査が読む。 */
export function asReact<Props extends object>(hosted: OctaneHostedComponent<Props>) {
  const Hosted = (props: Props) => <OctaneCompat component={hosted} props={props} />;
  return Object.assign(Hosted, { hosted });
}

/** props の型に名前が無い部品から、props の型を取り出す。 */
export type ComponentProps<Component> = Component extends (props: infer Props) => unknown ? Props : never;
