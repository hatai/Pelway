# cargo-nextest の JUnit XML を Trunk Flaky Tests へアップロードする CI 設定

Issue ではなく hatai からの T3 Code セッションでの直接の依頼。test collection `feM4PSyc` に cargo-nextest の結果を送る。

## 変更

- `.config/nextest.toml`: `ci` profile に `retries = 0`（明示）と `[profile.ci.junit] path = "junit.xml"`。`pelway-gateway --all-features` の 2 回目の実行が 1 回目のレポートを上書きしないよう、`ci` を継承する `ci-all-features` profile を追加した。レポートは profile ごとに `target/nextest/<profile>/junit.xml` に出る
- `mise.toml`: test タスクの 2 回目の nextest を `--profile ci-all-features` に変更
- `.github/workflows/verify.yml`: test ジョブの `mise run verify-test` の後に `trunk-io/analytics-uploader@v3.0.0` のステップを追加。`test-collection-id: feM4PSyc`、org slug は既存の client 用ステップと同じ `vars.TRUNK_ORG_URL_SLUG`、token は `secrets.TRUNK_API_TOKEN`。`if: ${{ !cancelled() }}` でテスト失敗時も送り、`continue-on-error: true` でアップロードの失敗が検査結果を上書きしないようにした。`TRUNK_API_TOKEN` / `TRUNK_TEST_COLLECTION_ID` は環境変数にも置いた（依頼の指定。アクション自体は `token` input を読む）
- `scripts/tests/trunk-nextest-upload.test.sh`: 上記 3 ファイルの構造がそろわないと検出できる退行テスト

## 検証

- `cargo nextest run --workspace --locked --profile ci`: 769 passed / 2 skipped、`target/nextest/ci/junit.xml` は 59 suite / 769 case
- `cargo nextest run -p pelway-gateway --all-features --locked --profile ci-all-features`: 37 passed、`target/nextest/ci-all-features/junit.xml` は 4 suite / 37 case
- `trunk-analytics-cli` 1.0.2（GitHub リリースの SHA256 一致を確認）で `validate --junit-paths 'target/nextest/**/junit.xml'`: exit 0、エラー 0。警告 2 件は `missing file or filepath` で、cargo-nextest が JUnit にファイルパスを出せない制限（Trunk 公式ドキュメントにも記載）。後処理でパスを捏造する方法は正確性を欠くため採用しなかった
- CI の `CARGO_TARGET_DIR=target-ci` でもレポートはワークスペースの `target/nextest/` に出ることを一時 profile で実測
- `bash scripts/tests/trunk-nextest-upload.test.sh`: ok。`jactionlint`、`scripts/actions-lock-check.sh`、`scripts/shellcheck.sh` も通過

## verify ゲートの例外（この push だけ）

`TMPDIR=/dev/shm mise run verify` は script-test 82 件中 81 件が通り、残りは `scripts/tests/conductor-watch-ensure.test.sh` のみ失敗（`stall test passes beside managed watch` が fallback / systemd の両方）。原因は mise shim が unshare 名前空間の中で trust されないことと最小 PATH に `cmp` / `find` が無いことで、修正済み・レビュー中の PR #1006（Issue #992）の対象。このブランチの変更ファイルとは無関係で、この実行環境（コンテナ）では決定論的に失敗する。

`verify-pelway` のテストが要求するディレクトリチェーンの検査は、この環境では `/tmp` と `/home` が nobody 所有に再マップされるため失敗し、`TMPDIR` を所有者が自分の tmpfs（`/dev/shm`）に向けて通した。セキュリティの検査ロジック自体は変えていない。

`PELWAY_AGENT_SKIP_VERIFY_GATE=1` の使用は、hatai がこの T3 セッションで直接承認したもので、この push に限る。GitHub 側の CI でも同じ verify が走るため、マージ前にそこで最終確認される。なお verify ゲートの例外手続きには決定者の記載が無く、AGENTS.md の「例外はルールが手続きと決定者を示す場合に限る」との関係では、本来はルール側に決定者を明記する改善の余地がある。
