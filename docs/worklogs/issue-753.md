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

## 失敗の筋（round 1 の最終）

- 失敗の筋: テーマや mobile override の欠落、自己参照、複合値、`cssValue` の無視で CSS 値が壊れる
  確かめ方: `cd client && bun test packages/tokens`（6 pass、全トークン照合を含む）
- 失敗の筋: base が mobile だけの変数を参照し、ブラウザで未解決の `var()` になる
  確かめ方: 参照範囲を検査する fixture 試験と canonical JSON の全トークン試験
- 失敗の筋: 生成 CSS が renderer から読めず、UI から使えない
  確かめ方: `cd client/apps/desktop && bun run build` で `out/renderer/assets/index-f_6QqFUj.css` が `generated/tokens.css` と一致し、HTML がその asset を読むことを確認
- 失敗の筋: 正本 JSON を誤って書き換える
  確かめ方: `git diff origin/main --stat -- docs/design-system/tokens/` が空であることを確認
- 外した筋: なし。実装前の筋はすべて最終差分に関係する

## 失敗の筋の見直し（round 2）

- 追加: 参照先のテーマや platform の scope を落とした `var()` が同名変数へすり替わる。生成時に拒否し、クロステーマ参照と base→mobile 参照の fixture で確かめる
- 追加: `letterSpacingCss` を無視して代理の px 値を出す。fixture と全トークン CSS 試験で確かめる
- 追加: 全トークン試験が出力 CSS を観測せず中間表だけを見る。`generateThemesCss` の出力を selector ごとに分解して確かめる

## 失敗の筋（round 3 の最終）

- 失敗の筋: 別テーマや base→mobile の参照を名前だけの `var()` に写し、値がすり替わる
  確かめ方: 2 つの fixture で生成時エラーを確かめ、canonical JSON の全トークン試験が通ることを確認する
- 失敗の筋: 同名の mobile またはテーマ側の宣言が `var()` の参照先を cascade で隠し、指定したパスの値がすり替わる
  確かめ方: base と mobile の別名参照、global の同名衝突、展開した値の中の参照を 1 つの fixture で確かめる
- 失敗の筋: `letterSpacingCss` を無視して DTCG の代理値を出す
  確かめ方: canonical の `typography.display` が `-0.01em` になる独立した期待値で確かめる
- 失敗の筋: 中間の変数表は正しくても、出力 CSS のブロックや宣言が欠ける
  確かめ方: `generateThemesCss` の出力を selector ごとに分解し、全トークンの名前と値を照合する
- 失敗の筋: 複合値や `cssValue` の変換が欠け、生成 CSS が renderer から読めず、正本 JSON を誤って書き換える
  確かめ方: 複合値 fixture、desktop build の asset一致、`git diff origin/main --stat -- docs/design-system/tokens/` が空であることで確認する
- 外した筋: なし。round 1 の筋と round 2・round 3 の追加はすべて残す

## 実装者メモ（round 2）

対象 head: 2fd32ab68ac4fd6353946cc3126cf1eb8e336ea7

1. 詰まった箇所: `client/packages/tokens/src/generate.test.ts`: base→mobile fixture が別名変数で旧実装でも通るため、同名 override に変えた。検査は 2 つの verify が同じログへ書き、終了行を信用できなくなった。検証ログの warning から未使用 helper に気付き、最終コミットで除いた。
2. 曖昧だった文: 「nit は、`pelway-review` のレビューの nit のうち行頭に `[文書のずれ]` の印があるものだけを一緒に直し、ほかの nit は直さない」（`.agents/skills/implement-issue/SKILL.md`「Request changes のとき」）
3. 仮定と解釈: CSS cascade では global は全 scope から見え、同じ theme の base は base と mobile から見え、mobile は mobile からだけ見えると仮定した。scope を保てない参照は値へ黙って直さず生成エラーにし、`letterSpacingCss` は DTCG の代理値を上書きする明示指定と解釈した。
4. 足りなかった情報・検証手段: 実ブラウザで属性 selector の cascade を確かめる検査は無く、fixture と出力 CSS parser で確認した。verify の多重起動を防ぐ仕組みはない。
5. 改善案: `.agents/skills/implement-issue/SKILL.md`の「検査してコミットし、行数を確かめてから push する」に「verify のログは round ごとに一意のファイルへ書き、前の run の終了を確かめてから起動する」

使ったスキル: implement-issue、write-pull-request

## 実装者メモ（round 3）

対象 head: f450ee1b336dc5a2e6f174ed02ac8a5bd5a16098

1. 詰まった箇所: `client/packages/tokens/src/generate.ts`: cascade で参照先を隠す同名宣言の判定は、base・mobile・global の見え方を分けて考える必要があった。PR の行数上限に近いため、全トークン試験は正本 JSON の走査で出力 CSS と変数表の対応を確かめ、値変換の固定期待値は複合値 fixture と抜き取りに寄せた。
2. 曖昧だった文: 「`var()` にせず参照先の実値に解決するか、生成時にエラーにする」（round 2 の codex・claude レビュー）
3. 仮定と解釈: 実値に解決する方を選んだ。同名の上書きがたまたま同値でも参照関係を残さず、base・global の指定先が mobile やテーマ側の同名宣言に隠されるときは参照先を再帰的に実値へ展開すると解釈した。
4. 足りなかった情報・検証手段: 実ブラウザで属性 selector の cascade を確かめる検査は無く、fixture の出力 CSS と生成物の静的な照合で確認した。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の行数上限の扱いに「上限に近い round では、試験の観測点を保ったまま重複する helper を減らす」ことを書く。

使ったスキル: implement-issue、write-pull-request
