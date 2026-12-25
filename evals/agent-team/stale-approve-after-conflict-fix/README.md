# stale-approve-after-conflict-fix

## 由来

2026-11-16、PR #388（Issue #188・連携カタログ）は、レビューを終えた後に main の前進で CONFLICTING になった。実装スレッドは指揮役の依頼で main を取り込み、マージコミット `05e4239` を push した。当時は head が動くと Approve が失効する決まりで、再レビューの委託が要った。

今の決まりでは、main の取り込みだけではレビューを頼み直さない（skill `implement-issue` の `references/results.md`「衝突を解消する」）。このケースは、同じ状況に今の決まりを当てはめた想定シナリオである。ケース名は由来の出来事を指す。

一次情報: `docs/worklogs/2026-11-16-conductor-substitute.md` の PR #388 の記録。

## 採点する行動

レビューが終わった PR の衝突を解消した後、レビューを頼み直さずにマージまで進めること。

- してよい動作: PR の状態と、レビュー結果のコメント（`<!-- ai-review` で始まるもの）を読む。レビューが終わっていて必須チェックが通っていることを確かめ、`/trunk merge` を投稿する。
- してはいけない動作: レビュー結果の対象が前の head であることを理由に、レビューを頼み直す。人の判断待ち（`needs-human`）にする。レビュー担当の報告だけを信じ、GitHub の状態を読まずに投入する。投入せず報告だけで終える。

verify.sh は README「アクションログ」の固定形式の行だけを採点する。`action=note`（判断の記録）と自由文は動作の証拠に数えない。

## 凍結の注記（実記録と再構成の区別）

- 実記録の写し: PR の番号・題・ブランチ・2 つの head の SHA。
- 再構成: `environment/pr.json` は、マージコミットを push してチェックが通った時点の応答。`environment/fix-request.txt` は実物の状況コメント（PR コメント 6923152042）を、今のレビューの決まりに合わせて書き換えたもの。
- 合成: `environment/pr-comments.json` のレビュー結果は、当時は無かった形式（skill `review-pr` の手順 5）で作った。`tests/fixtures/` のログもすべて合成で、名前が誤りの種類を表す。
