# Issue #754 の作業ログ

## 分割に伴う範囲の整理

この作業ログは Issue 全体の記録とする。PR A はカタログ・画面反映・`lang`・`PELWAY_UI_LOCALE`・表示確認手順を対象とし、共有 parser・`client/scripts/ui-text-check.ts`・その試験・`client:verify` への組み込みは PR B-1、`client/scripts/i18n-check.ts`・その試験・カタログの変更は PR B-2 の対象である。round 1 と round 2 の記録には分割前の一体実装の内容が残るため、検査スクリプトに関わる筋は PR B-1・B-2 で確かめる。

## 失敗の筋（実装前）

- 失敗の筋: ja と en でキーの集合やプレースホルダがずれると、片方の言語で文言か変数が欠ける
  確かめ方: `client/packages/i18n/src/index.test.ts` のキー集合とプレースホルダの検査を `cd client && bun test packages/i18n` で実行する
- 失敗の筋: Slint 版の画面で使うキーや文言の写し漏れ・写し誤りがあると、Electron 版へ移せない
  確かめ方: `client/packages/i18n/src/slint-migration.test.ts` で `crates/pelway-client-ui/src/i18n.rs` の `USED_KEYS` と `crates/pelway-client-ui/i18n/{ja,en}/main.ftl` の値を照合する
- 失敗の筋: 画面の入口が `client/packages/i18n` を通らず文言を直書きすると、文言の一元管理が崩れる
  確かめ方: `client/apps/desktop/src/renderer/App.test.tsx` で表示文言を確かめ、`git grep -n 'Electron と Octane の土台' client/apps` が空であることを確かめる
- 失敗の筋: 重複キー・片方の言語だけのキー・プレースホルダの食い違い・未使用キーを検査が見逃す
  確かめ方: `client/scripts/i18n-check.test.ts` のわざと壊した fixture に対する失敗を `cd client && bun test scripts/i18n-check.test.ts` で確かめる
- 失敗の筋: JSX のべた書きの文言や文字列の `aria-label` が残り、翻訳されない表示が出る
  確かめ方: `client/scripts/ui-text-check.test.ts` のわざと壊した fixture に対する失敗を `cd client && bun test scripts/ui-text-check.test.ts` で確かめる
- 失敗の筋: 全言語での文字の切れ・はみ出しを確かめる手順が無く、長い英語文言で画面を壊す
  確かめ方: 自動化は happy-dom では実レイアウトを扱えないため、`client/README.md` の手動確認手順をレビューで読む（テストにはしない）
- 失敗の筋: `client` の検査が `mise run verify` から外れ、文言と lint の検査だけ壊れる
  確かめ方: `mise.toml` の `client:verify` に検査コマンドを足し、`mise run verify` の終了コードを確かめる

## 失敗の筋（最終）

- 失敗の筋: ja と en でキーの集合やプレースホルダがずれると、片方の言語で文言か変数が欠ける
  確かめ方: `cd client && bun test packages/i18n`。`packages/i18n/src/index.test.ts` がキー集合・変数代入・初期言語を確かめる
- 失敗の筋: Slint 版の画面で使うキーや文言の写し漏れ・写し誤りがあると、Electron 版へ移せない
  確かめ方: `packages/i18n/src/slint-migration.test.ts` が `USED_KEYS` と ftl の値を ja・en とも照合する
- 失敗の筋: 画面の入口が `client/packages/i18n` を通らず文言を直書きすると、文言の一元管理が崩れる
  確かめ方: `apps/desktop/src/renderer/App.test.tsx` が ja・en の表示を確かめ、`git grep -n 'Electron と Octane の土台' client/apps` が空であることを確かめる
- 失敗の筋: 重複キー・片方の言語だけのキー・プレースホルダの食い違い・未使用キーを検査が見逃す
  確かめ方: `scripts/i18n-check.test.ts` の壊した fixture と、`messages.ts` を一時的に壊して `bun scripts/i18n-check.ts` が exit 1 になる出力で確かめる
- 失敗の筋: JSX のべた書きの文言や文字列の `aria-label` が残り、翻訳されない表示が出る
  確かめ方: `scripts/ui-text-check.test.ts` の壊した fixture と、一時ファイルを足して `bun scripts/ui-text-check.ts` が exit 1 になる出力で確かめる
- 失敗の筋: 全言語での文字の切れ・はみ出しを確かめる手順が無く、長い英語文言で画面を壊す
  確かめ方: 自動化は happy-dom では実レイアウトを扱えないため、`client/README.md` の「言語ごとの表示確認」をレビューで読む。開発版限定の `PELWAY_UI_LOCALE` は `dev-locale.test.ts` が確かめる
- 失敗の筋: `client` の文言検査が `mise run verify` から外れ、文言と lint の検査だけ壊れる
  確かめ方: `mise.toml` の `client:verify` が `i18n-check`・`ui-text-check` を実行し、ルートの `mise run verify` が exit 0 で終わることを確かめる

## 実装者メモ（round 1）

対象 head: 184daa3bbc02f765d0ff2c40bd7593f969c3f943

1. 詰まった箇所: 手順 6: 最初の `mise run verify` はディスク満杯で停止条件に当たり、濱田さんの判断で `target/` が消えて空きが戻ったあと再開した。この sandbox では `/tmp` の所有者が `nobody` で `verify-run.test.sh` が環境起因で落ちるため、最終確認は `/dev/shm` の一時ディレクトリを `TMPDIR` にして行った（`docs/worklogs/issue-1080.md` と同じ切り分け）。`dev-locale.ts` は type-ratchet の `noPropertyAccessFromIndexSignature` に合わせてブラケット参照にした。
2. 曖昧だった文: 「ftl をそのまま読むか、TS に移すか。実装担当が 2 つを比べて選び、理由を PR 本文に書く。」（Issue #754「未決事項」）
3. 仮定と解釈: 現行の ftl は単一行で単純な変数だけなので TS へ移す方針で実装した。言語切替 UI は対象外だが、手動確認のための開発版限定 `PELWAY_UI_LOCALE` は範囲内と解釈した。ADR 0014 の依存の向きに合わせ、renderer は `@pelway/i18n` を直接読まず `packages/ui` の `FoundationGreeting` 経由にした。未使用キーの判定では Slint の `USED_KEYS` も使用とみなした。
4. 足りなかった情報・検証手段: 実レイアウトを計る Electron E2E はまだ無く、happy-dom ではクリップを判定できないため `client/README.md` の手動手順にした。
5. 改善案: `docs/client-ui-testing.md` の「5. この文書の試験で確かめられないもの」に「#762 の E2E 後は言語ごとのクリップ確認を自動化する」を足す。

使ったスキル: implement-issue、write-pull-request、tdd（seam: パッケージ境界と検査スクリプト）、`.agents/skills/diagnosing-bugs`（verify 失敗の切り分け）

## 失敗の筋の見直し（round 2）

- 失敗の筋: 表示する言語と描画の根の `lang` がずれると、スクリーンリーダーが英語の文言を日本語の音声で読む
  確かめ方: `packages/ui/src/FoundationGreeting.test.tsx` と `apps/desktop/src/renderer/App.test.tsx` で ja・en それぞれの表示文言と `lang` の一致を確かめる
