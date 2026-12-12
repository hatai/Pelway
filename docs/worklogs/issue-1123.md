# Issue #1123 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: Rust Skills を新規の素材として扱い、輸入済みの 38 スキルの中身と Pelway の正本が参照する範囲との差を、差分表から漏らす。
  確かめ方: `skills-lock.json` の `actionbook/rust-skills` 由来のエントリを数えること（38 件）。GitHub の `compare/5c40d3ad785193231b7d0dbfb8e1eb447e5edd94...main` が `identical` を返すこと（worklog の 2.1 節）。
- 失敗の筋: clippy の計測で、bin が lib のソースを再検査する重複と `git blame --line-porcelain` の行の展開を誤り、lint 別の「うち直近 4 週」の件数を過小に数える。
  確かめ方: lint×ファイル×行の組で重複を除いた数を使うこと。ヒットした全行が blame で解決できること（集計時の `hits without blame` が 0 であること）。
- 失敗の筋: レビュー指摘の再発を語の検索だけで決め、Issue #1090 の閾値の判定を誤る。
  確かめ方: 週次ダイジェストの分類結果の件数を数え、該当する根本原因パターンの `.rs` の指摘本文を読んでから規則に対応づけること（worklog の 6 節）。
- 失敗の筋: worklog に秘密（トークン・鍵）や攻撃に使える詳細が紛れる。
  確かめ方: `git diff origin/main...HEAD` を読み、トークンらしき文字列が無いこと。

## 失敗の筋（最終）

- 失敗の筋: worklog に秘密（トークン・鍵）や攻撃に使える詳細が紛れる。
  確かめ方: `git diff origin/main...HEAD` を読み、トークンらしき文字列が無いこと。
- 失敗の筋: worklog の数値が、消えた証拠と照合できなくなる。
  確かめ方: worklog の 3.1 節に集計の定義（重複を除く単位、「本体」と「テスト・例」の範囲、「直近 4 週」の定義）、10 節に再現コマンドを書いてあり、手順どおりに再計測できること。
- 失敗の筋: 未確認のことを確認済みと読ませる。
  確かめ方: worklog の 9 節「未確認・できなかったこと」に、計測していない対象と読めていない範囲が列挙してあること。

実装前の 1 番から 3 番は調査の中で確認した筋で、最終的な差分には該当が残っていません（1 番は worklog の 2.1 節、2 番と 3 番は 3 節と 6 節の確認結果）。4 番は最終版にそのまま残しました。

## 実装者メモ（round 1）

対象 head: 8450a2cedf148099c9003283504bf33552b28e58

1. 詰まった箇所: `/tmp/opencode/i1123/blame.tsv` の作成。`git blame --line-porcelain` はコミットのグループの先頭行にだけヘッダーを出し、`author-time` は各行に出す。最初はヘッダーの行番号だけを記録し、グループの 2 行目以降が欠けた。別の集計では、lint 名を `tr '_' '-'` で変換したときにファイル名の `_` も変わった。どちらも報告の投稿前に気付き、blame を行ごとに展開し、ファイル名は変えずに集計し直した。
2. 曖昧だった文: 「同じ内容を `docs/worklogs/bugs/<slug>/report.md` に保存する（`<slug>` は症状の短い
英小文字とハイフン。ログの断片やキャプチャは同じディレクトリに置く）。」（docs/agents/investigate-bug-details.md「手順 5 の詳細: 報告と Draft PR」）
3. 仮定と解釈: 不具合ではない棚卸しには「症状」が無いので、保存先を Issue #1121 の報告と同じ日付付き worklog にした。`docs/worklogs/bugs/` は選ばなかった。「直近 4 週」は `git blame` の author-time が 2026-11-13T00:00:00Z 以降の行と解釈した（committer-time は選ばなかった）。
4. 足りなかった情報・検証手段: 2026-12-04〜12-10 の週のダイジェストの分類結果（手元に 3 週分しか無い）。clippy の `cargo` グループと `large_stack_arrays` の計測。指示に `Assigned:` の行が無く、PR 本文の `Implementer:` は `model=unknown effort=unknown` とした。
5. 改善案: docs/agents/investigate-bug-details.md の「手順 5 の詳細: 報告と Draft PR」に「不具合でない調査（棚卸し・監査）の報告は `docs/worklogs/<日付>-<slug>.md` に置き、保存先を PR 本文に書く」を足す。同じ節に「clippy の計測は `CARGO_TARGET_DIR` と `CLIPPY_CONF_DIR` を `/tmp/opencode` の下に置くと worktree の `target/` を使わない」を足す。

