// e2e（https://e2e.com ）の設定。ビルドしたアプリ（out/）を Electron で起動し、同じ画面をブラウザでも開いて確かめる。
// 動かし方は docs/client-ui-testing.md の「画面の E2E」にある。
import { electron } from "@e2e-dev/electron";
import { web } from "@e2e-dev/web";
import type { E2EConfig } from "e2e";

// web() は URL を必須にする。実際のポートは試験ごとに変わるので、開く URL は e2e/fixtures.ts が渡す。
const browserApp = { url: "http://127.0.0.1" } as const;

/**
 * e2e のコマンドが読み、コードからは型だけを import する。knip（使っていないコードの検査）に、使っていない export と数えさせない。
 * @public
 */
export default {
  tests: "e2e/**/*.e2e.ts",
  targets: [
    {
      name: "electron",
      // 試験は画面の文言で要素を探すので、起動した OS の言語に左右されないように固定する。
      // PELWAY_CLIENT_DEBUG は、道具がアプリを動かすパイプをアプリに閉じさせないため（src/main/debug-port.ts）。
      engine: electron({ env: { PELWAY_UI_LOCALE: "ja", PELWAY_CLIENT_DEBUG: "pipe" } }),
      app: { appPath: "." },
    },
    // ブラウザの画面は navigator.language で言語を決める。
    { name: "chromium", engine: web({ browser: "chromium", locale: "ja-JP" }), app: browserApp },
    { name: "firefox", engine: web({ browser: "firefox", locale: "ja-JP" }), app: browserApp },
    { name: "webkit", engine: web({ browser: "webkit", locale: "ja-JP" }), app: browserApp },
  ],
  // 既定では CI だけ 1 回やり直して合格にする。不安定な試験を隠さないため、どこでもやり直さない。
  retries: 0,
  actionTimeout: 10_000,
} as const satisfies E2EConfig;