- 失敗の筋: カタログキーと同じ文字列の `id`・`aria-labelledby` があるだけで未使用キーの検査を通り、実際には参照されないキーが残る
  確かめ方: `scripts/i18n-check.test.ts` で `message(locale, key)` の参照だけを数えることを確かめる
- 失敗の筋: 括弧や条件式で文字列を包むと JSX 文言検査をすり抜け、翻訳されない表示が残る
  確かめ方: `scripts/ui-text-check.test.ts` で括弧と条件式の両枝を失敗にすることを確かめる
- 失敗の筋: テストに表示文言を重複して書くと、受け入れ条件の `git grep -n 'Electron と Octane の土台' client/apps` が空にならない
  確かめ方: `apps/desktop/src/renderer/App.test.tsx` が `packages/ui` 経由の文言取得を使い、同じ grep が空であることを確かめる

## 失敗の筋（round 2 の最終）

- 失敗の筋: ja と en でキーの集合やプレースホルダがずれると、片方の言語で文言か変数が欠ける
  確かめ方: `cd client && bun test packages/i18n`。`packages/i18n/src/index.test.ts` がキー集合・変数代入・初期言語を確かめる
- 失敗の筋: Slint 版の画面で使うキーや文言の写し漏れ・写し誤りがあると、Electron 版へ移せない
  確かめ方: `packages/i18n/src/slint-migration.test.ts` が `USED_KEYS` と ftl の値を ja・en とも照合する
- 失敗の筋: 表示する言語と描画の根の `lang` がずれると、スクリーンリーダーが英語の文言を日本語の音声で読む
  確かめ方: `packages/ui/src/FoundationGreeting.test.tsx` と `apps/desktop/src/renderer/App.test.tsx` が ja・en それぞれで表示文言と描画の根の `lang` の一致を確かめる
- 失敗の筋: 画面の入口が `client/packages/i18n` を通らず文言を直書きすると、文言の一元管理が崩れる
  確かめ方: `apps/desktop/src/renderer/App.test.tsx` が `packages/ui` 経由の文言取得と表示を確かめ、`git grep -n 'Electron と Octane の土台' client/apps` が空であることを確かめる
- 失敗の筋: カタログキーと同じ文字列の `id`・`aria-labelledby` があるだけで未使用キーの検査を通り、実際には参照されないキーが残る
  確かめ方: `scripts/i18n-check.test.ts` が同名の識別子だけでは使用に数えず、`message(locale, key)` の参照だけを数えることを確かめる
- 失敗の筋: 括弧や条件式で文字列を包むと JSX 文言検査をすり抜け、翻訳されない表示が残る
  確かめ方: `scripts/ui-text-check.test.ts` が括弧で包んだ文字列と条件式の両枝を失敗にすることを確かめる
- 失敗の筋: 重複キー・片方の言語だけのキー・プレースホルダの食い違い・未使用キーを検査が見逃す
  確かめ方: `scripts/i18n-check.test.ts` の壊した fixture と、`messages.ts` を一時的に壊して `bun scripts/i18n-check.ts` が exit 1 になる出力で確かめる
- 失敗の筋: JSX のべた書きの文言や文字列の `aria-label` が残り、翻訳されない表示が出る
  確かめ方: `scripts/ui-text-check.test.ts` の壊した fixture と、一時ファイルを足して `bun scripts/ui-text-check.ts` が exit 1 になる出力で確かめる
- 失敗の筋: 全言語での文字の切れ・はみ出しを確かめる手順が無く、長い英語文言で画面を壊す
  確かめ方: 自動化は happy-dom では実レイアウトを扱えないため、`client/README.md` の「言語ごとの表示確認」をレビューで読む。開発版限定の `PELWAY_UI_LOCALE` は `dev-locale.test.ts` が確かめる
- 失敗の筋: `client` の文言検査が `mise run verify` から外れ、文言と lint の検査だけ壊れる
  確かめ方: `mise.toml` の `client:verify` が `i18n-check`・`ui-text-check` を実行し、ルートの `mise run verify` が exit 0 で終わることを確かめる

## 実装者メモ（round 2）

対象 head: cc7c02b54068b65f45d85b16674b2eafa7d1b0ee

1. 詰まった箇所: 手順 6: 一体実装は +928 / -21 で上限超過。分割後の既存 PR の扱いに手順書の決まりが無かったため、履歴を書き換えずレビュー履歴を残す方針で PR #1175 を PR A に使い、B 相当のファイルは通常コミットで最終差分から外した。round 2 の失敗の筋の見直しが後置きになったため同じ round で補った。
2. 曖昧だった文: 「既存の PR #1175 をどう扱うか（PR A に作り直すか、#1175 を PR A にするか）は手順書に従い、手順書に決まりがなければ実装担当の判断に任せる。」（Issue #754 の split-plan コメント）
3. 仮定と解釈: 作業ログは PR ごとではなく Issue 全体の記録と解釈し、検査スクリプトの筋は PR B で確かめる注記を置いた。round の番号は分割した PR 間で通しで数える。
4. 足りなかった情報・検証手段: 分割後の実装者メモの round の数え方と、履歴に一体実装が残る PR のレビューへの示し方の決まりが無かった。
5. 改善案: `docs/agents/implement-issue-details.md` の「手順 6 の詳細」に「分割で既存 PR を親 PR に使うときは、最終差分と作業ログで範囲を示し、round は Issue の作業ログで通しで数える」を足す。

使ったスキル: implement-issue、write-pull-request

## PR B の検査の確認（round 3）

対象 head: 571a158f6767dbc9c4264b7519375669548c7389

- `client/packages/i18n/src/messages.ts` の en から `rail-today` を一時的に消すと、`bun scripts/i18n-check.ts` は exit 1 で `en に無いキー: rail-today` を出した。戻すと exit 0 だった。
- `client/apps/desktop/src/renderer/HardcodedUiTextProof.tsx` に `<button aria-label="送信">送信</button>` を一時的に足すと、`bun scripts/ui-text-check.ts` は exit 1 で `jsx-attribute のべた書き: 送信` と `jsx-text のべた書き: 送信` を出した。消すと exit 0 だった。
- `mise run client:verify` は 2 つの検査を実行し、`83 pass`・`0 fail`・`317 expect() calls`・`Ran 83 tests across 15 files` で exit 0 だった。

## 実装者メモ（round 3）

対象 head: 571a158f6767dbc9c4264b7519375669548c7389