使ったスキル: `investigate-bug`、`ja-text-communication`、`write-pull-request`、`implement-issue`（報告 PR の着地。手順 8〜10）

## 失敗の筋の見直し（round 2）

変化あり（理由: round 1 のレビューの must-fix 1）。「未確認のことを確認済みと読ませる」の確かめ方に、0 節の結論と 4.1・4.2 の「推奨」の列と 5 節の照合を足した。ほかの 2 つの筋は変化なし（理由: 文書の差分だけで、確かめ方の枠は変わらない）。

## 失敗の筋（round 2 の最終）

- 失敗の筋: worklog に秘密（トークン・鍵）や攻撃に使える詳細が紛れる。
  確かめ方: `git diff origin/main...HEAD` を読み、トークンらしき文字列が無いこと。
- 失敗の筋: worklog の数値が、消えた証拠と照合できなくなる。
  確かめ方: worklog の 3.1 節に集計の定義（重複を除く単位、「本体」と「テスト・例」の範囲、「直近 4 週」の定義）、10 節に再現コマンドを書いてあり、手順どおりに再計測できること。
- 失敗の筋: 未確認のことを確認済みと読ませる。
  確かめ方: worklog の 9 節「未確認・できなかったこと」に、計測していない対象と読めていない範囲が列挙してあること。0 節の結論が、4.1・4.2 の各表の「推奨」の列と 5 節と食い違わないこと。Issue #1090 の閾値を満たすかは未確認と書いてあること。

## 実装者メモ（round 2）

対象 head: 854491d0d270fb23519cf78a319da364dc17e532

1. 詰まった箇所: `docs/worklogs/2026-12-11-rust-skills-beautifulrust-diff.md` の 4.2 の表。上流の `unsafe_code = "warn"` を「Pelway より緩い」と一律に扱い、禁止の属性が無い 8 クレートでは厳しくなる対象を分類 B に入れていなかった（round 1 のレビューの must-fix 2）。`-W unsafe_code` を渡して 16 件を計測し、行を足した。
2. 曖昧だった文: 「昇格の閾値: 直近4週で同種（分類＋根本原因）が3件以上（既存の候補化閾値を流用）」（Issue #1090 の本文「背景・前提」）。4 週間のうち 1 週間分を読めないまま、「数の上で閾値に達する」と結論に書いてしまった。
3. 仮定と解釈: `allow-unwrap-in-tests` は `#[test]` を付けた関数だけを許すと解釈していた。rust-1.99.0 の `clippy_utils/src/lib.rs` の `is_in_test` は `#[cfg(test)]` の親も調べるため、`src/` の下の `#[cfg(test)]` のコードも対象になる。上流の `unsafe_code = "warn"` の強さは、属性がある 9 クレート（緩くなる）と属性が無い 8 クレート（厳しくなる）に分けて書いた。
4. 足りなかった情報・検証手段: `unsafe_code` の警告件数。最初の計測では `unsafe_op_in_unsafe_fn` だけを有効にしていて、別の lint である `unsafe_code` は計測していなかった。
5. 改善案: docs/agents/investigate-bug-details.md の「手順 5 の詳細: 報告と Draft PR」に「結論が閾値や件数を参照するときは、確認できた期間と母数を結論の文に書く」を足す。同じ文書の「手順 3 の詳細: 証拠の集め方」に「素材の設定や lint は、適用先ごとに今より緩くなるか厳しくなるかを分けて数える」を足す。

