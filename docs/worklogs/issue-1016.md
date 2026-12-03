# Buildkite 残存設定と Trunk upload 検査の不整合の解消

## 依頼

PR #1012 の CI 失敗を main 側から解消する。hatai の指示では、Buildkite の利用はやめたので、`.buildkite/pipeline.yml` を復活させる方向ではなく、削除した状態で動く方向にする。

## 調査で確かめたこと

- PR #1012 の `test (cargo test)` は Rust のテストではなく script-test の 2 件で失敗していた。CI ログには `script-test: 2/86 failed` と、`scripts/tests/buildkite-pipeline.test.sh`、`scripts/tests/trunk-nextest-upload.test.sh` の名前があった。
- `scripts/tests/buildkite-pipeline.test.sh` は `.buildkite/pipeline.yml` を要求するが、main では 351b256c `Delete .buildkite directory` で同ファイルが消えていた。
- `scripts/tests/trunk-nextest-upload.test.sh` は Trunk upload の `env` に `TRUNK_API_TOKEN` と `TRUNK_TEST_COLLECTION_ID` を要求し、`org-slug` が `vars.TRUNK_ORG_URL_SLUG` であることを要求していた。main の workflow は 277f5184 `Refactor Trunk API environment variable usage` で `env` を持たず、`org-slug` は `secrets.TRUNK_ORG_URL_SLUG` を使う形になっていた。
- PR #1012 の差分は `.agents/skills/` と `docs/` だけで、`.buildkite`、`.github/workflows/verify.yml`、今回失敗した 2 つの script-test に触れていない。main 自身の verify も 277f5184 で失敗していた。
- PR #1008 はすでにマージ済みで、開いた PR として進められる状態ではない。PR #1002 は `verify.yml` の trigger と coverage 条件に触れるが、今回失敗した 2 つの script-test や Buildkite の importer を直さない。

## 方針

- Buildkite は利用しないので、`.buildkite/pipeline.yml` の存在を固定する `scripts/tests/buildkite-pipeline.test.sh` を削除する。
- `docs/dev-environment.md` から、存在しない `.buildkite/pipeline.yml` を main に入れて Buildkite を設定する手順を削除する。
- Trunk upload は `trunk-io/analytics-uploader` の input で設定する現在の workflow に合わせ、`scripts/tests/trunk-nextest-upload.test.sh` から重複した `env` の要求を外す。`org-slug` は現在の workflow と同じ `secrets.TRUNK_ORG_URL_SLUG` を要求する。

## 検証

- `bash scripts/tests/trunk-nextest-upload.test.sh` → `ok`
- `rg -n 'Buildkite|buildkite|\.buildkite' -S . --glob '!target*/**' --glob '!docs/worklogs/**' --glob '!docs/research/**' --glob '!evals/**'` → 一致なし
- `git diff --check` → exit 0
- `TMPDIR=/dev/shm MBX_DISABLE=1 mise run verify` → exit 0。`script-test: 85 tests ok`、`Finished in 433.12s`

## 失敗の筋（実装前）

- Buildkite を使わない決定後も importer の存在を要求する検査と手順が残り、main の verify が常に失敗する。
- Trunk upload の設定方法を workflow 側で input に寄せたあと、検査側が古い `env` と `vars` の形を要求し続け、実際にアップロードできる workflow でも script-test が失敗する。

## 残す判断

- Buildkite 側の pipeline や GitHub App の設定削除は、この変更では行わない。リポジトリ内の依存だけを外す。

## 対象 head

`79a63f63d71c326a599fd058354b43a624a1a9c4`

## 失敗の筋（最終）

- Buildkite を使わない決定後も importer の存在を要求する検査と手順が残り、main の verify が常に失敗する。
- Trunk upload の設定方法を workflow 側で input に寄せたあと、検査側が古い `env` と `vars` の形を要求し続け、実際にアップロードできる workflow でも script-test が失敗する。

## ルールの逸脱と根拠

- 既定: AI 開発チームの作業は `ready-for-agent` の Issue から始める。
- 根拠: hatai の直接の指示で、PR #1012 の CI 失敗の解消と Buildkite を使わない方向が示された。
- 範囲: Issue #1016 で扱う main の CI 修復。作業の途中で Issue #1016 を起票し、このメモを `docs/worklogs/issue-1016.md` に移した。
