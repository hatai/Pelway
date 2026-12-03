# Issue #993 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `Cargo.lock` の `pin-project-lite` が yank された `0.2.17` のままなので、`cargo deny check`（verify-static の deny-check）の advisories が `error[yanked]` で失敗する
  確かめ方: `mise run deny-check` が exit 0 で、出力に `error[yanked]` が無いこと。実装前は `error[yanked]: detected yanked crate` で非 0
- 失敗の筋: `Cargo.lock` の更新で `pin-project-lite` 以外の crate まで上がる、または `mise.lock` が変わる（最小差分から外れる）
  確かめ方: `git diff --stat` の対象が `Cargo.lock` と `docs/worklogs/issue-993.md` だけで、`git diff Cargo.lock` の変更が `pin-project-lite` の 1 エントリ（`version` と `checksum`）だけであること。`git diff --exit-code mise.lock` が exit 0
- 失敗の筋: verify-static の deny-check が yanked で落ちて、`mise run verify` が非 0 で終わる
  確かめ方: `mise run verify > <scratchpad>/verify.log 2>&1; echo "exit=$?"` が `exit=0`。`grep -nE 'FAIL|ERROR' <scratchpad>/verify.log` に `error[yanked]` が無く、`tail -n 3 <scratchpad>/verify.log` が `Finished in <秒>s`
- 失敗の筋: 作業ログ `docs/worklogs/issue-993.md` が無い
  確かめ方: `test -f docs/worklogs/issue-993.md`（実装前は exit 1）
- 失敗の筋: PR がマージまで届かない
  確かめ方: PR の state が `MERGED`（マージは指揮役が `automerge` を付けて Kodiak が行う。実装担当は Draft PR・レビュー・Draft の解除・終わりの報告まで）

## 実装中の記録（round 1）

