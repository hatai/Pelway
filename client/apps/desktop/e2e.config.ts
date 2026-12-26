// e2e（https://e2e.com ）の設定。ビルドしたアプリ（out/）を Electron で起動して確かめる。
// 動かし方は docs/client-ui-testing.md の「Electron の E2E」にある。
import { electron } from "@e2e-dev/electron";
import type { E2EConfig } from "e2e";

/**
 * e2e のコマンドが読み、コードからは import しない。knip（使っていないコードの検査）の対象から外す。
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
  ],
  // 既定では CI だけ 1 回やり直して合格にする。不安定な試験を隠さないため、どこでもやり直さない。
  retries: 0,
  actionTimeout: 10_000,
} satisfies E2EConfig;
