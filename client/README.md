# client

Pelway のデスクトップアプリ（Electron）と、その画面（Octane）を置く。決定と構成の正本は [ADR 0014](../docs/adr/0014-desktop-client-electron.md)。

## 構成

| パス                         | 中身                                                                                                             |
| ---------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `apps/desktop/src/main/`     | Electron の main。窓、セキュリティの既定（`security.ts`）、同梱の資産を出す `pelway://app/`（`app-protocol.ts`） |
| `apps/desktop/src/preload/`  | 画面に出す IPC の橋（`bridge.ts`）。`packages/contracts` で宣言したチャンネルだけを通す                          |
| `apps/desktop/src/renderer/` | 画面の殻。CSP は `index.html` に書く                                                                             |
| `packages/contracts/`        | IPC のチャンネルの一覧（`src/ipc.ts`）                                                                           |
| `packages/core/`             | `pelway-client-core` を TypeScript に移したもの（今は空）                                                        |
| `packages/ui/`               | 自前の UI 部品                                                                                                   |
| `packages/tokens/`           | デザイントークンの正本 JSON を CSS 変数に写す変換と、画面用の CSS を作る生成スクリプト                           |
| `packages/i18n/`             | 画面の文言（今は空）                                                                                             |
| `test/`                      | `bun test` の前に読むもの（happy-dom と、Octane のコンパイラを通す bun のプラグイン）                            |

`packages/contracts/src/generated/` には `pelway-contract` から ts-rs で書き出した契約型を置く。`mise run contract:typegen` で作り直す。

## デザイントークンの CSS 変数

`packages/tokens` は `../docs/design-system/tokens/pelway.tokens.json` を読み、4 テーマ（`light`、`dark`、`light-high-contrast`、`dark-high-contrast`）の CSS 変数に写す。正本 JSON は読むだけで書き換えない。変数名は leaf の `$extensions.pelway.css` が `--` で始まるときだけそれを使い、`--` で始まらない値とグループに付いた `css` は変数名として扱わず、`$extensions.pelway.cssPrefix` と leaf のパスから作る。`cssValue` の指定を優先し、参照は参照元の scope から `var(--...)` で正しく見え、かつ同名の宣言が cascade で参照先を隠さないときだけ `var` に写す。別テーマや base から mobile への参照のようにそもそも見えない参照は生成時に拒否し、mobile の値が同じ変数名の base を指すときや同名の上書きに隠されるときは参照先の実値に解決する。

desktop の `dev` と `build` では、`apps/desktop/electron.vite.config.ts` が `packages/tokens/src/write-themes-css.ts` を呼んで `apps/desktop/src/renderer/generated/tokens.css` を作る。このファイルは生成物なので git に入れない。`apps/desktop/src/renderer/index.html` は同じファイルを `<link rel="stylesheet">` で読み、`<html>` に `data-pw-theme="light"` と `data-pw-platform="desktop"` を付ける。テーマを切り替えるときは `data-pw-theme` を 4 テーマのどれかに変える。mobile の値を使う場面では `data-pw-platform="mobile"` にする。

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

- Node と bun の版は、リポジトリの直下の `mise.toml` で固定する。mise の Node は開発の道具（electron-vite・Vite・Octane のコンパイラ）を動かすためのもので、アプリの中で動く Node は Electron に同梱のもの。
- 依存の版は `package.json` の `workspaces.catalog` にまとめる。`bunfig.toml` で、公開から 7 日以上経った版だけを入れる（例外は `bunfig.toml` の `minimumReleaseAgeExcludes`）。
- lint は canary 版の bun の `bun lint`（devDependency の `bun`。依存の postinstall は走らせず、`scripts/canary-bun.ts` が lock で照合した OS ごとの本体を起動する）、整形は `bun fmt`、型検査は `bun check`、試験は `bun test`。

## 使い方

リポジトリの直下で次を実行する。

```bash
mise run client:bootstrap   # 依存を入れる（Electron の本体は初めて起動したときに取ってくる）
mise run client:dev         # Electron の開発版を起動する
mise run client:verify      # 整形・lint・型検査・試験（mise run verify からも回る）
```

`client/` の中で個別に回すときは次のとおり。

```bash
bun fmt            # 整形する（検査だけなら bun fmt --check）
bun run lint       # canary の bun lint
bun check          # 型検査
bun test           # 試験
```

## TypeScript の型エラーラチェット

まだ tsconfig で有効化できない TypeScript の厳格化オプションは、`client:type-ratchet` でエラー件数を `type-ratchet-baseline.json` 以下に縛る。普段は `mise run client:verify`（したがって `mise run verify`）から回る。エラーが増えたときは失敗し、減ったときも基準値を更新するまでは失敗する。

```bash
mise run client:type-ratchet                  # 基準値どおりか検査する
mise run client:type-ratchet-update           # 減った件数だけを基準値へ反映する
mise run client:type-ratchet-add <option>     # 新しい compiler option を現在の件数で追加する
```

更新は悪化した件数を自動で基準値へ入れない。悪化と改善が混ざったときは改善分だけが書き込まれ、悪化が残る限り終了コードは失敗になる。更新と追加は flock で直列化し、書き込みの直前に基準値が読み取り時から変わっていないかを確かめる。別の更新が先に入っていたときは上書きせず失敗するので、もう一度実行する。ロックはファイルの残存ではなくプロセスが持つ flock だけを見るため、中断したプロセスの残りでは止まらない。ファイルを rename したときは、基準値のパスを同じ変更で手動で移す。オプションのエラーが 0 件になったら、ラチェットで縛り続けず、tsconfig で有効化して基準値から外す。0 件のオプションは `client:type-ratchet-add` に拒否される。

## IPC のチャンネルを足すとき

`packages/contracts/src/ipc.ts` に宣言し、main のハンドラ（送り元を `isTrustedSender` で確かめる）、preload、画面の模擬（`@octanejs/electron` の `installElectronBridge`）を同じ変更で直す。`@octanejs/electron` から使うのは、`invoke`/`on` だけで動くフック（`useInvoke`・`useInvokeState`・`useIpcEvent`）と試験用の模擬だけで、組み込みの `octane:*` のチャンネルに頼るフックとヘルパー（アプリの情報と終了・窓の状態と操作・テーマ・ダイアログ・シェル・クリップボード・ディスプレイの情報）は使わない。
