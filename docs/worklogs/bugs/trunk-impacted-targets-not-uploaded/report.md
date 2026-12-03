# trunk.io のキューで impacted targets が無く PR が進まない

## 結論

直接の原因は、Trunk Merge Queue（trunk.io のマージキュー）が impacted targets の報告を要求する状態にあるのに、Pelway の CI に impacted targets を送る処理が無いことです。impacted targets とは、Parallel mode のキューが PR ごとに影響範囲を分けるために使うメタデータです。

現在ある `trunk-io/analytics-uploader` のステップは、JUnit XML のテスト結果を Trunk Flaky Tests（不安定なテストの分析）へ送るものです。Merge Queue の impacted targets を送るものではありません。したがって、テスト結果のアップロードを直しても、このキューの停止理由は消えません。

さらに、 impacted targets の問題とは別に、現在の main（`277f5184cc1c59e5ec0275c60ff74bb70810a18a`）では `mise run verify` が 2 つの script-test で失敗しています。Trunk が main に対する予測テストを始めても、このままでは `mise run verify` を通れません。マージを再開するには、impacted targets のゲートと main の verify の両方を直す必要があります。

## 報告の読み取り

- 期待: trunk.io のキューに入れた PR が、ブランチ保護と CI を通ったあとマージされる。
- 実際: Trunk の画面に `Impacted targets have not been uploaded` と表示され、PR がキューに入らずマージされない。
- 対象: GitHub リポジトリ `hatai/Pelway` の Trunk Merge Queue。調査時点で投入が確認できたのは PR #875（head `446b2d777f267ab7cd6f0fa485f9aecd1da43d02`）と PR #1012（head `e633645f67ad5f9fc43222c9410263c81c1266b7`）。
- 場所: Trunk Merge Queue の PR 詳細画面、GitHub Actions の `verify` workflow。
- 版: main は `277f5184cc1c59e5ec0275c60ff74bb70810a18a`。PR 側の版は上の head SHA。
- 時刻: PR #875 は 2026-12-03 19:21:27 JST、PR #1012 は 2026-12-03 19:30:51 JST に Trunk へ投入された。main の verify の失敗は 2026-12-03 20:22〜20:26 JST の run で確認した。
- 頻度: 調査時点に Trunk へ投入されている開いた PR 2 件中 2 件で、bot のコメントが impacted targets の報告待ちを示した。
- 回帰か: 不明。Kodiak ではなく Trunk Merge Queue を使う運用はまだ移行の途中で、Trunk で正常にマージできた版を確認できなかった。
- 最後に動いた版: 不明。Trunk Merge Queue での正常なマージを確認できなかった。
- 重さ: 重い。キューを使うマージが進まない。回避策として人間が GitHub 上で直接マージすることはできるが、それはキューの検査を迂回する。

## 修正済みか

修正済みではない。関連する対応中のものはあるが、今回の原因をカバーしていない。

- Issue #1000 と PR #1002 は、Trunk Merge Queue 導入のリポジトリ側準備として `.trunk/trunk.yaml`、`trunk-merge/**` への push で動く CI、切替手順書を扱っている。しかし Issue #1000 の対象外には `Parallel queues・Batching・Anti-flake などの最適化` と書かれている。
- main と PR #1002 のブランチ `origin/agent/1000-trunk-merge-queue` の両方で、`.github`、`.trunk`、`scripts`、`mise.toml`、`.config`、`docs` を `setImpactedTargets|impacted-targets|impactedTargets|IMPACTS_ALL|upload-impacted-targets|mergequeue` で検索した。impacted targets を送る処理は見つからなかった。
- `docs/worklogs/bugs/` に同じ症状の過去の調査は無い。

## 観測

### 1. 投入された PR は impacted targets の報告待ちになっている

PR #875 の trunk-io bot のコメント:

```text
✨ Submitted to Merge by hamada taigen (a GitHub user). It will be added to the merge queue once all branch protection rules pass and impacted targets have been uploaded.
```

PR #1012にも同じ文のコメントがある。どちらのコメントにも `https://app.trunk.io/pelway/merge-queue/32e95de7-9f10-4030-9036-06932d71149e/<PR番号>` へのリンクがある。

PR #875 は `mergeStateStatus` が `CLEAN` で、`mise run verify` を含むチェックはすべて成功している。それでもキューに入っていない。したがって PR #875 については、ブランチ保護の未達ではなく impacted targets のゲートが残っていることが停止理由である。

PR #1012 は `mergeStateStatus` が `UNSTABLE` で、`test (cargo test)` と `mise run verify` が失敗している。こちらは impacted targets に加えて、ブランチ保護側の失敗もある。

### 2. キューのテストは始まっていない

