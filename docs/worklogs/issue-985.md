# Issue #985 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 対象期間の PR が抜けたり、期間外の PR だけが出たりすると、週次集計の母集団がずれる
  確かめ方: `scripts/tests/review-extract.test.sh` で、期間内にレビューまたは QA がある PR だけを選ぶ fixture を実行する
- 失敗の筋: レビュー本文の `Reviewer:` 行や must-fix / nit / 別 Issue の項目を読み落とすと、担当別・指摘別の集計ができない
  確かめ方: 同じテストで、JSON の reviewer・rounds・findings・location・review_url を jq で固定する
- 失敗の筋: 後のラウンドの取り下げ・反論受入を見逃すと、誤検知の件数を引けない
  確かめ方: 同じテストで、後のラウンドの宣言行が前のラウンドの指摘の resolution に結び付く fixture を実行する
- 失敗の筋: API 応答の順序やページ順に出力が依存すると、同じ入力でも JSON が変わる
  確かめ方: 同じ fixture を 2 回実行した出力のバイト一致と、逆順に並べた入力でも同じ正規化順になることを確かめる
- 失敗の筋: QA コメントの作成者・1 行目・sha・run を読み違えると、合否を過大に合格へ寄せる
  確かめ方: 同じテストで `pelway-qa[bot]` の未編集の `QA: pass` だけを合格として読む fixture を実行する

## 失敗の筋（最終）

- 失敗の筋: 対象期間の PR の母集団がずれる
  確かめ方: `scripts/tests/review-extract.test.sh`（期間内に team review か有効な QA がある PR だけを選ぶ）
- 失敗の筋: reviewer・round・finding・location・review URL・QA を読み落とす、旧書式のエスケープ改行を読めない、または欠損を黙って空にする
  確かめ方: 同じテスト（JSON の形、unknown、欠けた URL、QA none、round 推定を jq で固定）
- 失敗の筋: `- なし` を指摘として数える、または後のラウンドの撤回・反論受入を見逃す
  確かめ方: 同じテスト（none marker、withdrawn、rebuttal_accepted、無関係な指摘の非解消を固定）
- 失敗の筋: API 応答順や実行順に出力が依存する
  確かめ方: 同じテスト（2 回実行のバイト一致、逆順 fixture の一致）
- 失敗の筋: 実データの量で止まる、または過去4週分を読めない
  確かめ方: `python3 -I scripts/review-extract --start 2026-11-04 --end 2026-12-02 --jobs 16` を実行し、JSON の PR・review・finding 件数を確認する

## 実装者メモ（round 1）

対象 head: 59d2bdf2a4d4368b96b4614741bacfaee3aae0e8

1. 詰まった箇所: 手順 4: 実データでは `## must-fix` / `## nit` に書式どおりの `なし` ではなく `- なし` が多く、古い本文は改行が `\n` の文字列で、初版は両方を読み違えた
2. 曖昧だった文: 「後のラウンドでの取り下げ・反論受入の有無」（Issue #985「受け入れ条件」）
3. 仮定と解釈: Issue #793 が未完了で撤回・反論受入の正本の書式が無いため、`- <location> 撤回:`・`- <location> 反論受入:` の明示行だけを解釈し、無い既存レビューを推測で解釈しない。round は未編集の round summary の時刻で区切り、無い PR では head の順で推定する
4. 足りなかった情報・検証手段: 撤回・反論受入の実例が無く、判定は fixture でだけ確かめられた。過去4週の実データでは API の瞬断があり、再試行を入れる前は 1 回失敗した
5. 改善案: `.agents/skills/review-pr/SKILL.md`の「4. 投稿する」に「前回の指摘の撤回・反論受入は `- <file>:<line> 撤回: <根拠>` または `- <file>:<line> 反論受入: <根拠>` の行で書く」

使ったスキル: implement-issue
