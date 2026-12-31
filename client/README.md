# client

Pelway のデスクトップアプリ（Electron）と、その画面（Octane）を置く。決定と構成の正本は [ADR 0014](../docs/adr/0014-desktop-client-electron.md)。

## 構成

| パス                         | 中身                                                                                                                                                                                                                      |
| ---------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `apps/desktop/src/main/`     | Electron の main。窓、セキュリティの既定（`security.ts`）、同梱の資産を出す `pelway://app/`（`app-protocol.ts`）                                                                                                          |
| `apps/desktop/src/preload/`  | 画面に出す IPC の橋（`bridge.ts`）。`packages/contracts` で宣言したチャンネルだけを通す                                                                                                                                   |
| `apps/desktop/src/renderer/` | 画面の殻と、サーバーを取り直し続ける `useLiveSession.ts`。CSP は `index.html` と main の `csp.ts`                                                                                                                         |
| `packages/contracts/`        | IPC のチャンネルの一覧（`src/ipc.ts`）と、ワイヤ上の型（`src/wire.ts`）                                                                                                                                                   |
| `packages/core/`             | 契約・承認カードの状態機械・判断待ちの盤・入力キー判定、サーバーとの通信層（`live.ts`）、見せているカードの版の管理（`approval-desk.ts`）、決定の結果の保持（`decision-desk.ts`）、引き継ぎ欄の保持（`handover-desk.ts`） |
| `packages/ui/`               | 自前の UI 部品                                                                                                                                                                                                            |
| `packages/tokens/`           | デザイントークンの正本 JSON を CSS 変数に写す変換と、画面用の CSS を作る生成スクリプト                                                                                                                                    |
| `packages/i18n/`             | ja・en の画面文言カタログと文言の取得                                                                                                                                                                                     |
| `packages/logging/`          | main のログの包み。秘密を伏せる処理（`redact.ts`）と、回しながら書くファイル（`file-log.ts`）                                                                                                                             |
| `packages/user-errors/`      | エラーを種類に分け、利用者に見せる文のキーと参照番号に変える包み                                                                                                                                                          |
| `test/`                      | `bun test` の前に読むもの（環境変数と HOME の切り離し、happy-dom、Octane のコンパイラを通す bun のプラグイン）と、偽の Pelway サーバー（`fake-pelway-server.ts`）、ストーリーの検査（`ui-stories.test.ts`）               |
| `scripts/`                   | 開発と検査のスクリプト。`mise run client:dev` の本体は `dev.ts`                                                                                                                                                           |

`packages/contracts/src/generated/` には `pelway-contract` から ts-rs で書き出した契約型を置く。`mise run contract:typegen` で作り直す。

## デザイントークンの CSS 変数

`packages/tokens` は `../docs/design-system/tokens/pelway.tokens.json` を読み、4 テーマ（`light`、`dark`、`light-high-contrast`、`dark-high-contrast`）の CSS 変数に写す。正本 JSON は読むだけで書き換えない。変数名は leaf の `$extensions.pelway.css` が `--` で始まるときだけそれを使い、`--` で始まらない値とグループに付いた `css` は変数名として扱わず、`$extensions.pelway.cssPrefix` と leaf のパスから作る。`cssValue` の指定を優先し、参照は参照元の scope から `var(--...)` で正しく見え、かつ同名の宣言が cascade で参照先を隠さないときだけ `var` に写す。別テーマや base から mobile への参照のようにそもそも見えない参照は生成時に拒否し、mobile の値が同じ変数名の base を指すときや同名の上書きに隠されるときは参照先の実値に解決する。

desktop の `dev` と `build` では、`apps/desktop/electron.vite.config.ts` が `packages/tokens/src/write-themes-css.ts` を呼んで `apps/desktop/src/renderer/generated/tokens.css` を作る。このファイルは生成物なので git に入れない。`apps/desktop/src/renderer/index.html` は同じファイルを `<link rel="stylesheet">` で読み（`packages/ui` の部品の CSS は、隣の `app.css` が取り込む）、`<html>` に `data-pw-theme="light"` と `data-pw-platform="desktop"` を付ける。テーマを切り替えるときは `data-pw-theme` を 4 テーマのどれかに変える。mobile の値を使う場面では `data-pw-platform="mobile"` にする。

`packages/ui` の部品では、次のように CSS 変数を使う。

```css
.panel {
  color: var(--pw-ink);
  background: var(--pw-tile);
  border-radius: var(--pw-radius-tile);
  font: var(--pw-type-body);
  letter-spacing: var(--pw-type-body-letter-spacing);
}
```

typography の `--pw-type-*` は CSS の `font` shorthand なので、`font` プロパティに使う。letter spacing は shorthand に入らないため、同じ名前に `-letter-spacing` を付けた変数を併用する。`$extensions.pelway.letterSpacingCss` があるときは DTCG の代理値よりその指定を優先する。alpha が 1 未満の色は `color(srgb ...)` になる。