1. 詰まった箇所: 手順 6: 積み上げ PR の初回 push では `branch.agent/754-client-i18n-checks.gh-merge-base` が未設定で、`origin/main` 基準では親 PR 込みの +955 / -21 になる。`agent-gh` は git のグローバル `-c` を受け付けないため、永続の git config は変えず、その push だけに効く `GIT_CONFIG_PARAMETERS` で `gh-merge-base` を親ブランチに合わせた。
2. 曖昧だった文: 「積み上げ PR（分割計画で親 PR のブランチに積む PR。GitHub 上の base が main ではない PR）では `bash scripts/pr-size.sh --base <親ブランチ>` で測る。」（`docs/agents/implement-issue-details.md` の「積み上げ PR」）
3. 仮定と解釈: `<親ブランチ>` は push ゲートと同じ `origin/agent/754-client-i18n-ja-en` と解釈した。round は Issue 全体で通しで数え、PR B のブランチは `agent/754-client-i18n-checks`、base は PR A の `agent/754-client-i18n-ja-en` とする。base が main になるまでレビューは委託しない。
4. 足りなかった情報・検証手段: PR 作成前の積み上げブランチで、push ゲートに親ブランチの base をどう与えるかの決まりが無かった。
5. 改善案: `docs/agents/implement-issue-details.md` の「積み上げ PR」に、PR 作成前の初回 push で `gh-merge-base` を親ブランチに合わせる安全な手順例を足す。

使ったスキル: implement-issue、write-pull-request

## 失敗の筋（round 4 の最終）

- 失敗の筋: ja・en のキー集合がずれると、片方の言語で文言が欠ける。変数が足りないキーは実行時に例外になる
  確かめ方: `packages/i18n/src/index.test.ts` のキー集合・変数代入・不足時例外の試験
- 失敗の筋: Slint 側の ftl だけが更新され、TypeScript カタログとの値がずれると、Slint と Electron で同じキーの文言が分かれる
  確かめ方: `packages/i18n/src/slint-migration.test.ts` が `USED_KEYS` 61 件について Rust 側キーと ja・en ftl の値を照合する
- 失敗の筋: 表示する言語と描画の根の `lang` がずれると、スクリーンリーダーが英語の文言を日本語の音声で読む
  確かめ方: `packages/ui/src/FoundationGreeting.test.tsx` と `apps/desktop/src/renderer/App.test.tsx` が ja・en それぞれで表示文言と描画の根の `lang` の一致を確かめる
- 失敗の筋: 表示テストの期待値をカタログから引くだけだと、en の文言へ日本語をコピーしたときに表示と期待値が一緒に変わり、誤った翻訳を検出できない
  確かめ方: `packages/ui/src/FoundationGreeting.test.tsx` が ja・en の title・message を固定値で確かめる。en の `app-foundation-ready` を一時的に日本語へ変えると同テストの en が exit 1 で失敗し、戻すと exit 0 になることを確かめた
- 失敗の筋: 画面の入口に翻訳済み文言がべた書きで残ると、言語を変えても日本語のままになる
  確かめ方: `git grep -n 'Electron と Octane の土台' client/apps` が出力を返さないこと、`App.test.tsx` がカタログからの表示と `lang` を確かめること
- 失敗の筋: 開発版の言語上書きが不正な値やパッケージ済みアプリに効くと、開発時の確認対象と利用者向けの挙動が分かれない
  確かめ方: `dev-locale.test.ts` が許可する値・拒否する値・`app.isPackaged` の分岐を確かめる

## 実装者メモ（round 4）

対象 head: 0dd73c8611b6a2e6fec1a2d3ef6077b36d4e600c

1. 詰まった箇所: 手順 9: base に無い新規テストの中で round 中に期待値の作り方を変えた変更は、最終 diff の `-` 行と `+` 行だけでは弱めに見えないのに、レビューでは弱める変更として理由を求められた。`確かめ方を弱める変更` の記録対象を PR 内の前の版からの変化まで含むと読む必要があった。
2. 曖昧だった文: 「`client/apps` の外の部品テストまたはカタログテストで、固定値で検出できるようにする」（Codex review 7730418954）
3. 仮定と解釈: 固定値はカタログの別テストに分けるより、描画結果を直接確かめる `client/packages/ui/src/FoundationGreeting.test.tsx` に置く方が、文言と `lang` を同じ場所で追えると解釈した。`App.test.tsx` は受け入れ条件の grep を守るため helper 由来の期待値のままにした。
4. 足りなかった情報・検証手段: 固定ピンを部品テストとカタログテストのどちらへ優先して置くかの基準が無かった。
5. 改善案: `review-pr` の「確かめ方を弱める変更」に、固定文字列を置けない層では近い下位層のテストへ固定ピンを移す判断例を足す。

使ったスキル: implement-issue、write-pull-request、receiving-code-review（repo 外。手順の根拠にはしない）

## 失敗の筋の見直し（round 5）

- 失敗の筋: 本番の入口は `createRoot(root).render(App)` と props を渡さずに呼ぶ。`App` が props なしを受けられないと、起動時に分割代入が TypeError になり画面が描画されない
  確かめ方: `apps/desktop/src/renderer/App.test.tsx` に、本番と同じく `createRoot(container).render(App)` で props を渡さず描画し、見出しと本文が出ることを確かめる試験を足す

## 失敗の筋（round 3 の最終）

- 失敗の筋: 本番の入口は `createRoot(root).render(App)` と props を渡さずに呼ぶ。`App({ locale }: AppProps)` が props なしを受けられないと、起動時に `Cannot destructure property 'locale' from null or undefined value` の TypeError で画面が描画されない
  確かめ方: `apps/desktop/src/renderer/App.test.tsx` の `本番と同じ props なしの呼び方で画面を描画する` が `root.render(App)` で見出しと英語本文を確かめる。`scripts/red-check 605c7a970f0eaf3438945685e4e5c2f5ec249f43 --keep client/apps/desktop/src/renderer/App.test.tsx -- bash -c 'cd client && bun install --frozen-lockfile >/dev/null 2>&1 && bun test apps/desktop/src/renderer/App.test.tsx'` は修正前の実装で exit 1 になり同じ TypeError を出した。`App` の引数に `= {}` を付けた修正後は `bun test apps/desktop/src/renderer/App.test.tsx` が exit 0 になる

## 実装者メモ（round 5）

対象 head: 4741f457ebcf0b2d1594341fac200163864af53a

1. 詰まった箇所: 手順 4: `@octanejs/testing-library` の `render(App)` は bare component を `createElement` に包み、props なしでも空の object が渡るため、本番の `root.render(App)` で起きる TypeError を再現できなかった。`createRoot(container).render(App)` を直接呼ぶ試験に変えて red を確かめた。
2. 曖昧だった文: 「あわせて本番と同じ props なしの呼び方で描画して見出しと本文が出ることを確かめる試験を足し」（開発リードの round 3 修正指示）
3. 仮定と解釈: 本番の呼び出し側は `render(App)` のままにし、`App` の引数の既定値 `= {}` で props なしを安全にする解釈を選んだ。呼び出し側を `render(App, {})` に変えると、本番と同じ props なしの経路を試験で残せないため。作業ログの実装 round は Issue 全体で通しの round 5、レビュー round に合わせた最終の筋の見出しは指示どおり round 3 とした。
4. 足りなかった情報・検証手段: `red-check` の一時 worktree には client の node_modules が無く、そのままでは依存不足で red と区別できなかった。コマンド側で `bun install --frozen-lockfile` を先に実行する必要があった。
5. 改善案: `docs/agents/implement-issue-details.md` の「`client/` の UI に触れる round」に、client の bun 試験を `red-check` に掛けるときは一時 worktree で `bun install --frozen-lockfile` を実行する例を足す。

使ったスキル: implement-issue、write-pull-request、receiving-code-review（repo 外。手順の根拠にはしない）

