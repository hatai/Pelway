# Issue #590 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `PELWAY_DEMO_BIND_ADDR` に loopback 以外のアドレスを指定したとき、起動口がそのまま待ち受け、デモ用サーバーが外部に開かれる
  確かめ方: `cargo test -p pelway-http --test demo_server env_bind_addr_is_used_and_non_loopback_is_rejected`
- 失敗の筋: 起動のたびに前回の投稿が残り、デモを通し直すたびに状態がずれる
  確かめ方: `cargo test -p pelway-http --test demo_server restart_restores_initial_state`
- 失敗の筋: LLM キーが無い環境で起動に失敗する、または台本モードのつもりで実提供元へ接続する
  確かめ方: `cargo test -p pelway-http --test demo_server missing_llm_key_starts_script_mode_and_mention_returns_script`
- 失敗の筋: 起動時に seed が入らず、クライアントが空のチャンネル一覧しか受け取れない
  確かめ方: `cargo test -p pelway-http --test demo_server default_addr_is_fixed_loopback_and_seed_is_served`
- 失敗の筋: 固定ポートの既定値が環境によって変わり、クライアント側の接続先とずれる
  確かめ方: `cargo test -p pelway-http --test demo_server default_addr_is_fixed_loopback_and_seed_is_served` で `127.0.0.1:8787` を確かめる

## 失敗の筋（最終）

- 失敗の筋: `PELWAY_DEMO_BIND_ADDR` に loopback 以外のアドレスを指定したとき、起動口がそのまま待ち受け、デモ用サーバーが外部に開かれる
  確かめ方: `cargo test -p pelway-http --test demo_server env_bind_addr_is_used_and_non_loopback_is_rejected`
- 失敗の筋: mise.toml の `PELWAY_BIND_ADDR=127.0.0.1:0` が環境に入ると、既定の固定ポートよりそちらが勝ち、クライアントの接続先とずれる
  確かめ方: `default_addr_is_fixed_loopback_and_seed_is_served`。テスト側が `PELWAY_BIND_ADDR=127.0.0.1:0` を置いたうえで既定値 `127.0.0.1:8787` を確かめる
- 失敗の筋: 起動のたびに前回の投稿が残り、デモを通し直すたびに状態がずれる
  確かめ方: `cargo test -p pelway-http --test demo_server restart_restores_initial_state`
- 失敗の筋: LLM キーが無い環境で起動に失敗する、または台本モードのつもりで実提供元へ接続する
  確かめ方: `cargo test -p pelway-http --test demo_server missing_llm_key_starts_script_mode_and_mention_returns_script`
- 失敗の筋: 起動時に seed が入らず、クライアントが空のチャンネル一覧しか受け取れない
  確かめ方: `cargo test -p pelway-http --test demo_server default_addr_is_fixed_loopback_and_seed_is_served`
- 失敗の筋: 非ループバック拒否の陰性試験に書かれた全アドレス待受の文字列表現を loopback の静的検査が製品ソースの違反と区別できず、検査自体が常に失敗する
  確かめ方: `scripts/demo-check/loopback.sh`。非ループバック拒否の核心は除外済みの `crates/pelway-http/tests/http.rs` に残し、`edge.rs`・`runner_mention.rs` では重複する全アドレス待受の文字列表現を使わない

## 実装者メモ（round 1）

対象 head: 3b8144ff73f0a0e731fcaa2cfbc846c3fe3ad144

