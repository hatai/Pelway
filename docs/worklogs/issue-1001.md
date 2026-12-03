# Issue #1001 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `mise run test` が通常テストを cargo-nextest ではなく `cargo test` で実行する
  確かめ方: `mise.toml` の `[tasks.test]` の `run` を確認する
- 失敗の筋: pre-push が cargo-nextest ではなく `cargo test` を実行する
  確かめ方: `hk.pkl` の pre-push の `check` を確認する
- 失敗の筋: coverage が cargo-nextest ではなく cargo test 系の実行に留まる
  確かめ方: `mise.toml` の `[tasks.coverage]` の先頭コマンドを確認する
- 失敗の筋: `externally_held_lock_is_refused` が flock から起動した孫プロセスを残し、nextest が leaky と報告する
  確かめ方: `cargo nextest run -p pelway-agent-watch --test once externally_held_lock_is_refused` の出力を確認する
- 失敗の筋: 現行の案内が通常テストや ignored テストを `cargo test` に誘導する
  確かめ方: `docs/dev-environment.md` と crate の案内コメントを確認する

## 実装中の記録（round 1）

- 赤（移行前の実行経路）: `origin/main` の `mise.toml` の `test`・`coverage` と `hk.pkl` の `pre-push` は通常テストを `cargo test` / `cargo llvm-cov` に送っていた。nextest 化後は `rg 'cargo test|cargo llvm-cov' mise.toml hk.pkl` の残りは doctest 実行の `cargo test --doc --workspace --locked` だけ。
- 赤（nextest の leak 検出）: 移行前の `externally_held_lock_is_refused` を nextest で実行すると、テスト自体は通っても外部 lock 用の孫プロセスが残り、workspace 実行で `1 leaky` になった。
- 緑（通常テスト）: `mise run test` の nextest 部分は workspace が `769 tests run: 769 passed, 2 skipped`（41.351s）、`pelway-gateway --all-features` が `37 tests run: 37 passed, 0 skipped`。doctest 部分は workspace 全体で 0 件、exit 0。
- 緑（leak 修正）: `flock` に `-F`（`--no-fork`）を付け、lock を持つプロセス自体が `sleep` に置き換わる形に変えたあと、`cargo nextest run -p pelway-agent-watch --test once externally_held_lock_is_refused` は `1 test run: 1 passed, 88 skipped` で leak 表示なし。
- 速度の参考値（同一 worktree・同一ホスト。厳密なベンチマークではない）: `cargo test --workspace --locked` は exit 0・wall 121.77s・769 passed/2 ignored。nextest の workspace 実行は 41.351s・769 passed/2 skipped。測定中にほかの worktreeのビルドが走っていたため、速度は受け入れ判定に使わない。
- 緑（coverage）: `mise run coverage` は exit 0。`565 tests run: 565 passed, 2 skipped`、`Finished report saved to lcov.info`、生成された `lcov.info` は 573K。coverage では既存どおり dev crate と agent-watch を除外するため、件数は workspace 全体より少ない。
- verify: `mise run verify`（TMPDIR は `/dev/shm` の下の専用ディレクトリ）は exit 1、`Finished in 493.49s`。81 件の script-test のうち失敗は `scripts/tests/conductor-watch-ensure.test.sh` のみで、`[fallback] FAIL fallback: stall test passes beside managed watch` と `[systemd] FAIL systemd: stall test passes beside managed watch`。fmt・clippy・nextest・doctest・そのほかの静検査と残り 80 件は通った。
- 切り分け（diagnosing-bugs Phase 2）: 変更を `git stash -u` で退避した同じツリーでも `bash scripts/tests/conductor-watch-ensure.test.sh` は exit 1 で同じ 2 件に失敗した（`2 failure(s): behavior-fallback behavior-systemd`）。そのためこの失敗は今回の差分に依らない環境起因と判断し、push では手順どおり `PELWAY_AGENT_SKIP_VERIFY_GATE=1` を使う。


## 失敗の筋（最終）

- 通常テストの公式経路が `cargo test` に残り、nextest のプロセス管理と出力が使われない。`mise.toml` の `[tasks.test]` と `hk.pkl` の pre-push を確認し、通常テストは nextest、doctest だけ `cargo test --doc` であることで確かめる。
- coverage が `cargo llvm-cov` の従来実行に残り、nextest で実行したテストの計測にならない。`mise run coverage` の exit 0 と `lcov.info` の生成で確かめる。
- `externally_held_lock_is_refused` が外部 lock の子孫プロセスを残し、nextest が leaky と報告する。`cargo nextest run -p pelway-agent-watch --test once externally_held_lock_is_refused` に leak 表示が無いことで確かめる。
- 手動 ignored test や golden 更新の案内が `cargo test` のまま残り、利用者が公式経路と違う runner を使う。crate の案内文と `docs/dev-environment.md` の現行手順が nextest 構文であることで確かめる。
- GitHub Actions の job 表示名は今回の対象外なので `test (cargo test)` が残る。実害は表示名だけで、実行は `mise run verify-test` 経由の nextest である。実装前の筋「現行の案内が cargo test に誘導する」から、履歴の検証記録と workflow の表示名は外した。履歴は過去の事実、workflow 変更は Issue の対象外のため。

## 実装者メモ（round 1）

対象 head: 28821a34f7a917c2b24302e8e6b5e40cded7a9eb

1. 詰まった箇所: `crates/pelway-agent-watch/tests/once.rs`: `flock` が fork した子孫プロセスが nextest の leak 検出に残り、`-F` で lock を持つプロセス自体を直接の子にする必要があった。
2. 曖昧だった文: 「`mise.toml` と `hk.pkl` で通常テストを `cargo test` に送る実行経路が無く、`cargo test` の使用が doctest 実行だけになる → `rg 'cargo test' mise.toml hk.pkl` の出力確認」（Issue #1001「受け入れ条件」）。`mise.toml` 内の coverage 用 `cargo llvm-cov` まで含むのか、通常テストの `cargo test` に限るのかが一瞬分かれた。
3. 仮定と解釈: coverage は通常テスト実行の一部なので `cargo llvm-cov nextest` に移すと解釈し、doctest だけ `cargo test` に残した。workflow YAML を変えない決定に従い、CI の表示名 `test (cargo test)` は残す。Issue に `ready-for-agent` が無いまま進めたのは、hatai がこのスレッドに `implement-issue` の手順を直接渡したことを、この Issue の round 1 に限る指示と解釈したため。
4. 足りなかった情報・検証手段: coverage 件数が workspace 全体と違う理由（既存の `--exclude`）は `mise.toml` の引数を読むまで分からなかった。
5. 改善案: `docs/agents/write-issue` ではなく `.agents/skills/write-issue/SKILL.md` の「受け入れ条件の書き方」に、「複数の実行経路を対象にするときは、除外する経路（coverage・doctest・手動実行）も条件に書く」を足す。

使ったスキル: write-issue, write-pull-request, implement-issue, brainstorming（設計確認）、diagnosing-bugs、pr（PR 本文）