## 道具

- Node と mise の bun の版は、リポジトリの直下の `mise.toml` で固定する。mise の Node は開発の道具（electron-vite・Vite・Octane のコンパイラ）を動かすためのもので、アプリの中で動く Node は Electron に同梱のもの。lint に使う npm の `bun` 包みは別に `package.json` で固定する。
- 依存の版は `package.json` の `workspaces.catalog` にまとめる。`bunfig.toml` で、公開から 7 日以上経った版だけを入れる（例外は `bunfig.toml` の `minimumReleaseAgeExcludes`）。
- lint は npm の `bun` 包みに固定した canary `1.4.5-canary.20261215.1` の `bun lint`、整形は `bun fmt`、型検査は `bun check`、試験は `bun test`。`bun --version` は 1.5.0。依存の postinstall は走らせず、`scripts/canary-bun.ts` が lock で照合した OS ごとの本体を `--no-script` で起動する。canary の本体が script の起動失敗を報告しながら exit 0 で終わる出力（行頭の `error: Failed to run script lint:`。`posix_spawn` の失敗や spawn 自体の失敗）を検出したときは、ラッパーが失敗に直す。照合には ANSI の色を除いた写しを使い、利用者へ返す stderr はそのままにする。安定版の 1.4.5 には `bun lint` が無い。安定版に `bun lint` が入り、npm の `@types/bun` との組で `bun check` が通ることを確かめるまでは安定版へ戻さない。

## 使い方

リポジトリの直下で次を実行する。

```bash
mise run client:bootstrap   # 依存を入れる（Electron の本体は、使うタスクが取ってくる）
mise run client:dev         # ローカルの Pelway サーバーと Electron の開発版を一緒に起動する
mise run client:stop        # この worktree の client:dev を止める
mise run client:storybook   # UI 部品のカタログ（Storybook）を開く
mise run client:verify      # client/ の自動検査をまとめて回す（内容は mise.toml。mise run verify からも回る）
mise run client:vrt         # カタログの全ストーリーを撮り、基準の画像と比べる
mise run client:e2e         # ビルドしたアプリを Electron とブラウザで開いて試験する（docs/client-ui-testing.md の 5 節）
mise run client:real-server # 通信層を、ビルドした本物のデモサーバーにつないで試験する
mise run desktop:package    # この OS 向けの署名なしの配布物を作る（下の「配布物を作る」）
mise run desktop:verify-package # 作った配布物を検査し、sha256 を出す
```

デモ機の Windows で、まっさらな状態から起動する手順と実機での確認項目は [docs/testing/windows-client-dev.md](../docs/testing/windows-client-dev.md) にある。

`client/` の中で個別に回すときは次のとおり。

```bash
bun fmt            # 整形する（検査だけなら bun fmt --check）
node scripts/canary-bun.ts lint   # canary の bun lint（client:verify と同じ入口）
bun scripts/i18n-check.ts    # 文言カタログのキーの検査
bun scripts/ui-text-check.ts # JSX と利用者に見える属性のべた書き文言の検査
bun scripts/ui-foundation-check.ts # 素の部品・色や寸法のべた書き・使っていない CSS クラスの検査
node node_modules/knip/bin/knip.js   # 使っていないコードと依存の検査
(cd apps/desktop && node node_modules/electron-vite/bin/electron-vite.js build)   # desktop のビルド
bun scripts/verify-preload-bundle.ts # ビルドした preload のバンドルの検査
bun check          # 型検査
bun test           # 試験
```

lint を自動検査から呼ぶときは `bun run lint` を通さない。Bun は package script 本体の起動に失敗しても exit 0 で返ることがあり、このとき script が始まらないため script 側では失敗を検出できない。

## 複数の worktree で同時に動かす

`mise run client:dev` は worktree ごとに開発サーバーのポートを割り当て、次からも同じポートを使う。そのポートをほかのプロセスが使っているときは、割り当て直す。同じ worktree で 2 つ同時には動かせない。

割り当ての記録は、どの worktree からも見える 1 つのファイル `${XDG_STATE_HOME:-~/.local/state}/pelway/client-dev/instances-v1.sqlite`（Windows では `%LOCALAPPDATA%` の下）に置く。ポート、サーバーのアドレス、動かしたプロセスの PID が入る。消えた worktree の分は、次にどこかで `client:dev` を起動したときに空く。中身は次のコマンドで見られる。

```bash
bun -e 'import { Database } from "bun:sqlite"; console.table(new Database(process.argv[1], { readonly: true }).query("SELECT * FROM instances").all())' \
  "${XDG_STATE_HOME:-$HOME/.local/state}/pelway/client-dev/instances-v1.sqlite"
```

Electron のユーザーデータは、worktree の中の `client/apps/desktop/.dev-user-data/`（git の対象外）に置く。消すと開発版の状態が初期化される。