使ったスキル: `implement-issue`（手順 9）、`ja-text-communication`

## 失敗の筋の見直し（round 3）

変化なし（理由: round 2 のレビューの must-fix は、上流の `unsafe_code = "warn"` の強さをコンパイル対象ごとに書き分けるもので、失敗の筋とその確かめ方は round 2 の最終から変わらない）。

## 実装者メモ（round 3）

対象 head: 34f404a4635db3d7f0859fc45c4a3b6326191023

1. 詰まった箇所: `docs/worklogs/2026-12-11-rust-skills-beautifulrust-diff.md` の A18 と 4.2 の `unsafe_code` の行。上流の `unsafe_code = "warn"` の強さをクレートの単位で書いていたが、`forbid`・`deny` の属性はライブラリの `src/lib.rs` にだけあり、同じパッケージのバイナリ（例: pelway-contract の `export-contract-types`。`ts-rs` 機能でビルド）には効かない（round 2 のレビューの must-fix）。コンパイル対象（ライブラリ・バイナリ・結合テスト・例）の単位で書き直し、機能を有効にした 2 本でも `-W unsafe_code` を計測して 0 件であることを確かめた。A18 の行を直したときに表のセルが 1 つ増え、列がずれたのに気付いて直した。
2. 曖昧だった文: 「同じ PR の 2 回目以降のレビューは 1 段上げる。3 回目のレビューで改めて effort を上げる運用はやめる（skill `implement-issue` の手順 9 も同じ）。」（.agents/skills/command-team/SKILL.md「レビュー担当と effort」）。3 回目は 2 回目と同じ `xhigh` のままにした。
3. 仮定と解釈: Cargo.toml の `[lints]` は rustc への引数になるため、ライブラリ以外のコンパイル対象にも付くと解釈した（Cargo の文書の `[lints]` の節「show up first on the command-line to tools like rustc」による。Cargo.toml に置いての実測はしていない）。`deny` の属性は上流の `warn` より強いため変わらないと解釈した。印の無い nit 2 件は skill `implement-issue` 手順 9 の決まりどおり直していない。
4. 足りなかった情報・検証手段: 上流の設定を Cargo.toml に置いて実際にビルドした場合の警告件数。コマンドラインの `-W unsafe_code` で代用した。
5. 改善案: docs/agents/investigate-bug-details.md の「手順 3 の詳細: 証拠の集め方」に「lint の強さはコンパイル対象（ライブラリ・バイナリ・結合テスト・例）ごとに数える。クレートの入口の属性はライブラリのターゲットにだけ効く」を足す。

使ったスキル: `implement-issue`（手順 9）、`ja-text-communication`

## 失敗の筋の見直し（round 3 の nit 対応）

変化なし（理由: round 3 のレビューの `[文書のずれ]` の nit 3 件は、属性の一覧と計測の条件の説明を正確にするもので、失敗の筋とその確かめ方は round 2 の最終から変わらない）。

## 実装者メモ（round 3 の nit 対応）

対象 head: cb950da43ae5ab27d77d281ba7f510dd75f58287

