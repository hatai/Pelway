# Buildkite GitHub Actions Compatibility の調査

Pelway の GitHub Actions workflow を Buildkite Pipelines へ読み込むときの制約を、Buildkite の公式文書と `buildkite/buildkite-gha` のソースで整理する。対象は `run-name`、concurrency、trigger、cancellation、secret と token の扱いである。

## 結論

| 論点 | 確認結果 | 根拠の強さ |
|---|---|---|
| compile-time expression で使える `github` の値 | `actor`、`actor_id`、`base_ref`、`event_name`、`head_ref`、`ref`、`ref_name`、`ref_type`、`repository`、`repository_id`、`repository_owner`、`repository_owner_id`、`sha`、`workflow`、event data、field-specific context が使える。`github.run_id` はこの一覧にない | 公式文書に明記されている [buildkite-compat (2026/12), 「Compile-time expressions」] |
| workflow レベルの concurrency と `github.run_id` | v0.106.0 以降、hosted upload の workflow レベルの concurrency では `github.run_id` を owning Buildkite build ID として使える。同じ例外は他の compile-time field、`github.run_number`、`github.run_attempt` には広がらない | 公式文書に明記されている [buildkite-compat (2026/12), 「Concurrency」] |
| workflow レベルの例外の実装 | compiler の `BuildID` は workflow concurrency だけに `github.run_id` を供給し、offline caller は空にする。expression authority の設計でも、hosted adapter が owning build ID を共有 GitHub context とは別に供給すると書かれている | 実装に明記されている [bk-gga-config (2026/11), `internal/compiler/config.go` L187-L189] [bk-gga-expression (2026/11), `docs/expression-authority.md` L99-L102] |
| offline validation の限界 | hosted のテストは build ID を渡した compile が `CodeQL-<build ID>` の group を作ることを確認し、build ID を渡さない validate / compile / offline validate が `github.run_id requires a Buildkite build identity` で失敗することを確認する。`BUILDKITE_BUILD_ID` の環境変数だけでは offline validation の identity にならない | 実装のテストに明記されている [bk-gga-hosted-test (2026/11), `internal/cli/hosted_compile_test.go` L133-L190] |
| `workflow_run` | pipeline trigger では `repository_dispatch`、`workflow_run`、`check_run`、`check_suite` が unsupported。imported workflow は GitHub workflow run を作らず、workflow-run event も出さない | 公式文書に明記されている [buildkite-compat (2026/12), 「Events and triggers」] |
| `workflow_dispatch` | custom importer は explicit snapshot または authoritative event env から選べるが、native manual run は preparation で失敗する。branch、tag、type filter も unsupported | 公式文書に明記されている [buildkite-compat (2026/12), 「Events and triggers」] |
| `schedule` | cron 設定は Buildkite Pipelines が持つ。`on.schedule` の workflow はどの scheduled build にも一致し得るが、runtime は開始元の cron expression を識別できない | 公式文書に明記されている [buildkite-compat (2026/12), 「Events and triggers」] |
| cancellation | workflow の `cancel-in-progress` は whole-build cancellation ではなく best-effort。opening gate を通過した古い job は動き続け、新旧 workflow が重なり得る。`cancel-in-progress` の expression では `github.run_id` を読めない | 公式文書に明記されている [buildkite-compat (2026/12), 「Important differences」および「Concurrency」] |
| secret | GitHub secrets は Buildkite へコピーされない。secret を使うには Buildkite Secrets へ移す | 公式文書に明記されている [buildkite-compat (2026/12), 「Important differences」] |
| GitHub workflow token | token を使う job には immutable な top-level workflow permissions が必要。top-level が empty map なら token は発行されず、job ごとの permissions map で権限を広げることはできない。workflow-authored `github.token` は step-only で、supported token spelling は authorized `secrets.GITHUB_TOKEN` | 公式文書に明記されている [buildkite-compat (2026/12), 「GitHub token」および「Permissions」] |

## 引用

compile-time expression で使える値は次のとおりである。

```text
Statically resolvable fields support github.actor, actor_id, base_ref, event_name, head_ref, ref, ref_name, ref_type, repository, repository_id, repository_owner, repository_owner_id, sha, and workflow, plus event data and the field-specific matrix, input, strategy, and variable contexts described above.

静的に解決できる field では、github.actor、actor_id、base_ref、event_name、head_ref、ref、ref_name、ref_type、repository、repository_id、repository_owner、repository_owner_id、sha、workflow に加え、event data と field ごとの matrix、input、strategy、variable context を使える。
```

[buildkite-compat (2026/12), 「Compile-time expressions」]

workflow レベルの concurrency だけ、`github.run_id` の例外を持つ。