`mise run client:stop` は、この worktree の記録にある PID のプロセスだけを止める。プロセスの名前では探さない。PID が別のプロセスに使い回されていれば、止めない。

## 動いている開発版を外から読む・撮る・操作する

`PELWAY_CLIENT_DEBUG=1` を付けて起動した開発版には、`scripts/dev-drive.ts` がデバッグポート（CDP）でつなぎ、窓の中を読み書きする。つなぐ先は、同じ worktree の `client:dev` で動いている開発版だけである。

```bash
PELWAY_CLIENT_DEBUG=1 mise run client:dev   # 別の端末で動かしておく

bun client/scripts/dev-drive.ts text                  # 画面の文言を出す
bun client/scripts/dev-drive.ts screenshot shot.png   # 窓の中を撮って保存する（同じ名前のファイルがあれば失敗する）
bun client/scripts/dev-drive.ts type --role textbox --name メッセージ --text こんにちは --write
bun client/scripts/dev-drive.ts click --role button --name 投稿 --write
```

- `click` と `type` はアプリの状態を変えるので、`--write` を付けないと何もせずに失敗する。
- 要素は、支援技術に見える役割と名前で指す。合う要素が無いときは、同じ役割の要素の名前を並べて失敗する。
- `type` は `input` と `textarea` の末尾に文字を足す。いま入っている文字は消さない。
- ポートは開いている間、この PC のどのプログラムからも操作できる。そのため普段の `client:dev` でも、パッケージにした版でも、起動引数で指定されても開かない（`apps/desktop/src/main/debug-port.ts`）。

## 配布物を作る

`mise run desktop:package` は、動かした OS 向けの配布物だけを `apps/desktop/dist/<系統>/` に作る。`mise run desktop:verify-package` は、最後のビルドが作った配布物の fuse・asar・ライセンスの一覧・自動更新の設定を確かめて sha256 を出し、外れがあれば失敗する。Linux では AppImage の中を、Windows と macOS ではインストーラーに詰めた元のフォルダを見る。

```bash
mise run desktop:package && mise run desktop:verify-package
PELWAY_DESKTOP_CHANNEL=production mise run desktop:package   # 本番の版。検査のときも同じ値を渡す
```

- 系統は `PELWAY_DESKTOP_CHANNEL` で選び、未設定なら試しの版になる。名前・アプリの ID・アイコンは `apps/desktop/packaging/channel.ts` で分ける。開発版（`client:dev`）のアイコンは `apps/desktop/src/main/window-icon.ts` が選ぶ。名前が違うので、ユーザーデータは系統ごとに分かれる。
- 設定は `apps/desktop/electron-builder.config.ts`。証明書を使った署名はしない（macOS は、起動に要る ad-hoc の署名だけを付ける）。署名して作るときの設定は `electron-builder.signed.config.ts` に分けてあり、まだどのタスクからも使わない。
- 検査が求める fuse の値は `apps/desktop/packaging/verify.ts` が設定とは別に持つ。fuse を変えるときは両方を直す。
- fuse で有効にした asar の完全性の検査を、起動のときに実際に行うのは Windows と macOS だけで、Linux の Electron は行わない。
- ライセンスの一覧は、配布物の `resources/licenses/` に入る。npm の分は、`apps/desktop/package.json` の `dependencies` から末端までたどって作る。`devDependencies` は入らないので、画面や main に含める依存は `dependencies` に書く。
- AppImage の起動スクリプト（electron-builder が作る）は、ユーザー名前空間を使えない Linux では `--no-sandbox` を付けてアプリを起動する。配布版はこのとき、理由を出して終わる（`apps/desktop/src/main/start-main.ts`）。

### 自動更新

Windows と Linux の配布版は、起動のときに新しい版を確かめて取っておき、アプリの終了のときに入れ替える（`apps/desktop/src/main/updater.ts`）。結果は画面の知らせに、詳しい経過はログに出る。macOS と開発版は確かめない。

- 取得先は `apps/desktop/packaging/channel.ts` で系統ごとに決める。ホスト名は仮のもので、差し替えるまでの配布版は、起動のたびに新しい版を取得できなかったと知らせる。
- 前の版から更新できることは、次のコマンドで確かめる。2 つの版を一時フォルダに作り、手元の偽のサーバーから配って、入れ替わった版が起動するところまで進める。Linux だけで動き、`xvfb-run` が要る。

```bash
mise run desktop:upgrade-check
```

### 配布の割合を確かめる

割合を入れた更新の manifest を手元に作るときは `mise run desktop:rollout` を使う。正本と検査の規則は [ADR 0014](../docs/adr/0014-desktop-client-electron.md) の「配布経路」「段階的な公開」、試験用の環境変数は `apps/desktop/packaging/rollout.ts` を見る。

### リリースの配布物を作る

`.github/workflows/desktop-release.yml` が、3 つの OS の配布物を同じコミットから作り、`SHA256SUMS`・SBOM・artifact attestation・Windows と Linux の更新の manifest（`latest.yml`・`latest-linux.yml`）を付ける。始めるのは手動か、ほかの workflow からの `workflow_dispatch` だけ。

