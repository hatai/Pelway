# Issue #987 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 直近4週の同じ分類＋根本原因パターンが3件以上あるのに候補 Issue が立たない、または閾値未満で立ってしまう
  確かめ方: `scripts/tests/review-improvement.test.sh` を実行し、3件で作成・2件では作成しないことを確かめる
- 失敗の筋: 候補 Issue の本文に一次記録の引用・リンク・対象とみられるスキル名が欠ける、または `ready-for-agent` が付く
  確かめ方: `scripts/tests/review-improvement.test.sh` で fake GitHub API に送られた作成 JSON を検査する
- 失敗の筋: 同じパターンの open な候補 Issue があるのに重複起票する、または既に記録した指摘を毎週重複追記する
  確かめ方: `scripts/tests/review-improvement.test.sh` で既存 Issue の検出、追記、再実行時の no-op を確かめる
- 失敗の筋: スキル改訂のマージ後に、前4週と後4週の対象パターン頻度と QA 不合格・すり抜け件数の変化が Issue に記録されない、または二重に記録される
  確かめ方: `scripts/tests/review-improvement.test.sh` で測定コメントの本文と再実行時の no-op を確かめる
- 失敗の筋: 候補化と測定の記録先・形式が command-team 手順4から参照できず、週次処理で実行されない
  確かめ方: `scripts/tests/review-improvement.test.sh` で `docs/agents/command-team-details.md` と `.agents/skills/improve-skills/SKILL.md` の必要な参照を確かめる

## 失敗の筋（最終）

- 失敗の筋: 直近4週の同じ分類＋根本原因パターンが3件以上あるのに候補 Issue が立たない、または閾値未満で立ってしまう
  確かめ方: `scripts/tests/review-improvement.test.sh` を実行し、3件で作成・2件では作成しないことを確かめる
- 失敗の筋: 候補 Issue の本文に一次記録の引用・リンク・対象とみられるスキル名が欠ける、または `ready-for-agent` が付く
  確かめ方: `scripts/tests/review-improvement.test.sh` で fake GitHub API に送られた作成 JSON を検査する
- 失敗の筋: 同じパターンの open な候補 Issue があるのに重複起票する、または既に記録した指摘を毎週重複追記する
  確かめ方: `scripts/tests/review-improvement.test.sh` で既存 Issue の検出、追記、再実行時の no-op を確かめる
- 失敗の筋: 引用されたレビュー本文に marker と同じ文字列があると、未記録の指摘を記録済みと誤認して追記が欠ける
  確かめ方: `scripts/tests/review-improvement.test.sh` で、引用文中の evidence marker らしき文字列を無視し f202 を追記することを確かめる
- 失敗の筋: スキル改訂のマージ後に、前4週と後4週の対象パターン頻度と QA 不合格・すり抜け件数の変化が Issue に記録されない、または二重に記録される
  確かめ方: `scripts/tests/review-improvement.test.sh` で測定コメントの本文と再実行時の no-op を確かめる
- 失敗の筋: 同じ QA 不合格コメントが複数週の抽出 JSONに載り、効果測定で二重に数える
  確かめ方: `scripts/tests/review-improvement.test.sh` で、後続週に重複した QA verdict を置いても後4週が1件のままであることを確かめる
- 失敗の筋: 候補化と測定の記録先・形式が command-team 手順4から参照できず、週次処理で実行されない
  確かめ方: `scripts/tests/review-improvement.test.sh` で `docs/agents/command-team-details.md` と `.agents/skills/improve-skills/SKILL.md` の必要な参照を確かめる

## 実装者メモ（round 1）

対象 head: 8f5367ee1f41b37aba63d6d3ceddef4c4a511bb5

1. 詰まった箇所: 手順 6: 最初の `mise run verify` はホームのディスク枯渇で失敗し、次は mbx の壊れた共有 target で dep-info 欠落になった。`CARGO_TARGET_DIR=/tmp/pelway-target-987 TMPDIR=/dev/shm` で verify を完走した。2. 曖昧だった文: 「前4週 vs 後4週の対象パターンの頻度と、ガードレール指標（QA 不合格・すり抜け件数）の変化が記録される。」（Issue #987「受け入れ条件」）
3. 仮定と解釈: 前後4週は UTC の28日間で、マージ日を後4週の先頭に含める。頻度は週次ダイジェストと同じく分類された出現件数で、論理的な重複は除かない。ガードレールは全 PR の QA 不合格とすり抜けの件数とし、週をまたぐ抽出の重複は同じコメント・原因ごとに除く。候補 Issue は未ふるい分けなので `ready-for-agent` を付けず、対象スキルは引用と撤回の有無からの自動推定に留める。4. 足りなかった情報・検証手段: 既存の改訂 Issue には、どの分類・根本原因パターンを直したかを機械が読める構造化欄が無かったため、`improvement-target` marker を入口Aの形に足した
5. 改善案: `docs/agents/review-finding-classes.md`の「分類スレッドの出力契約」に「根本原因パターンの slug を変えたときは、改善 Issue の `improvement-target` も同じ slug にそろえる」を足すと、分類の改名と測定対象のずれを防げる

使ったスキル: implement-issue、write-pull-request
