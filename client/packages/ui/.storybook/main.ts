// Storybook の設定（使い方は client/README.md の「部品のカタログ（Storybook）」）。
import { resolve } from "node:path";
import type { StorybookConfig } from "@storybook/react-vite";
import { octane } from "octane/compiler/vite";
import react from "@vitejs/plugin-react";
import { writeThemesCss } from "@pelway/tokens/write-themes-css";

writeThemesCss(resolve(import.meta.dirname, "generated/tokens.css"));

export default {
  stories: ["../src/**/*.stories.tsx"],
  // Octane の公式の例と同じく、React 用の Storybook に Octane の部品を載せる（src/story.tsx の asReact）。
  framework: "@storybook/react-vite",
  // 利用状況を外部へ送らない（この設定を読めないときの分は、mise.toml の環境変数が止める）。
  core: { disableTelemetry: true, disableWhatsNewNotifications: true },
  // React の部品の型を読む道具。Octane の部品の props は読めない。
  typescript: { reactDocgen: false },
  // Octane のコンパイラを先に置く。@jsxImportSource octane と書いたファイルだけを Octane が、残りを React が変換する。
  viteFinal: (config) => ({
    ...config,
    plugins: [octane({ requireDirective: true }), react(), ...(config.plugins ?? [])],
  }),
} satisfies StorybookConfig;
