# Issue #767 の作業ログ

`client/packages/ui` の部品のカタログを Storybook で作り、ストーリーの無い部品を `mise run verify` で失敗させた。

## 決めたこと

- Octane の公式の例と同じく、React 用の Storybook に `OctaneCompat` で部品を載せた。`@storybook/html-vite` の描画だけを Octane に替える形も試して動いたが、描画のつなぎを自分たちで保守することになる。hatai が公式の例の形を選んだ。ADR 0014 の「React を使わない」には、開発用のカタログだけの例外を足した。
- 部品のファイルに `@jsxImportSource octane` の印を付けた。Storybook の中で Octane と React のコンパイラを使い分けるために、Octane の `requireDirective` が求める。
- Storybook は 11.1.0 ではなく 11.0.7 にした。`client/bunfig.toml` の `minimumReleaseAge`（公開から 7 日）を満たす最新の版のため。
- ストーリーの有無の検査は `packages/ui` の中ではなく `client/test/` に置いた。部品を動的に import するので、`packages/ui` の import の向きの lint を通らない。
- `Composer` のキーの割り当ては `@pelway/core` にあり、`packages/ui` からは読めない。ストーリーではキーに何も割り当てず、送信はボタンで確かめる。
- 作業ログを新しく作らない既定（skill `implement-issue` の `references/memo.md`）から外れる。根拠は、hatai が `ready-for-agent` を付けた Issue #767 の受け入れ条件「作業ログが `docs/worklogs/issue-<この Issue の番号>.md` にある」。範囲はこのファイルだけ。