## 実装者メモ（round 6）

対象 head: 16ac37569fc703cb98ec2a81b01785c3e5afd652

1. 詰まった箇所: 手順 9: 競合は `client/README.md` と `client/bun.lock` に出た。`client/README.md` は main 側の `packages/core` の説明更新と PR 側の `packages/i18n` 追加を両方残し、`client/bun.lock` は main 側の依存更新を取り込みつつ PR 側の workspace 構成を保った。
2. 曖昧だった文: 「Claude の印なしの nit（`docs/worklogs/issue-754.md:131` の見出しと置き場所）は任意で、直すなら同じ push に入れる」（開発リードの衝突解消指示）
3. 仮定と解釈: 「同じ push」を競合解消の実装 commit の push と読み、実装 commit には競合解消だけを入れた。nit の注記を後の文書 push に入れると指示の範囲を外れるおそれがあったため、今回は直さない。round の実装対象 head は merge commit `16ac37569fc703cb98ec2a81b01785c3e5afd652` とし、このあとの文書 commit でメモだけを積む。
4. 足りなかった情報・検証手段: レビュー済み head に approve が揃ったあとの競合解消では、欠けていた round 4 の summary をいつ補うか、新しい round の summary を `review: none` にするかの例が無かった。
5. 改善案: `implement-issue` の「衝突の解消」に、approve 済み head の summary を先に補い、競合解消だけの新しい round は `review: none` で記録する流れ例を足す。

使ったスキル: implement-issue、write-pull-request

## 失敗の筋の見直し（round 5 の `[文書のずれ]` nit 再対応）

- 失敗の筋: bun の lint を canary 版とする説明が残ると、安定版 1.4.5 を lockfile で固定する今の設定と手順がずれる
  確かめ方: `client/README.md`・`docs/adr/0014-desktop-client-electron.md`・`client/bunfig.toml`・`client/scripts/canary-bun.ts`・`mise.toml` から canary 版という説明が無いことを grep で確かめる
- 失敗の筋: 英語カタログと移行元の英語 ftl に `AI staff` が残ると、用語集の `AI Bot` と画面の呼称がずれたまま TypeScript 側へ移る
  確かめ方: `packages/i18n/src/index.test.ts` の `英語カタログに用語集の AI Bot の表記が入っている` を足し、修正前は `ai-bot-label` が `AI staff` で exit 1、ftl とカタログを `AI Bot` にそろえたあとは `bun test packages/i18n` が exit 0 になることを確かめる。`slint-migration.test.ts` が ftl とカタログの一致を確かめる

## 実装者メモ（round 5 の `[文書のずれ]` nit 再対応）

対象 head: db00253487d3b1c4f2eb3e4695f73f9c72d8014d

1. 詰まった箇所: 手順 9: `AI staff` は移行元の英語 ftl と一致していたが、`GLOSSARY.md` は正本と UI の語彙を `AI Bot` に揃えると書くため、移行の忠実性と用語統一が衝突した。UI 側の正本に合わせ、英語 ftl・TypeScript カタログ・固定の存在確認を同じ値に直した。
2. 曖昧だった文: 「`GLOSSARY.md:8` の `AI Bot` 表記と揃える場合は、値を照合する移行テストに合わせて両カタログを更新してください。」（Codex review run 7737495242）
3. 仮定と解釈: `DMs · AI staff` は複数形にせず `DMs · AI Bot` とし、用語集の表記を保つと解釈した。`canary-bun.ts` のファイル名と関数名は nit が説明文のずれなので変えず、説明だけ安定版の npm `bun` 包みに合わせた。
4. 足りなかった情報・検証手段: 移行元 ftl が用語集とずれているときに、移行テストの一致を保ったまま用語を正す手順が無かった。英語カタログの固定の存在確認を先に red にしてから直した。
5. 改善案: `GLOSSARY.md` の「AI Bot」に「英語 UI の呼称にも同じ表記を使う」を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、receiving-code-review（repo 外。手順の根拠にはしない）

## 失敗の筋の見直し（round 6）

- 失敗の筋: main の通信基盤が入れた `connection.offline`・`channel.compose`・`channel.post` を PR A のカタログへ統合せず、`index.ts` と `messages.ts` に文言の正本が分かれると、片方だけの修正で日英や表示がずれる
  確かめ方: `packages/i18n/src/index.test.ts` が ja・en のキー集合と `connection.offline` を `text` で引くことを確かめる。`packages/i18n/src/messages.ts` の両カタログに 3 キーを置き、`slint-migration.test.ts` は Slint の `USED_KEYS` 61 件の照合を保つ

## 実装者メモ（round 7）

対象 head: e3ee9190a4b378a17954496d4ea1ae78db637cc6

1. 詰まった箇所: 手順 9: `client/packages/i18n` の競合は文字列の衝突だけでなく API の重なりだった。main の #891 は固定文言 3 キーと `text`、PR A は全カタログと変数代入つき `message` を持ち、両方を残す置き場所が必要だった。
2. 曖昧だった文: 「この修正は競合の解消なので 1 ラウンドに数え、前の approve と QA は無効になる。」（開発リードの round 6 指示）
3. 仮定と解釈: レビュー round は指示どおり 6 とし、作業ログの実装 round は round 5 メモに書いた Issue 全体の通し番号を継続して 7 とした。main で公開済みの dot 付きキー名と `text` は残し、3 キーを `messages.ts` に移して `message` の正本に統合した。PR #1177 には触れない。
4. 足りなかった情報・検証手段: main へ先に入った dot 付き・未使用の通信キーを PR B の key format と未使用キーの lint にどう引き継ぐかの基準が無かった。sandbox では `/home` が read-only で新規依存を bun cache に書けず、`BUN_INSTALL_CACHE_DIR` を `/dev/shm` に向けて verify した。
5. 改善案: `implement-issue` の「衝突の解消」に、main で先行公開された API と積み上げ PR の lint が衝突するときは、公開キーを落とさず、積み上げ側への影響を実装者メモに書く例を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`

## 失敗の筋の見直し（round 8）

- 失敗の筋: TypeScript 7 で旧 compiler API が無くなると文言検査が実行前に落ち、べた書きやカタログ不正を検査しないまま verify が失敗するだけになる
  確かめ方: `cd client && bun scripts/i18n-check.ts` と `bun scripts/ui-text-check.ts` を直接実行し、`@tsrx/oxc/parser` へ換えた後は exit 0、両スクリプトの単体試験と `mise run verify` が通ることを確かめる

## 失敗の筋（round 8 の最終）
- 失敗の筋: TypeScript 7 で旧 compiler API を実行時に使えないままだと文言検査が起動せず、カタログとべた書きの検査が verify から外れる
  確かめ方: `@tsrx/oxc/parser` に換えた両検査の直接実行と単体試験、`mise run verify` が通ることを確かめる

## 実装者メモ（round 8）

対象 head: 5f8ee2bd174d7a2fcf7eef075bd280d11abd88d0

1. 詰まった箇所: 手順 9: `mise.toml` と `docs/client-ui-testing.md` で `client:verify` の並びが衝突し、main の canary lint 直接起動と PR 側の 2 検査を両方残した。さらに main の `typescript` 7.0.2 の実行時入口で `ts.ScriptTarget` が undefined になり、2 検査が実行前に落ちたため `@tsrx/oxc/parser` の ESTree 形へ移した。
2. 曖昧だった文: 「Bring the checked-out branch up to date with `main` using this repository's convention, resolve every conflict while preserving the intent of both sides, and verify the project still builds before pushing.」（このスレッドの指示）
3. 仮定と解釈: 「both sides」は文字上の競合だけでなく、main で入った TypeScript 7・canary Bun と PR 側の文言検査の意味も保つことと解釈した。作業ログの実装 round は Issue 全体で通しにし、PR A の round 7 の次を round 8 とした。`@tsrx/oxc` は main が既に入れていた依存なので新しい依存や lockfile の変更は足さない。
4. 足りなかった情報・検証手段: TypeScript 7 の旧 compiler API 代替として、単一ソースの解析だけを行う公式の軽い経路が見つからなかった。`@tsrx/oxc/parser` の ESTree 互換の範囲は実行と既存テストで確かめるしかなかった。
5. 改善案: `implement-issue` の「衝突の解消」に、main の道具更新で PR の検査脚本体が壊れたときは競合ファイル以外の意味上の衝突として直し、採用した parser と検証を実装者メモに書く例を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`