```text
From v0.106.0, workflow-level concurrency during hosted upload also accepts github.run_id, such as group: codeql-${{ github.run_id }}. This uses the owning Buildkite build ID: repeated imports in one build share a group, and different builds get different groups. Offline validation and compilation need a Buildkite build identity. This doesn't admit run identity in other compile-time fields, or admit github.run_number or github.run_attempt in concurrency.

v0.106.0 から、hosted upload の workflow レベルの concurrency は group: codeql-${{ github.run_id }} のような github.run_id も受け付ける。これは owning Buildkite build ID を使う。同じ build で繰り返された import は同じ group を共有し、別の build は別の group を得る。offline validation と compilation には Buildkite build identity が必要である。この例外は他の compile-time field の run identity や、concurrency の github.run_number・github.run_attempt を認めない。
```

[buildkite-compat (2026/12), 「Concurrency」]

ソースでも、`BuildID` の用途は workflow concurrency に限られている。

```go
// BuildID supplies github.run_id to workflow concurrency only. Offline
// callers leave it empty; an event payload cannot supply run identity.
BuildID string
```

[bk-gga-config (2026/11), `internal/compiler/config.go` L187-L189]

trigger の対応状況は次のとおりである。

```text
workflow_dispatch | Custom importers can select this event from an explicit snapshot or authoritative GITHUB_EVENT_NAME or BUILDKITE_GITHUB_EVENT. Native manual runs currently fail during preparation. Branch, tag, and type filters are unsupported.
schedule | Buildkite Pipelines owns cron configuration. Every on.schedule workflow is eligible for every scheduled build; the runtime can't identify which cron expression started it.
repository_dispatch, workflow_run, check_run, check_suite | Unsupported by pipeline triggers. Imported workflows don't create GitHub workflow runs or emit workflow-run events. Native builds on completed check runs are a separate integration. Consider Buildkite trigger steps for cross-pipeline orchestration.

workflow_dispatch | custom importer は explicit snapshot または authoritative な GITHUB_EVENT_NAME か BUILDKITE_GITHUB_EVENT からこの event を選べる。native manual run は現在 preparation で失敗する。branch、tag、type filter は unsupported。
schedule | cron 設定は Buildkite Pipelines が持つ。すべての on.schedule workflow はすべての scheduled build の対象になり得るが、runtime はどの cron expression で始まったかを識別できない。
repository_dispatch、workflow_run、check_run、check_suite | pipeline trigger では unsupported。import された workflow は GitHub workflow run を作らず、workflow-run event も出さない。完了した check run による native build は別の integration。pipeline をまたいだ orchestration には Buildkite trigger step を検討する。
```

[buildkite-compat (2026/12), 「Events and triggers」]

## Pelway の workflow への影響

ここからは、上の一次資料と Pelway の `.github/workflows/notify-grokbot.yml` を読み合わせた分析である。

- `run-name` は compile-time の field なので、`github.run_id` を置けない。PR 以外の表示には、event data か compile-time に使える `github.sha` を使う必要がある [buildkite-compat (2026/12), 「Compile-time expressions」]。
- job レベルの concurrency にある `github.run_id` には例外がない。conditional expression の形を保つなら、workflow レベルへ移す必要がある [buildkite-compat (2026/12), 「Concurrency」]。
- `notify-grokbot.yml` の job は `notify` の 1 つなので、job レベルの conditional concurrency を workflow レベルへ移しても、現在の GitHub Actions 上では同じ実行単位を直列化する。これは Pelway の workflow 構造から導いた分析であり、Buildkite の公式文書に書かれた移行手順ではない。
- workflow レベルへ移した式に `github.run_id` が残っても、hosted upload では Buildkite build ID が供給される。ただし offline validation では identity が無いため、実ファイルの compile を local で完全には再現できない [bk-gga-hosted-test (2026/11), `internal/cli/hosted_compile_test.go` L179-L190]。
- `workflow_run` は Buildkite では trigger として動かない。GitHub Actions を正本として残し、Buildkite では warning を許容するなら、workflow を分割する必要はない [buildkite-compat (2026/12), 「Events and triggers」]。
- Buildkite secrets を設定しない場合、`GROKBOT_WEBHOOK_URL` と `GROKBOT_WEBHOOK_AUTH` は空になる。Pelway の workflow は secret 未設定を通知 skip として扱うため、通知を送らず成功する設計と整合する。これは Pelway の workflow の step から読んだ分析である。

## 先行例

Buildkite 自身の `expression-oracle.yml` は workflow レベルで `group: expression-oracle-${{ github.run_id }}` を使っている [bk-gga-oracle (2026/11), `.github/workflows/expression-oracle.yml` L13-L14]。この例は、workflow レベルの `github.run_id` を Buildkite 側が想定していることと一致する。

Bitcoin Core の CI は workflow レベルで event によって `github.run_id` と `github.ref` を使い分けている [bitcoin-core-ci (2026/12), `.github/workflows/ci.yml`]。Elastic `cloudbeat` は workflow レベルで `github.head_ref || github.run_id` を使っている [elastic-cloudbeat (2026/12), `.github/workflows/binary-size-monitor.yml`]。どちらも GitHub Actions 用の workflow であり、Buildkite 互換性を確認した例ではない。採用するのは event ごとに group を分ける考え方だけで、`cancel-in-progress: true` や `head_ref` 中心の grouping は Pelway の notify-grokbot に合わない。