```bash
gh workflow run desktop-release.yml --ref <ブランチ>          # dry-run。配布物は実行の成果物に残り、Release とタグには触れない
gh workflow run desktop-release.yml --ref desktop-vX.Y.Z      # 公開。タグと、そのタグの下書きの Release が先に要る
gh attestation verify <配布物> --repo hatai/Pelway --signer-workflow hatai/Pelway/.github/workflows/desktop-release.yml --source-ref refs/tags/desktop-vX.Y.Z
```

- dry-run の配布物にも attestation が付く。リリースのものかは `--source-ref` がタグかどうかで見分ける。
- 公開した Release の添付は変えられず、同じタグ名も使い直せない。取り下げの手順は [ADR 0014](../docs/adr/0014-desktop-client-electron.md) の「配布経路」。
- 公開の実行が終わるまで、その Release とタグを手で変えない。確かめてから公開するまでの間に変えられると、防ぐ手段が GitHub に無い（タグが無いまま公開すると、GitHub がタグを作る）。
- 途中で失敗した公開は、下書きのままなら、失敗したジョブをやり直せる。
- SBOM は `mise run desktop:sbom` が、配布物ごとに `<配布物の名前>.cdx.json` として作る。

## 起動時間・メモリ・CPU を測る

変更の前と後で 1 回ずつ測り、結果の差を出す。測れるのは Linux だけで、窓を出せる環境が要る。1 回の測定はビルドを除いて約 1 分かかる。

```bash
mise run client:perf -- --out before.json   # 変更の前のコミットで
mise run client:perf -- --out after.json    # 変更の後のコミットで
bun client/scripts/perf.ts compare before.json after.json
```

`client:perf` はアプリをビルドし、専用のデモサーバーにつないで繰り返し起動する。シェルに設定した `PELWAY_` で始まる環境変数は使わない。出す値は、各回の中央値である（回数は `--runs` で変える）。開発サーバーは使わないので、`client:dev` の体感とは違う。

| 項目       | 測り方                                                                                                                                     |
| ---------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| 最初の描画 | Electron のプロセスを起動する直前から、画面に最初の文字か画像が描かれる（First Contentful Paint）まで                                      |
| PSS・RSS   | 起動が落ち着いた後の、main とその子孫（zygote・GPU・utility・renderer）の `/proc/<pid>/smaps_rollup` の合計                                |
| CPU        | 何も操作しない間に、同じプロセス木（間に終わった子を含む）が使った CPU 時間の割合。1 コアを使い切ると 100%。終わった子の分は親の種別に入る |

- ADR 0014 のメモリの目標とは PSS の合計で比べる。RSS は、プロセスどうしで共有する分を重ねて数えるので、合計が実際より大きく出る。
- 測る間は、ビルドや試験など CPU を使うものを止め、窓を隠さない。最初の描画の記録が無い回があると、測定は失敗する。
- 比べるのは同じ PC で測った結果どうしにする。OS・CPU・画面・待ち時間が違うと、`compare` が警告を出す。
- `compare` が「ばらつき内」と付けた差は、前と後で各回の値の範囲が重なっている。変わったと判断しない。負荷平均が高いときは、ほかの作業が動いていたので測り直す。各回の値は、保存した JSON の `runs` にある。

## デモサーバーへの接続

`mise run client:dev` は、`pelway-demo-server` をビルドして起動し、待ち受けたアドレスを `PELWAY_SERVER_URL` で Electron に渡す。窓を閉じるか端末で Ctrl+C を押すと、サーバーも止まる。サーバーが起動できないときは Electron を起動しない。WSL で `Missing X server or $DISPLAY` と出て窓が開かないときは、`/tmp/.X11-unix/X0` があるのを確かめ、`export DISPLAY=:0` の後に起動し直す。サーバーのポートは、指定が無ければサーバーの既定値を使う。既定値を使う `client:dev` がほかの worktree で動いているときだけ、空いているものを OS が選ぶ。

ポートを決めて使うときは、どちらか一方の変数を渡す。

```bash
PELWAY_SERVER_URL=http://127.0.0.1:9999 mise run client:dev
PELWAY_DEMO_BIND_ADDR=127.0.0.1:9999 mise run client:dev
```

renderer はサーバーへ直接 fetch する。接続先は main が決め（`server-config.ts`）、CSP の `connect-src` は同一オリジン（開発版では Vite の HMR を含む）とその接続先の Origin だけを許す（`csp.ts`）。ページの Origin は開発版が `http://localhost:<割り当てたポート>`、配布版が `pelway://app` と違う。`client:dev` は、この 2 つを許す設定でサーバーを起動する。`PELWAY_CORS_ALLOWED_ORIGINS` を自分で設定したときはその値をそのまま使うので、割り当てたポートの Origin も入れる。

