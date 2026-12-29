# クライアント UI（Electron・Octane）の試験

`client/` の画面と Electron の main/preload に触れる実装者が、試験を書くときの決まりをまとめる。QA が利用者の道筋を起動して確かめる手順は `.agents/skills/verify-pelway/features/client-ui.md` に置き、この文書では重ねて管理しない。

## 1. 検査の入口と範囲

- 入口は `mise run client:verify`。依存で `client:type-ratchet` が先に回り、`client:type-ratchet` は `client:bootstrap`（`bun install --frozen-lockfile`）に依存する。`client:verify` 本体の実行内容は `bun fmt --check`、`node scripts/canary-bun.ts lint`、`bun scripts/i18n-check.ts`、`bun scripts/ui-text-check.ts`、`bun scripts/ui-foundation-check.ts`、`node node_modules/knip/bin/knip.js`、`bun check`、`bun test --reporter=junit --reporter-outfile junit.xml --retry=0`、Storybook のビルド（`mise.toml` の `client:verify`）。`mise run verify` からも同じ検査が回る。
- `bun test` は `client/bunfig.toml` の `[test].preload` で `client/test/` の前処理を先に読む。個別のテストファイルで同じ初期化を繰り返さない。
- 前処理の `client/test/hermetic.ts` が、試験を開発者の環境変数とホームから切り離す。消す変数の名前の決まりと理由はこのファイルだけに書く。試験に要る環境変数は、開発者の環境に頼らず試験の中で設定する。`env` を省いた Worker にも、切り離した後の環境変数が渡る。ただし前処理は Worker の中では動かないので、Worker の中の `os.homedir()` と、`env` を省いた `Bun.spawn`・`Bun.spawnSync` は、起動時のホームと環境変数を使う。Worker の中では、ホームを `process.env` の `HOME` から読み、子プロセスには `env` を明示する。
- `client:verify` と `bun test` は Electron の実行ファイルを起動しない。ローカルの Pelway サーバーにも接続しない。起動の確認は `mise run client:dev` を動かす手順、端から端までの E2E は 5 節の `mise run client:e2e` で扱う。
- 試験ファイルは対象のファイルの隣に置く（例外は、`packages/ui` の全部品をまとめて見る `client/test/ui-stories.test.ts`）。TypeScript は `*.test.ts`、Octane の部品は `*.test.tsx` を使う。

## 2. Octane の部品の試験

- `client/test/happy-dom.ts` は `@happy-dom/global-registrator` で DOM を `globalThis` に入れる。部品の試験はこの DOM の上で動かす。
- `client/test/octane-plugin.ts` は Octane のコンパイラを `environment: "client"` で通す bun のプラグイン。`packages/ui` と `apps/desktop/src/renderer` の `.ts`・`.tsx` を画面用に変換する。Octane が用意するサーバー向けの読み込みを部品の試験に使わない。
- この DOM は `fetch`・`Response`・`AbortSignal` も happy-dom のものに替える。これらを Bun の `Bun.serve` や `Bun.fetch` と混ぜると、応答の解析や signal の型の検査で失敗し、その失敗が確かめたい接続の失敗に見える。通信の失敗は、`fetch` を差し替えて作る（例は `client/packages/user-errors/src/index.test.ts`）。実際の接続での確認は、`bun test` の外で `bun <スクリプト>` として動かす。
- 部品は `@octanejs/testing-library` の `render` で出し、`screen` の role・label・表示文字で確かめる。`afterEach(cleanup)` で DOM を片付ける。例は `client/packages/ui/src/components.test.tsx`。
- 確かめるのは、props と callback の境界で見える振る舞い（表示、状態、操作の結果）にする。Octane のコンパイル後の内部表現や DOM の実装詳細を固定しない。
- `packages/ui` の部品にはストーリーを必ず付ける。決まりと書き方は `client/README.md` の「部品のカタログ（Storybook）」、検査は `client/test/ui-stories.test.ts`。
- happy-dom は実ブラウザではない。OS の IME、NVDA・VoiceOver・Orca、実際のフォーカス移動を合格にしない。これらは 5 節の実機確認と将来の E2E で扱う。部品の見た目も合格にせず、`mise run client:vrt` で比べる。
- `client/test/ui-stories.test.ts` の axe は DOM と ARIA の静的な違反を見る。色のコントラストや読み上げの順序が実機で正しいことは、この検査では分からない。

