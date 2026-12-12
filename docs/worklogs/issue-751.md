# Issue #751 の作業ログ

## 失敗の筋（実装前）
- 失敗の筋: feature を付けない通常ビルドでも ts-rs が依存に入る。確かめ方: `scripts/tests/contract-typegen.test.sh` の cargo tree 検査。
- 失敗の筋: Rust 側で契約型を変えても TypeScript 側が古いまま残る。確かめ方: 再生成差分検査の比較器テストと、実装後の wire tag 一時変更。
- 失敗の筋: 生成物を手で整形し忘れ、`bun fmt --check` が生成物で失敗する。確かめ方: `mise run contract:typegen` 後に `cd client && bun fmt --check`。
- 失敗の筋: `u64` が `bigint` に写され、既存の JSON 数値として扱う画面コードとずれる。確かめ方: `contract-types.test.ts` の type-level assertion。
- 失敗の筋: generated に手書きファイルが混ざり、消えるべきでないファイルまで消える。確かめ方: 生成コマンドと比較器の手書き混入検出。

## 失敗の筋（round 1 の最終）
- 失敗の筋: feature を付けない通常ビルドでも ts-rs が依存に入る。確かめ方: `scripts/tests/contract-typegen.test.sh` の cargo tree 検査。
- 失敗の筋: Rust 側で契約型を変えても generated TypeScript が古いまま残る。確かめ方: CI の lint グループ（`verify-lint`）が `contract:typegen-check` を依存に持ち、temp 生成物と committed generated を再帰比較する。比較器の変更・不足・余分・手書き混入は `contract-typegen.test.sh`、wire tag の end-to-end 失敗は一時変更で確かめた。
- 失敗の筋: 生成物を手で整形し忘れ、`bun fmt --check` が生成物で失敗する。確かめ方: 生成・検査の両方が `bun fmt` を掛け、`client:verify` の `bun fmt --check` が通る。
- 失敗の筋: `u64` が `bigint` に写され、画面側の JSON 数値とずれる。確かめ方: `contract-types.test.ts` の type-level assertion と `bun check`。
- 失敗の筋: generated に手書きファイルが混ざり、消えるべきでないファイルまで消える。確かめ方: 生成コマンドの生成印・種類・拡張子の guard、手動ファイルでの失敗確認、比較器の手書き混入テスト。

## 実装者メモ（round 1）
対象 head: 3b21fcaca0a328fd45d3d9b55483a7af9c6b2a87
1. 詰まった箇所: `scripts/contract-typegen-check`: `target/` 配下の一時出力は `bun fmt` が ignore するため、`client/` 配下に変えた。レビューで CI の 3 ジョブが `verify-*` だけを回し `verify` 本体の depends を見ないと分かり、`verify-lint` へ移した。CI では新 advisory RUSTSEC-2026-0620 が curve25519-dalek 5.0.0 を拒否したため 5.1.0 へ更新した。
2. 曖昧だった文: 「書き出し直して差分が無いことを確かめるタスクがあり、`mise run verify` から回る（`verify.yml` は変えない）」（Issue #751「受け入れ条件」）
3. 仮定と解釈: 当初は受け入れ条件どおり `verify` の直接依存と解釈したが、CI で効かないため round 1 で `verify-lint` の依存に直した。`u64`/`i64` は JSON 数値として `number` に写し、2^53 を超える値はこの Issue では扱わない。ID は branding や実行時検証のない `string` 別名とした。
4. 足りなかった情報・検証手段: ts-rs derive は `serde(transparent)`・`try_from` を警告するため、ID の TS impl は手動で置いた。ローカルの `mise run verify` は sandbox の `/tmp` が `nobody` 所有で `verify-pelway` だけが落ちる。`mise run mutants:diff` は 13/13 missed（生成 CLI の引数・guard・export 呼び出し。cargo test はこの CLI を実行せず、round 1 時点の shell 検査も CLI を呼ばないため、CI の正常系生成・比較器の自動試験・手書きファイルの手動確認だけがカバーするテストギャップ）。
5. 改善案: Issue テンプレートの「受け入れ条件」に、CI の 3 ジョブ分割があるときは `verify` 本体と `verify-*` のどちらへ配線するかを書く。
使ったスキル: grilling, implement-issue, write-pull-request, pr-watch, tdd（seam: cargo tree / mise deps / generated diff / `@pelway/contracts` import）

