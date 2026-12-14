# Issue #1005 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `run-name` に `github.run_id` が残り、Buildkite が import-time expression を解決できず workflow 全体を拒否する。
  確かめ方: `python3 docs/worklogs/gh-notify-samples/notify_harness.py run-tests` の静的検査で `github.run_id` を参照しない exact run-name を固定する。
- 失敗の筋: conditional concurrency が job レベルに残り、Buildkite が `github.run_id` を job レベルの compile-time expression として拒否する。
  確かめ方: `bash docs/worklogs/gh-notify-samples/check.sh` で conditional concurrency が workflow レベルにあり、job レベルに無いことを固定する。
- 失敗の筋: concurrency の移動で `synchronize` の直列化条件や `cancel-in-progress: false` が変わり、GitHub Actions 側の dedup が同じ head sha の送信を見逃す。
  確かめ方: `python3 docs/worklogs/gh-notify-samples/notify_harness.py run-tests` と `bash docs/worklogs/gh-notify-samples/check.sh`。

## 失敗の筋（round 1〜4 の runner guard 方式）

この節は、round 4 までの runner guard 方式（`fbe921e3bb978968679fb1f65a76078dd3e60456` 系）に対する検証の記録である。round 5 で explicit importer 方式に変え、notify workflow は merge-base の形へ戻したため、現行コードにこの節の表示名・concurrency・runner 条件は当てはまらない。

- 失敗の筋: runner guard 方式の対象版で `run-name` に `github.run_id` が残ると、Buildkite が import-time expression を解決できず workflow 全体を拒否する。
  確かめ方: その版では `python3 docs/worklogs/gh-notify-samples/notify_harness.py run-tests` の静的検査で `github.run_id` を参照しない exact run-name を固定し、Buildkite の検証コピーで 3 event が admitted になることを確かめた。
- 失敗の筋: runner guard 方式の対象版で conditional concurrency が job レベルに残ると、Buildkite が `github.run_id` を job レベルの compile-time expression として拒否する。
  確かめ方: その版では `bash docs/worklogs/gh-notify-samples/check.sh` で workflow レベルの conditional concurrency と job レベルの concurrency の不在を固定した。
- 失敗の筋: concurrency の移動で `synchronize` の直列化条件や `cancel-in-progress: false` が変わり、GitHub Actions 側の dedup が同じ head sha の送信を見逃す。
  確かめ方: その版では `python3 docs/worklogs/gh-notify-samples/notify_harness.py run-tests`、`bash docs/worklogs/gh-notify-samples/check.sh`、`bash scripts/tests/gh-notify-samples.test.sh`。

- 失敗の筋: Buildkite の runtime が `runner.environment` を `self-hosted` として扱っても、notify の step に runner guard が無ければ shell と通知処理が実行される。
  確かめ方: その版では `python3 docs/worklogs/gh-notify-samples/notify_harness.py run-tests` で 6 step の `if` を exact に固定し、buildkite-gha 0.138.1 の `TestRunnerEnvironmentIsSelfHostedAtRuntime` で Buildkite runtime では github-hosted 条件の step が skip されることを確かめた。

## 実装者メモ（round 1）

1. 詰まった箇所: 手順 6: `mise run verify` は変更と無関係な `conductor-watch-ensure.test.sh` の stall 判定で失敗した。変更前の tree でも同じ単体失敗を再現済み。
2. 曖昧だった文: 「変更を退避した同じツリーで再現する失敗は環境起因として、verify の内訳と再現確認を PR 本文の「確認方法/検証」に書いて先へ進めてよい」（docs/agents/implement-issue-details.md「verify の失敗が自分の変更と無関係に見えるとき」）
3. 仮定と解釈: `run-name` の表示一意性は dedup に必要な PR 系だけを厳密に保ち、workflow_dispatch の重複表示は許容する。Buildkite 検証では workflow レベル `github.run_id` だけを固定値に置く。
4. 足りなかった情報・検証手段: hosted upload の Buildkite build ID は offline validation に無いため、実ファイルのままでは workflow レベル `github.run_id` を検証できない。
5. 改善案: `docs/agents/implement-issue-details.md`の「verify の失敗が自分の変更と無関係に見えるとき」に「既存の失敗を再現した branch・commit と実行コマンドを実装者メモに書く」