## 3. main・preload・security の単体試験

- main と preload の単体試験では Electron の実行ファイルを起動しない。対象の関数に、試験に要るメソッドだけを持つ代わりのオブジェクトを渡す。
- `security.ts` のように `electron` から型だけを読む設計にすると、試験で `electron` パッケージの実行時の中身を読まずに済む。実行時の `app`・`BrowserWindow`・`session` が要る処理は、小さい関数へ分けて値を注入する。
- `security.test.ts` の形に倣い、`WebContents`・`Session`・`IpcRenderer` の代わりのオブジェクトには試験で使うメソッドだけを持たせる。網羅的な Electron の模倣を作らない。
- preload の橋は `createBridge` の単体試験で、宣言したチャンネルだけを通すことと、listener に `IpcRendererEvent` を渡さないことを確かめる（例は `client/apps/desktop/src/preload/bridge.test.ts`）。
- main の資産解決・送信元検査・遷移の拒否は、実際の窓を作らずに確かめる（例は `client/apps/desktop/src/main/app-protocol.test.ts` と `security.test.ts`）。
- main と preload のビルド出力は `client/apps/desktop/electron.vite.config.test.ts` が確かめる。main が直接または間接に読む `@pelway/` の包みは bundle に含め、パッケージへの import を出力に残さない（Electron の ESM ローダーはパッケージの公開先の TypeScript を読めないため。`bun test` は bun 自身が解決して読むので、ビルドを出さないと検出できない）。

## 4. CSP の試験

- renderer の CSP は、`client/apps/desktop/src/renderer/index.html` の `<meta http-equiv="Content-Security-Policy">` と、main が応答のヘッダーで重ねる `connect-src`（`client/apps/desktop/src/main/csp.ts`）の 2 つで、両方を満たす通信だけが通る。`<meta>` は HTML を読んで directive ごとに分解し（`client/apps/desktop/src/renderer/csp.test.ts`）、ヘッダーは main の単体試験で確かめる（`client/apps/desktop/src/main/csp.test.ts`）。
- `script-src 'self'` と `object-src 'none'` を外さない。外部のスクリプトや object を足す変更は、ADR 0014 のセキュリティの既定に反する。
- `frame-ancestors` は `<meta>` の CSP では効かないので、HTML に書かない。窓の遷移と新しい窓は main の `hardenWebContents` で止める。
- サーバーへ renderer から直接 fetch する通信では、CSP の `connect-src` で接続先を自前の server に絞る。接続先のポートは起動ごとに決まるので、1 つのオリジンへの絞り込みは `<meta>` ではなくヘッダーの側で行う。

## 5. 画面の E2E

```bash
mise run client:e2e                        # ビルドして全部の試験を回す
mise run client:e2e -- --target chromium   # 動かす先を絞る（electron・chromium・firefox・webkit）
mise run client:e2e -- --grep メンション   # 名前で絞る
mise run client:e2e -- --headed --step     # 1 手ずつ進める（画面のある環境では窓が見える）
```