割り当ての後に開発サーバーのポートがほかのプロセスに取られたとき、`client:dev` は別のポートへ移らずに失敗する。移ると Origin が変わり、サーバーの CORS に拒まれるためである。

### サーバーが許す Origin の設定

デモサーバーは、起動時に環境変数 `PELWAY_CORS_ALLOWED_ORIGINS` から、応答を許す Origin の一覧を読む。未設定なら、既定の `pelway://app` と loopback の開発サーバー `http://localhost:5173` だけを許す。値はカンマ区切りで書き、次の例は `client:dev` に渡す形で、`http://localhost:5173` のポートは、`client:dev` が起動時に出すポートに合わせる。

```bash
# 既定の 2 つに、別のポートの開発サーバーを 1 つ足す
PELWAY_CORS_ALLOWED_ORIGINS="pelway://app,http://localhost:5173,http://localhost:4173" \
  mise run client:dev
```

- 設定した値は既定に足されず、既定を置き換える。既定の Origin も使い続けるときは、例のように一緒に書く。
- 値は `scheme://host[:port]` の形で書く。照合は要求の `Origin` ヘッダーとの完全一致で、`http://localhost:5173` を許しても `http://127.0.0.1:5173` は許さない。カンマの前後の空白は無視する。
- 次の値が 1 つでもあれば、サーバーは起動しない: `*` やワイルドカード（`http://*.example` など）、path（末尾の `/` だけでも）・query・fragment・`user@` の付いた値、空の要素（空文字や末尾のカンマ）、scheme の無い値（`localhost:5173`・`null` など）、0〜65535 を外れたポート。UTF-8 でない値でも起動せず、既定には戻さない。

## 画面の文言

画面に出す文言は `packages/i18n` のカタログにキーで置き、`message(locale, key, values)` で引く。文言を足すときは ja・en の両方へ同じキーと同じプレースホルダで入れる（禁止表記は `index.test.ts` と `scripts/tests/repo-doc-invariants.test.sh` が検査する）。

カタログのキーは `bun scripts/i18n-check.ts` が検査する。見つける誤りは `scripts/i18n-check.test.ts` に並べてある。未使用の判定では、`apps/desktop/src/main`・`apps/desktop/src/renderer`・`packages/ui`・`packages/user-errors`（試験とストーリーを除く）の `message`・`text` に渡したキーを数える。引数で受け取ったキーや、別のファイルで決めたキーまではたどれない。使っているのに未使用と出たときは、キーを文字列で書いた宣言に、`MessageKey[]` や `{ key: MessageKey; id: string }[]` のように型を直接書く（別名の型の中の `MessageKey` は読まない）。

`mise run client:verify`（したがって `mise run verify`）は、この検査に続けて `bun scripts/ui-text-check.ts` を `bun check` と試験の前に実行し、`apps/desktop/src/renderer` と `packages/ui` （試験とストーリーを除く）での JSX の文言のべた書きと、文字列で書いた `aria-label`・`alt`・`placeholder`・`title` を検査する。

## UI の基盤の検査

`mise run client:verify`（したがって `mise run verify`）は `bun scripts/ui-foundation-check.ts` を回し、`apps/desktop/src/renderer` と `packages/ui` の画面のコード（試験とストーリーを除く）が、`packages/ui` の部品とデザイントークンを通しているかを確かめる。数える違反の種類は `scripts/ui-foundation-check.ts` の `LABELS`、例は `scripts/ui-foundation-check.test.ts` にある。1 件でもあれば失敗する。

- 素の部品を指摘されたら、`@pelway/ui` の部品を使う。無ければ `packages/ui` に足す。
- 値を指摘されたら、トークンの CSS 変数に替える。配置だけの宣言で、値に意味が無いものは、`STRUCTURAL` に性質を足す。
- 使っていない CSS クラスは消す。使っているとみなすのは、`class` に渡した式から同じファイルの中でたどれる名前なので、クラス名は使うファイルの中に書く。`` `pw-tone-${tone}` `` のように組み立てた名前は、式の所を何にでも当てて使っているとみなすので、その形のクラスの消し忘れは見つからない。
- UI ライブラリの import は、この検査ではなく `bunfig.toml` の依存の向きの lint が止める。

## 試験の書き方の lint

`bunfig.toml` は `scripts/test-hygiene.ts` の `pelway-test/*` を `*.test.ts` と `*.test.tsx` にだけ当てる。規則ごとの正例と負例は `scripts/test-hygiene-fixtures/` にあり、`scripts/test-hygiene.test.ts` が、正例では診断が出ないことと、負例では `// flag` の行だけに診断が出て lint が失敗することを確かめる。fixture は lint と型検査の対象から外すため、拡張子を `.ts` にしていない。