## 失敗の筋の見直し（round 9）

- 失敗の筋: カタログの計算キーやスプレッドを読み飛ばすと、実行時には後の定義で前のキーが消えるのに重複検査を通る。静的に読めない定義を黙って捨てると、カタログの一部が検査の外に出る
  確かめ方: `client/scripts/i18n-check.test.ts` の計算キー重複・スプレッド拒否・未解決キー拒否の試験が修正前は失敗し、修正後は `cd client && bun test scripts/i18n-check.test.ts` が通ることを確かめる
- 失敗の筋: 呼び出し名だけで `message`・`text` の参照を数えると、ローカル束縛に隠された呼び出しで未使用キーが使用済みになり、逆に `const key = "..."` 経由の正しい利用を落とす
  確かめ方: `client/scripts/i18n-check.test.ts` の named import・namespace import のシャドーイングと const 経由の参照の試験が修正前は失敗し、修正後は同じ試験が通ることを確かめる
- 失敗の筋: 固定文言 3 キーを例外に残すと未使用キー検査の受け入れ条件を満たさず、逆に無判断で外すと Issue #333 が main に入れた API を壊す
  確かめ方: hatai の 2026-12-19 16:42 JST の決定どおり 3 キーを外し、`cd client && bun scripts/i18n-check.ts` と `bun test packages/i18n scripts/i18n-check.test.ts` が通ることを確かめる。Issue #333 の後続で利用箇所と一緒に戻す方針は PR 本文と実装者メモに書く
- 失敗の筋: JSX の短絡評価・配列・spread 属性をたどらないと、画面に出るべた書きや利用者向け属性の文字列が検査を通る
  確かめ方: `client/scripts/ui-text-check.test.ts` の本文と属性それぞれの回帰試験が修正前は失敗し、修正後は `cd client && bun test scripts/ui-text-check.test.ts` が通ることを確かめる
- 失敗の筋: symlink・`dist`・`node_modules` を含めて走査すると、ツリー外や生成物の大量入力を解析し、誤検出・リソース枯渇・ツリー外内容の診断出力につながる
  確かめ方: `client/scripts/i18n-check.test.ts` の走査範囲の試験で symlink 拒否と `dist`・`node_modules` 除外を確かめ、両検査が同じ走査 helper を使うことを `client/scripts/i18n-check.ts` と `client/scripts/ui-text-check.ts` の import で確かめる

## 失敗の筋（round 9 の最終）
- 失敗の筋: カタログの計算キー・スプレッド、束縛を無視した参照、JSX の短絡・配列・spread 属性、symlink・生成物の走査を残すと、重複キー・未使用判定・べた書き検出・読み取り境界がいずれも実態とずれる
  確かめ方: `client/scripts/i18n-check.test.ts` と `client/scripts/ui-text-check.test.ts` の重複・拒否、束縛の隠蔽・const 経由、本文・属性、symlink・`dist`・`node_modules` の回帰試験と、両検査・`mise run verify` の exit 0 で確かめる
- 失敗の筋: 未使用の通信 3 キーを例外に残すと受け入れ条件とずれ、無判断で外すと Issue #333 の公開 API を壊す
  確かめ方: hatai の決定どおり `connection.offline`・`channel.compose`・`channel.post` を外し、Issue #333 の後続で利用箇所と一緒に戻す方針を実装者メモと PR 本文に記録する

## 実装者メモ（round 9）

対象 head: 6bc07c09cb214ca2f55b8b5f068e7e1346df70eb

1. 詰まった箇所: 手順 9: `PUBLIC_FIXED_TEXT_KEYS` の 3 キーは Issue #333 で main に入った API だが利用側が無く、実際の参照だけを数える条件と公開 API の維持が衝突した。hatai の 2026-12-19 16:42 JST の決定どおり、この PR では `connection.offline`・`channel.compose`・`channel.post` を外し、Issue #333 の後続で利用箇所と一緒に戻す。
2. 曖昧だった文: 「公開済みのキーを残す必要があるなら、実際の参照を数えるか、この 3 キーを許容するよう分割計画の受け入れ条件に判断を記録してください。」（Codex review run 7842348112）
3. 仮定と解釈: 「実際の参照」は名前の一致ではなく `@pelway/i18n` の named import・namespace import へスコープ込みで解決できる呼び出しと解釈した。`const`・テンプレート・`+` 連結で静的に読めるキーだけを数え、読めないキーはカタログ利用として失敗にした。JSX spread 属性はレビュー例どおりインラインのオブジェクトに限定した。
4. 足りなかった情報・検証手段: oxc の module info と ESTree 形をまたぐ束縛解決の先例は repo 内に無く、`noPropertyAccessFromIndexSignature` を含む既存 baseline との差だけを見る自動検査も無かった。sandbox の `/tmp` では verify の一時ディレクトリを作れず、今回も `/dev/shm` の mode 700 ディレクトリへ `TMPDIR` と `BUN_INSTALL_CACHE_DIR` を向けた。
5. 改善案: `client/scripts/type-ratchet.ts` に strict な index signature アクセスの新規違反だけを数える区分を足し、`docs/dev-environment.md` に sandbox の `/tmp` 制約と `/dev/shm` を使う verify 手順を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、receiving-code-review（repo 外。手順の根拠にはしない）

## 失敗の筋の見直し（round 10）

- 失敗の筋: スコープの束縛を構文木の訪問順で登録すると、宣言より先に現れるクロージャの参照を誤解決し、後置のローカル宣言や switch・static block の束縛でカタログ利用を誤検知または見逃す
  確かめ方: `scripts/red-check HEAD --keep client/scripts/i18n-check.test.ts client/scripts/ui-text-check.test.ts -- bash -lc 'ln -s /home/hatai/.t3/worktrees/Pelway/agent-754-client-i18n-j-c5d4e8fd97a2722e/client/node_modules client/node_modules; cd client && bun test scripts/i18n-check.test.ts scripts/ui-text-check.test.ts'` で `参照解決の宣言順: 後置 const のキー`・`後置ローカル宣言の shadow`・`switch case の後置 const`・`static block の var` の 4 試験が前の実装で失敗し、修正後は `cd client && bun test scripts/i18n-check.test.ts` が通ることを確かめる