- 赤の手順 1 回目（`0c11a2b0`、`Cargo.lock` 未変更）: `mise run deny-check` は exit 0（`advisories ok, bans ok, licenses ok, sources ok`）で赤にならなかった。`.agents/skills/diagnosing-bugs` の Phase 2 で切り分けた。ローカルの sparse index のキャッシュ（`~/.cargo/registry/index/index.crates.io-1949cf8c6b5b557f/.cache/pi/n-/pin-project-lite`、更新時刻 2026-11-21 18:59）が yank の前の状態で、cargo-deny は 0.2.17 を yanked として扱わなかった。CI は index を取り直すため落ちた。
- 赤の手順 2 回目: `cargo update -p pin-project-lite --dry-run`（`Cargo.lock` を変えない。index のキャッシュだけが 12/3 02:38 に更新された）のあとに `mise run deny-check` を実行すると exit 1。`error[yanked]: detected yanked crate (try \`cargo update -p pin-project-lite\`)`（`Cargo.lock:438`）、`advisories FAILED, bans ok, licenses ok, sources ok`。PR #978 の CI（run 46931112709）と同じ出力。
- `cargo update -p pin-project-lite` は exit 0。`Updating pin-project-lite v0.2.17 -> v0.2.19`。差分は `Cargo.lock` の 2 行（`version` と `checksum`）で、`pin-project-lite` の 1 エントリだけ。`git diff --exit-code mise.lock` は exit 0。
- 緑: `mise run deny-check` は exit 0。`advisories ok, bans ok, licenses ok, sources ok`。`error[yanked]` なし。
- 試験のファイルは足していない。yanked かどうかはレジストリの index が決めるため、`Cargo.lock` の版を固定する試験は条件の意味を確かめられない（AGENTS.md の「LLM judges」）。verify-static の `deny-check` タスク自身が、受け入れ条件 1 の赤と緑を返す試験になる。
- `mise run verify` は exit 1（`Finished in 356.02s`）。TMPDIR は `mktemp -d -p /dev/shm` で作った自分が所有するディレクトリにした（`/tmp` はこのホストでは `nobody:nogroup` の所有で、`.agents/skills/verify-pelway/verify-run.test.sh` の `dir_chain_safe` に外れるため）。失敗は `script-test: 1/81 failed` の `scripts/tests/conductor-watch-ensure.test.sh` だけ: `FAIL fallback: stall test passes beside managed watch` と `[systemd] FAIL systemd: stall test passes beside managed watch`（`2 failure(s): behavior-fallback behavior-systemd`）。ほかのタスク（fmt-check・clippy・toolchain-check・hk-validate・`cargo test`・script-test の残り 80 件・hk-check・fnox-check・pitchfork-check・deny-check（`advisories ok, bans ok, licenses ok, sources ok`）・actions-lock-check・shellcheck・client:verify の 23 pass / 0 fail）は通った。
- 切り分け（`diagnosing-bugs` の Phase 2）: `Cargo.lock` の変更を `git stash` で退避した同じ作業ツリーで `bash scripts/tests/conductor-watch-ensure.test.sh` を実行しても exit 1（同じ `2 failure(s)`）。名前空間と同じ最小 PATH で `scripts/tests/conductor-watch-stall.test.sh` を直接実行すると `mise ERROR Config files in /home/hatai/.config/mise/config.toml are not trusted.` と `line 343: find: command not found`（19 番）で `29 failed`。Issue #992 の 2 点と同じで、この Issue の差分（`Cargo.lock` と作業ログ）を読む試験ではない。
- 前のスレッドは、割り当ての指示（ゲートの回避と skip 用の環境変数は使わない）により、コミット・push・PR をしないで停止した。上の `mise run verify` と切り分けはそのときの記録。
- 引き継ぎ（2026-12-03）: hatai の許可（2026-12-03 09:50 JST、開発リードからの指示で伝達）により、#993 の今回の push 1 回に限り `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push を行う。2 回目以降の push には使わない。既定（手順 6 の「`mise run verify` が失敗したらコミットしない」と push の verify ゲート）から外す根拠はこの許可で、範囲はこの 1 回の push だけ。
- 赤（引き継ぎ後、`scripts/red-check HEAD -- mise run deny-check`）: exit 1。`red-check: HEAD (0c11a2b0) に 0 個を重ねて実行`。`error[yanked]: detected yanked crate (try \`cargo update -p pin-project-lite\`)`（`Cargo.lock:438:1`、`pin-project-lite 0.2.17`）、`advisories FAILED, bans ok, licenses ok, sources ok`。
- 緑（引き継ぎ後、`mise run deny-check`）: exit 0。`advisories ok, bans ok, licenses ok, sources ok`。`error[` は無し。
- `cargo metadata --locked --format-version 1` は exit 0。`cargo tree --locked -i pin-project-lite` は `pin-project-lite v0.2.19`（exit 0）。
- `mise run verify`（引き継ぎ後。TMPDIR は `/dev/shm` の下に作った自分が所有するディレクトリ）: exit 1、`Finished in 309.08s`（10:15:08〜10:20:53 JST）。失敗は `script-test: 1/81 failed` の `scripts/tests/conductor-watch-ensure.test.sh` だけ（`[fallback] FAIL fallback: stall test passes beside managed watch`、`[systemd] FAIL systemd: stall test passes beside managed watch`。前のスレッドの切り分けと同じ #992 の環境起因）。ほかは通過: deny-check は `advisories ok, bans ok, licenses ok, sources ok`、`cargo test` は `test result: ok` が 96 行で `test result: FAILED` なし、script-test の残り 80 件。ログはこのホストの `/tmp/opencode/pelway-993/verify-takeover.log`。

## 失敗の筋（最終）

- `Cargo.lock` の `pin-project-lite` が yank された `0.2.17` のままなので、`cargo deny check`（verify-static の deny-check）の advisories が `error[yanked]` で失敗する。`mise run deny-check` が exit 0 で `error[yanked]` が出ないことで確かめる。
- ローカルの index のキャッシュが古いと、`pin-project-lite` が yank されたままでも `mise run deny-check` が通って見える（実装中に見つかった）。index を更新してから（この作業では `cargo update -p pin-project-lite --dry-run`）確かめることで防ぐ。CI は index を取り直すため、必須チェックの `mise run verify` でも確かめられる。
- `Cargo.lock` の更新で `pin-project-lite` 以外の crate まで上がる、または `mise.lock` が変わる。`git diff Cargo.lock` が `pin-project-lite` の 1 エントリだけであることと、`git diff --exit-code mise.lock` が exit 0 であることで確かめる。
- verify-static の deny-check が yanked で落ちて、`mise run verify` が非 0 で終わる。`mise run verify` の exit code と `grep -nE 'FAIL|ERROR'`、`tail -n 3` で確かめる。
- 作業ログ `docs/worklogs/issue-993.md` が無い。`test -f docs/worklogs/issue-993.md` で確かめる。
- PR がマージまで届かない。PR の state が `MERGED` であることで確かめる（マージは指揮役と Kodiak が行う）。
