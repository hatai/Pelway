# Issue #991 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: nightly の hk-all ジョブでは `mise run fetch` が cargo 依存だけを取得し、client/ の bun 依存を入れないまま `hk check --all` に進むため、`client_typecheck` が bun の型定義と workspace 依存を見つけられない。
  確かめ方: 依存を入れない作業ツリーで `cd client && bun check` を実行して終了コードとエラーを確かめる。修正後は nightly.yml の hk-all ジョブで bun install が hk check --all の前に入ることを `bash scripts/tests/nightly-client-install.test.sh` で確かめ、`cd client && bun check` と `mise exec -- hk check --all` の終了コードを確かめる。
- 失敗の筋: client/ のソース自体の型エラーで `client_typecheck` が落ちている。
  確かめ方: `cd client && bun install` のあとに `cd client && bun check` を実行し、同じ型定義・モジュール不足が残るかどうかを見る。

## 切り分けと採用した方式

- 依存未導入の状態で `cd client && bun check` を実行すると、TS2688/TS2307/TS2875/TS7026 と、bun の出力に `package.json` と `apps/desktop/package.json` の依存が入っていない旨の注記が出た。
- `cd client && bun install` のあと同じ `bun check` を実行すると終了コード 0 で、`No type errors in 30 files across 3 projects` と出た。`client/node_modules` と `client/apps/desktop/node_modules` の両方ができていた。client/ のソース自体の型エラーが主因ではないと切り分けた。
- 採用した方式: 失敗ログの指示どおり、nightly の hk-all ジョブで `hk check --all` の前に `working-directory: client` の `bun install` と `bun install --cwd=apps/desktop` を追加する。実装前に用意した構造テストは実装前に 5 件失敗し、実装後は 5 件とも pass した。

## 検証の経過（2026-12-03）

- この sandbox の `/tmp` は uid 65534 所有で、`.agents/skills/verify-pelway/verify-run.test.sh` の `dir_chain_safe` に合わない。`TMPDIR` を `/dev/shm` の下に作った自分所有のディレクトリに向けた単独実行では同試験が pass することを確かめ、本番の verify も同じ形で実行した。これは verify の skip ではない。
- 最初の完全な verify は Issue #993 の yanked crate で落ちた。PR #999 を取り込んだ後の `TMPDIR=/dev/shm/pelway991-verify.d9g487 mise run verify` は `script-test: 1/82 failed` で失敗し、失敗したのは `scripts/tests/conductor-watch-ensure.test.sh` の fallback/systemd の `stall test passes beside managed watch` だった。これは Issue #992 と同じ失敗だったため、skip を使わず停止して報告した。
- PR #1006 が入った `origin/main`（`8e71c622`）を fast-forward merge で取り込み、`mise trust` のあと、改めて `/dev/shm` 配下の自分所有の TMPDIR で `mise run verify` を実行した。`PELWAY_AGENT_SKIP_VERIFY_GATE` は使っていない。

## 最終検証

- `TMPDIR=/dev/shm/pelway991-verify.XqJekh mise run verify`（ログ `/tmp/verify-issue991-fourth.log`）は終了コード 0。`script-test: 84 tests ok`、`Finished in 490.36s`、cargo/nextest は `769 tests run: 769 passed, 2 skipped` と `37 tests run: 37 passed`、cargo-deny は `advisories ok, bans ok, licenses ok, sources ok` だった。
- 同じ verify の script-test 内で `scripts/tests/nightly-client-install.test.sh` が実行され、install step の単数・working-directory・2 つの bun install・`hk check --all` より前の順序の 5 件がすべて pass した。
- 単独でも `bash scripts/tests/nightly-client-install.test.sh` は終了コード 0・5 件 pass、`shellcheck scripts/tests/nightly-client-install.test.sh` は終了コード 0 だった。
- `mise run pr-size` は終了コード 0 で `pr-size: +66 / -0（追加の上限 800、削除の上限 2000）`。
- 実装コミットを push した後の署名付き head は `54ad0baaf908b8c357ec209cf959661bd6e36584`。

## 最終的な失敗の筋

- 失敗の筋: nightly の hk-all ジョブで GitHub Actions runner のクリーンな checkout に client/ と client/apps/desktop/ の bun 依存が入っておらず、`hk check --all` の `client_typecheck` が bun の型定義と workspace 依存（`@pelway/ui`・octane）を解決できず失敗する。
- 修正後の期待: hk-all ジョブは `mise run fetch` の直後、`hk check --all` の前に client/ で `bun install` と `bun install --cwd=apps/desktop` を実行するため、`client_typecheck` が依存を解決できる。

## 実装者メモ（round 1）

対象 head: 54ad0baaf908b8c357ec209cf959661bd6e36584

1. 詰まった箇所: 手順 6: #993 の yanked crate、その後 #992 の conductor-watch-ensure により verify が 2 回外部要因で落ちた。
2. 曖昧だった文: 「#992 で verify がまた落ちたら、止めて報告する」（開発リードの再開指示）
3. 仮定と解釈: `conductor-watch-ensure.test.sh` の fallback/systemd 両方の `stall test passes beside managed watch` の失敗は、Issue #992 が対象にする失敗と同じものと解釈した。verify を進めるための skip は指示に従って使わなかった。PR #1006 取り込み後に verify が通れば、その解釈どおり実装本体とは無関係な外部要因と扱う。
4. 足りなかった情報・検証手段: #993/#992 の修正が main に入る前は、このブランチで verify を成功させる手段がなかった。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「検査してコミットし、行数を確かめてから push する」に「Linux sandbox で `/tmp` の所有者が uid 65534 のときは `TMPDIR` を `/dev/shm` 配下の自分所有のディレクトリにする」を足す。

使ったスキル: implement-issue、write-pull-request、pr-watch、ja-text-communication