- 道具は [e2e](https://e2e.com)。同じ試験を、ビルドしたアプリを起動した Electron と、同じ画面を開いたブラウザで動かす。どちらも、試験ごとに空のユーザーデータと新しい偽のサーバーで始める（`client/apps/desktop/e2e/fixtures.ts`）。画面の無い Linux では xvfb の中で動く。
- ブラウザの試験は、描画エンジンごとの違いを見つけるためのもの。ブラウザ版の製品は無い（ADR 0014）。main と preload は動かず、画面が接続先を聞く橋は `fixtures.ts` の代わりの橋が答える。画面は偽のサーバーが API と同じ Origin で出す。Electron だけの機能の試験には `{ platforms: ["electron"] }` を付ける。
- ブラウザの本体は、無ければ最初の実行で取ってくる。Linux で OS のライブラリが足りずに起動しないときは、`mise run client:e2e-browsers firefox webkit` で入れる（sudo を使う）。
- 試験の書き方と失敗の調べ方は、道具の公式スキル `.agents/skills/e2e/SKILL.md` にある。適用ルールは `docs/agents/external-skills.md` の「e2e の適用ルール」。
- 試験は `client/apps/desktop/e2e/` に `*.e2e.ts` で置く。要素は role・label・表示文字で探し、結果は `expect` で確かめる。
- デモの台本の全体は `demo-script.e2e.ts` が通す。台本の段や、押すボタンの文言を変えたら、同じ PR で直す。偽のサーバーに AI Bot は居ないので、ハルの返事とカードは試験が足す。前の段の結果が画面に出てから足さないと、画面の自動の更新が壊れていても合格する。
- 直した不具合の試験は、直しを一度外して落ちることを確かめる。次の書き方では、壊れていても合格する。
  - `doubleTap` は間を空けずに 2 回押すので、1 回目の後、保存などを待ってから画面が替わる不具合を通らない。`mouse.down` にはクリック回数を渡せず、2 回押しても `event.detail` は 1 になる。間隔とクリック回数が要る確認は、試験の外の一時スクリプトで Playwright を直接使う。
  - 狭い窓の配置を見る試験に、折り返せない長い値（メールアドレスなど）があると、部品が窓より広がり、狭い配置にならない。
  - 短い本文だけの試験では、画面の外にある要素への `focus()` で会話が動く不具合が出ない。
- ボタンの位置は、書体が違っても成り立つ条件で確かめる。CI の Electron には日本語の書体が無く、文字の幅が手元と違う。
- LLM に操作や判定を任せる `agent.act`・`agent.assert` は使わない。モデルを設定していないので、呼ぶと失敗する。使い始めるときは、費用と、画面の内容を渡す相手を先に決める。
- 失敗したら、出力の `trace` の行が指す `trace.md` を読む。失敗した時点の画面の要素と、アプリのログが入っている。
- 道具の Electron 対応は experimental で、patch の更新でも動きが変わりうる。版を上げる PR では、必須でなくても `client-e2e` の結果を見る。
- `mise run verify` には入らない。CI では `.github/workflows/client-e2e.yml` が回し、GitHub の Actions の画面からも手動で走らせられる。必須チェックではない。

部品ごとの見た目の崩れは、E2E ではなく `mise run client:vrt` で見つける。使い方は `client/README.md` の「部品の画像の比較（VRT）」。

## 6. この文書の試験で確かめられないもの

- `mise run client:dev` での起動と見た目は、試験では確かめられないので、動かして見る。サーバーにつながればチャンネルの会話が出て、つながらなければ「つながっていません」と出る。手順は verify-pelway の `features/client-ui.md`、全言語での見え方の手順は `client/README.md`。
- 実際の Chromium の描画・OS 連携・ウィンドウの挙動を `bun test` で合格にしない。E2E に無い流れは `mise run client:dev` で確かめる。
- 実機の IME・文字選択・NVDA・VoiceOver・Orca は 3 OS で確かめる。happy-dom の試験はその代わりにならない。
- 通信層と画面の試験と E2E は、偽の Pelway サーバー（`client/test/fake-pelway-server.ts`）の上で動く。本物のデモサーバーにつなぐのは `mise run client:real-server` だけで、通信層による会話の取得と投稿までを見る（CI では `client-e2e.yml` が回す）。CORS と、カードなどほかの経路の実サーバーとの食い違いは検出できない（CSP は E2E だけが検出する）ので、通信を変えたときは `mise run client:dev` で実サーバーと Electron の開発版を起動して確かめる。
