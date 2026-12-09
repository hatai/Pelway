# Issue #1093 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: ドメインエラーに `std::error::Error` と `Display` の実装が無いものがあり、実装済みのものは手書きのままなので、標準エラーとして扱えず boilerplate も残る
  確かめ方: `cargo test -p pelway-contract --test error_impls` で、対象エラーが `std::error::Error` を実装することと、既存の表示文が変わらないことを確認する
- 失敗の筋: thiserror の derive への置き換えで serde のタグやフィールドをうっかり変え、エラーのワイヤ形式が変わる
  確かめ方: `cargo test -p pelway-contract --test serde_contract` と `cargo test -p pelway-client-core --test contract` を変更なしで通す
- 失敗の筋: コメント本文の検証が `validate_comment` を呼んだ経路だけの検査に留まり、`CardComment` を直接組み立てる経路や serde からの復元で不正な本文を作れる
  確かめ方: `cargo test -p pelway-contract --test domain_values` で、`CommentBody::try_new`・`CardComment` の serde 復元・台帳への保存が同じ不変条件を通ることを確認する
- 失敗の筋: nutype を `SaveCommentRequest` に直接使うと不正な本文が serde の脱直列化エラーになり、現在の 422 `empty_body` / `too_long` の API 契約が 400 に変わる
  確かめ方: `cargo test -p pelway-http --test http comments_on_awaiting_card_with_same_bodies_return_422` と同じテストファイルの上限境界テストを変更なしで通す
- 失敗の筋: serde ありきの型定義にすると、`pelway-contract` を `default-features = false` で使う `pelway-db` のビルドが壊れる
  確かめ方: `cargo check -p pelway-contract --no-default-features` と `cargo check -p pelway-db` を通す

## 実装中の記録（round 1）

- 赤（実装前）: `cargo test -p pelway-contract --test error_impls` は exit 101。`ApproveError`・`CreateCardError`・`CommentError`・`DecisionError`・`CreateDecisionError`・`HandoffError` が `std::error::Error` を実装していないという E0277 で失敗した。`cargo test -p pelway-contract --test domain_values` も exit 101 で、`CommentBody`・`CommentBodyError`・`parse_comment_body` が無いという E0432 で失敗した。
- 緑（新規テスト）: 実装後の `cargo test -p pelway-contract --test error_impls` は exit 0 で 3 件 pass、`cargo test -p pelway-contract --test domain_values` は exit 0 で 3 件 pass。
- 緑（既存契約）: `cargo test -p pelway-contract --test serde_contract` は 14 件 pass、`cargo test -p pelway-client-core --test contract` は 13 件 pass。`cargo test -p pelway-http --test http comments_on_awaiting_card_with_same_bodies_return_422` は 1 件 pass、`flag_emoji_4000_code_points_ok_and_4001_too_long` も 1 件 pass。
- 緑（feature 境界）: `cargo check -p pelway-contract --no-default-features` と `cargo check -p pelway-db` は exit 0。
- 緑（crate 全体）: `cargo test -p pelway-contract` は 110+3+3+14 件 pass、`cargo test -p pelway-client-core` は 9+25+13+18 件 pass。
- mutation: `mise run mutants:diff` は exit 0。8 mutants tested in 37s: 4 caught, 4 unviable。

## thiserror 導入の記録（round 1）

- 対象: `StoreError`・`InvalidIdempotencyKey` の手書き `Display` / `Error` 実装を thiserror の derive に置き換えた。表示文は `error_impls.rs` で固定し、変わっていない。
- 削減行数: 既存の手書き実装では `StoreError` が 15 行（`use std::fmt`・`impl fmt::Display`・`impl std::error::Error`）、`InvalidIdempotencyKey` が 7 行で、derive 側の `#[error]` はそれぞれ 3 行と 1 行。差し引き 18 行減。
- 残った手書き実装: pelway-contract / pelway-client-core のドメインエラーでは残っていない。pelway-client-core には独自のドメインエラー enum が無く、対象は pelway-contract 側だけだった。ID newtype の `Display` はエラー実装ではないため対象外。
- 実測で分かった前提とのずれ: `ApproveError`・`CommentError`・`DecisionError`・`CreateDecisionError`・`HandoffError`・`CreateCardError` には、そもそも `Display` / `Error` の実装が無かった。ワイヤ形式を持つ型付きエラーを標準エラーとして扱えるようにするため、これらにも thiserror の derive を追加した。boilerplate の置き換えではなく新規の標準実装なので、この部分は行数削減に入れていない。

