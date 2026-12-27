# Issue #767 の作業ログ

`client/packages/ui` の部品のカタログを Storybook で作り、ストーリーの無い部品を `mise run verify` で失敗させた。

## 決めたこと

- `@storybook/html-vite` を土台にし、描画だけを Octane に替えた。Octane の公式の例は React 用の Storybook に `OctaneCompat` で部品を載せる形だが、ADR 0014 は React を使わないと決めているので採らなかった。比較は Issue #767 のコメントにある。
- Storybook は 11.1.0 ではなく 11.0.7 にした。`client/bunfig.toml` の `minimumReleaseAge`（公開から 7 日）を満たす最新の版のため。
- ストーリーの有無の検査は `packages/ui` の中ではなく `client/test/` に置いた。部品を動的に import するので、`packages/ui` の import の向きの lint を通らない。
- `Composer` のキーの割り当ては `@pelway/core` にあり、`packages/ui` からは読めない。ストーリーではキーに何も割り当てず、送信はボタンで確かめる。
- 作業ログを新しく作らない既定（skill `implement-issue` の `references/memo.md`）から外れる。根拠は、hatai が `ready-for-agent` を付けた Issue #767 の受け入れ条件「作業ログが `docs/worklogs/issue-<この Issue の番号>.md` にある」。範囲はこのファイルだけ。
