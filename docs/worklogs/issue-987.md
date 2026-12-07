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