- 失敗の筋: JSX 本文・利用者向け属性の配列でインライン配列を展開する spread をたどらないと、画面に出る文字列が検査を通る
  確かめ方: 同じ red-check で `配列の本文` と `配列 spread の属性` が前の実装で失敗し、修正後は `cd client && bun test scripts/ui-text-check.test.ts` が通ることを確かめる
- 失敗の筋: カタログを静的 import すると、モジュールローダーが固定ルートと通常ファイルの検査より先にカタログを読み、入口の境界検査が読み込みに先行しない
  確かめ方: `検証したカタログの内容を静的に読む` と `カタログ入口では境界検査が読み込みに先行する` の試験で、検証したソースを使うことと symlink を境界で拒否することを確かめる。red-check では `検証したカタログの内容を静的に読む` も前の実装で失敗した

## 失敗の筋（round 10 の最終）
- 失敗の筋: 宣言収集を参照解決より先に行わないと、後置 const・ローカル宣言・switch・static block の束縛でカタログ利用の判定が実態とずれる
  確かめ方: `client/scripts/i18n-check.test.ts` の `参照解決の宣言順` の 4 試験と `参照解決` の直接・const・shadow の試験が通ることを確かめる
- 失敗の筋: 配列要素の spread をたどらないと、JSX 本文と利用者向け属性のべた書きを見逃す
  確かめ方: `client/scripts/ui-text-check.test.ts` の `配列の本文` と `配列 spread の属性` が通ることを確かめる
- 失敗の筋: カタログをモジュールとして読むと、境界検査より先にローダーがファイルを読み、検査対象外の読み込み経路が残る
  確かめ方: `client/scripts/i18n-check.ts` が `messages` を import せず、`検証したカタログの内容を静的に読む` と `カタログ入口では境界検査が読み込みに先行する` が通ることを確かめる

## 失敗の筋の見直し（round 11）

- 失敗の筋: PR B-1 の範囲を狭めるときに共有 parser や UI 検査の組み込みまで外すと、PR B-1 の受け入れ条件を満たさず、PR B-2 も同じ土台を重複して持つ
  確かめ方: PR B-1 の diff に `client/scripts/source-ast.ts`・`client/scripts/ui-text-check.ts`・その試験と `mise.toml` の `bun scripts/ui-text-check.ts` だけが残り、`cd client && bun test scripts/ui-text-check.test.ts` と `bun scripts/ui-text-check.ts` が通ることを確かめる
- 失敗の筋: i18n 側を外しすぎると、PR B-2 に入れるべきカタログ検査・カタログ変更・文書の修正が `c7375651a8ce2ae7295086f4cea48263c1d661be` から復元できず、round 2 の修正を落とす
  確かめ方: PR B-1 の diff から `client/scripts/i18n-check.ts`・その試験・`client/packages/i18n` の変更・README と ADR の文言検査の説明を外し、B-2 では同コミットの内容と照合して戻す
- 失敗の筋: 現在の main を取り込むときに main 側の client 更新を巻き戻すと、PR B-1 が無関係な差分とコンフリクトを持つ
  確かめ方: `git diff origin/main...HEAD` に無関係なファイルが出ないこと、ADR と `mise.toml` が main の Node・依存・canary lint の記述を保つことを確かめる

## 失敗の筋（round 11 の最終）

- 失敗の筋: 共有 parser の走査が symlink・`dist`・`node_modules`・固定ルートの外を読むと、生成物やツリー外の内容を検査対象にし、誤検出と境界外の読み込みにつながる
  確かめ方: `client/scripts/source-ast.test.ts` の走査除外・symlink 拒否・固定ルート拒否が通ることを確かめる。`scripts/red-check origin/main --keep client/scripts/source-ast.test.ts -- bash -lc 'ln -s /home/hatai/.t3/worktrees/Pelway/agent-754-client-i18n-j-c5d4e8fd97a2722e/client/node_modules client/node_modules 2>/dev/null || true; cd client && bun test scripts/source-ast.test.ts'` は実装の無い main 側で `Cannot find module './source-ast'` の exit 1 だった
- 失敗の筋: JSX 本文や利用者向け属性のべた書きを検査が見逃すと、翻訳されない表示が残る
  確かめ方: `client/scripts/ui-text-check.test.ts` の本文・`aria-label`・条件・配列 spread・spread 属性の試験が通ることを確かめる。`apps/desktop/src/renderer` と `packages/ui` に一時ファイルを足すと `bun scripts/ui-text-check.ts` は exit 1 で 4 件を出し、消すと exit 0 だった
- 失敗の筋: 分割の境界を誤ると PR B-1 に i18n カタログ検査が残る、または PR B-2 で使う共有 parser が欠ける
  確かめ方: PR B-1 の diff が共有 parser・UI 検査・両試験・`client:verify` の `bun scripts/ui-text-check.ts`・関係文書に限られ、`client/scripts/i18n-check.ts` と `client/packages/i18n` の変更を含まないことを確かめる

## 実装者メモ（round 11）

対象 head: 8038041d0c2243d2ad009b03c60702072a936d85

1. 詰まった箇所: 手順 6: 既存ブランチで origin/main を merge すると、merge commit が push 範囲に入り、createCommitOnBranch による実装コミットの再署名が効かないことが分かった。`scripts/agent-gh dev git rm` は対象外のため、削除は `rm` のあと `git add` で記録した。
2. 曖昧だった文: 「既存の PR #1177 を PR B-1 として更新するか、新しいブランチ・新しい PR で進めるかは、既存の split-plan の運用と手元のコミット `c7375651` の整理しやすさに沿って実装担当が安全に決める。」（Issue #754 の split-plan）
3. 仮定と解釈: 署名付きの実装コミットと現在の main を両立するため、PR B-1 は新しいブランチ `agent/754b1-client-ui-text-check` にし、PR #1177 は閉じずに残すと解釈した。作業ログは Issue 全体の記録なので round 8〜10 は PR B-1 に載せ、PR B-2 ではカタログ側の最終記録を足す。ADR の TypeScript 表記は split-plan の割り当てどおり PR B-2 に残し、PR B-1 では `client:verify` の実行内容だけを実態に合わせた。
4. 足りなかった情報・検証手段: split-plan には新しいブランチ名の指定が無く、既存 PR を使ったときの merge commit と再署名の組み合わせの例も無かった。検証は最終 tree が既存ブランチ上の検証済み tree `f802bd264999e68830da302b6856019be6486808` と一致することを `git write-tree` で確かめた。
5. 改善案: `docs/agents/implement-issue-details.md` の「積み上げ PR」に、既存 PR を分割前段として再利用するときは main の merge commit が再署名可能な push 範囲に入るかを先に確かめる一行を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、brainstorming（repo 外。手順の根拠にはしない）

## 失敗の筋の見直し（round 12）

