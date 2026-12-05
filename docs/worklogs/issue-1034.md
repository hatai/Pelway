# Issue #1034 実装者メモ

## スコープ

- `.github/workflows/codeql.yml` を新設し、code scanning をデフォルトセットアップから advanced setup（main push・週次・手動）へ移す。
- `.github/workflows/actions.lock` を `scripts/agent-gh dev actions-lock` で再生成（codeql-action のエントリ追加）。
- 配線テスト `scripts/tests/codeql-workflow.test.sh` を新設。
- `docs/dev-environment.md` の CI 節に codeql の記述を追加。

## 既定からの逸脱

- `ready-for-agent` の付与を hatai の直接指示（「1 あなたが代わりにやってください」）により実装者が代行した。本来は人間が付ける決まり。

## 判断の記録

- rust の `build-mode` は `none` のみ対応（GitHub 公式ドキュメント）。rust-analyzer が build.rs とマクロをコンパイルするがフルビルドは行わず、rustup / cargo がランナーに必要。ubuntu-latest のプリインストールを使い、mise の rust は入れない（抽出にプロジェクトの toolchain 一致は不要で、数分のセットアップを省く）。
- concurrency は jactionlint の concurrency-limits ルールが要求するため置き、グループを sha にすることで「異なる push のスキャンはすべて完走」（verify と同じ待機置き換えの問題を避ける）と「同じ sha の重複だけ打ち切り」を両立させた。
- actions.lock の再生成は機械生成ファイル全体を対象に行うため、pullfrog.yml のエントリも含まれる（本 PR の対象外だが、lock は単一ファイルで部分再生成ができない）。この再生成で pullfrog.yml 由来の actions-lock-check 失敗（main の既存の失敗）も解消する見込み。ただし hk trailing-whitespace の失敗は別件で残る。

## 確かめ方を弱める変更

- なし（配線テストの新設のみ）。

## 引き継ぎ

- マージ後に hatai がリポジトリ設定で CodeQL のデフォルトセットアップを無効化する必要がある（手順は PR 本文の wizard を参照）。無効化まではデフォルトと advanced の二重スキャンになり、GitHub が警告を出す。
- マージ後の最初の main push で rust / python / javascript-typescript / actions の 4 ジョブが成功することを確認する。rust の抽出が失敗する場合はランナーの rustup / cargo 周りを疑う。
