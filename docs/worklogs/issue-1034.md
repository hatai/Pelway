# Issue #1034 実装者メモ

## 失敗の筋（実装前）

- PR トリガーの復活（pull_request / pull_request_target）で PR ごとのスキャンが戻る
- main push・週次・手動の欠落でスキャン自体が止まる
- 言語マトリクスからの欠落でその言語のスキャンが消える
- rust の build-mode 不備で初期化が失敗する
- security-events: write の欠落でアップロードが権限不足で失敗する
- デフォルトセットアップが有効な間、advanced の SARIF アップロードが拒否されて run が失敗する（マージ後・無効化前の期間）
- 必須チェックではないため、main や週次の run が失敗し続けても気づかずスキャンが止まる
- ランナーの rustup / cargo 依存で rust 抽出が失敗する

## スコープ

- `.github/workflows/codeql.yml` を新設し、code scanning をデフォルトセットアップから advanced setup（main push・週次・手動）へ移す。
- `.github/workflows/actions.lock` を `scripts/agent-gh dev actions-lock` で再生成（codeql-action のエントリ追加）。
- 配線テスト `scripts/tests/codeql-workflow.test.sh` を新設。
- `docs/dev-environment.md` の CI 節に codeql の記述を追加。

## 既定からの逸脱

- `ready-for-agent` の付与を hatai の直接指示（「1 あなたが代わりにやってください」）により実装者が代行した。本来は人間が付ける決まり。hatai の決定コメント: https://github.com/hatai/Pelway/issues/1034#issuecomment-7430577653 （AC3 の改訂と ready-for-agent 委任の記録）
- レビューの 2 番手は codex のはずが、hatai の直接指示（「codex の代わりに devin にレビューさせて」「通常の devin つかって」）により、sandbox 済みの `devin_review` ではなく通常の `acpRegistry_devin`（モデル swe-2-high）に委託した。経緯: codex の子スレッドが managed policy（DangerFullAccess 不許可）で起動できず、`devin_review` インスタンスは T3 で無効化されていた。途中、`acpRegistry_devin` でのレビューはレビュー担当の fail-closed チェック（書き込み系ツールが見える環境ではレビューを拒否）で `verdict: failed` になり成立しないことが判明した。hatai の直接指示（選択肢の「2」）により、高リスクの 2 担当制からの逸脱として claude 単独のレビューで進める。この PR のレビューに限る逸脱。

## 判断の記録

- rust の `build-mode` は `none` のみ対応（GitHub 公式ドキュメント）。rust-analyzer が build.rs とマクロをコンパイルするがフルビルドは行わず、rustup / cargo がランナーに必要。ubuntu-latest のプリインストールを使い、mise の rust は入れない（抽出にプロジェクトの toolchain 一致は不要で、数分のセットアップを省く）。
- concurrency は jactionlint の concurrency-limits ルールが要求するため置き、グループを sha にすることで「異なる push のスキャンはすべて完走」（verify と同じ待機置き換えの問題を避ける）と「同じ sha の重複だけ打ち切り」を両立させた。
- actions.lock の再生成は機械生成ファイル全体を対象に行うため、pullfrog.yml のエントリも含まれる（本 PR の対象外だが、lock は単一ファイルで部分再生成ができない）。この再生成で pullfrog.yml 由来の actions-lock-check 失敗（main の既存の失敗）も解消する見込み。hk trailing-whitespace の失敗は、この PR での pullfrog.yml の修正で解消した。

## 確かめ方を弱める変更

- なし（配線テストの新設のみ）。

## 失敗の筋（最終）

- トリガー・言語・build-mode・権限の各筋は配線テスト `scripts/tests/codeql-workflow.test.sh` とその negative fixture 8 件で固定
- デフォルトセットアップ無効化前のアップロード拒否は、無効化（hatai の手操作）で解消される一時的な状態として受け入れる。無効化までは main push の codeql run が失敗しうる
- 失敗の見張りは必須チェックに乗らないため、マージ後の最初の main push と週次の最初の run の確認を引き継ぎ事項として残す
- rust 抽出は ubuntu-latest のプリインストール toolchain に依存する。失敗したら mise での toolchain 導入を検討する

## 引き継ぎ

- マージ後に hatai がリポジトリ設定で CodeQL のデフォルトセットアップを無効化する必要がある（手順は PR 本文の「hatai の手順」の節を参照）。無効化までは、main push で走る advanced の analyze が SARIF アップロードを拒否されて失敗しうる（Upload with CodeQL results rejected due to "default setup"）。
- マージ後の最初の main push で rust / python / javascript-typescript / actions の 4 ジョブが成功することを確認する。rust の抽出が失敗する場合はランナーの rustup / cargo 周りを疑う。