## token と permissions の分析

`mise-bump.yml` は workflow レベルを `permissions: {}` にし、bump job へだけ `contents: write`、`pull-requests: write`、`actions: write` を与えている。Buildkite の token 発行は immutable な top-level permissions を見るため、この形では hosted event の job-plan construction に進めない [buildkite-compat (2026/12), 「Permissions」]。

直し方には少なくとも 2 つある。1 つは top-level permissions に必要な権限を移し、token の参照を step env の `secrets.GITHUB_TOKEN` に限定する方法である。現在は job が 1 つなので実行時の権限は同じだが、将来追加した job も同じ権限を継承するため、Pelway の「後からジョブを足しても権限を継承しない」というコメントの意図とは合わない。もう 1 つは `mise-bump` を Buildkite の対象外に残す方法である。GitHub の `schedule` 宣言は Buildkite schedule を自動作成せず、standalone の `workflow_dispatch` は native manual run で preparation に失敗するため、Buildkite 側の運用を作らない限りこの workflow は動かない [buildkite-compat (2026/12), 「Events and triggers」]。

## local probe

2026-12-03 に buildkite-gha 0.138.1 で行った確認。コマンドは実ファイル、または `.github/workflows/` の下か `/tmp` に置いた一時コピーに対して実行し、リポジトリの workflow は変更していない。

- `buildkite-gha validate .github/workflows/verify.yml` は compile 可能。cancellation の warning が出る。
- `buildkite-gha validate .github/workflows/security-scan.yml` は compile 可能。cancellation の warning が出る。
- `buildkite-gha validate .github/workflows/mise-bump.yml` は compile 可能。ただし `buildkite-gha validate --profile hosted --all-events` では、job レベルの permissions と job env の `secrets.GITHUB_TOKEN` の組合せにより `job "bump" references secrets.GITHUB_TOKEN but has no effective permissions` で失敗する。`github.token` に書き換えただけのコピーでは `github.token is unavailable in this field` で失敗する。
- `buildkite-gha validate .github/workflows/nightly.yml` は workflow レベルの `github.run_id` が offline identity を持たないため失敗する。同じ値だけを固定値に置き換えたコピーは、`buildkite-gha validate --profile hosted --all-events` で `workflow_dispatch` と `schedule` が admitted / pipeline generation passed になった。
- `notify-grokbot.yml` について、`run-name` から `github.run_id` を除き、job レベルの conditional concurrency を workflow レベルへ移し、workflow レベルの `github.run_id` だけを固定値に置き換えた `/tmp` の検証コピーは、`buildkite-gha validate --profile hosted --all-events` で `pull_request`、`pull_request_review`、`workflow_dispatch` の 3 event が admitted / pipeline generation passed になった。残った warning は `workflow_run` unsupported だけだった。

この probe は exact artifact の hosted upload を再現しない。workflow レベルの `github.run_id` を固定値に置き換えた時点で、確認対象は compile-time expression の大半と supported trigger の admission に限られる。

## 出典

[buildkite-compat, 2026/12] Buildkite. "GitHub Actions Compatibility reference." Buildkite Docs. https://buildkite.com/docs/pipelines/migration/run-github-actions-workflows/compatibility

[bk-gga-expression, 2026/11] Buildkite. "Expression authority architecture." buildkite-gha repository, commit 831befde2d9ba091cce23f9d96eaf7c41a0dcaa0. https://github.com/buildkite/buildkite-gha/blob/831befde2d9ba091cce23f9d96eaf7c41a0dcaa0/docs/expression-authority.md

[bk-gga-config, 2026/11] Buildkite. "internal/compiler/config.go." buildkite-gha repository, commit 831befde2d9ba091cce23f9d96eaf7c41a0dcaa0. https://github.com/buildkite/buildkite-gha/blob/831befde2d9ba091cce23f9d96eaf7c41a0dcaa0/internal/compiler/config.go

[bk-gga-hosted-test, 2026/11] Buildkite. "internal/cli/hosted_compile_test.go." buildkite-gha repository, commit 831befde2d9ba091cce23f9d96eaf7c41a0dcaa0. https://github.com/buildkite/buildkite-gha/blob/831befde2d9ba091cce23f9d96eaf7c41a0dcaa0/internal/cli/hosted_compile_test.go

[bk-gga-oracle, 2026/11] Buildkite. "expression-oracle.yml." buildkite-gha repository, commit 831befde2d9ba091cce23f9d96eaf7c41a0dcaa0. https://github.com/buildkite/buildkite-gha/blob/831befde2d9ba091cce23f9d96eaf7c41a0dcaa0/.github/workflows/expression-oracle.yml

[bitcoin-core-ci, 2026/12] Bitcoin Core. ".github/workflows/ci.yml." GitHub. https://github.com/bitcoin/bitcoin/blob/master/.github/workflows/ci.yml

[elastic-cloudbeat, 2026/12] Elastic. ".github/workflows/binary-size-monitor.yml." GitHub. https://github.com/elastic/cloudbeat/blob/main/.github/workflows/binary-size-monitor.yml