## 実装者メモ（round 1 の文書のずれ対応）
対象 head: 72cea85a203d4a98532b71e500ad049e48954b13
1. 詰まった箇所: `client/README.md` の表は、generated 契約型の説明を表の行に足すと `bun fmt` が表全体を整形し、pr-size を超えた。説明は表の外の 1 行に置いた。
2. 曖昧だった文: 「`packages/contracts/` の中身を「IPC のチャンネルの一覧（`src/ipc.ts`）」と書いているが、この PR で `src/generated/`（`pelway-contract` から ts-rs で書き出した契約型）が加わる」（PR #884 の GLM レビュー）
3. 仮定と解釈: GLM の approve に残った `[文書のずれ]` 2 件だけを直し、`.github/workflows/verify.yml` のコメントとほかの nit は対象外とした。
4. 足りなかった情報・検証手段: `/tmp` が `nobody` 所有なので、verify には自分が持ち主の `/dev/shm` 下の一時ディレクトリを TMPDIR に使う。
5. 改善案: `docs/agents/skill-helpers.md` の「implement-issue」に、pr-size 上限に近い PR では作業ログの追記で上限を超えることを書く。
使ったスキル: implement-issue, write-pull-request, pr-watch

## 失敗の筋の見直し（round 2）
- 失敗の筋: ID を同じ `ids.ts` にまとめると、依存側の generated import か公開 export が壊れる。確かめ方: `scripts/tests/contract-typegen.test.sh` の `ids.ts`・index export 検査と `bun check`。
## 実装者メモ（round 2）
対象 head: 2ed5e75be5afc04c000a97e21406c20286d229d1
1. 詰まった箇所: 手順 6: 失敗の筋を復元すると pr-size が +814 / -5 になった。説明やテストを削らず、独立した文字列 ID の生成先を ts-rs の merge 機能で `ids.ts` にまとめて収めた。
2. 曖昧だった文: 「行数を合わせるためにテスト・受け入れ条件の確認・説明を削らない」（`.agents/skills/implement-issue/SKILL.md`「止まる条件」）
3. 仮定と解釈: 受け入れ条件は generated 下に型があることで、1 型 1 ファイルは要求ではない。ID は依存を持たない文字列別名なので `ids.ts` にまとめても公開型は変わらない。guard の自動テスト・一時ディレクトリ・`import type` の説明は、このレビューの must-fix ではなく別の挙動に触えるためこの round では直さない。
4. 足りなかった情報・検証手段: ts-rs が同じ出力ファイルへの export を merge することは、crate の `export_and_merge` と生成結果で確かめた。verify には `/dev/shm` 下の自分が持ち主の TMPDIR を使う。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の手順 6 に、生成物が行数を圧迫するときは生成ファイルの配置も重複除去の対象になることを書く。
使ったスキル: implement-issue, pr-watch

## 失敗の筋の見直し（round 3）
- 失敗の筋: 生成先や親が symlink だとリンク先の別領域のファイルを消し書きする。確かめ方: 生成コマンドを呼ぶ試験で symlink 経由を拒否しリンク先が変わらないこと。
- 失敗の筋: 短縮ヘッダーとの前方一致で手書き .ts を生成物と誤認して消す。確かめ方: 生成コマンドを呼ぶ試験で手書きファイルが残ること。
## 実装者メモ（round 3）
対象 head: 103628def891254710adce659a333597f63f4715
1. 詰まった箇所: 手順 6: guard の追加で pr-size の上限に乗る。テストは削らず、CI の `contract:typegen-check` がカバーする正常系の重複だけを省き、比較器 fixture をリポジトリの dense な形に畳んだ。
2. 曖昧だった文: 「生成先の実体を検証して、所定の領域外への削除や書き込みを拒否してください」（PR #884 の Codex レビュー）
3. 仮定と解釈: 「所定の領域外」は symlink 越し全般と解釈し、リンク先がツリー内でも拒否する側に倒した。ツリー内だけ許す判定は複雑で、呼び出し側は固定パスのため用途が無い。生成印は比較器と同じ先頭行の完全一致にそろえた。
4. 足りなかった情報・検証手段: `mise run mutants:diff` は 16/16 missed（すべて生成 CLI の引数・guard・export 呼び出し）。cargo-mutants は shell のテストを見ないが、guard の mutant は CLI を直接呼ぶ `contract-typegen.test.sh` で検出できる。
5. 改善案: `.cargo/mutants.toml` の冒頭に、shell テストだけがカバーする mutant の読み方を書く。
使ったスキル: implement-issue

