# Issue #754 の作業ログ

## 分割に伴う範囲の整理

この作業ログは Issue 全体の記録とする。PR A はカタログ・画面反映・`lang`・`PELWAY_UI_LOCALE`・表示確認手順を対象とし、`client/scripts/i18n-check.ts`・`client/scripts/ui-text-check.ts`・両検査の試験・`client:verify` への組み込みは PR B の対象である。round 1 と round 2 の記録には分割前の一体実装の内容が残るため、検査スクリプトに関わる筋は PR B で確かめる。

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