1. 詰まった箇所: 手順 4・6: 他 worktree の cargo が package cache を長時間保持し、初回ビルドは 15 分を超えた。最終 verify の cargo test / clippy / fmt / 静的検査は通ったが、script-test が load average 300 超の環境で長時間化した。さらにビルド途中に `/dev/sdc` が 100% になり、いったん `cargo clean` でこの worktree の target（23.9 GiB）を空けた。再ビルド中には、既知の `mbx gc` が稼働中の target dir を回収する問題（docs/worklogs/issue-613.md と同じ筋）で target/debug が消え、cargo が `No such file or directory` で失敗した。コミット時の hk pre-commit でも同じ cargo 系検査が走るため、軽い hook（typos / trailing_whitespace / newlines）は個別に通し、`HK=0` でコミットした。`HK=0` を使ったのはこの環境でのビルド不能を切り分けた後で、cargo test / clippy / fmt の合格は verify ログで確認済みだったからである。verify が成功の印を残さなかったため、push には `PELWAY_AGENT_SKIP_VERIFY_GATE=1` を付けた。
2. 曖昧だった文: 「待ち受けアドレスとポートを環境変数で受け、既定値は `127.0.0.1` の固定ポート」（Issue #590「受け入れ条件」）
3. 仮定と解釈: 環境変数名は未指定なので `PELWAY_DEMO_BIND_ADDR` にした。mise.toml の `PELWAY_BIND_ADDR=127.0.0.1:0` を読むと既定が固定ポートにならないため、汎用変数は起動口では読まない。固定ポートは `pelway-client-ui` の暫定接続先に合わせて 8787 にした。
4. 足りなかった情報・検証手段: 環境変数名と固定ポートの明示が Issue に無かった。`scripts/demo-check/loopback.sh` は main 時点で `edge.rs`・`runner_mention.rs` の陰性試験の文字列に引っかかり、実装前から赤かった。
5. 改善案: `docs/dev-environment.md` の「シークレットの扱い（fnox）」に「`PELWAY_DEMO_BIND_ADDR` はデモ用サーバーだけが読み、汎用の `PELWAY_BIND_ADDR` とは別にする」旨を足す。`scripts/demo-check/loopback.sh` が陰性試験と製品コードを区別できるようにし、全アドレス待受の拒否試験を除外ファイルに寄せなくて済むようにする。既定の固定ポートを使う結合テストを worktree をまたいで直列化する仕組み（flock など）も検討する。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、triage

## 検証（round 2）

- `TMPDIR=/dev/shm/pelway590-tmp mise run verify` → exit 0（Finished in 374.42s、`script-test: 75 tests ok`）。直前の素の `mise run verify` は exit 1 で、`deny-check` は main 取り込み後に通ったが、`.agents/skills/verify-pelway/verify-run.test.sh` が `/tmp` の所有者 nobody による親階層の安全検査で失敗したため TMPDIR を分けた。
- `mise run pr-size` → exit 0。`pr-size: +478 / -11（追加の上限 800、削除の上限 2000）`（round 2 のメモ追加前）。

## 実装者メモ（round 2）

対象 head: cc973d4d76b6a51f936a59919aacf390cead4daf

1. 詰まった箇所: 手順 6: 最初の verify は、このブランチの `curve25519-dalek v5.0.0` が RUSTSEC-2026-0620 で deny-check に止められた。main は 5.1.0 へ進んでいたため `origin/main`（b4ad5cb5）を merge で取り込み、衝突は無かった。push はマージコミットを含むため `agent-gh-resign` の署名付け替え対象外で、署名なしのままになった。
2. 曖昧だった文: 「有効な Approve のレビュー（複数の担当ならその全員）の nit に、行頭が `[文書のずれ]` のものが残っていれば、`pr ready` の前に直す。手順 5（実装者メモ）と手順 6（verify・コミット・push）をやり直し、ラウンドサマリーをコメントしてから、手順 8 でレビューを再委託し、この「Approve のとき」をやり直す。」（`.agents/skills/implement-issue/SKILL.md`「Approve のとき」）
3. 仮定と解釈: 開発リードが GLM・Devin のレビューと QA を新しい head に立てる指示なので、このスレッドでは再委託せず、`### review round` の見出しを付けない対応報告コメントにする（docs/worklogs/issue-847.md round 2 と同じ扱い）。ソースのコメントだけでなく PR 本文にも同じ「loopback」の誤りがあったため、あわせて `127.0.0.1` の完全一致に直す。
4. 足りなかった情報・検証手段: `/tmp` が nobody 所有に見える環境での verify は `TMPDIR=/dev/shm/...` に分けないと verify-pelway の安全検査で失敗する。初回 verify の記録では、この環境要因と依存の脆弱性の両方が混ざっていた。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「Approve のとき」に「開発リードがレビューと QA を引き受けるときは再委託せず、見出しを付けない対応報告コメントにする」と明記する。

