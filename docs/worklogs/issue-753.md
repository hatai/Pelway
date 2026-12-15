# Issue #753 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: テーマごとの変数が欠ける、または mobile の上書きが base の値で上書きされる
  確かめ方: `client/packages/tokens/src/generate.test.ts` の fixture 試験と、正本 JSON の全 leaf を走査する試験。`cd client && bun test packages/tokens` で確認する
- 失敗の筋: 参照を `var()` に写すとき、mobile 上書きが自分自身を参照して CSS 変数が無効になる
  確かめ方: fixture で `{color.dark.bg}` のような自己参照が参照先の実値に解決されることを確かめる試験
- 失敗の筋: 色の alpha、影・枠線・transition・cubic-bezier・font shorthand などの複合値が欠けたり順序を誤ったりする
  確かめ方: fixture 試験で代表値を固定し、正本 JSON の全 leaf を値まで照合する試験
- 失敗の筋: `$extensions.pelway.cssValue`（円を `50%` にする指定など）を無視して DTCG の代理値 `9999px` を出す
  確かめ方: fixture 試験と正本 JSON の全 leaf の照合
- 失敗の筋: 生成した CSS が画面の入口から読めず、`packages/ui` の部品から変数を使えない
  確かめ方: 生成スクリプトを実行して `client/apps/desktop/src/renderer/generated/tokens.css` ができること、入口の HTML がその CSS を読むこと、`client/README.md` の手順と一致することを確認する
- 失敗の筋: 正本 `docs/design-system/tokens/pelway.tokens.json` を誤って書き換える
  確かめ方: 実装後に `git diff origin/main --stat -- docs/design-system/tokens/` が空であることを確認する

## 実装者メモ（round 1）

対象 head: 534bad554a8fcb036407d135a22375426cca1052

1. 詰まった箇所: `client/apps/desktop/electron.vite.config.ts`: electron-vite が writer を Node で読み、拡張子なしの `./generate` を解決できなかった。package export 経由に分けた。手順 6 では sandbox の `/tmp` が他人所有に見えて verify-run.test.sh が止まったため、`TMPDIR=/dev/shm` で再実行した。
2. 曖昧だった文: 「作った CSS 変数の名前と値が、`pelway.tokens.json` の値と一致する（全トークン）」（Issue #753「受け入れ条件」）
3. 仮定と解釈: 「採用する方式」は空欄だが、未決事項は生成 CSS の扱いを実装担当に委ねていると読んだ。正本 JSON を読む方向は ADR 0014 と `crates/pelway-client-ui/src/theme.rs` に合わせ、`cssValue` は CSS の代理値を上書きする指定、参照は `var()`、自己参照だけ実値、alpha は `color(srgb)` と解釈した。生成 CSS はコミットせず build/dev 時に作る。
4. 足りなかった情報・検証手段: happy-dom では実 Chromium の `var()` と font shorthand の解決を確かめられないため、`electron-vite build` で asset 化と CSP 上の外部 CSS 参照を確かめた。
5. 改善案: `docs/client-ui-testing.md` の「1. 検査の入口と範囲」に「build-time asset は electron-vite build の出力でも確かめる」を足す。

使ったスキル: implement-issue、write-pull-request

## 失敗の筋（最終）

- 失敗の筋: テーマや mobile override の欠落、自己参照、複合値、`cssValue` の無視で CSS 値が壊れる
  確かめ方: `cd client && bun test packages/tokens`（6 pass、全トークン照合を含む）
- 失敗の筋: base が mobile だけの変数を参照し、ブラウザで未解決の `var()` になる
  確かめ方: 参照範囲を検査する fixture 試験と canonical JSON の全トークン試験
- 失敗の筋: 生成 CSS が renderer から読めず、UI から使えない
  確かめ方: `cd client/apps/desktop && bun run build` で `out/renderer/assets/index-f_6QqFUj.css` が `generated/tokens.css` と一致し、HTML がその asset を読むことを確認
- 失敗の筋: 正本 JSON を誤って書き換える
  確かめ方: `git diff origin/main --stat -- docs/design-system/tokens/` が空であることを確認
- 外した筋: なし。実装前の筋はすべて最終差分に関係する
