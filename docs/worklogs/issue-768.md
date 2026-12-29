# Issue #768 の作業ログ

`client/packages/ui` のカタログで言語と配色を切り替えられるようにし、全ストーリーを axe-core（アクセシビリティ検査のライブラリ）で調べる検査を `mise run verify` に入れた。

## 決めたこと

- カタログの言語と配色は、Storybook のツールバーのグローバル値にした。ストーリーが `locale` の初期値を持っていても、decorator（全ストーリーに共通する包み）がツールバーの値を渡す。`locale` を Controls から変えても効かなくなるため、Controls には出さない。decorator と `play` は同じ関数でツールバーの言語を読み、部品の表示と操作に使う名前がずれないようにする。
- テーマは `data-pw-theme`、言語は `<html lang>` に出す。値が無いときと知らない値のときは、日本語と Light に戻す。
- axe は Storybook の portable stories（ストーリーをテストから実行する仕組み）で全ストーリーを描き、`play` が終わった後に実行する。これは、カタログに出る見た目と同じ decorator・loader・play を検査に使うためである。
- Storybook が Octane 部品を載せるために入れる `display: contents` の host は、製品の DOM には無い。axe には host を外した複製を見せる。これは、製品では `<li>` が `<ol>` の直接の子になる構造を、テスト用の橋が壊して見せてしまうためである。
- `region` 違反への対応として、全画面のストーリー以外を `<main>` に入れる。全画面のストーリーは、画面そのものが landmark（支援技術が飛べる領域）を持つ。
- `MessageRow` は発言一覧の 1 件なので、ストーリーでも `<ol>` の中に置く。違反を例外にせず、使われる構造に合わせた。
- 言語だけが違うストーリーは残さない。ツールバーがその役割を持つため、英語固定のストーリーは既定の日本語と重複する。代わりに、ツールバーの切り替えをテストと画面で確かめる。
- axe の例外は `client/test/axe-exceptions.ts` だけに置く。今は 0 件である。

## 既存実装との比較

- nightly-labs/openbot は、カタログのツールバーで言語と配色を切り替え、Storybook の a11y パネルを `test: "error"` にする。CI ではビルドだけが走り、axe の結果で自動的に失敗しない。Pelway は切り替えの考え方だけを採り、検査はテストの中で実行する。
- fluent-connect-sdk は、Vitest から portable stories でストーリーを描き、axe-core を実行する。例外には理由を求め、検査が実際に落ちることを probe（わざと違反を入れる確認用のストーリー）で確かめている。Pelway は portable stories と理由付き例外の考え方を採る。probe を恒久的なストーリーとして残す代わりに、実装時に一時的な悪い変更で確かめる。
- uswds は、Storybook の test-runner から実ブラウザのページに axe を注入して実行する。実ブラウザのレイアウトまで見られる一方、Pelway の `mise run verify` に既にある happy-dom の試験とは起動の重さと対象が違う。今回は `verify` で速く落ちることを優先し、実ブラウザでの検査は VRT と実機確認に残す。

## 失敗の筋（実装前）

- 失敗の筋: ツールバーの値がストーリーに届かず、ストーリーに書いた `locale` が残る
  確かめ方: `client/test/ui-stories.test.ts` の「カタログの言語と配色をツールバーで切り替えられる」
- 失敗の筋: ストーリーが landmark を持たず、axe の `region` で落ちる
  確かめ方: 全ストーリーを対象にする axe の試験。最初の実行で `region` 違反として再現した
- 失敗の筋: Storybook と React の橋が入れる host のせいで、製品では正しい `<ol>` と `<li>` の構造が `list`・`listitem` 違反に見える
  確かめ方: 製品に近い DOM の複製で axe を実行する試験
- 失敗の筋: `play` を待たずに axe を実行し、操作後の状態を見ない
  確かめ方: portable stories の `run()` を使い、`play` まで終わった DOM を検査する
- 失敗の筋: ツールバーを English にすると部品は英語になるのに、`play` は日本語の名前で要素を探して操作後の状態へ進めない
  確かめ方: 全ストーリーを `locale: "en"` で実行する試験
- 失敗の筋: happy-dom では計算できない検査が `incomplete` になり、それを失敗にすると環境依存で落ちる
  確かめ方: `violations` だけを失敗にする。`incomplete` は実機や実ブラウザの検査に残す
- 失敗の筋: axe の例外がテストのあちこちに散らばり、理由を見失う
  確かめ方: `client/test/axe-exceptions.ts` だけを読む試験

## 検査の記録

- 実装前の赤: `preview.ts` に default export が無く、`client/test/ui-stories.test.ts` が失敗した。
- 途中の赤: 全ストーリーの axe 実行で `region`、`listitem`、`list` が出た。landmark とストーリーの構造を直した。
- 悪い変更の確認: `DemoBanner` に `aria-label` とテキストの無い `<button type="button"></button>` を一時的に足し、`cd client && bun test test/ui-stories.test.ts --reporter=dot --retry=0 -t 'DemoBanner'` が exit 1 になった。2 件のストーリーで `button-name (critical): button` が出た。確認後に元へ戻した。
- 実装後の対象テスト: `cd client && bun test test/ui-stories.test.ts --reporter=dot --retry=0` は exit 0、267 件合格・0 件失敗だった。件数は、言語だけが違うストーリーを外し、例外が 0 件であることの検査を分けた後の数である。
- レビュー 1 回目の赤: 全ストーリーを `locale: "en"` で実行する試験を足すと 13 件が失敗し、レビューで指摘された 13 件と一致した。`play` が参照する表示名をツールバーの言語で引くように直した。
- レビュー修正後の対象テスト: 同じコマンドは exit 0、396 件合格・0 件失敗。English での実行を加えたため、全ストーリーの描画・English での実行・axe の 3 組になった。
- 画面の確認: Storybook を Chromium で開き、ツールバーで English と Dark high contrast を選ぶと、iframe の `<html>` が `lang="en"` と `data-pw-theme="dark-high-contrast"` になった。日本語の 4 テーマと English の画面を画像に残した。
- VRT: `mise run client:vrt -- -u` は exit 0、131 件合格。`MessageRow` の 3 件は `<ol>` の正しい余白を映すように基準を撮り直した。続けて `mise run client:vrt -- --grep features-conversation-messagerow --repeat-each 5` は exit 0、15 件合格で、撮り直した画像が毎回一致した。
- レビュー修正後の `mise run verify` は exit 0。`mise run doc-claims` も exit 0 で、出た 15 件はコードと照合した。

## 残る限界

- happy-dom の axe は DOM と ARIA の静的な違反を見る。実機の色の見え方、読み上げの順序、フォーカス移動は分からない。実機の読み上げは Issue #750 の対象である。
- ストーリーに無い状態は axe の対象に出ない。状態ごとのストーリーがそろっていることはレビューで見る。

## 作業ログを置く根拠

実装者メモだけにする既定から外れ、このファイルを置く。根拠は、hatai が `ready-for-agent` を付けた Issue #768 の受け入れ条件「作業ログが `docs/worklogs/issue-<この Issue の番号>.md` にある」である。範囲はこのファイルだけである。
