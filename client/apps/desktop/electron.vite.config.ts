// electron-vite の設定（ADR 0014）。main・preload・画面（renderer）を別々に組み立てる。
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { defineConfig } from "electron-vite";
import { octane } from "octane/compiler/vite";
import { writeThemesCss } from "@pelway/tokens/write-themes-css";
import { devServerPort } from "./dev-server-port";

writeThemesCss(resolve(import.meta.dirname, "src/renderer/generated/tokens.css"));

export default defineConfig({
  main: {
    build: {
      // electron-vite の既定では dependencies を bundle の外に置く。main が読む @pelway の包みの公開先は拡張子の
      // 無い相対 import を持つ TypeScript で、Electron（Node）の ESM ローダーは読めない。外に残ると main は
      // app.whenReady() より前に落ちるので、preload と同じく bundle に含める。
      // electron-updater も、配布物に node_modules を入れないので、同じく含める。
      externalizeDeps: {
        exclude: ["@pelway/contracts", "@pelway/i18n", "@pelway/logging", "@pelway/user-errors", "electron-updater"],
      },
      rollupOptions: { input: { index: "src/main/index.ts" } },
    },
  },
  preload: {
    build: {
      // sandbox: true の preload は require できるモジュールが electron などに限られるので、
      // 依存（@pelway/contracts）を含めて 1 つの CJS のファイルにまとめる。
      externalizeDeps: false,
      isolatedEntries: true,
      rollupOptions: {
        input: { index: "src/preload/index.ts" },
        external: ["electron"],
        output: { format: "cjs", entryFileNames: "[name].cjs" },
      },
    },
  },
  renderer: {
    root: "src/renderer",
    // サーバーの CORS は割り当てたポートの Origin だけを許す。別のポートへ移ると、画面は出るのにつながらない。
    server: { port: devServerPort(process.env), strictPort: true },
    plugins: [octane()],
    resolve: {
      // 画面のビルドが選ぶ `browser` 条件の実装（index.dom.js）は innerHTML で文字参照を読むので、使わない実装に差し替える（ADR 0020）。
      alias: {
        "decode-named-character-reference": fileURLToPath(import.meta.resolve("decode-named-character-reference")),
      },
    },
    build: {
      rollupOptions: {
        input: {
          index: resolve(import.meta.dirname, "src/renderer/index.html"),
        },
      },
    },
  },
});