使ったスキル: implement-issue、write-pull-request、diagnosing-bugs（Phase 2 の再現確認）

## 実装者メモ（round 2）

1. 詰まった箇所: Codex レビューで、ハーネスが workflow の実値ではなくテスト内の固定文字列を検査している穴が 3 件指摘された。実値を読む検査へ直した。
2. 曖昧だった文: 受け入れ条件の「run-name / concurrency / trigger / payload を固定する」は、部分一致や複製した payload 組立では足りず、workflow から読んだ実値の完全一致と、抽出した Send step が生成する JSON のキー集合を確かめる意味だと解釈した。
3. 仮定と解釈: YAML 全体を外部パッケージで parse せず、この workflow の固定インデントに沿ったトップレベル block と trigger list を読む。workflow 自体の構造は変えない。
4. 足りなかった情報・検証手段: Buildkite の runtime 失敗ログは GitHub の check output と未認証の Buildkite API には無い。round 2 の変更は workflow ファイルに触れず、検査だけを強化した。
5. 改善案: 検査対象の文字列を期待値としてテスト内に複製するときは、複製が workflow 実値を読んでいるかを mutation 例付きでレビューする。

使ったスキル: implement-issue、receiving-code-review

## 実装者メモ（round 3）

1. 詰まった箇所: Codex round 2 で、on ブロック全体・job レベル concurrency の表記揺れ・payload がオブジェクトであることの 3 点が未検査と指摘された。
2. 解釈: trigger の固定はイベント名と子キーの存在ではなく、コメントを除く `on:` ブロックの宣言全体を固定する意味とした。payload はキー集合だけでなく JSON object であることを確かめる。
3. 検証: `bash docs/worklogs/gh-notify-samples/check.sh` pass（harness の実行検査を含む）。

## 実装者メモ（round 4）

1. 詰まった箇所: 最初は job レベル `if: runner.environment == 'github-hosted'` を考えたが、GitHub Actions の job レベル `if` では `runner` context を使えず、jactionlint が `context "runner" is not allowed here` で止めた。step レベル `if` では `runner` context を使えるため、全 step の先頭に同じ guard を置く形に変えた。
2. 曖昧だった文: 「Buildkite で実行されない」は Buildkite の build/job オブジェクトを作らない意味ではなく、workflow の shell/通知処理を実行しない意味と解釈した。Buildkite の recommended trigger は workflow ごとの build を作り、repo 側に workflow 除外 selector は無い。
3. 仮定と解釈: `runner.environment` は GitHub-hosted runner では `github-hosted`、buildkite-gha runtime では `self-hosted` になる。buildkite-gha は step 条件を runtime に残すため、secret 参照を含む job の secret resolution など、step 条件より前の runtime setup までは防げない。今回の目的である shell/通知処理の不実行と重複通知の防止は step guard で満たす。
4. 足りなかった情報・検証手段: Buildkite の実 job log は GitHub 側に無い。代わりに buildkite-gha 0.138.1 の upstream runtime test `TestRunnerEnvironmentIsSelfHostedAtRuntime` を実行し、github-hosted 条件の step が skip されることを確かめた。
5. 改善案: workflow の platform 差を使う guard を書くときは、GitHub の context availability と Buildkite runtime のどちらでも compile/lint を通る位置（job か step か）を先に確かめる。

使ったスキル: implement-issue、diagnosing-bugs

## 失敗の筋（round 5 の最終）