| 規則                                    | 止めるもの                                                                                                           | 理由と代わり                                                                                                                                                                                                                                                       |
| --------------------------------------- | -------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `pelway-test/no-snapshot-tests`         | `toMatchSnapshot`、`toMatchInlineSnapshot`、`toMatchFileSnapshot`、スナップショットで例外を確かめるマッチャー        | 写しの差分は、変わった値が振る舞いに関わるかを示さない。壊れてほしい値を `toEqual` などで直接確かめる                                                                                                                                                              |
| `pelway-test/no-class-assertions`       | `toHaveClass`                                                                                                        | CSS クラスは見た目を出す実装で、利用者の操作や読み上げの契約ではない。操作できないことなどは `disabled` や `aria-*` で確かめ、形や配置はストーリーと VRT で確かめる                                                                                                |
| `pelway-test/no-class-selector-queries` | `querySelector`・`querySelectorAll`・`closest` に渡したクラスセレクター                                              | クラス名や DOM の入れ子を変えただけで、振る舞いが変わらなくても試験が壊れる。role・名前・ラベル・見える文字で見つける。見つけられないときは試験だけの逃げ道を足さず、部品の意味づけを直す                                                                          |
| `pelway-test/no-inner-html-assertions`  | `innerHTML`・`outerHTML` を `expect` に渡すこと                                                                      | 要素の入れ子やエスケープの写しは実装である。HTML として解釈されないことや見える文字は、要素と文字列で確かめる                                                                                                                                                      |
| `pelway-test/no-testid-queries`         | `getByTestId`・`queryByTestId`・`findByTestId` と、それぞれの複数形                                                  | 試験だけの id は、利用者や支援技術がその要素を見つけられることを示さない。role・名前・ラベルで見つける                                                                                                                                                             |
| `pelway-test/no-sleep-in-tests`         | 試験の本体の中で await する固定時間の待ち（Promise を成功させる 0 より長い `setTimeout` と、0 より長い `Bun.sleep`） | 実際の時計に任せた待ちは、遅い環境では不調になり、速い環境では試験を遅くする。見える条件・要求の完了・偽のタイマー・制御したタイマーで待つ。`0` のイベントループ譲渡と、失敗時の期限は止めない。条件を調べて繰り返すヘルパーの間隔は、この規則の直接の対象ではない |
| `pelway-test/no-module-mocking`         | `mock.module`、`vi.mock`、`vi.doMock`、`vi.unstable_mockModule`、`jest.mock`                                         | モジュールの差し替えは import の配線に依存し、製品の境界を通らない試験になりやすい。依存を引数で渡すか、偽の Pelway サーバーのように境界の契約を守る偽物を使う。Electron や OS の境界は小さく包んで差し替える                                                      |

見た目だけの確認は、原則としてストーリーと VRT に置く。CSS 変数との結線そのものが対象の試験では `getComputedStyle` を使うことがあるが、その試験でも要素は role などで見つける。

## 部品のカタログ（Storybook）

`mise run client:storybook` で、`packages/ui` の部品を状態ごとに単独で開ける。サーバーも Electron も要らない。設定は `packages/ui/.storybook/`、ストーリーは部品の隣の `<部品の名前>.stories.tsx` に置く。

