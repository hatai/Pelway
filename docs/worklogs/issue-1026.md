# Issue #1026 の作業ログ

## 失敗の筋（実装前）
- 失敗の筋: reviewer-version 行がレビュー本文に無い、または `Reviewer:` の行と入れ替わって既存の末尾行照合を壊す。確かめ方: `scripts/tests/reviewer-version-docs.test.sh` で必須の形と値の決め方を確認し、既存の `scripts/tests/review-extract.test.sh` で `Reviewer:` の読み取りが残ることを確かめる
- 失敗の筋: round サマリーに版の組が写らず、レビュー本文を辿らないと判定時の版が分からない。確かめ方: `scripts/tests/reviewer-version-docs.test.sh` で round サマリーの形と転記規則を確認する
- 失敗の筋: 抽出器が reviewer-version 行を読めず、過去のレビューと新しいレビューで出力の形が揺れる。確かめ方: `scripts/tests/review-extract.test.sh` で版の組の出力と、行が無いレビューの unknown を固定する
- 失敗の筋: 仮説対応表の 5〜12 が欠けたまま、または判定だけで根拠が無い。確かめ方: `scripts/tests/reviewer-version-docs.test.sh` で 5 番と 12 番の行、判定列、根拠列の存在を確認し、表の意味は PR レビューで読む

## 失敗の筋（最終）
- 失敗の筋: reviewer-version 行がレビュー本文に無い、または置き場がぶれて人手・機械の両方で読めない。確かめ方: `scripts/tests/reviewer-version-docs.test.sh` が必須文言の存在を確認する（wording pin）。置き場の意味はレビューで読み、`scripts/tests/review-extract.test.sh` が既存の `Reviewer:` 抽出と併存することを確かめる
- 失敗の筋: round サマリーに版の組が写らず、レビュー本文を辿らないと判定時の版が分からない。確かめ方: `scripts/tests/reviewer-version-docs.test.sh` が round サマリーの形と転記規則を確認する
- 失敗の筋: 抽出器が末尾より前の記録や重複した reviewer-version 行を実際の宣言と誤読し、過去のレビューと新しいレビューで出力の形が揺れる。確かめ方: `scripts/tests/review-extract.test.sh` が重複行では末尾の宣言を選ぶ fixture、末尾 4 行より前の宣言を unknown にする fixture、4値の出力を固定する
- 失敗の筋: 仮説対応表の 5〜12 が欠けたまま、または判定だけで根拠が無い。確かめ方: `scripts/tests/reviewer-version-docs.test.sh` が表の見出し、5〜12 の各行、判定値、空でない根拠を確認し、表の意味は PR レビューで読む

## 実装者メモ（round 1）

対象 head: `2512f496b1aa13eba23ddcd2946a3b82857e694f`

1. 詰まった箇所: `mise run verify`: 以前の aws-lc キャッシュでオブジェクト欠損が出て、その後は `/tmp` の所有者が root ではない環境差で `.agents/skills/verify-pelway/verify-run.test.sh` が落ちた。`mise run clippy` 単独は通り、変更なしの `git archive HEAD` でも同じ固定具が落ちることを確かめた
2. 曖昧だった文: 「レビュー投稿末尾の機械可読な1行 `<!-- reviewer-version: ... -->` が必須化される」（Issue #1026「受け入れ条件」）
3. 仮定と解釈: 「末尾」は投稿末尾の記録領域と解釈し、既存の末尾行照合を壊さないため `Reviewer:` の直前に置く。`Reviewer:` の後ろに置く解釈は末尾行の定義を広く直すため採らなかった。現在の委託実行は GitHub Action ではないため `action=none`、分類表に版が無かったため `1` を導入し表の変更で増やす決まりにした
4. 足りなかった情報・検証手段: 仮説対応表 1〜4 の元表。Issue #1025 の本文・コメント、repo 内検索、T3 の active thread 検索では見つからず、親 Issue の仕様の測定値と設計決定から表を再構成した
5. 改善案: `.agents/skills/review-pr/SKILL.md` の「4. 投稿する」に「複数担当で最初の reviewer-version が競合したときの決め方」を足す

使ったスキル: implement-issue、write-pull-request、diagnosing-bugs

## 実装者メモ（round 2）

対象 head: `7efff573d1b31496a4ec8dc53576fb8323ec2ca1`

1. 詰まった箇所: `.agents/skills/review-pr/SKILL.md` と `scripts/tests/review-extract.test.sh`: round 1 で固定する仕様とレビューごとの実測値を残す目的が衝突し、テストの例示行も抽出条件に掛かっていなかった
2. 曖昧だった文: 「round サマリーに版の組が転記される」（Issue #1026「受け入れ条件」）
3. 仮定と解釈: round サマリーは処理したレビューの実測値を写す記録で、後のレビュー担当が前の値を使ったことにする指定ではないと解釈した。round 1 固定のために後の round の手順解決自体を変える解釈は、Issue #1026 の対象外のレビュー手順変更になるため採らなかった
4. 足りなかった情報・検証手段: worktree の手順に従う経路で instructions に書く SHA の定義。レビュー指摘に従い `git log -1 --format=%H` で読んだ worktree の HEAD の SHA を使う
5. 改善案: `.agents/skills/review-pr/SKILL.md` の「4. 投稿する」に「round 1 固定を導入するときは、値の転記ではなく同じ instructions SHA の手順を実際に読む」を足す

使ったスキル: implement-issue、receiving-code-review、write-pull-request

## 実装者メモ（round 3）

対象 head: `1435092d7e9932e81552fcaaf6296b9b680bef44`

1. 詰まった箇所: `.agents/skills/implement-issue/SKILL.md`: main の主担当継続の記録と reviewer-version の転記規則が同じ位置に入って衝突した。両方を残し、転記規則、試行時追加行の順に解消した
2. 曖昧だった文: 「コンフリクトの解消を含まない main の取り込みだけで head が変わっても、新しいラウンドにしない。」（`.agents/skills/command-team/SKILL.md`「レビューのラウンド」）
3. 仮定と解釈: 今回は本文衝突を手で解消したため新しいラウンドと解釈した。Issue #1028 に試行開始記録が無いことを確認し、`owner:` と `owner-change:` は round サマリーに入れない
4. 足りなかった情報・検証手段: コンフリクト解消だけを確かめる専用テストは無く、`reviewer-version-docs`・`review-extract`・`review-main-docs-read-docs`・`implement-issue-disk-full-docs` と `mise run verify` で確認した
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「9. レビュー結果を処理する」に「round サマリーの必須行を追加するときはテンプレートと直後の説明のどちらに入れるか」を足す

使ったスキル: implement-issue、write-pull-request
