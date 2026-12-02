# Issue #751 の作業ログ
## 失敗の筋（round 1 の最終）
- feature を付けない通常ビルドに ts-rs が入る: `scripts/tests/contract-typegen.test.sh` の cargo tree 検査。
- Rust 側だけ変わり generated TypeScript が古いまま残る: CI の lint グループの `contract:typegen-check`、比較器テスト、wire tag の一時変更。
- 生成物の整形が `bun fmt` とずれる: 生成・検査の両方が `bun fmt` を掛け、`client:verify` が通る。
- `u64` が `bigint` になり画面側の JSON 数値とずれる: type-level assertion と `bun check`。
- generated に手書きファイルが混ざり再生成で消える: 生成印・種類・拡張子の guard、手動ファイルでの失敗確認、比較器テスト。

## 実装者メモ（round 1）
対象 head: 3b21fcaca0a328fd45d3d9b55483a7af9c6b2a87
1. 詰まった箇所: 一時出力は `target/` だと `bun fmt` に ignore されるため `client/` 配下に置いた。CI は `verify` 本体でなく `verify-*` を回すため `contract:typegen-check` を `verify-lint` へ移した。RUSTSEC-2026-0620 のため curve25519-dalek を 5.1.0 へ更新した。
2. 曖昧だった文: 「書き出し直して差分が無いことを確かめるタスクがあり、`mise run verify` から回る」（Issue #751）。当初は `verify` の直接依存と解釈したが、CI で効く `verify-lint` の依存に直した。
3. 仮定と解釈: `u64`/`i64` は JSON 数値として `number` に写し、2^53 を超える値は扱わない。ID は branding や実行時検証のない `string` 別名とした。
4. 足りなかった情報・検証手段: ts-rs derive は `serde(transparent)`・`try_from` を警告するため ID の TS impl は手動で置いた。`mise run mutants:diff` は 13/13 missed で、生成 CLI を cargo test が実行しないテストギャップが残る。
5. 改善案: Issue テンプレートに、CI の 3 ジョブ分割があるときは `verify` 本体と `verify-*` のどちらへ配線するかを書く。

## 実装者メモ（round 1 の文書のずれ対応）
対象 head: 72cea85a203d4a98532b71e500ad049e48954b13
1. 詰まった箇所: なし。
2. 曖昧だった文: なし。
3. 仮定と解釈: GLM の approve に残った `[文書のずれ]` だけを直し、workflow のコメントとほかの nit は対象外とした。
4. 足りなかった情報・検証手段: `/tmp` が `nobody` 所有なので、verify には自分が持ち主の `/dev/shm` 下の一時ディレクトリを TMPDIR に使う。
5. 改善案: なし。
使ったスキル: grilling, implement-issue, write-pull-request, pr-watch, tdd