`scripts/agent-gh dev git ls-remote origin 'refs/heads/trunk-merge/*' 'refs/heads/trunk-temp/*'` の出力は空だった。Trunk が予測テスト用の `trunk-merge/**` ブランチを作る前に止まっていることと一致する。

### 3. Pelway の CI には impacted targets を送る処理が無い

main の `.github/workflows/verify.yml` にある Trunk 関連のステップは 2 つだけで、どちらも `trunk-io/analytics-uploader@v3.0.0` である。

- `static (hk / fnox / pitchfork)` ジョブ: `junit-paths: client/junit.xml`
- `test (cargo test)` ジョブ: `junit-paths: target/nextest/**/junit.xml`

`trunk-io/analytics-uploader` の README には、次の用途が書かれている。

```text
Running this action will upload junit.xml files to Trunk Flaky Tests

この action を実行すると、junit.xml ファイルを Trunk Flaky Tests へアップロードする。
```
[trunk-analytics-uploader-readme (2026/12), Usage]

一方、Trunk の Parallel queues の文書には、次の条件が書かれている。

```text
When Trunk Merge Queue is running in parallel mode, pull requests will not be processed until the list of impacted targets are uploaded.

Trunk Merge Queue が parallel mode で動いているとき、impacted targets の一覧がアップロードされるまで pull request は処理されない。
```
[trunk-parallel-queues (2026/12), How does it work?]

同じ文書は、impacted targets を PR ごとに API で送る仕組みとして説明している。GitHub Actions から送う公式手順は、`trunk-io/login@v1` で GitHub Actions の OIDC トークンを Trunk の短期ログインに交換し、`trunk mergequeue upload-impacted-targets` を実行する形である。

Pelway のワークフローには `trunk mergequeue upload-impacted-targets` も `PUT /v2/impacted-targets` も `setImpactedTargets` も無い。つまり、Trunk Flaky Tests へのテスト結果送信はあっても、Merge Queue が要求する impacted targets の送信は無い。

### 4. main の verify は別理由で失敗している

main `277f5184cc1c59e5ec0275c60ff74bb70810a18a` の `test (cargo test)`（run `47094608816`、job `144212138701`）は失敗している。失敗した script-test は 2 件である。

```text
FAIL: .buildkite/pipeline.yml is missing
FAIL scripts/tests/buildkite-pipeline.test.sh
FAIL verify.yml: Trunk upload の env に TRUNK_API_TOKEN が無い
FAIL verify.yml: Trunk upload の env に collection feM4PSyc が無い
FAIL verify.yml: Trunk upload に org-slug が無い
FAIL scripts/tests/trunk-nextest-upload.test.sh
script-test: 2/86 failed
```

この worktree で同じ 2 つのテストを実行し、同じ失敗を再現した。

- `bash scripts/tests/trunk-nextest-upload.test.sh`: `FAIL verify.yml: Trunk upload の env に TRUNK_API_TOKEN が無い`、`FAIL verify.yml: Trunk upload の env に collection feM4PSyc が無い`、`FAIL verify.yml: Trunk upload に org-slug が無い`、終了コード 1
- `bash scripts/tests/buildkite-pipeline.test.sh`: `FAIL: .buildkite/pipeline.yml is missing`、終了コード 1

関係する main への 3 つのコミットは次のとおりである。

1. `351b256c`（2026-12-03 20:01 JST）: `.buildkite/pipeline.yml` を削除した。`scripts/tests/buildkite-pipeline.test.sh` はこのファイルの存在を要求したままである。
2. `e211469d`（同日）: Trunk analytics の環境変数に `TRUNK_ORG_URL_SLUG` を足した。
3. `277f5184`（2026-12-03 20:18 JST）: `env:` ブロックを削除し、`org-slug` を `vars.TRUNK_ORG_URL_SLUG` から `secrets.TRUNK_ORG_URL_SLUG` に変えた。`scripts/tests/trunk-nextest-upload.test.sh` は `env:` ブロックと `vars.TRUNK_ORG_URL_SLUG` を要求したままである。

### 5. テスト結果アップロードの失敗と成功の履歴

PR #875 の 17:46〜17:53 JSTの run では、両方の upload ステップが `Missing organization url slug` で失敗していた。例えば job `144125184089` のログ:

```text
Run trunk-io/analytics-uploader@v3.0.0
##[error]Missing organization url slug
```

この失敗は `continue-on-error: true` のため GitHub チェックを失敗させなかった。したがって、チェックが緑でもアップロードが成功したとは限らない。

