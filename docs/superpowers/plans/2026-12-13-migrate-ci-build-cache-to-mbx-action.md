# CI のビルドキャッシュを mr-boxington-action に移行する Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** verify.yml の `lint`・`test` と nightly.yml の `test` のビルドキャッシュを、`actions/cache`（`target-ci` とレジストリ）から `jdx/mr-boxington-action` に置き換える。

**Architecture:** Action の既定の `github` backend と `target` ペイロードで、Cargo の `target/` と registry を GitHub Actions cache に保存・復元する。3 ジョブともジョブの `env` で `CARGO_TARGET_DIR` を `target` に戻す（ペイロードは `CARGO_TARGET_DIR` で移した先を運ばない）。coverage と nightly の `hk-all` は `actions/cache` のまま。試行の影ジョブ `lint (mbx trial)` は削除する。

**Tech Stack:** GitHub Actions、`jdx/mr-boxington-action` v1.10.0（コミット `3f106fb3da31d787c9c05b5b3fdb3f9b4ffca0b6`）、mbx 2.0.1（`mise.toml` が固定）、yq（`scripts/tests/verify-trigger.test.sh`）。

**Spec:** Issue #1155（https://github.com/hatai/Pelway/issues/1155）と、試行の記録（同 Issue のコメント https://github.com/hatai/Pelway/issues/1155#issuecomment-7668409950）、2026-12-13 のセッションで hatai が承認した設計（次の Global Constraints が全文）。

## Global Constraints

- 変更は PR #1156 のブランチ `mrboxington-stup` に入れる。コミットと push は hatai の指示により agent が `scripts/agent-gh dev git` で行う。
- 対象は verify.yml の `lint`・`test` と nightly.yml の `test` の 3 ジョブ。coverage（verify.yml）と nightly の `hk-all`・`deps`・`docs-v07` は変えない。
- Action のステップ名は `Setup mbx cache (mr-boxington-action)`、`id` は `mbx`、`uses` は `jdx/mr-boxington-action@v1.10.0`。`with` は `cache-key-suffix: ${{ github.job }}` と `incremental: false` の 2 つだけ。`version`・`backend`・`cache-generation`・`save-on-*` は置かない。
- verify.yml の 2 ジョブでは Action のステップに `if: steps.docs_only.outputs.skip != 'true'` を付ける。nightly.yml には付けない。
- 3 ジョブともジョブの `env` は `CARGO_TARGET_DIR: ${{ github.workspace }}/target` の 1 つだけ。
- Action の直後に `Report mbx cache state` ステップを置く。環境変数名は `CACHE_STATE_` で始める（mbx は `MBX_*` を設定名として読むため `MBX_` を使わない）。
- Action のステップは mise の導入・版の確認・trust のあと、`Fetch dependencies` の前に置く（PATH の mbx と rustc でキャッシュのキーを作るため）。
- 検査の中身（`mise run fetch`、`mise run verify-lint`、`mise run verify-test`、JUnit のアップロード）は変えない。
- 試行の影ジョブ `lint-mbx-trial` とその説明は削除する。

## Review Focus

- Action が coverage や nightly の `hk-all` に紛れ込む、逆に 3 ジョブのどこかで漏れる → `mbx-action-jobs`、`nightly-action-jobs`、`mbx-<job>-action`、`nightly-test-mbx-action-count` が検出する。
- `save-on-pull-request` などの `save-on-*` が本体のジョブに置かれ、PR の run がキャッシュを書く → `MBX_ACTION_STEP_OK` が検出する（陰性の検査「lint の save-on-pull-request」）。
- ジョブの `env` の `CARGO_TARGET_DIR` の上書きが落ち、`target-ci` にビルドしてキャッシュが空になる → `mbx-<job>-env`、`nightly-test-env` が検出する（陰性の検査「lint の env の削除」）。
- Action のステップに `env` が付き、`MBX_*` で動作を変えられる → `MBX_ACTION_STEP_OK` が検出する（陰性の検査「Action のステップへの env」）。
- 手順の順序が崩れて検査は緑のままキャッシュが効かない → `mbx-lint-step-order`、`mbx-test-step-order` が検出する。nightly.yml の `test` の手順の順序は固定していない（`mise-pin.test.sh` の `NDBURL` が検査ステップの形を固定する）。
- test のエントリの大きさと、`target/nextest/`（nextest のストア。JUnit とアーカイブが入る）がペイロードに含まれるか → ローカルでは検証できない。マージ後の最初の main の push の run で確かめる。

---

### Task 1: 検査を先に書く

**Files:**
- Modify: `scripts/tests/verify-trigger.test.sh`

- [x] **Step 1: 試行の影ジョブの検査を移行の検査に置き換える**（`mbx-action-jobs` は `lint,test`、`nightly-action-jobs` は `test`、各ジョブの `env`・Action のステップ・`actions/cache` の不在・手順の順序、coverage と `hk-all` が `actions/cache` を保つこと、陰性の検査 5 つ）
- [x] **Step 2: 失敗を確認する** — `bash scripts/tests/verify-trigger.test.sh` が終了コード 1（29 件の失敗）になること。

### Task 2: workflow を移行する

**Files:**
- Modify: `.github/workflows/verify.yml`、`.github/workflows/nightly.yml`、`.github/workflows/actions.lock`

- [x] **Step 1: verify.yml** — `lint`・`test` にジョブの `env` を足し、`actions/cache` の 2 ステップを Action と `Report mbx cache state` に置き換える。影ジョブを削除する。コメントを書き換える。
- [x] **Step 2: nightly.yml** — `test` にジョブの `env` を足し、`actions/cache` の 2 ステップを Action と `Report mbx cache state` に置き換える。
- [x] **Step 3: actions.lock** — nightly.yml の一覧に `jdx/mr-boxington-action@v1.10.0` を足す。
- [x] **Step 4: 検査が通ることを確認する** — `verify-trigger.test.sh`、`mise-pin.test.sh`、`mise exec -- jactionlint`、`scripts/actions-lock-check.sh`、`mise run shellcheck` がすべて終了コード 0。

### Task 3: ドキュメント

**Files:**
- Modify: `docs/dev-environment.md`

- [x] **Step 1:** 「ビルドキャッシュ」を Action 中心の説明に書き換える。「CI 固有の cargo 設定」の `CARGO_TARGET_DIR` の行、docs 系だけの PR の説明、ネイティブ依存を入れるジョブの一覧、mbx の節を更新する。試行の影ジョブの表の行と箇条書きを削除する。

### Task 4: マージ後に確かめること（このプランの対象外）

- main の最初の push の run で 3 エントリが保存されること、`test` のエントリの大きさ、`target/nextest/` がペイロードに含まれるか。
- PR の run と再実行で温まった状態の所要時間（Issue #1155 に記録する）。
- 従来の `Linux-cargo-target-lint-*` と `Linux-cargo-target-test-*`、試行の `trial-1155` のエントリが失効または削除されること。