## nutype 試行の記録（round 1）

- 対象: コメント本文を `CommentBody` にした。保存済みコメント（`CardComment.body`）だけを検証つき newtype にし、要求 DTO の `SaveCommentRequest.body` は `String` のまま残した。
- 生成時検証の効果: `CommentBody::try_new` を通らない値は型として作れず、`CardComment` の内部表現では「空白だけ」「4000 コードポイント超過」を表せない。台帳は `parse_comment_body` で `CommentError` へ写像してから保存する。
- serde との統合: nutype 0.8 の `derive(Serialize, Deserialize)` と `#[serde(transparent)]` で、ワイヤ上は従来どおり文字列になる。脱直列化でも検証が走ることを `domain_values.rs` で確認した。ただし pelway-contract は serde を optional feature にしているため、serde あり・なしで `#[nutype]` の定義を 2 つ書く必要があった。nutype 0.8 の `cfg_attr(feature = "serde", derive(Serialize, Deserialize))` も試したが、serde なしのビルドでも macro が `Serialize` を検査して失敗したため、単一定義にはできなかった。この重複は導入コストである。
- エラー型の扱い: nutype の生成エラーは `PredicateViolated` / `LenCharMaxViolated` で、API が返す `EmptyBody` / `TooLong` とは粒度が違う。そのまま要求 DTO に使うと serde の 400 に変わるため、`SaveCommentRequest` には採用せず、台帳の入口で `CommentError` に写像した。
- 全面採用の推奨: 全面採用は推奨しない。`CardComment` のように所有するドメイン値で、ワイヤエラーの粒度を落としてよい値には段階導入してよい。要求 DTO や、エラーの理由ごとに別の API コードを返す必要がある値には採用しない。

## 実装者メモ（round 1）

対象 head: e61eec1a376e19be7a04ef88dae2773b0f4a8bfa

1. 詰まった箇所: `crates/pelway-contract/src/approval.rs`: nutype を serde optional feature と両立させるため、serde あり・なしで `CommentBody` の定義を分けた。`SaveCommentRequest` に適用すると 422 の契約が崩れるため、保存済みコメントだけを対象にした。
2. 曖昧だった文: 「ドメインエラーは型付き enum で手書きされている（ApproveError、CommentError など）」（Issue #1093 の「背景・前提」）
3. 仮定と解釈: 「手書きされている」は enum そのものではなく `Display` / `Error` 実装のことと解釈した。実際に手書き実装があった `StoreError`・`InvalidIdempotencyKey` は置き換え、標準エラー実装が無かった API エラーにも derive を足す範囲を選んだ。`validate_comment` は公開 API なので残し、内部は `parse_comment_body` に寄せた。 レビュー担当の通常順（PR 番号の偶数では codex）からの逸脱は、hatai の指示「指揮役を待たずに進めます」に従い、codex_review の利用上限を受けて PR #1096 の round 1 は claude_review に委託する。
4. 足りなかった情報・検証手段: nutype の `cfg_attr` が feature off のビルドでも `derive(Serialize, Deserialize)` を検査すること。1 定義化を試し、`cargo check -p pelway-contract --no-default-features` で失敗を確かめて cfg 分割へ戻した。
5. 改善案: `docs/agents/implement-issue-details.md` の「輸入スキル」に「エラー型の設計では `.agents/skills/m06-error-handling` と `.agents/skills/m13-domain-error` を読む」を足す。

使ったスキル: `.agents/skills/implement-issue/SKILL.md`、`.agents/skills/m06-error-handling/SKILL.md`、`.agents/skills/m13-domain-error/SKILL.md`、`.agents/skills/mutation-testing/SKILL.md`、外部スキル `ja-text-communication`、外部スキル `deslop`