- `packages/ui` に部品を足すときは、同じ変更でストーリーも足す。export した部品にストーリーが無いか、最初の表示でエラーになるストーリーがあれば、`test/ui-stories.test.ts` が失敗する。
- カタログの上のツールバーで、部品に出す言語と配色を切り替えられる。`locale` を受け取る部品には、ストーリーに書いた初期値ではなくツールバーで選んだ言語が渡る。
- 言語だけが違うストーリーは足さない。英語で見たいときはツールバーを English にする。
- 部品に状態や見た目を足す・変えるときは、その状態のストーリーも同じ変更で足す・直す。操作した後にだけ出る状態（失敗の表示など）は、`play` でその操作をして、表示が出るまで待つ。状態の抜けは検査では見つからないので、レビューで見る。
- `test/ui-stories.test.ts` は、全ストーリーを `play` まで進めてから document 全体を axe-core で調べ、違反があれば失敗する。部品だけのカタログにはページの唯一の `<h1>` が無いのが普通なので `page-has-heading-one` だけ外し、landmark やページの題名などのページ単位のルールは残す。許す例外が要るときは `client/test/axe-exceptions.ts` に理由を書いて足す。テストの中で個別に除外しない。
- meta の `component` には、見せる部品を `packages/ui/src/story.tsx` の `asReact` で包んで渡す。検査はこれで部品とストーリーを結び付ける。共通の見本は `story-fixtures.ts` にある。見本には架空のデータだけを書く。
- callback には `storybook/test` の `fn()` を渡す。呼ばれた内容が Actions に出る。
- Storybook は React 用のもので、`asReact` が Octane の部品を載せる（[Octane の公式の例](https://github.com/octanejs/octane/tree/main/examples/storybook)と同じ形）。React はストーリー（`*.stories.tsx`）・`src/story.tsx`・Storybook の設定（`.storybook/preview.ts`）だけが使い、製品のコードからの import は lint が止める。
- `packages/ui` の部品のファイルは `/** @jsxImportSource octane */` で始める。無いと Storybook が React の部品として変換する（`test/ui-stories.test.ts` が止める）。ストーリーの中で JSX を書くときは `/** @jsxImportSource react */` で始める。
- Storybook・React・Octane の版を上げたら、カタログを開いて、部品が出ることと、Controls で値を変えられることを確かめる。

## 部品の画像の比較（VRT）

`mise run client:vrt` は、カタログの全ストーリーを Chromium で撮り、`packages/ui/vrt/stories.e2e.ts-snapshots/` の基準の画像と比べる。言語だけが違うストーリーは足さないが、英語で撮る対象は `packages/ui/vrt/stories.e2e.ts` の `ENGLISH_TARGETS` が持ち、toolbar の English に切り替えて日本語とは別名の基準と比べる。違えば失敗し、出力の `diff:` の行が、違う所を示す画像を指す。CI の画像は残らないので、手元で回して見る。

- 見た目を変える・ストーリーを足すときは、`mise run client:vrt -- -u` で基準を撮り直し、画像を見て確かめてから同じ変更でコミットする。PR では、GitHub の差分の画面で変更の前後を見比べる。
- `-u` は、撮るたびに画像が変わるストーリーでも合格になる。撮り直した後に `mise run client:vrt -- --grep <ストーリーの id> --repeat-each 5` で比べ、毎回合うことを確かめる。id は基準の画像のファイル名の `-chromium-linux.png` より前の部分（例: `badge--info`）。会話がスクロールするストーリーで位置が 1px ずれることがあり、スクロールしない長さの内容にすると安定する。
- 道具が縁のぼかしとみなした違いは数えないので、角の丸みの 1px の違いのような小さな変更は、合格でも見逃していることがある。
- 意図していない画像まで変わったら、撮り直さずに原因を直す。
- ストーリーを消す・名前を変えるときは、前の画像を消す。残っていると失敗する。
- 確かめてあるのは Ubuntu だけ。Windows では WSL の Ubuntu の中で動かす。書体と文字の描き方は固定してある（`packages/ui/vrt/fonts.conf`）。絵文字は 1 色で出る。文字が出ないときは、`mise run client:e2e-browsers chromium` で OS の書体を入れる（sudo を使う）。
- ブラウザ・書体・Storybook の版を上げたら、同じ PR で撮り直す。
- `mise run verify` には入らない。CI では `.github/workflows/client-e2e.yml` が回す。必須チェックではない。

## 利用者に見せるエラー

エラーを画面に出すときは `packages/user-errors` を通す。`toUserError(error)` が種類・文のキー・参照番号に変え、`userErrorMessage(locale, error)` が画面の言語の文にする。種類とキーの一覧は `src/index.ts` の `USER_ERROR_KEYS`。

- main のハンドラが失敗したときは、throw せずに `{ error: toUserError(error) }` を返す。throw すると、Electron が元のエラーの文を画面に送る。信頼しない送り元を拒むときだけは throw する。
- 参照番号に入れるのは、`src/index.ts` の一覧にある code と HTTP のステータスだけにする。`code` や `message` には秘密が入りうるので、一覧に無い値は書き写さない。種類は、一覧の code のほかに HTTP のステータスやエラーの名前からも決め、どれでも決まらなければ「不明」にする。
- 種類を足すときは、`packages/contracts/src/ipc.ts` の `UserErrorKind`、`USER_ERROR_KEYS`、ja・en のカタログを同じ変更で直す。

## ログと、終わり方の記録

main のログは `packages/logging` を通して、ユーザーデータのフォルダの `logs/` に書く。クラッシュダンプも同じフォルダの中に残り、どちらも外へは送らない（ADR 0014 の「クラッシュとログ」）。

- トークンなどの秘密を読み込む処理を足すときは、使う前に main の `redactor.register` に渡す。形で見分けられない値は、登録しないと伏せられない。
- 利用者は、メニューの「診断情報」か復旧の窓から、ログとクラッシュダンプを zip に書き出せる（`apps/desktop/src/main/diagnostics.ts`）。書き出すときにもう一度伏せるが、ダンプはメモリの写しなので、登録も既知の形も無い秘密は残ることがある。
- 起動と終了の記録は `apps/desktop/src/main/start-attempts.ts` が書く。前回きれいに終わらなければ画面で知らせ、画面を出す前の失敗が続くと復旧の窓を出す。開発版を強制終了した次の起動でも、同じ知らせが出る。

## 言語ごとの表示確認

文言のはみ出しとクリップは自動計測ではなく、画面を開いて確認する。`PELWAY_UI_LOCALE` は開発版だけで使う確認用の上書きで、Chromium の `--lang` に渡る。製品版では OS・ブラウザの言語を使う。

```bash
PELWAY_UI_LOCALE=ja mise run client:dev
PELWAY_UI_LOCALE=en mise run client:dev
```

それぞれ次を確認する。

- 画面に出る文言が指定した言語になっている
- 初期のウィンドウサイズで、文言が切れていない・重なっていない・はみ出していない
- ウィンドウを狭めたときも、意図した折り返し以外のクリップ・重なり・横方向のはみ出しがない

問題を見つけたときは、言語・ウィンドウサイズ・見え方が分かるスクリーンショットを添えて直すか Issue に残す。

## TypeScript の型エラーラチェット

まだ tsconfig で有効化できない TypeScript の厳格化オプションは、`client:type-ratchet` でエラー件数を `type-ratchet-baseline.json` 以下に縛る。普段は `mise run client:verify`（したがって `mise run verify`）から回る。エラーが増えたときは失敗し、減ったときも基準値を更新するまでは失敗する。

```bash
mise run client:type-ratchet                  # 基準値どおりか検査する
mise run client:type-ratchet-update           # 減った件数だけを基準値へ反映する
mise run client:type-ratchet-add <option>     # 新しい compiler option を現在の件数で追加する
```

更新は悪化した件数を自動で基準値へ入れない。悪化と改善が混ざったときは改善分だけが書き込まれ、悪化が残る限り終了コードは失敗になる。更新と追加は flock で直列化し、書き込みの直前に基準値が読み取り時から変わっていないかを確かめる。別の更新が先に入っていたときは上書きせず失敗するので、もう一度実行する。ロックはファイルの残存ではなくプロセスが持つ flock だけを見るため、中断したプロセスの残りでは止まらない。ファイルを rename したときは、基準値のパスを同じ変更で手動で移す。オプションのエラーが 0 件になったら、ラチェットで縛り続けず、tsconfig で有効化して基準値から外す。0 件のオプションは `client:type-ratchet-add` に拒否される。Windows では flock を使う書き込みができないため、更新と追加は理由を出して止まる。基準値の更新と追加は WSL か Linux で実行する。

## 使っていないコードの検査

`mise run client:verify`（したがって `mise run verify`）は [knip](https://knip.dev) を回し、使っていないファイル・export・型・依存と、`package.json` に記載の無い依存があれば失敗する。設定と、除外ごとの理由は `knip.jsonc` にある。

- 指摘されたものは消すか、`export` を外す。残す理由があるときだけ、`knip.jsonc` に除外を足すか、その export に `@public` を付け、コメントに理由を書く。
- 直接起動するスクリプトや、道具が読む設定・前処理のファイルを足したときは、`knip.jsonc` の `entry` に足す。knip が `package.json` などから自分で見つけるファイルも、`entry` に無いと使わない export を見逃す。
- 試験だけが使う export は、使っているものとして数える。
- `client/package.json` に書いた依存は、どの包みから import しても記載があるものとして扱う。包みの `package.json` への書き忘れは、この場合は見つからない。

## IPC のチャンネルを足すとき

`packages/contracts/src/ipc.ts` に宣言し、main のハンドラ（送り元を `isTrustedSender` で確かめる。`scripts/tests/repo-doc-invariants.test.sh` が静的検査する）、preload、画面の模擬を同じ変更で直す。模擬は preload の橋の第 2 の実装で、`apps/desktop/src/renderer/preview/mock-bridge.ts` の 1 か所に置く。チャンネルを使う画面を別の変更（分割した PR など）に分けるときも、模擬は宣言と同じ変更で足す（宣言にあって模擬に無いチャンネルがあると、隣の `mock-bridge.test.ts` が失敗する）。画面の試験は `installMockBridge` で模擬を入れ、応答を変えたいチャンネルだけを引数で差し替える。main が `@pelway/contracts` などの `packages/` の包みを、直接またはほかの包みを通して実行時に読むなら、`apps/desktop/electron.vite.config.ts` の main で bundle 対象にする（既定では dependencies が bundle の外に置かれ、Electron の ESM ローダーは読めない。`electron.vite.config.test.ts` が確かめる）。`@octanejs/electron` から使うのは、`invoke`/`on` だけで動くフック（`useInvoke`・`useInvokeState`・`useIpcEvent`）と試験用の模擬（`installElectronBridge`）だけで、組み込みの `octane:*` チャンネルは使わない（`scripts/tests/repo-doc-invariants.test.sh` が静的検査する）。

main のハンドラは、引数を読む前に送り元を確かめる。雛形は次の形にする。信頼しない送り元は throw して拒み、それ以外の失敗は Electron が元のエラーの文を画面へ送らないように `{ error: toUserError(error) }` で返す。

```ts
ipcMain.handle(EXAMPLE_CHANNEL, async (event, value) => {
  if (!isTrustedSender(event as IpcEventLike, trustedOrigin)) {
    throw new Error("untrusted IPC sender");
  }
  try {
    // ここから先で value を読み、検査してから処理する。
    return await handleExample(value);
  } catch (error) {
    return { error: toUserError(error) };
  }
});
```
