# Issue #796 の作業ログ: `audit-release` を今の main に当てた結果

skill `audit-release` を 1 度実行した記録。スキルの振り分けと検査が動くことを確かめるための試しで、リリースの可否の判断には使わない。実行日は 2026-12-27。

## 報告

監査: サーバーとデスクトップ 最初のリリース..4db152b65f9d1170269750ba14ef025364849801（origin/main）

`git ls-remote --tags origin` と `gh release list` はどちらも 0 件で、配布物を作る workflow も無い（#759）。リポジトリに配布の記録は見つからなかったので、空のツリーを比べる元にした。サーバーを配ったことが無いかは依頼した人に聞いていない。試しなので進めたが、実際の監査ではスキルのとおり先に聞く。

範囲: 1996 件 = ゲートに入れた 527 件（重複を除く）+ 外した 1469 件 + 残り 0 件

| ゲート | 状態 | 件数 | 確かめたコマンドと結果 | 検出の確認 | 結果 |
|---|---|---|---|---|---|
| A. DB の移行 | 発火した | 27 | `migration_rules` 13 件合格。`mise run test:db` 216 件合格・skipped 0。`migrations/deferred/` は無い。7 つの移行を読み、大きな表への制約・索引の追加や行の書き換えに当たるものは無い（どれも空のデータベースに適用される）。リリース済みの移行の変更は、比較の対象なし（最初のリリース） | 使い捨ての worktree で `0004` に 1 行足し `0003` を改名すると、`M` と `D` の 2 行が出た | 問題なし |
| B. 契約と保存した値 | 発火した | 103 | `mise run contract:typegen-check` 合格。前のリリースとの互換は、比較の対象なし（最初のリリース） | `scripts/tests/contract-typegen.test.sh` 合格 | 問題なし |
| C. 認証とテナントの分離 | 発火した | 57 | `pelway-auth` 29 件合格。`rls.rs` は A の `mise run test:db` で合格。`cargo tree --workspace -e normal -i pelway-auth` に、使う側の crate が出ない | 同じコマンドを `pelway-db` に使うと `pelway-http` が出た | 問題 1 |
| D. 監査の鎖 | 発火した | 21 | `pelway-audit-checkpoint` 29 件合格。`admin_audit_events` への `GRANT` は `pelway_audit` の `SELECT, INSERT` だけ。`compat.rs` の固定値は、比較の対象なし（最初のリリース） | 使い捨ての worktree で固定値を変えると、差分に 1 行の変更が出た | 問題なし |
| E. 外への送信と実行 | 発火した | 61 | 5 つの crate 87 件合格・skipped 2（どちらも実際の LLM につなぐ手動の試験 `real_llm.rs`）。`real_send` 14 件合格。`pelway-http` のほかの試験は A の `mise run test:db` に含まれ、合格。メールの提供元へ送る呼び出しは `crates/pelway-http/src/mail.rs` の 1 か所。LLM の接続先は `crates/pelway-llm/src/config.rs` の一覧で、それ以外は別の環境変数で明示したときだけ使う | 不要（出力なしを合格とする検査を使わない） | 問題なし |
| F. デスクトップ | 確かめられなかった | 204 | 配布物が無く、fuse と asar の検査を確かめられない。確かめるには #758 の配布物が要る。ほかは終えた: `mise run client:verify` 合格（516 件）。`security.ts` と `index.ts` を ADR 0014 の表と突き合わせた。`client/apps` と `client/packages` に、端末へ保存する処理は無い | 端末に書く場所の検索は、`write-themes-css.ts` などの `writeFileSync` を拾った | 問題 2 |
| G. 依存と検査 | 発火した | 178 | `mise run deny-check` と `mise run actions-lock-check` 合格。`client` の `bun audit` は 330 個で 0 件。同じコミットの security-scan は 3 ジョブとも成功（[実行](https://github.com/hatai/Pelway/actions/runs/51991665377)） | `scripts/tests/actions-lock-check.test.sh` 合格。`bun audit` は、使い捨ての worktree の `client/bun.lock` に、脆弱性のある `lodash` 4.17.15 を入れると検出し exit 1 | 問題なし。脆弱性の例外は `rsa` の 1 件（#228）で、使うのは C のとおり配るサーバーに入っていない `pelway-auth` だけ |

外したまとまり:

- 開発チームの道具（567 件）: `.agents`・`.claude`・`evals`・`crates/pelway-agent-watch` など。配布物に入らず、ゲートの検査も使っていない
- 文書（832 件）: `docs` のうちゲートに入れたもの以外と、`README.md`・`GLOSSARY.md`。同じ理由
- ロゴの画像（40 件）: `assets`。クライアントもサーバーも読み込んでいない
- 開発用の crate（25 件）: `crates/dev-*`。配るサーバーの依存に入らない
- 開発の設定（5 件）: `typos.toml`・`renovate.json` など。配布物に入らず、ゲートの検査も使っていない

結論: 止める

1. サーバーは、操作した人を確かめていない。`crates/pelway-http/src/lib.rs` の冒頭にあるとおり、操作した人は要求のヘッダーやクエリの値で決まり、認証の crate は組み込まれていない。待ち受けは `127.0.0.1` だけなのでデモの範囲に収まっているが、そのまま利用者に配れない。HTTP の処理を認証を足せる土台に置き換えるのは #1446。
2. デスクトップの配布物を作る仕組みがまだ無く、ADR 0014 の「Electron のセキュリティの既定」の 19（fuse と asar の検査）を確かめる対象も無い。#758 で作る。

## 試して分かり、スキルに反映したこと

- 発火しなかったゲートは無かった。最初のリリースでは全ファイルが範囲に入るため、「発火しなかった」の行は 2 回目以降のリリースで初めて出る。
- `mise.security.toml`、`.mise`、`.config`、デザイントークン、ADR 0014 が残りに出た。ゲートの検査が使うので、G と F のパスに足した。このスキル自身も、弱めると監査が弱まるので G に入れた。
- `scripts/tests/actions-lock-check.test.sh` は、`mise exec --` を付けないと道具が見つからずに落ちた。動かし方を手順 3 に書いた。
- `mise run test:db` は、この PC では mise の `initdb` の版が決まっておらず失敗した。`PELWAY_PG_BIN` に PostgreSQL 16 の `bin` を渡すと通った。
- 1 つのファイルが複数のゲートに触れることがある。`crates/pelway-http` を E に、`client/bun.lock` と `client/package.json` を G に足し、ゲートに入ったファイルもほかのゲートに照らす手順にした。
- `BASE` のコミットが手元に無いと、パイプの末尾の `sort` が成功して全件 0 に見える。コマンドを `set -euo pipefail` のスクリプトにまとめ、無いコミットを渡すと exit 128 で止まることを確かめた。
