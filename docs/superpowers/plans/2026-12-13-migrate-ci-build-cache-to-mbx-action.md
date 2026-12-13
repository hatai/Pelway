# CI のビルドキャッシュを mr-boxington-action に移行する Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** verify.yml の `lint`・`test` と nightly.yml の `test` のビルドキャッシュを、`actions/cache`（`target-ci` とレジストリ）から `jdx/mr-boxington-action` に置き換える。

**Architecture:** Action の既定の `github` backend と `target` ペイロードで、Cargo の `target/` と registry を GitHub Actions cache に保存・復元する。3 ジョブともジョブの `env` で `CARGO_TARGET_DIR` を `target` に戻す（ペイロードは `CARGO_TARGET_DIR` で移した先を運ばない）。coverage と nightly の `hk-all` は `actions/cache` のまま。試行の影ジョブ `lint (mbx trial)` は削除する。

**Tech Stack:** GitHub Actions、`jdx/mr-boxington-action` v1.10.0（コミット `3f106fb3da31d787c9c05b5b3fdb3f9b4ffca0b6`）、mbx 2.0.1（`mise.toml` が固定）、yq（`scripts/tests/verify-trigger.test.sh`）。

**Spec:** Issue #1155（https://github.com/hatai/Pelway/issues/1155）と、試行の記録（同 Issue のコメント https://github.com/hatai/Pelway/issues/1155#issuecomment-7668409950）、2026-12-13 のセッションで hatai が承認した設計（次の Global Constraints が全文）。

## Global Constraints

- 変更は PR #1156 のブランチ `mrboxington-stup` に入れる。コミットと push は hatai の指示により agent が `scripts/agent-gh dev git` で行う。
- 対象は verify.yml の `lint`・`test` と nightly.yml の `test` の 3 ジョブ。coverage（verify.yml）と nightly の `hk-all`・`deps`・`docs-v07` は変えない。
- Action のステップ名は `Setup mbx cache (mr-boxington-action)`、`id` は `mbx`、`uses` は `jdx/mr-boxington-action@v1.10.0`。`with` は `cache-key-suffix: ${{ github.job }}`、`cache-generation: v1-${{ github.job }}`、`incremental: false` の 3 つだけ。`version`・`backend`・`save-on-*` は置かない。`cache-generation` は最終レビューで追加した（「最終レビューでの修正」参照）。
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
- 手順の順序が崩れて検査は緑のままキャッシュが効かない → `mbx-lint-step-order`、`mbx-test-step-order`、`nightly-test-step-order` が検出する。
- `cache-generation` が落ちて `lint` と `test` の復元キーの接頭辞が共通になり、依存の digest が変わったときに互いのエントリを復元する → `MBX_ACTION_STEP_OK` が検出する（陰性の検査「lint の cache-generation の削除」）。
- test のエントリの大きさと、`target/nextest/`（nextest のストア。JUnit とアーカイブが入る）がペイロードに含まれるか → ローカルでは検証できない。マージ後の最初の main の push の run で確かめる。

---

### Task 1: 検査を先に書く

**Files:**
- Modify: `scripts/tests/verify-trigger.test.sh`

- [x] **Step 1: 試行の影ジョブの検査を移行の検査に置き換える**（`mbx-action-jobs` は `lint,test`、`nightly-action-jobs` は `test`、各ジョブの `env`・Action のステップ・`actions/cache` の不在・手順の順序、coverage と `hk-all` が `actions/cache` を保つこと、陰性の検査）
- [x] **Step 2: 失敗を確認する** — `bash scripts/tests/verify-trigger.test.sh` が終了コード 1 になること。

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

- main の最初の push の run で、`lint` と `test` の主エントリ（および `source-times` など補助的な小さなエントリ）が保存されること、`test` のエントリの大きさ、`target/nextest/` がペイロードに含まれるか。
- 依存の digest が変わった最初の main への push でも、各ジョブが自分の前の世代のエントリを復元していること（`Report mbx cache state` の行と Action の保存ログで確認する）。
- PR の run と再実行で温まった状態の所要時間（Issue #1155 に記録する）。
- 従来の `Linux-cargo-target-lint-*` と `Linux-cargo-target-test-*`、試行の `trial-1155` のエントリが失効または削除されること。

## 最終レビューでの修正

Task 1〜3 の実装後に別コンテキストのレビューを受け（Critical 0、Important 3、Minor 5）、次を直した。

- Important: `lint` と `test` が復元キーの接頭辞を共有し、依存の digest が変わったときに互いのエントリを復元していた。`cache-generation: v1-${{ github.job }}` を 3 ジョブに足して接頭辞をジョブごとに分けた（Global Constraints から「`cache-generation` は置かない」を外した）。`docs/dev-environment.md` の「digest が変わった最初の run はフルビルドになる」という記述を、前の世代を復元してからビルドするという実態に直した。
- Important: nightly.yml の「Action のステップに `if` を付けない」検査が、yq 4.54 の `A and (B | not)` の評価（右辺が文脈なしで評価される）により常に true になっていた。式全体を括弧で囲み、`if` を付ける変異の陰性の検査を足した。
- Important: ジョブの面（`defaults`・`container`・ジョブ `env`）についての陰性の検査 3 つが、`lint`・`test` がジョブ `env` を持つようになったことで空転していた。`lint`・`test` 用の式（`JOB_FACET_EXPR_NOENV` と `MBX_JOB_ENV_OK`）を使うようにした。
- Minor: nightly.yml の `test` の手順の順序を `nightly-test-step-order` で固定した。coverage ジョブの `actions/cache` のコメントを、使うのが coverage と nightly の `hk-all` だけという実態に合わせた。`docs/dev-environment.md` の Action の一覧を更新した（`jdx/mise-action@v5.4.0` のコミットと `jdx/mr-boxington-action@v1.10.0` を追加）。`verify.yml` のコメントに残っていた `@v5.3.0` を `@v5.4.0` に直した。
- Minor（未対応）: `Report mbx cache state` の形（env の 5 つの `CACHE_STATE_*`、`run`、無効化キーの不在）は verify.yml では `MBX_` で始まる env 名の不在しか検査しておらず、nightly.yml では検査していない。

## CodeRabbit の指摘への対応

- `actions/cache` を使うままにした coverage と nightly の `hk-all` では、mbx の OUT_DIR 共有が有効なままなので `target-ci` を復元しても再コンパイルが起きる（main の run 48987238689 の coverage で exact hit の後に 232 ユニットを再コンパイル）。両ジョブのジョブの `env` に `MBX_SHARE_OUT_DIR: "0"` を置いた。`scripts/tests/mise-pin.test.sh` の job レベルの env の許可リストに `mbx_share_out_dir` を足し、`scripts/tests/verify-trigger.test.sh` が両ジョブの `env` がこの 1 つだけであることを固定する。Global Constraints の「coverage と nightly の `hk-all` は変えない」から、この env の追加だけを除く。
- `docs/dev-environment.md` の「ビルドキャッシュ」で、表の直後の説明文が表の一部として表示されないよう空行を入れた。
