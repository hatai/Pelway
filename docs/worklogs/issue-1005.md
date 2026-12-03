# Issue #1005 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `run-name` に `github.run_id` が残り、Buildkite が import-time expression を解決できず workflow 全体を拒否する。
  確かめ方: `python3 docs/worklogs/gh-notify-samples/notify_harness.py run-tests` の静的検査で `github.run_id` を参照しない exact run-name を固定する。
- 失敗の筋: conditional concurrency が job レベルに残り、Buildkite が `github.run_id` を job レベルの compile-time expression として拒否する。
  確かめ方: `bash docs/worklogs/gh-notify-samples/check.sh` で conditional concurrency が workflow レベルにあり、job レベルに無いことを固定する。
- 失敗の筋: concurrency の移動で `synchronize` の直列化条件や `cancel-in-progress: false` が変わり、GitHub Actions 側の dedup が同じ head sha の送信を見逃す。
  確かめ方: `python3 docs/worklogs/gh-notify-samples/notify_harness.py run-tests` と `bash docs/worklogs/gh-notify-samples/check.sh`。

## 失敗の筋（最終）

- 失敗の筋: `run-name` に `github.run_id` が残り、Buildkite が import-time expression を解決できず workflow 全体を拒否する。
  確かめ方: `python3 docs/worklogs/gh-notify-samples/notify_harness.py run-tests` の静的検査で `github.run_id` を参照しない exact run-name を固定し、Buildkite の検証コピーで 3 event が admitted になることを確かめた。
- 失敗の筋: conditional concurrency が job レベルに残り、Buildkite が `github.run_id` を job レベルの compile-time expression として拒否する。
  確かめ方: `bash docs/worklogs/gh-notify-samples/check.sh` で workflow レベルの conditional concurrency と job レベルの concurrency の不在を固定した。
- 失敗の筋: concurrency の移動で `synchronize` の直列化条件や `cancel-in-progress: false` が変わり、GitHub Actions 側の dedup が同じ head sha の送信を見逃す。
  確かめ方: `python3 docs/worklogs/gh-notify-samples/notify_harness.py run-tests`、`bash docs/worklogs/gh-notify-samples/check.sh`、`bash scripts/tests/gh-notify-samples.test.sh`。

## 実装者メモ（round 1）

1. 詰まった箇所: 手順 6: `mise run verify` は変更と無関係な `conductor-watch-ensure.test.sh` の stall 判定で失敗した。変更前の tree でも同じ単体失敗を再現済み。
2. 曖昧だった文: 「変更を退避した同じツリーで再現する失敗は環境起因として、verify の内訳と再現確認を PR 本文の「確認方法/検証」に書いて先へ進めてよい」（docs/agents/implement-issue-details.md「verify の失敗が自分の変更と無関係に見えるとき」）
3. 仮定と解釈: `run-name` の表示一意性は dedup に必要な PR 系だけを厳密に保ち、workflow_dispatch の重複表示は許容する。Buildkite 検証では workflow レベル `github.run_id` だけを固定値に置く。
4. 足りなかった情報・検証手段: hosted upload の Buildkite build ID は offline validation に無いため、実ファイルのままでは workflow レベル `github.run_id` を検証できない。
5. 改善案: `docs/agents/implement-issue-details.md`の「verify の失敗が自分の変更と無関係に見えるとき」に「既存の失敗を再現した branch・commit と実行コマンドを実装者メモに書く」

使ったスキル: implement-issue、write-pull-request、diagnosing-bugs（Phase 2 の再現確認）
