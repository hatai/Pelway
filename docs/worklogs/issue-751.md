# Issue #751 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: feature を付けない通常ビルドでも ts-rs が依存に入り、依存が必要なときだけ有効化する受け入れ条件を満たせない。
  確かめ方: `scripts/tests/contract-typegen.test.sh` で `cargo tree -p pelway-contract --locked` に `ts-rs` が無く、`--features ts-rs` ではあることを確かめる。
- 失敗の筋: Rust 側で契約型を変えても TypeScript 側が古いまま残り、画面側がずれた型でコンパイルされる。
  確かめ方: `mise run contract:typegen-check` が temp に生成して committed generated と再帰比較で失敗すること。恒久テストでは `scripts/tests/contract-typegen.test.sh` が比較器の変更・不足・余分・手書き混入の検出を確かめ、実装後に Rust 型への一時変更で end-to-end の失敗を確かめる。
- 失敗の筋: 生成物を手で整形し忘れ、`client:verify` の `bun fmt --check` が生成物で失敗する。
  確かめ方: `mise run contract:typegen` 後に `cd client && bun fmt --check` が通ること。
- 失敗の筋: `u64` が `bigint` に写され、既存の JSON 数値として扱う画面コードとずれる。
  確かめ方: `client/apps/desktop/src/main/contract-types.test.ts` で `number` 型の値を `card_version`・`version`・`wait_ms` に代入し、`bun check` と `bun test` が通ること。
- 失敗の筋: generated ディレクトリに手書きファイルが混ざり、再生成で消えるべきでないファイルまで消える。
  確かめ方: 生成コマンドは ts-rs の生成印が無いファイルやサブディレクトリを見つけたら削除せず失敗すること。`scripts/tests/contract-typegen.test.sh` が比較器側の手書き混入検出も確かめる。

## 実装者メモ（round 1）

対象 head: 3665bcb373eda7e83fe23029f32c9246f380a0fc

1. 詰まった箇所: `scripts/contract-typegen-check`: `target/` 配下の一時出力は `bun fmt` が ignore するため、`client/` 配下に変えた。CI では `agent-gh-verify-gate` の toy mise.toml に新しい依存タスクの stub が無く落ちたため、stub を足した。
2. 曖昧だった文: 「書き出し直して差分が無いことを確かめるタスクがあり、`mise run verify` から回る（`verify.yml` は変えない）」（Issue #751「受け入れ条件」）
3. 仮定と解釈: 受け入れ条件どおり `verify` の直接依存にし、`verify-static` には足さなかった。`u64`/`i64` は JSON 数値として `number` に写し、2^53 を超える値はこの Issue では扱わない。ID は branding や実行時検証のない `string` 別名とした。
4. 足りなかった情報・検証手段: ts-rs derive は `serde(transparent)`・`try_from` を警告するため、ID の TS impl は手動で置いた。`mise run verify` は 424 秒で完了したが、sandbox の `/tmp` が `nobody` 所有で `verify-pelway`・`agent-gh-verify-gate` の安全検査だけが落ち、残りは通った。CI の root 所有 `/tmp` で再確認する。`mise run mutants:diff` は 13/13 missed（生成 CLI の引数・guard・export 呼び出し。cargo test はこの CLI を実行せず、shell の end-to-end 検査だけがカバーするテストギャップ）。
5. 改善案: Issue テンプレートの「受け入れ条件」に、CI の 3 ジョブ分割があるときは `verify` 本体と `verify-*` のどちらへ配線するかを書く。

使ったスキル: grilling, implement-issue, write-pull-request, pr-watch, tdd（seam: cargo tree / mise deps / generated diff / `@pelway/contracts` import）