検証（round 3 最終）: origin/main（#999・#1006 を含む）を取り込み、コンフリクトは docs/dev-environment.md の 1 件（両側の注記を両立）。`mise run verify` 通過（script-test 84/84、#992 は #1006 で解消）。pr-size は上限超過のまま例外扱い。

## 失敗の筋（round 4 の最終）
- 失敗の筋: feature を付けない通常ビルドでも ts-rs が依存に入る。確かめ方: `contract-typegen.test.sh` の cargo tree 検査（CI の CI の test ジョブが実行する script-test）。
- 失敗の筋: Rust 側で契約型を変えても generated TypeScript が古いまま残る。確かめ方: CI の lint ジョブ（`verify-lint`）が `contract:typegen-check` で temp 生成物と committed generated を再帰比較。比較器の fixture 試験は CI の test ジョブが実行する script-test。
- 失敗の筋: 生成物を手で整形し忘れ、`bun fmt --check` が生成物で失敗する。確かめ方: 生成・検査の両方が `bun fmt` を掛け、`client:verify` の `bun fmt --check` が通る。
- 失敗の筋: `u64` が `bigint` に写され、画面側の JSON 数値とずれる。確かめ方: `contract-types.test.ts` の type-level assertion と `bun check`。
- 失敗の筋: generated に手書きファイルが混ざり、消えるべきでないファイルまで消える。確かめ方: 生成コマンドを直接呼ぶ試験（CI の test ジョブが実行する script-test）で、生成印の一部だけの手書きファイルが残り、stderr に理由が出ること。
- 失敗の筋: ID を同じ `ids.ts` にまとめると、依存側の generated import か公開 export が壊れる。確かめ方: `contract-typegen.test.sh` の `ids.ts`・index export 検査と `bun check`。
- 失敗の筋: 生成先や親が symlink だとリンク先の別領域のファイルを消し書きする。確かめ方: 生成コマンドを直接呼ぶ試験（CI の test ジョブが実行する script-test）で symlink 経由を拒否し、リンク先が変わらず、stderr に `is a symlink` が出ること。正の対照（空の dir で生成が成功する）で、実行ファイルが動いていない状態を検出する。
- 失敗の筋: 短縮ヘッダーとの前方一致で手書き .ts を生成物と誤認して消す。確かめ方: 上と同じ試験で、先頭行の完全一致にそろえた guard が手書きファイルを残すこと。
- 失敗の筋: CI の `CARGO_TARGET_DIR`（target-ci）で実行ファイルの置き場が変わり、決め打ちの guard 試験が実行せずに通る。確かめ方: 出力先を `cargo metadata` に聞き、`[[ -x ]]` と正の対照で実行を担保する（この試験自体）。

## 実装者メモ（round 4）
対象 head: このメモを含む commit
1. 詰まった箇所: なし。
2. 曖昧だった文: 「実行ファイルの場所を cargo に聞くか、cargo run で起動する」（PR #884 の claude レビュー）
3. 仮定と解釈: verify-run と同じ `cargo metadata` の型を選んだ（cargo run は起動ごとに cargo の stderr が混ざり、理由の grep と相性が悪い）。jq は verify-run など既存のスクリプトが使うため依存に足してよいと判断。guard の stderr 検査は、symlink 拒否・生成印拒否のどちらも fail-closed のまま理由を絞った。
4. 足りなかった情報・検証手段: CI の `CARGO_TARGET_DIR` あり・なしの両方で `contract-typegen.test.sh` を実行して確かめた。Codex の指摘（投稿なし・run 7371468608）も同じ round に含めた: 検査後のパスたどり直し（TOCTOU）は chdir で出力先の実体に pin し、chdir で pin した実体の canonical パスと要求パスを照合する形に直し（検査中の差し替えで別実体に着いても必ずずれて拒否。fmt も cd して相対で掛ける）、生成印の改行の食い違いは両側とも `\n` だけで区切る形にそろえた（CRLF は両側とも手書き扱い、末尾改行なしは両側とも生成物扱い。試験で一致を確かめた）。
5. 改善案: なし。
使ったスキル: implement-issue
