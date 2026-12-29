import "./preview.css";
import { createElement, useEffect } from "react";
import type { Decorator, Preview } from "@storybook/react-vite";
import { localeFromGlobals } from "../src/story";

const themes = ["light", "dark", "light-high-contrast", "dark-high-contrast"] as const;

document.documentElement.dataset["pwTheme"] = "light";
document.documentElement.dataset["pwPlatform"] = "desktop";

const WithCatalogGlobals: Decorator = (Story, context) => {
  const locale = localeFromGlobals(context.globals);
  const themeValue = context.globals["theme"];
  const theme = themes.find((known) => known === themeValue) ?? "light";

  useEffect(() => {
    document.documentElement.lang = locale;
    document.documentElement.dataset["pwTheme"] = theme;
    document.documentElement.dataset["pwPlatform"] = "desktop";
  }, [locale, theme]);

  const args = "locale" in context.args ? { ...context.args, locale } : context.args;
  const story = Story({ args });
  return context.parameters["layout"] === "fullscreen" ? story : createElement("main", null, story);
};

export default {
  // 言語はツールバーで切り替えるので、効かない Controls の入力を出さない。
  argTypes: { locale: { table: { disable: true } } },
  globalTypes: {
    locale: {
      name: "言語",
      description: "カタログに出す部品の言語",
      toolbar: {
        icon: "globe",
        items: [
          { value: "ja", title: "日本語" },
          { value: "en", title: "English" },
        ],
      },
    },
    theme: {
      name: "配色",
      description: "カタログに出す部品の配色",
      toolbar: {
        icon: "paintbrush",
        items: [
          { value: "light", title: "Light" },
          { value: "dark", title: "Dark" },
          { value: "light-high-contrast", title: "Light high contrast" },
          { value: "dark-high-contrast", title: "Dark high contrast" },
        ],
      },
    },
  },
  initialGlobals: { locale: "ja", theme: "light" },
  decorators: [WithCatalogGlobals],
} satisfies Preview;