- 失敗の筋: `.buildkite/pipeline.yml` の `workflows` に `notify-grokbot.yml` が残り、regular setup へ切り替えたとき Buildkite が通知 workflow を import する。
  確かめ方: `bash scripts/tests/buildkite-pipeline.test.sh` で import 対象が `security-scan.yml` と `verify.yml` の 2 件だけであることを固定する。
- 失敗の筋: importer の plugin や runtime を pin せず、workflow selection の意味が外部の最新版の変更で変わる。
  確かめ方: `bash scripts/tests/buildkite-pipeline.test.sh` で `github-actions#v0.17.0` と runtime `v0.138.1` を固定する。
- 失敗の筋: リポジトリに `.buildkite/pipeline.yml` を置いただけで切り替わると誤解し、推奨方式の GitHub Actions pipeline trigger が残ったまま `notify-grokbot` の build が作られる。
  確かめ方: `docs/dev-environment.md` に、regular setup への切り替えと GitHub Actions pipeline trigger の無効化が Buildkite 側で必要であることを書く。

## 実装者メモ（round 5）

1. 詰まった箇所: step guard では Buildkite の build 作成と secret resolution を防げないことが判明し、hatai が explicit plugin への移行を選んだ。GitHub Actions pipeline trigger の server-side workflow selection のままでは workflow 単位の除外ができない。
2. 曖昧だった文: 「Buildkite で実行されないようにして」は、round 4 では shell/通知処理を実行しない意味に狭めていたが、round 5 では Buildkite の import 対象にしない意味とした。
3. 仮定と解釈: 現在 Buildkite で実際に必要な workflow は PR/main の `verify.yml` と `security-scan.yml` で、`nightly.yml`・`mise-bump.yml` は schedule/manual 中心で現在の GitHub Actions pipeline trigger でも実用上 import されない。そのため explicit importer の最初の対象は `verify`・`security-scan` の 2 件に限定する。step guard と compile 互換は explicit import では不要になり、notify workflow は merge-base の形へ戻した。
4. 足りなかった情報・検証手段: Buildkite pipeline の server 設定はリポジトリから変更できない。`.buildkite/pipeline.yml` と検査は repo 側で用意できるが、regular setup への切替、GitHub Actions pipeline trigger の無効化、通常の GitHub trigger の設定は hatai が Buildkite 側で行う必要がある。
5. 改善案: 外部サービスの選択方式を変える Issue では、repo 内で完了する部分とサービス設定として人間が行う部分を受け入れ条件で分ける。

使ったスキル: implement-issue

## 実装者メモ（round 6）

対象 head: aae0c4da54b067dbed1f31ef43654c9d2079e1c1

1. 詰まった箇所: Codex と Claude のレビューで、importer 検査が YAML 構造ではなく行文字列を見ている点、negative fixture が無い点、切替手順に pipeline upload の初期ステップが無い点、runner guard 方式の検証記録が現行コードと食い違う点が指摘された。
2. 解釈: importer 検査は `yq` で YAML を parse し、root の `steps`、単一の importer step、plugin、runtime、workflow list 全体を構造として固定する意味とした。余分な step、コメントを挟んだ余分な workflow 項目、`steps` キーの変更、plugin/runtime の pin 外しを negative case で検出する。
3. 検証: `bash scripts/tests/buildkite-pipeline.test.sh` pass（リポジトリ外の cwd からの実行も pass）、`shellcheck scripts/tests/buildkite-pipeline.test.sh` pass、`git diff --check` pass、`mise run pr-size` pass（+268/-0）。`mise run verify` は 82 件中 `scripts/tests/conductor-watch-ensure.test.sh` だけが既存の stall 判定で失敗した（fallback/systemd の 2 件）。変更は Buildkite importer と文書だけで conductor-watch に触れていない。verify の印が無いため `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
4. 足りなかった情報・検証手段: Buildkite の YAML steps editor の実画面はリポジトリ側から確かめられないため、公式手順の `buildkite-agent pipeline upload` に合わせて初期ステップを文書化した。

使ったスキル: implement-issue、receiving-code-review
