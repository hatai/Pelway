# 割り当てと実装のモデル

skill `command-team` の「割り当ての可否（blocker の確認）」「実装のモデルと effort」で、Issue を割り当てる・起動する・再開するときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。「詳細文書」は `docs/agents/command-team-details.md` を指す。止まる条件の正本は `SKILL.md` の「止まる条件」である。

## 割り当ての可否（blocker の確認）

Issue を割り当てる直前に、runbook の「割り当て・停止・再開」の blocker の確認を通す。割り当てを止める条件、Issue に残すコメント、順番を変えるとき、割り当てた後に blocker が開き直したとき、見張りに確認を組み込むときの決まりも、同じ節が正本。

高リスク（「レビュー担当と effort」の高リスクの条件に当たる仕事）と security=yes の仕事は、さらに必須の担当の確認を通す: 割り当て・起動・再開の直前に `scripts/agent-team-config effective <login>` を実行し、JSON の `missing` に codex があれば止める。判定は JSON の `missing`（または `developers.<login>.use` の値）で行い、標準エラーの `missing-required` の警告では確かめない（警告には local のキー名がそのまま入るため、細工したキー名が不足の印を装いうる）。`effective` の実行が失敗する（toml を取得できない・検証を通らない・出力を読めない）ときは不足なしとみなさず、確かめられるまで止める。見張りの `slots.json` の `missing` は見通し用の記録で、記録が新しくても巡回のあとに local が変わりうるため、この確認の代わりにはしない。止める理由は、codex が使えないあいだは「マージ」の codex 担当の条件を満たせず、始めてもマージに辿り着けないこと。止まっているあいだの扱いは conductor-owned の決定待ちとして `needs-decision` を付け、直し方（codex を `use` に戻すか、人が担当を割り当て直す）を伝える。通常の優先順位の仕事はこの確認では止めない（Issue #804 の hatai 決定）。

## 実装のモデルと effort

下の値は現在の値で、改善ループ（手順 4）で調整する。値を変えたら、この表を直す。

条件ごとの担当は `agent-team.toml` の `[developers.<login>.priority.implement]` の対応するキーの先頭から枠の空いているものを選ぶ（優先順位・枠・登録情報は `agent-team.policy.toml` と合成した結果）。選んだ担当の provider インスタンス名・モデル・effort の option と段の一覧は `scripts/agent-team-config effective <login>` の `[agents.<担当>]` から読む（起動の形は runbook の「実装を始める」）。

| 条件 | 担当と effort |
|---|---|
| 定型・小規模（Issue の規模の見積もりが小、変更が文書・設定・テストだけ） | `small` の先頭の担当。effort は `effort.raise` の先頭の値 |
| 通常（仕様が固まった実装） | `normal` の先頭から枠が空いている担当。同時に空いていれば先頭を優先する。effort は `effort.raise` の先頭から 2 番目の値（`default` なら option を渡さない） |
| 曖昧で長い調査・デバッグ系の Issue | `ambiguous` の先頭の担当 |
| 「Devin CLI のハーネスごと任せる」チケット（人間が Issue で明示するか、指揮役が「実装スレッドの枠組みでは進めにくい自律作業」と判断したもの。例: 環境構築を伴う検証、複数リポジトリにまたがる調査） | `harness` の先頭の担当。その担当に `assign_label` があれば Issue に付ける |
| コア部分（`crates/pelway-contract`、承認・状態遷移・権限）、`unsafe` を含む・含みうる変更 | 選んだ担当の effort を `effort.raise` の先頭から 3 番目の値にする |
| 同じ Issue の修正の指示が 2 回を超えた（3 回目以降の修正に入る）。数えるのは、レビューの本物の must-fix に基づく指示だけ（分割計画が無い時期の誤判定や、再起動による自動の再開は数えない） | `t3_thread_configure` で `effort.option` の値を `effort.raise` の順で 1 段上げる。最後の値でも直らなければ、`normal` の先頭の担当に替え、その担当の `effort.raise` の最後の値にする（すでにその担当のときは替えない）。Issue に理由をコメントする |

runbook と仕様の `round`（スレッドの実行回数）は、誤判定や再起動による再開でも増える。指揮役は `round` を目安にとどめ、effort の引き上げは上の表の「修正の指示の回数」で判断する。ここで数える「修正の指示の回数」と、実装側がラウンドサマリーの履歴から続けるレビューのラウンド（「レビューのラウンド」）は別の数え方である。

## 利用上限で止まったとき

実装スレッドやレビュースレッドが理由を残さずに `failed` になったら、`t3_thread_read`（`view: activity`）で error の項目を読む。「Usage limit reached」（GLM の 5 時間あたりの上限、Devin のプランの上限など）なら、Issue の中身の失敗ではないので、runbook の「2 回目の `failed` でエスカレーション」に数えない。リセット時刻まで新しいスレッドを立てるのを止め、リセット後に小さな試験のスレッドで使えることを確かめてから、止まったスレッドに「続きをやり直す」を送る。
