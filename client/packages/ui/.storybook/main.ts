// Storybook の設定（使い方は client/README.md の「部品のカタログ（Storybook）」）。
import { resolve } from "node:path";
import type { StorybookConfig } from "@storybook/html-vite";
import { octane } from "octane/compiler/vite";
import { writeThemesCss } from "@pelway/tokens/write-themes-css";

writeThemesCss(resolve(import.meta.dirname, "generated/tokens.css"));

export default {
  stories: ["../src/**/*.stories.tsx"],
  // Octane 用の公式の包みは無い。素の HTML 用を土台にし、部品の描画だけを preview.tsx で差し替える。
  framework: "@storybook/html-vite",
  // 利用状況を外部へ送らない（この設定を読めないときの分は、mise.toml の環境変数が止める）。
  core: { disableTelemetry: true, disableWhatsNewNotifications: true },
  viteFinal: (config) => ({ ...config, plugins: [...(config.plugins ?? []), octane()] }),
} satisfies StorybookConfig;