PR #1012 の 20:38 JSTの run では、`277f5184` の変更後、org slug は秘密値として渡り、JUnit XML のアップロード自体は行われた。ただし `previous-step-outcome` が `failure` だったため、アップローダーは `No test failures found, but non zero exit code provided: 1` を報告した。これはテスト結果アップロード側の表示であり、Merge Queue の impacted targets とは別の問題である。

## 根本原因

トリガーと原因を分ける。

- トリガー: PR を Trunk Merge Queue に投入した。
- 原因: キューが impacted targets の報告を要求する状態にあるのに、Pelway の CI が impacted targets を計算して Trunk に送らない。

Trunk の設定画面は認証が必要で、この調査では直接読めなかった。したがって、Parallel mode の設定値そのものは直接観測していない。ただし、Trunk の bot が両方の PR で impacted targets の報告待ちを示し、公式文書はこのゲートを Parallel mode の要件として説明している。この 2 つから、現在のキューが Parallel mode（または同等の graph mode）として動いていると判断した。

main の verify の失敗は独立した第 2 の問題である。`.buildkite/pipeline.yml` の削除と Trunk analytics の設定変更が、対応する退行テストの更新なしに main へ入った。impacted targets を直しても、Trunk が最新の main を含む予測テストを実行すれば `mise run verify` にぶつかる。

## 修正案

目的を 2 つに分けて直す必要がある。

### A. まずマージキューを動かす最小の修正

Issue #1000 の範囲どおり Parallel queues を今は使わないなら、Trunk Merge Queue の mode を Single に戻す。Single は既定の mode で、impacted targets の報告を要件にしない。これが impacted targets のゲートを外す最小の操作である。設定変更は Trunk の Web 画面で hatai が行う必要がある。

Parallel mode を使いたいなら、Single に戻す代わりに、impacted targets を送る workflow を追加する。公式手順では、`pull_request` で動く workflow に `id-token: write` を付け、`trunk-io/login@v1` でログインし、変更ファイルから target を計算して `trunk mergequeue upload-impacted-targets` を実行する。target の計算方法は別途決める必要がある。最も簡単な top-level folder 方式は導入が小さいが、依存関係を表さない。全 PR を `impactsAllTargets` 扱いにする方式は正しさを保ちやすいが、Parallel mode の高速化の利点はほぼ無い。Bazel や Nx のような依存関係を持つ build system は Pelway に無いため、導入前に方式の比較が要る。

### B. main の verify を戻す修正

impacted targets とは別に、main で落ちている 2 つの script-test を直す。

1. `.buildkite/pipeline.yml` を削除する決定を維持するなら、`scripts/tests/buildkite-pipeline.test.sh` と関連文書を削除または更新する。Buildkite の運用を戻すなら、`.buildkite/pipeline.yml` を復元する。
2. `verify.yml` の Trunk analytics 設定と `scripts/tests/trunk-nextest-upload.test.sh` のどちらを正にするか決めて一致させる。少なくとも現在のログでは、`secrets.TRUNK_ORG_URL_SLUG` を `org-slug` input に渡す形で org slug は読めている。一方、worklog `docs/worklogs/2026-12-03-trunk-nextest-upload.md` は `vars.TRUNK_ORG_URL_SLUG` と `env:` の存在を意図した構成として記録している。この差は設定の意図を決めてから直す必要がある。

## 未解決の問い

- Trunk の設定画面で、実際にどの mode が選ばれているか。認証が必要なため、この調査では読めなかった。
- Parallel mode を使うことが意図だったのか、導入途中に誤って有効になったのか。Issue #1000 は Parallel queues を対象外にしている。
- `scripts/tests/buildkite-pipeline.test.sh` の失敗のうち、Buildkite 移行のどの状態が正しいのか。`.buildkite/pipeline.yml` は削除されているが、退行テストは残っている。
- Trunk のキューに入っている PR を個別に解除する必要があるか。Web 画面または `/trunk cancel` の操作は行っていない。

## 出典

[trunk-analytics-uploader-readme, 2026/12] trunk.io. "analytics-uploader README." GitHub. https://github.com/trunk-io/analytics-uploader

[trunk-parallel-queues, 2026/12] trunk.io. "Parallel queues." Trunk documentation. https://docs.trunk.io/merge-queue/optimizations/parallel-queues

[trunk-github-actions-impacted-targets, 2026/12] trunk.io. "Upload impacted targets from GitHub Actions." Trunk documentation. https://docs.trunk.io/merge-queue/optimizations/parallel-queues/github-actions

## 使ったスキル

`.agents/skills/investigate-bug`、`.agents/skills/write-pull-request`、`/home/hatai/.agents/skills/ax`、`/home/hatai/.agents/skills/ja-text-communication`、`/home/hatai/.agents/skills/documenting-with-sources`、`/home/hatai/.agents/skills/writing-quotation`