- 失敗の筋: `c7375651a8ce2ae7295086f4cea48263c1d661be` の木をそのまま戻すと、分割後に main へ入った client・ADR・`mise.toml` の更新を巻き戻し、PR B-2 が無関係な差分を持つ
  確かめ方: 復元は `client/scripts/i18n-check.ts`・その試験・`client/packages/i18n` の変更に限り、README・ADR・`docs/client-ui-testing.md`・`mise.toml` は現在の main と PR B-1 の記述を残した上で i18n 側の行だけを足す。diff に無関係なファイルが出ないことを確かめる
- 失敗の筋: 積み上げ PR の行数を main 基準で測ると、PR B-1 の差分まで数えて上限超過と誤判定し、PR B-2 の実差分を見誤る
  確かめ方: `bash scripts/pr-size.sh --base origin/agent/754b1-client-ui-text-check` で測り、push 時のゲートにも同じ親ブランチを渡す
- 失敗の筋: i18n カタログ検査を `client:verify` に入れ忘れると、単体試験は通っても日英のキー差・重複・未使用キーがルートの verify で止まらない
  確かめ方: `mise.toml` の `client:verify` が `bun scripts/i18n-check.ts` を実行し、片方の言語からキーを消すと `cd client && bun scripts/i18n-check.ts` が exit 1 になることを確かめる
- 失敗の筋: カタログ利用の参照解決を弱く戻すと、後置宣言・shadow・const 経由のキーで未使用判定が実態とずれる
  確かめ方: `client/scripts/i18n-check.test.ts` の `参照解決`・`参照解決の宣言順` の試験が通ることを確かめる
- 失敗の筋: 未使用の通信 3 キーを例外に残すと未使用キー検査の受け入れ条件を満たさず、記録無しに外すと Issue #333 の後続で戻す判断を追えない
  確かめ方: hatai の 2026-12-19 16:42 JST の決定どおり `connection.offline`・`channel.compose`・`channel.post` を外し、Issue #333 の後続で利用箇所と一緒に戻す方針を README・PR 本文・実装者メモに書く

## 失敗の筋（round 12 の最終）

- 失敗の筋: ja・en のキー差、空の文言、プレースホルダ差、ソース上の重複キー、未使用キーを検査しないと、画面で使う文言カタログのずれが残る
  確かめ方: `client/scripts/i18n-check.test.ts` の 21 試験と `cd client && bun scripts/i18n-check.ts` が通ることを確かめる。`app-name` を en から消すと `en に無いキー: app-name` を出して exit 1 になり、戻すと exit 0 だった
- 失敗の筋: 計算キー・スプレッド・後置宣言・shadow・const 経由の参照を静的に解決しないと、重複と未使用の判定が実際のカタログ利用とずれる
  確かめ方: `client/scripts/i18n-check.test.ts` の計算キー・スプレッド拒否、`参照解決`、`参照解決の宣言順` の試験が通ることを確かめる。`scripts/red-check e03d68732cb2783312a74ca68fa5c8a7f95e5240 --keep client/scripts/i18n-check.test.ts -- bash -lc 'ln -s /home/hatai/.t3/worktrees/Pelway/agent-754-client-i18n-j-c5d4e8fd97a2722e/client/node_modules client/node_modules 2>/dev/null || true; cd client && bun test scripts/i18n-check.test.ts'` は実装の無い PR B-1 の木で `Cannot find module './i18n-check'` の exit 1 だった
- 失敗の筋: カタログを境界検査より先にモジュールローダーで読むと、固定ルートと通常ファイルの検査を通らない読み込み経路が残る
  確かめ方: `client/scripts/i18n-check.ts` が `messages` を import せず、`検証したカタログの内容を静的に読む` と `カタログ入口では境界検査が読み込みに先行する` が通ることを確かめる
- 失敗の筋: 文言カタログ検査が `client:verify` から外れると、ルートの `mise run verify` で日英のずれを止められない
  確かめ方: `mise.toml`・`client/README.md`・`docs/adr/0014-desktop-client-electron.md`・`docs/client-ui-testing.md` が `bun scripts/i18n-check.ts` を `bun check` の前に置き、ルートの `mise run verify` が exit 0 で終わることを確かめる
- 失敗の筋: 積み上げ PR の境界を誤ると、PR B-2 に PR B-1 の UI 文言検査を重複して実装する、または親 PR の差分を行数へ数える
  確かめ方: PR B-2 の diff が i18n カタログ検査・カタログ変更・文書の i18n 側修正に限られ、`bash scripts/pr-size.sh --base origin/agent/754b1-client-ui-text-check` が上限内であることを確かめる

## 実装者メモ（round 12）

対象 head: fc130674d8dd032eb9d91538c01610b4c3e425a4

1. 詰まった箇所: 手順 6: `c7375651` の木をそのまま戻すと分割後に main へ入った client・ADR・`mise.toml` の更新を巻き戻すため、i18n 側のファイルだけを戻し、README・ADR・`docs/client-ui-testing.md`・`mise.toml` は現在の main と PR B-1 の記述に手で合わせた。
2. 曖昧だった文: 「積み上げ PR では `bash scripts/pr-size.sh --base <親ブランチ>` で測る」（`docs/agents/implement-issue-details.md` の「積み上げ PR」）。
3. 仮定と解釈: `<親ブランチ>` は push 済みの `origin/agent/754b1-client-ui-text-check` と解釈し、pre-push の `branch.agent/754b2-client-i18n-catalog-check.gh-merge-base` には `origin` を付けない `agent/754b1-client-ui-text-check` を、この push だけの `GIT_CONFIG_PARAMETERS` で渡した。PR #1177 は開いたまま残し、PR B-2 は新しい積み上げ PR にすると解釈した。
4. 足りなかった情報・検証手段: 積み上げブランチの初回 push で `GIT_CONFIG_PARAMETERS` に入れる quoting の例が詳細文書に無かった。issue-752 の記録どおりキーと値全体を単一引用符で囲み、ゲートは base `origin/agent/754b1-client-ui-text-check` で `+555 / -15` を測って通った。
5. 改善案: `docs/agents/implement-issue-details.md` の「積み上げ PR」に、git config を書かず `GIT_CONFIG_PARAMETERS` で `gh-merge-base` を渡す quoting 例を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、brainstorming（repo 外。手順の根拠にはしない）

## 失敗の筋の見直し（round 13）

- 失敗の筋: 装飾画像を読み上げ対象から外す空の `alt` をべた書きと同じ診断にすると、正しい `<img src={icon} alt="" />` でも `client:verify` が失敗する
  確かめ方: `client/scripts/ui-text-check.test.ts` に直接指定・式・インライン spread の空の `alt` を許容する試験と、同じ経路で文言入りの `alt` を残す試験を足し、前の head で落ちることと修正後に通ることを確かめる
- 失敗の筋: `client:verify` の短い一覧から文言検査が抜けると、利用者は `client/README.md` の詳細な説明を読むまで文言検査が自動検査に入ることを追えない
  確かめ方: `client/README.md` の使い方と `mise.toml` の `client:verify` の注記に文言検査を入れ、実際の `run` の並びと同じ順序にする

