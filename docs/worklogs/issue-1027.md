# Issue #1027 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: PR の `created_at` が抽出結果に入らず、PR 作成から初回レビューまでの待ち時間を同じ入力から計算できない。
  確かめ方: `scripts/tests/review-extract.test.sh` で、fixture の PR 作成時刻が `.prs[].created_at` に出ることを確かめる。
- 失敗の筋: `synchronize` の時刻が入らない、または `opened`・`ready_for_review` を push と混同して、push から再レビュー着手までの待ち時間が歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` で、fixture の verify workflow run から初回 head を除き、新しい head の run だけが `.prs[].synchronize_events` に出ることを確かめる。
- 失敗の筋: workflow run の並びやページの順序で出力が変わり、週次集計を再実行したときに結果がずれる。
  確かめ方: `scripts/tests/review-extract.test.sh` の既存のバイト一致テストに加え、逆順入力でも同じ `synchronize_events` になることを確かめる。

## 実装者メモ（round 1）

対象 head: bc82cde08455bd546a2b394227c699aef489dc0d

1. 詰まった箇所: 手順 4: GitHub の REST timeline には `synchronize` が出ず、GraphQL の `Commit.pushedDate` も createCommitOnBranch 由来の commit では null だったため、workflow run の記録を使う方式に切り替えた。実機抽出では workflow runs API が 1 クエリ 1000 件で打ち切られることも分かり、日ごとの取得に分けた。
2. 曖昧だった文: 「scripts/review-extract の出力に PR の created_at と push（synchronize）イベントの時刻が含まれる」（Issue #1027「受け入れ条件」）
3. 仮定と解釈: `notify #<PR> synchronize` の run を正確な記録とし、それより前は verify workflow run で、作成直後 2 分以内の opened run を除き、初めて現れる head を push とみなす。head の変わらない `ready_for_review` を push に含めない解釈を選び、GraphQL timeline の並びから時刻を推測する解釈は選ばなかった。
4. 足りなかった情報・検証手段: GitHub API には synchronize そのものの時刻を返す読み取り endpoint が無く、実データでの近似精度は notify と verify の run が同じ second で作られることの照合までだった。
5. 改善案: `docs/agents/command-team-details.md`の「レビュー指摘の週次ダイジェスト」に「待ち時間の測定では `synchronize_events[].source` を併記し、verify 推定分と notify 実記録分を分けて読む」と足す。

使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。

## 失敗の筋（最終）

- 失敗の筋: PR の `created_at` が抽出結果に入らず、PR 作成から初回レビューまでの待ち時間を同じ入力から計算できない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `includes the PR creation time`。
- 失敗の筋: `opened`・`ready_for_review` を push と混同する、または opened の run が無い PR で最初の push を落とし、push から再レビュー着手までの待ち時間が歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `extracts synchronize events for new heads only`、`ignores repeated same-head and other-branch workflow runs`、`counts the first new head when no opening run is near creation`。
- 失敗の筋: notify-grokbot が記録した実際の synchronize と verify run からの推定が重なり、同じ push を二重に数える。
  確かめ方: `scripts/tests/review-extract.test.sh` の `prefers an exact notify synchronize record over the inferred verify run`。
- 失敗の筋: workflow runs API の 1 クエリ 1000 件の打ち切りで古い push が静かに欠け、過去4週の分布が新しい PR に偏る。
  確かめ方: `scripts/review-extract` が日ごとの範囲に分けて取得し、1000 件を超える範囲ではエラーで止まること；実機で PR #110 の 2026-11-11〜12 の run が抽出できることを確認する。
- 失敗の筋: workflow run の並びやページの順序で出力が変わり、週次集計を再実行したときに結果がずれる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `same input produces byte-identical output` と `input ordering does not change the output`。

## 失敗の筋の見直し（round 2）

round 1 のレビュー（request-changes、must-fix 6）で、round 1 の筋に無かった次の筋を足す。既存の筋は残る。

- 失敗の筋: verify の run をブランチ名だけで PR に結び付けると、同じブランチを使う別 PR の run が混ざり、push の時刻が歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` で、ブランチ名の一致する別 PR のある fixture で、PR 番号のひも付く run と open 期間で一意に定まる run だけが対象の PR に入ることを確かめる。
- 失敗の筋: 作成時の head が分からないとき、最初の run を push と確定したり逆に捨てたりして、件数と待ち時間が両方向に歪む。
  確かめ方: notify opened・作成直後の verify run で裏付けられる場合と、裏付けられず uncertain の印が付く場合の fixture で確かめる。
- 失敗の筋: B、C、B の順に push すると 2 度目の B が落ち、最後の B に対する待ち時間が計算できない。
  確かめ方: B、C、B と各 push に重複する verify run の fixture で、3 件とも残ることを確かめる。
- 失敗の筋: 再レビューの投稿時刻を着手とするとレビュー作業時間が混ざり、「push → 再レビュー着手」の待ち時間を分離できない。
  確かめ方: `[review-request]` コメントの fixture で、`.prs[].review_requests` に head と時刻が出ることを確かめる。
- 失敗の筋: `--repo` の先に workflow が無いと 404 で抽出全体が止まり、レビュー・QA の JSON も出力できない。
  確かめ方: workflow が 404 の fixture で抽出が続き、取得できなかった旨の印が出ることを確かめる。
- 失敗の筋: fixture が日・ページによらず同じ応答を返すと、日分割をやめた実装でもテストが通り、古い push の欠損を検知できない。
  確かめ方: 日・ページで応答の変わる fixture にし、1 日が上限を超えた場合のエラーを確かめる。