1. 詰まった箇所: `docs/worklogs/2026-12-11-rust-skills-beautifulrust-diff.md` の 2.4 節の属性の一覧。`#![forbid(unsafe_code)]` を `lib.rs`・`main.rs` だけで数え、モジュール単位の 3 箇所（`pelway-http/src/trace.rs`、`pelway-contract/src/trace.rs`、`pelway-at-rest/src/attachments.rs`）を抜かしていた（round 3 のレビューの `[文書のずれ]` の nit）。全体で 12 箇所を検索し直して書き直した。
2. 曖昧だった文: 「16 件は 3.1 と同じ 3 本の構成（ワークスペースの既定の機能、pelway-gateway の全機能、pelway-contract の `ts-rs`）で計測した数です。」（round 3 で自分で書いた docs/worklogs/2026-12-11-rust-skills-beautifulrust-diff.md の 4.2 の注記）。コマンドラインの `-W unsafe_code` による計測か、Cargo.toml に置いた結果かが書かれていなかった。
3. 仮定と解釈: 16 件は `-W unsafe_code` をコマンドラインで渡した代用の計測で、Cargo.toml の `[lints]` に置いた結果ではない、と明記した。`unsafe_code` は rustc の lint なので `CLIPPY_CONF_DIR` は結果に影響しないが、計測時の条件どおりに再現手順で解除することを書いた。
4. 足りなかった情報・検証手段: Cargo.toml の `[lints.rust]` に `unsafe_code = "warn"` を置いてビルドした結果（確認していない）。10 節に書いた `unsafe_code` の 3 本のコマンドを実行し、16 件が再現され、前の計測と一致することを確かめた（2026-12-11 23:14 JST）。
5. 改善案: docs/agents/investigate-bug-details.md の「手順 3 の詳細: 証拠の集め方」に「ソース内の属性を数えるときは、クレートの入口とモジュール単位の両方をファイル単位で検索し、数えた範囲を書く」を足す。

使ったスキル: `implement-issue`（手順 9）、`ja-text-communication`

## 失敗の筋の見直し（round 3 の nit 対応・2 回目）

変化なし（理由: round 3 の nit 対応へのレビューの `[文書のずれ]` の nit 1 件は、`allow` を指定する属性の内訳を正確にするもので、失敗の筋とその確かめ方は round 2 の最終から変わらない）。

## 実装者メモ（round 3 の nit 対応・2 回目）

対象 head: 95e2dfffc1d4e6c937191b4d73f0c74d0e678e5c

1. 詰まった箇所: `docs/worklogs/2026-12-11-rust-skills-beautifulrust-diff.md` の 2.4 節の属性の一覧。`allow` を指定する属性 8 箇所をすべて `#[allow(...)]` と書いていたが、`crates/pelway-contract/src/ledger.rs:431` は `#[cfg_attr(not(test), allow(dead_code))]` だった（round 3 の nit 対応へのレビューの `[文書のずれ]` の nit）。前回の見直しでは `#![forbid(unsafe_code)]` だけを検索し直し、同じ行にある `allow` の属性は検索し直さなかった。調査対象のコミット（`ccb7a2cb`）の木で `allow(` を指定する属性を検索し直し、内訳（`#[allow(...)]` が 7 箇所、`cfg_attr` が 1 箇所）を書いた。
2. 曖昧だった文: 「`#[allow(...)]` 8 箇所（`crates/pelway-gateway/src/acp.rs` に 4、`crates/dev-llm-eval/src/lib.rs` に 2、`crates/pelway-contract/src/ledger.rs:431`、`crates/pelway-llm/tests/gateway.rs:695`）です。」（調査の時点で自分で書いた docs/worklogs/2026-12-11-rust-skills-beautifulrust-diff.md の 2.4 節）
3. 仮定と解釈: 「`allow` を指定する属性」は、`#[allow(...)]` の形の属性と、`#[cfg_attr(..., allow(...))]` の形で `allow` を指定する属性の両方を数えるとした。4.2 の `allow_attributes` の行の「直す箇所は 8 箇所」と同じ集合だと解釈した。
4. 足りなかった情報・検証手段: 前回の見直しで `allow` の属性を検索し直さなかったこと。今回は `git grep -nE '#!?\[(cfg_attr\([^]]*\)?, *)?allow\(' ccb7a2cb -- 'crates/*.rs'` で 8 箇所を確認した。3.1 の計測と同じ 3 本の出力（`clippy.json`、`clippy-gw.json`、`clippy-ct.json`）を合わせた `clippy::allow_attributes` の指摘も、同じ 8 箇所（本体 7、テスト・例 1）だった。
5. 改善案: docs/agents/investigate-bug-details.md の「手順 3 の詳細: 証拠の集め方」の前回の改善案に「条件付きの形（`cfg_attr` の中で指定される `allow` など）も含める」を足す。

使ったスキル: `implement-issue`（手順 9）、`ja-text-communication`