## 失敗の筋（round 13 の最終）

- 失敗の筋: 空の `alt` を診断すると装飾画像の正しい指定まで失敗にし、逆に空の `alt` の判別を全属性へ広げると `aria-label` などの空文字まで見逃す
  確かめ方: `client/scripts/ui-text-check.ts` では `alt` の空文字だけを除外し、`client/scripts/ui-text-check.test.ts` の `空の alt`・`式の空の alt`・`spread の空の alt` は診断なし、`条件の空の alt と文言`・`spread の空の alt と文言` は文言入りの方だけを診断する。`scripts/red-check e03d68732cb2783312a74ca68fa5c8a7f95e5240 --keep client/scripts/ui-text-check.test.ts -- bash -lc 'ln -s /home/hatai/.t3/worktrees/Pelway/agent-754-client-i18n-j-c5d4e8fd97a2722e/client/node_modules client/node_modules 2>/dev/null || true; cd client && bun test scripts/ui-text-check.test.ts'` は前の実装で 13 pass / 5 fail、修正後の `cd client && bun test scripts/ui-text-check.test.ts` は 18 pass / 0 fail だった
- 失敗の筋: `client:verify` の短い一覧が実際の `run` とずれると、文言検査の有無を文書だけでは判断できない
  確かめ方: `client/README.md` の `mise run client:verify` の注記と `mise.toml` の `client:verify` の注記がともに `整形・lint・文言検査・型検査・試験` になり、実行内容と同じ並びであることを確かめる

## 実装者メモ（round 13）

対象 head: 71f714ad067dcdf2f79b3101defd97945ad78054

1. 詰まった箇所: 手順 6: 最初の `mise run verify` は `scripts/tests/conductor-rebuild.test.sh` の `term-ignoring read killed: returns after the grace` だけで失敗した。有効な `/dev/shm` の TMPDIR で単体再実行は全件通り、孤立した再実行の full verify は exit 0 だった。
2. 曖昧だった文: 「空文字の `alt` を許容し、空の指定と文言入りの `alt` を各経路で区別できる回帰試験を足してください。」（Codex review run 7865898090）
3. 仮定と解釈: 許容するのは `alt` の完全な空文字だけで、空白だけの文字列や他の利用者向け属性には広げないと解釈した。Issue 全体の round 番号は PR B-2 が round 12 を使うため、この PR B-1 の修正は round 13 とした。
4. 足りなかった情報・検証手段: 空文字は診断では `jsx-attribute:` のように見え、原因の区別が件数だけでは付かなかった。直接指定・式・spread ごとに空と文言入りを並べる試験が必要だった。
5. 改善案: `scripts/tests/conductor-rebuild.test.sh` の時間依存の期限判定を負荷に強い待ち方にし、`mktemp` が失敗したときはテストを即座に終わらせる。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、receiving-code-review・diagnosing-bugs（repo 外。手順の根拠にはしない）

## 失敗の筋の見直し（round 14）

- 失敗の筋: テンプレートリテラルの静的な部分を `trim` 後に空なら捨てると、`aria-label={``}` や `alt={` `}` が診断を通り、引用符で書いた同じ値と判定がずれる
  確かめ方: 直接指定とインライン spread の両方で、空の `aria-label` と空白だけの `alt` を診断し、空の `alt` は許容する試験を足す。前の head で red になることを確かめる
- 失敗の筋: 空文字の保持を本文の検査にも広げると、表示されない `{``}` まで診断し、属性の判定に必要な区別と本文の意味を混ぜる
  確かめ方: 属性の抽出だけに空の静的テンプレートを残す引数を渡し、本文の既存試験が変わらず通ることを確かめる

## 失敗の筋（round 14 の最終）

- 失敗の筋: 空や空白だけの静的テンプレートを属性の判定まで残さないと、引用符では診断される値がテンプレートでは検査を通る
  確かめ方: `client/scripts/ui-text-check.test.ts` の `テンプレートの空の aria-label`・`テンプレートの空白だけの aria-label`・`テンプレートの空白だけの alt`・`spread のテンプレートの空の aria-label`・`spread のテンプレートの空白だけの alt` が通ることを確かめる。`scripts/red-check 1e81c1a53ca55900e6b3f9af80257e8cb53df865 --keep client/scripts/ui-text-check.test.ts -- bash -lc 'ln -s /home/hatai/.t3/worktrees/Pelway/agent-754-client-i18n-j-c5d4e8fd97a2722e/client/node_modules client/node_modules 2>/dev/null || true; cd client && bun test scripts/ui-text-check.test.ts'` は前の実装で 22 pass / 5 fail、修正後の `cd client && bun test scripts/ui-text-check.test.ts` は 27 pass / 0 fail だった
- 失敗の筋: 空文字の例外を `alt` 以外に広げる、または空白だけの `alt` まで許すと、利用者向け属性の空・空白の誤指定を見逃す
  確かめ方: `引用符の空の aria-label` と `テンプレートの空の aria-label` は診断され、`空の alt`・`式の空の alt`・`spread の空の alt`・`テンプレートの空の alt`・`spread のテンプレートの空の alt` は診断されず、`引用符の空白だけの alt`・`テンプレートの空白だけの alt`・`spread のテンプレートの空白だけの alt` は診断されることを確かめる
- 失敗の筋: 空の静的テンプレートの保持を本文にも広げると、画面に出ない `{``}` まで診断され、属性の空文字の問題と無関係な警告が増える
  確かめ方: `hardcodedTexts` の空の静的テンプレートを残す引数は `attributeHardcodedTexts` からだけ `true` で呼び、JSX 本文と属性の既存試験がともに通ることを確かめる

## 実装者メモ（round 14）

対象 head: fb4bb7d60465d546406f671320d07142258a44da

1. 詰まった箇所: 手順 6: 最初の `mise run verify` は、前の shell で作った `/dev/shm` の一時ディレクトリを後の shell で使おうとして、`No such file or directory` で開始できなかった。この sandbox では `/dev/shm` の内容がコマンドをまたいで残らないため、同じ shell で一時ディレクトリを作って実行した verify は exit 0 だった。
2. 曖昧だった文: 「静的テンプレートの値を属性の判定まで残し、空文字の例外は `alt` に限る」（Codex review run 7867447417）
3. 仮定と解釈: 埋め込み式の無い静的テンプレートに限り、空文字と空白だけの文字列を属性の判定まで残すと解釈した。埋め込み式のあるテンプレートでは、これまでどおり静的な部分を `trim` して残し、空の静的部分だけでは診断しない。本文の検査に空文字を広げず、属性の抽出だけに残す。許容するのは `alt` の完全な空文字だけで、空白だけの `alt` は診断する。
4. 足りなかった情報・検証手段: 空文字と空白だけの文字列は診断の出力では見分けにくく、件数だけでは回帰を確かめられなかった。試験では `jsx-attribute:` と `jsx-attribute: ` の exact match で区別した。
5. 改善案: `runUiTextCheck` の診断出力で文字列を引用符付きか JSON 形式で出し、空文字と空白だけの文字列を見分けられるようにする。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、receiving-code-review・diagnosing-bugs（repo 外。手順の根拠にはしない）
