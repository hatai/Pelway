# verify-pelway のコマンド面（骨格）

この文書は、verify-pelway が持つべき検証面の契約である。**この時点で `launch` / `drive` / `prove` / `cleanup` の独立した実行ファイルは無い。** 現在の実行入口は `verify-run` で、その内部順序を将来の面に対応付ける。新しい駆動実装を足すときは、ここに書いた名前と責務から外れない。

## 目次

- 実行の単位
- `doctor`
- `launch`
- `drive`
- `prove`
- `cleanup`
- 現在の `verify-run` との対応
- 駆動実装への未決事項

## 実行の単位

1 回の検証は 1 つの run である。run は checkout の SHA、feature、起動した対象、証拠ディレクトリ、run-id を持つ。各段は同じ run-id を引き継ぎ、`cleanup` は成功・失敗・中断に関係なく最後に実行する。

標準の順序:

```text
doctor → launch → drive → prove → cleanup
```

- `doctor` は起動より前に実行し、前提が欠けていればそこで止める。
- `launch` から `prove` までの間に失敗しても、`cleanup` で run が起動したものだけを止める。
- 独立コマンド化しても、状態を別 run や別 checkout と共有しない。run をまたぐ永続デーモンは作らない。

## `doctor`

目的: 検証対象と環境が、意味のある証明を出せる状態かを起動前に判定する。

入力:

- 対象 checkout/worktree
- feature id または検証対象の面（`backend` / `client-ui`）
- 必要なら実行環境の種別（local/CI）

責務:

- repo の SHA、dirty state、必要な toolchain、依存、bootstrap 状態を確かめる。
- 起動対象の build artifact と source の新しさを確かめる。古い build や混ざった checkout を FAIL にする。
- port、ユーザーデータのディレクトリ、証拠ディレクトリ、lock、表示サーバー、xvfb、Electron binary などの前提を確かめる。
- 既に動いている Pelway や、どの checkout のものか分からない開発インスタンスに黙って接続しない。run が所有しない process への接続は FAIL にする。
- 不足を勝手に直さない。修復が必要なら、何を変えるかを報告するにとどめる。

出力:

- `PASS` / `FAIL` と、失敗した前提ごとの理由。
- 直し方の最小コマンド。推測で直す手順は書かない。

## `launch`

目的: run が所有する隔離済みの対象を起動する。

責務:

- backend なら公開 HTTP 境界で起動し、client-ui なら実際の Electron runtime で起動する。
- port、データディレクトリ、ユーザーデータのディレクトリ、log、PID、証拠ディレクトリを run-id に紐付ける。checkout/worktree と run ごとに隔離し、利用者の開発インスタンスと衝突させない。
- client-ui のユーザーデータは run 専用の一時領域に置き、証拠に必要な部分だけを選んで残す。利用者の開発プロファイルや共有プロファイルは読み取りにも使わない。
- 起動引数と環境変数を記録する。secret は値ではなく名前だけ記録する。
- readiness を公開境界で待つ。process が生きていることだけを準備完了の証拠にしない。
- client-ui を Electron で起動するときは、呼び出し元の環境をそのまま継承しない。`PATH`・`HOME`・表示サーバーなど必要な名前だけの許可リストを作り、秘密を含む環境では起動しない。driver が既定で `--no-sandbox` を付ける場合でも、Chromium sandbox を維持する option または起動方法を選び、維持できない環境では FAIL にする。
- CDP/remote debugging、main process の Node inspector などの debug interface は loopback に限定する。引数だけで信頼せず、起動後にすべての debug 用 listen address と所有 process を確かめる。本物の利用者プロファイル、共有プロファイル、run 外の既存インスタンスには接続しない。

出力:

- run-id、起動対象、endpoint、PID の所有関係、artifact の path、プロファイル/ユーザーデータのディレクトリ。
- 起動に失敗した場合は、読めた log と `FAIL`。

## `drive`

目的: 利用者に見える経路を通して状態を変える。

責務:

- backend では HTTP API、client-ui では実画面への入力と遷移を使う。
- feature file に書いた user POV の順序を守る。内部的な関数呼び出し、直接 DB 更新、`Runtime.evaluate` での state 書き換えを証明の主経路にしない。
- 入力ごとに action、対象、待った条件、結果を記録する。
- 待機は可視状態や公開境界の変化で行う。固定 sleep だけで進まない。
- 駆動実装が内部診断 API を使う場合は、それを操作ではなく観測または test fixture の準備として区別する。

出力:

- action log。失敗時は最後に観測できた状態、スクリーンショットまたは response、console/log を残す。

## `prove`

目的: 最終状態と副作用が feature の期待に合うかを判定する。

責務:

- 見える状態、読み取れる副作用、永続化された結果を独立に確認する。
- UI では geometry/visibility/accessibility/DOM の観測、backend では HTTP response/store/status を使う。
- 「操作 API が成功を返した」だけで通さない。利用者が次に見る状態か、再度読んだ公開境界で確認する。
- `PASS` / `FAIL` / `SKIP` を区別する。判定不能や skip を PASS に畳まない。
- 証拠を evidence format に従って書く。

出力:

- 検証項目ごとの verdict、観測値、証拠 path、全体 verdict。

## `cleanup`

目的: run が起動したものだけを確実に止め、証拠を読める状態で残す。

責務:

- run が所有する process、port、lock、一時データディレクトリを止める/解放する。
- run 外の process を殺さない。所有関係が確認できないものは触らず報告する。
- cleanup の結果、残存 process、破棄した一時状態、保持した証拠を記録する。
- 証拠は消さない。checksum は cleanup 後の最終形に対して作る。

出力:

- `PASS` / `FAIL`、残存物の一覧、証拠ディレクトリ。

## 現在の `verify-run` との対応

| 骨格の段 | 現在の実装 |
|---|---|
| `doctor` | git/toolchain/道具/lock/build target の確認 |
| `launch` | `cargo build`、`demo-serve` の起動、ready 行、起動後の `env_check`、`seed_ready` |
| `drive` | `operate` の各 HTTP 要求 |
| `prove` | PASS/FAIL 行、steps/env/tools/build/network/proc-fd/server/demo-check |
| `cleanup` | `cleanup` と `publish_verdict` の checksum |

`verify-run` はこの 5 段を 1 つの bash 入口に畳んだものである。client-ui の駆動実装を追加するときも、この 1 入口で完結する形を保ち、利用者に長時間残るサービスを作らない。

## 駆動実装への未決事項

- UI 駆動の実装方式は hatai が最終決定する。調査と推奨は `docs/research/verify-pelway-driving.md` にある。
- Playwright Electron のような Node 依存の駆動実装を採用する場合、skill helper の制約（bash/POSIX/jq 等）とどう分離するかを実装 Issue で決める。駆動実装を skill helper に直接入れる前提にしない。
- CDP endpoint は起動時にだけ開く。remote debugging port を既定の dev 起動に常時開ける設計にはしない。