## 失敗の筋（最終）

- 失敗の筋: thiserror derive の追加で serde のタグやフィールドをうっかり変え、エラーのワイヤ形式が変わる
  確かめ方: `cargo test -p pelway-contract --test serde_contract` と `cargo test -p pelway-client-core --test contract`
- 失敗の筋: nutype の `len_char_max` が byte 数や書記素数で数える、またはカスタム predicate との合成で空白だけの本文を通し、既存の 4000 コードポイント境界と一致しなくなる
  確かめ方: `cargo test -p pelway-contract --test domain_values` と `cargo test -p pelway-http --test http flag_emoji_4000_code_points_ok_and_4001_too_long`
- 失敗の筋: nutype を `SaveCommentRequest` に直接使うと不正な本文が serde の脱直列化エラーになり、現在の 422 `empty_body` / `too_long` の API 契約が 400 に変わる
  確かめ方: `cargo test -p pelway-http --test http comments_on_awaiting_card_with_same_bodies_return_422`
- 失敗の筋: `CommentBodyError` から `CommentError` への写像を間違え、空白だけと長すぎが逆になる、または同じ `empty_body` / `too_long` に潰れる
  確かめ方: `cargo test -p pelway-contract --test domain_values`
- 失敗の筋: serde ありきの型定義にすると、`pelway-contract` を `default-features = false` で使う `pelway-db` のビルドが壊れる
  確かめ方: `cargo check -p pelway-contract --no-default-features` と `cargo check -p pelway-db`
- 失敗の筋: thiserror derive と main の ts-rs derive を同じエラー enum に併記すると、TypeScript 型の生成や committed generated との一致が壊れる
  確かめ方: `cargo check -p pelway-contract --all-features --locked` と `bash scripts/contract-typegen-check`
- 失敗の筋: `CommentBody` にすることで台帳やクライアントの既存コードが `String` を期待したままになり、保存した本文や改行が失われる
  確かめ方: `cargo test -p pelway-contract` と `cargo test -p pelway-client-core`

外した筋: 「標準エラーとして扱えず boilerplate も残る」は最終差分では解消済みのため、PR 本文の失敗の筋からは外し、この記録に留める。

- verify（round 2）: `mise run verify` は exit 0。`script-test: 98 tests ok`、`Finished in 347.40s`。
- pr-size（round 2）: `mise run pr-size` は exit 0、`+320 / -77`。
- mutation testing（round 2）: `mise run mutants:diff` は exit 0。8 mutants tested、4 caught、4 unviable。
- contract type generation（round 2）: `bash scripts/contract-typegen-check` は exit 0。`cargo check -p pelway-contract --all-features --locked` / `--no-default-features --locked` も通過。

## 実装者メモ（round 2）

対象 head: af63b7ac5482f9fd5ba9a9afed97a918a32e3a26

1. 詰まった箇所: `crates/pelway-contract/src/approval.rs` / `decision.rs`: main の ts-rs derive とこの PR の thiserror derive が、同じエラー enum の属性群で衝突した。両方の意図を残して属性を併記した。
2. 曖昧だった文: 「両立する変更は両側残す。片方を採るときは、落とした側と理由を round サマリーに書く」（`.agents/skills/implement-issue/SKILL.md` の「修正依頼」）
3. 仮定と解釈: ts-rs の TypeScript export と thiserror の標準エラー実装は独立に両立すると解釈し、片方を落とさなかった。`serde` feature は nutype/serde を維持し、`ts-rs` feature は main の形を残した。
4. 足りなかった情報・検証手段: 両方の derive を付けた enum を ts-rs の derive が処理できるか。`cargo check -p pelway-contract --all-features --locked` と `bash scripts/contract-typegen-check` で確かめた。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「修正依頼」に「属性だけの衝突でも、生成物のチェックを両立の証拠にする」を足す。

使ったスキル: `.agents/skills/implement-issue/SKILL.md`、`.agents/skills/m06-error-handling/SKILL.md`、`.agents/skills/m13-domain-error/SKILL.md`、`.agents/skills/mutation-testing/SKILL.md`