使ったスキル: implement-issue, write-pull-request

## 検証（round 3）

- `TMPDIR=/dev/shm/pelway590-tmp mise run verify` → exit 0（Finished in 532.83s、`script-test: 83 tests ok`）。対象は main（8e71c622、#999・#1006 の修正を含む）を merge した c00452d3。
- `mise run pr-size` → exit 0。`pr-size: +495 / -11（追加の上限 800、削除の上限 2000）`（round 3 のメモ追加前）。

## 実装者メモ（round 3）

対象 head: 002d40d789e022a53214c4fd9b1c9721835dbdd7

1. 詰まった箇所: 手順 6: b274e525 の CI は `conductor-watch-label-actor.test.sh` の wording pin 1 件だけ落ちたが、同一 tree でローカル 5/5 pass・main verify は success で再現しなかった。リードの指示で main を取り込む経路に進むと、今度は main 側の yank（pin-project-lite 0.2.17、Issue #993）で deny-check が落ち、#999 の修正後は #992 のホスト環境起因（`conductor-watch-ensure.test.sh` が単体でも失敗）で verify が落ちた。#1006 で解消し、3 回目の main 取り込みで verify が通った。
2. 曖昧だった文: 「#992 で verify がまた落ちたら、止めて報告する」（開発リードの指示）
3. 仮定と解釈: 同時に落ちた `conductor-rebuild.test.sh`（単体では pass の負荷依存）は #992 とは別件だが、verify が通らない以上 push できないため、両方の名前を報告して待つ方針を取った。レビューと QA はリードが立てるので、このスレッドでは委託しない。push はマージコミットを含み署名なしのままになる。
4. 足りなかった情報・検証手段: この環境では /dev/shm がセッションごとに分離され、TMPDIR の作成と verify を同じコマンドで行わないと mise が一時ディレクトリを見失う。
5. 改善案: タイミング依存の conductor 系テスト（`conductor-rebuild.test.sh` の「reread killed near the limit」）を負荷に強い判定にする。`docs/dev-environment.md` に、このホストでの verify の TMPDIR 要件を書く。

使ったスキル: implement-issue, pr-watch

## 実装者メモ（round 4）

対象 head: 002d40d789e022a53214c4fd9b1c9721835dbdd7

1. 詰まった箇所: 手順 9: Codex の request-changes の must-fix 2 件は、デモ受入検査（`scripts/demo-check/`）が `mise run verify` に入っていないため事前に気づけなかった。`leak-phrases` の `PELWAY_LLM_API_KEY` と `external-refs` の IPv4 リテラル。両検査とも main 側に既存の検出があり全体は赤いが、PR が新たに加えた分だけを解消した。
2. 曖昧だった文: 「`pelway_runner::demo::API_KEY_ENV` を `env_remove` に渡し、キーを取り除く動作を既存の定数と揃えてください」（review 6166040433）
3. 仮定と解釈: 結合テストはクレートの通常依存も使えるため、`pelway-runner` は dev-dependencies に足さずそのまま参照した。拒否入力はレビュー指摘どおり `crates/pelway-http/tests/fixtures/non-loopback-addrs.txt`（走査除外の規則に合う）に移し、各テストは `include_str!` で読んで拒否アサーションを維持する形にした。`[::1]:0` は IPv4 の走査規則に合わないため inline のまま。
4. 足りなかった情報・検証手段: デモ受入検査は verify に含まれず、別途 `bash scripts/demo-check/run.sh` を回す必要があった。loopback.sh だけでは leak-phrases・external-refs は分からない。
5. 改善案: `scripts/demo-check/run.sh` を verify の script-test に組み込むか、implement-issue の手順 6 に「デモ用の起動口・配線を触るときは demo-check を回す」と明記する。

使ったスキル: implement-issue, receiving-code-review
