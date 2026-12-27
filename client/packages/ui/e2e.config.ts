// 部品の画像の比較（VRT）の設定。使い方は client/README.md の「部品の画像の比較（VRT）」にある。
import { web } from "@e2e-dev/web";
import type { E2EConfig } from "e2e";

// 文字の描き方が OS ごとに違うので、基準の画像は Linux の分だけを持つ。
if (process.platform !== "linux") {
  throw new Error("部品の画像の比較は Linux（Ubuntu）でだけ動きます。Windows では WSL の中で動かしてください");
}

/**
 * e2e のコマンドが読み、コードからは型だけを import する。knip に、使っていない export と数えさせない。
 * @public
 */
export default {
  tests: "vrt/**/*.e2e.ts",
  targets: [
    {
      name: "chromium",
      // 画像が、撮った機械の言語・時刻帯・配色・動きの設定で変わらないようにする。
      engine: web({
        viewport: { width: 1000, height: 700 },
        locale: "ja-JP",
        timezoneId: "Asia/Tokyo",
        colorScheme: "light",
        reducedMotion: "reduce",
      }),
      // web() は URL を必須にする。開く URL は vrt/stories.e2e.ts が渡す。
      app: { url: "http://127.0.0.1" },
    },
  ],
  fullyParallel: true,
  workers: 4,
  // 不安定な画像を隠さないため、どこでもやり直さない。
  retries: 0,
} as const satisfies E2EConfig;
