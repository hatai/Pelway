# Issue #1028 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 主担当と副担当を PR ごとに固定する決まりが command-team のレビュー担当の手順に無く、実装担当がラウンドごとに担当を選び直す
  確かめ方: `.agents/skills/command-team/SKILL.md` の「レビュー担当と effort」と `.agents/skills/implement-issue/SKILL.md` の手順 8 を読み、主担当・副担当の固定と継続の手順があるかを確認する
- 失敗の筋: 交代の例外と引き継ぎ台帳の形式が無く、枠切れ・環境故障・hatai の指示以外の理由で担当が代わっても監査できない
  確かめ方: `.agents/skills/command-team/SKILL.md` と `docs/agents/command-team-details.md` を読み、交代理由の制限と台帳の型があるかを確認する
- 失敗の筋: ラウンドサマリーに交代の有無と理由を書く行が無く、2 週間の試行の集計で交代率と理由を再現できない
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 9 のラウンドサマリーの形を読み、交代の有無と理由の行があるかを確認する
- 失敗の筋: 2 週間試行の開始条件・全 PR への適用・固定指標・巻き戻しの手順が無く、指揮役の巡回で運用を再現できない
  確かめ方: `.agents/skills/command-team/SKILL.md`・`docs/agents/command-team-details.md`・`docs/agents/grokbot-runbook.md` を読み、試行の運用手順があるかを確認する

## 失敗の筋（最終）

- 失敗の筋: 主担当と副担当を PR ごとに固定する決まりが command-team のレビュー担当の手順に無く、実装担当がラウンドごとに担当を選び直す
  確かめ方: `.agents/skills/command-team/SKILL.md` の「主担当の継続（Issue #1028 の試行）」を読み、`[review-owner]` の指名、主担当・副担当の選び方、2 回目以降の継続があることを確認する
- 失敗の筋: 交代の例外と引き継ぎ台帳の形式が無く、枠切れ・環境故障・hatai の指示以外の理由で担当が代わっても監査できない
  確かめ方: `.agents/skills/command-team/SKILL.md` の同じ節と `docs/agents/command-team-details.md` の「引き継ぎ台帳」を読み、交代理由の制限、台帳の項目、連鎖の確かめ方があることを確認する
- 失敗の筋: ラウンドサマリーに交代の有無と理由を書く行が無く、2 週間の試行の集計で交代率と理由を再現できない
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 9 を読み、`owner:` と `owner-change:` の 2 行の形があることを確認する
- 失敗の筋: 2 週間試行の開始条件・全 PR への適用・固定指標・巻き戻しの手順が無く、指揮役の巡回で運用を再現できない
  確かめ方: `docs/agents/command-team-details.md` の「開始の記録と期間」「巡回での運用」「測定と記録」「品質悪化時の巻き戻し」と `docs/agents/grokbot-runbook.md` の巡回の処理順 5 を読み、運用の入口から記録まで辿れることを確認する
- 失敗の筋: 指名コメントや引き継ぎ台帳が複数・枝分かれしたときに、新しいものや都合のよいものを推測で選び、監査上の主担当が分岐する
  確かめ方: `docs/agents/command-team-details.md` の指名コメントと引き継ぎ台帳の確認手順を読み、ちょうど 1 件・連鎖の一致だけを有効とし、分岐時は人間に確かめることが書かれていることを確認する
- 失敗の筋: 交代後のレビュー担当が未解消 must-fix・撤回済み・反論中・確認済み SHA を読まず、継続の代わりに context を失った再レビューになる
  確かめ方: `docs/agents/command-team-details.md` の引き継ぎ台帳の項目と `.agents/skills/implement-issue/SKILL.md` の委託文に台帳 URL を渡す行を確認する
- 失敗の筋: 比較期間には `owner:` の行が無いため、同一 PR 内比較を owner 行だけで数えると試行前と試行中で母集団が揃わない
  確かめ方: `docs/agents/command-team-details.md` の「測定と記録」の同一 PR 内比較を読み、比較期間と試行期間で共通に使える実際のレビュー担当の agent で数え、model の格上げを新規レビュー担当に数えないことが書かれていることを確認する
- 外した筋: 2 週間試行そのものをこの実装 PR の期間内に完了させる筋。開始前に hatai が数値目標を決める必要があり、14 暦日の観測は実装 PR のレビュー期間を超えるため、本 PR では開始・運用・測定・巻き戻しの手順を main に置き、試行の実施は指揮役の巡回に委ねる解釈を選んだ


## 失敗の筋（round 2 の最終）

- 失敗の筋: 主担当の固定を agent・model の組にすると、security・高リスク・round 数によるモデル格上げが主担当に効かず、弱いモデルのままレビューが進む
  確かめ方: `.agents/skills/command-team/SKILL.md` の「主担当の継続（Issue #1028 の試行）」を読み、固定するのは agent だけで、model は委託ごとの表で選び、いったん上がった model を下げないことを確認する
- 失敗の筋: 委託する側の設定の誤り（`wrong runtime`・runtimeMode の拒否）やレビュー環境の起動失敗・設定の不備を環境故障に入れると、既存の再委託・停止の手順を飛ばして副担当へ恒久的に交代できる
  確かめ方: `.agents/skills/command-team/SKILL.md` の交代理由を読み、これらが環境故障に含まれず、既存の扱いまたは hatai の判断後の `reason=hatai` になることを確認する
- 失敗の筋: 引き継ぎ台帳の連鎖を agent・model で照合すると、正しいモデル格上げで連鎖が欠け、正しい交代でも人間確認に止まる
  確かめ方: `docs/agents/command-team-details.md` の引き継ぎ台帳を読み、`from`・`to`・`next-secondary` が agent だけで、連鎖の照合も agent だけであることを確認する
- 失敗の筋: 比較期間には `owner:` の行が無いため、同一 PR 内比較を owner 行だけで数えると試行前と試行中で母集団が揃わない
  確かめ方: `docs/agents/command-team-details.md` の「測定と記録」の同一 PR 内比較を読み、比較期間と試行期間で共通に使える実際のレビュー担当の agent で数え、model の格上げを新規レビュー担当に数えないことを確認する


## 失敗の筋（round 3 の最終）

- 失敗の筋: 主担当の固定を agent・model の組にすると、security・高リスク・round 数によるモデル格上げが主担当に効かず、弱いモデルのままレビューが進む
  確かめ方: `.agents/skills/command-team/SKILL.md` の「主担当の継続（Issue #1028 の試行）」を読み、固定するのは agent だけで、model は委託ごとの表で選び、いったん上がった model を下げないことを確認する
- 失敗の筋: 委託する側の設定の誤りやレビュー環境の停止条件を環境故障に入れると、既存の再委託・停止を飛ばして副担当へ恒久的に交代できる
  確かめ方: `.agents/skills/command-team/SKILL.md` の交代理由を読み、環境故障が `missing`・確認保留だけで、`wrong runtime`・runtimeMode の拒否・レビュー環境の起動失敗・`設定の不備:` が既存の扱いまたは hatai の判断に留まることを確認する
- 失敗の筋: 引き継ぎ台帳の連鎖を agent・model で照合すると、正しいモデル格上げで連鎖が欠け、正しい交代でも人間確認に止まる
  確かめ方: `docs/agents/command-team-details.md` の引き継ぎ台帳を読み、`from`・`to`・`next-secondary` が agent だけで、連鎖の照合も agent だけであることを確認する
- 失敗の筋: 5 ラウンド以上の割合の目標値の向きを誤ると、達成と未達を逆に記録し、hatai の採用判断を誤らせる
  確かめ方: `docs/agents/command-team-details.md` の開始記録と結果の記録を読み、目標値が上限で、割合が目標値を上回っても自動では巻き戻さないことを確認する
- 失敗の筋: 試行後の採用・不採用の片付けが無く、試行条件付きの手順が残って通常運用と混ざる
  確かめ方: `docs/agents/command-team-details.md` の「試行後の片付け」を読み、不採用なら除去する revert PR、採用なら通常運用へ書き直す PR を通すことを確認する
- 失敗の筋: 比較期間には `owner:` の行が無いため、同一 PR 内比較を owner 行だけで数えると試行前後で母集団が揃わない
  確かめ方: `docs/agents/command-team-details.md` の「測定と記録」の同一 PR 内比較を読み、比較期間と試行期間で共通に使える実際のレビュー担当の agent で数え、model の格上げを新規レビュー担当に数えないことを確認する


## 失敗の筋（round 4 の最終）

- 失敗の筋: 開始記録の投稿時刻を開始日と照合しないと、過去の開始日でも有効になり、14 暦日分を適用していないのに測定と結果記録へ進める
  確かめ方: `docs/agents/command-team-details.md` の「開始の記録と期間」を読み、開始記録の `created_at` が開始日の `00:00:00Z` より前のものだけを有効とすることを確認する
- 失敗の筋: 結果コメントがあるだけで試行を `closed` にすると、品質悪化の記録直後に巡回が止まったとき巻き戻しが再開されない
  確かめ方: `docs/agents/command-team-details.md` の「巡回での運用」と「品質悪化時の巻き戻し」を読み、`rollback-required: yes` では revert PR のマージを確かめた完了コメントがあるまで `measurement-due` のままで、未完の段から再開することを確認する
- 失敗の筋: 抽出 JSON が期間外のレビューも含むのに `round_count` や全指摘を使うと、期間後に進んだ round や期間外の指摘を比較期間・試行期間の結果に混ぜる
  確かめ方: `docs/agents/command-team-details.md` の「測定と記録」を読み、指標 1 は期間末時点の到達 round、指標 2・3 は `in_period` が true のレビューだけで数えることを確認する
- 失敗の筋: 後続修正・revert の追跡期間が比較期間と試行期間で違うと、古い期間ほど長く観測できる分だけ品質が悪く見える
  確かめ方: `docs/agents/command-team-details.md` の「測定と記録」を読み、両期間とも対象期間の開始日から終了日の 7 日後までの 21 暦日に固定し、試行の最終結果を終了日の 8 日後まで待つことを確認する
- 失敗の筋: 主担当と抜き取り担当が同じ agent になると、委託ガードで独立した抜き取りを立てられず、主担当の指摘を抜き取りだけの発見に誤って数える
  確かめ方: `.agents/skills/command-team/SKILL.md` の主担当の継続の節と `.agents/skills/implement-issue/SKILL.md` のラウンドサマリーを読み、重なったときは抜き取りを委託せず `sampling: skipped reason=owner-overlap` と記録し、実施時だけ `sampling: done agent=<agent>` とすることを確認する

## 実装者メモ（round 1）

対象 head: e1a401013955fe50f94e2c7503b642314d7704d3

1. 詰まった箇所: `docs/agents/command-team-details.md` の測定。比較期間には `owner:` の行が無く、同一 PR 内比較を owner 行で数えると試行前後で測り方が変わるため、実際のレビュー担当の agent・model の初登場で数える形にした
2. 曖昧だった文: Issue #1028 の「例外は枠切れ・環境故障・hatai の指示に限定」と「数値目標（5 ラウンド以上の割合の目標値）は hatai と相談して開始前に決める」
3. 仮定と解釈: 「枠切れ」は同時レビュー枠の不足と provider の利用上限の両方を含むと解釈した。主担当の単位は agent だけでなく agent・model の組と解釈した（round や追加行によるモデル変更も新しい担当として測定されてきたため）。2 週間試行はこの実装 PR 内で完結できないため、開始は hatai の未編集の開始記録コメント、運用と測定は指揮役の巡回と解釈した
4. 足りなかった情報・検証手段: 数値目標の値と「重大な見落とし」の severity 定義は Issue に無かった。数値目標は開始記録で hatai が固定する形にし、重大な見落としは週次分類に依存せず再現できるよう、抜き取り担当だけが先に出した must-fix の代理指標に置いた。受け入れ条件は文書の確認条件なので新しい wording pin は足さず、実装前に該当語句が無いことを `rg` で確かめ、既存の docs pin を通した
5. 改善案: レビュー測定の Issue では、主担当の単位（agent か agent・model か）、枠切れの種類、品質対抗指標の operational definition を受け入れ条件に書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`


## 実装者メモ（round 2）

対象 head: 6a00d4d33289875ec6fd143d66b19a3c2df53cb2

1. 詰まった箇所: 主担当の固定単位。round 1 では agent・model の組で固定したが、レビュー指摘どおり security 向けのモデル格上げが主担当に効かなくなる問題を直すため、agent だけを固定し model は委託ごとの表で上げる形に直した
2. 曖昧だった文: 試行終了後も期間中に指名した PR の継続を適用するか。終了日の後に始めるレビューには適用しないと決め、新しい PR への適用停止と同じ扱いにそろえた
3. 仮定と解釈: `設定の不備:` は環境故障ではなく既存の停止条件を優先する。交代する場合も hatai の判断後で `reason=hatai` とした
4. 足りなかった情報・検証手段: なし
5. 改善案: 試行系の手順では、有効期間の終了後に進行中の PR をどう扱うかを受け入れ条件に書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`


## 実装者メモ（round 3）

対象 head: 798272eaab7d8b42652ecabc6900d5dfcaa1f921

1. 詰まった箇所: 環境故障の境界。`wrong runtime` と runtimeMode の拒否は委託する側の設定の誤りで、レビュー環境の起動失敗も既存の停止条件と重なるため、環境故障は `missing`・確認保留に限った
2. 曖昧だった文: 引き継ぎ台帳の `from`・`to`・`next-secondary` に model を残すか。主担当の固定単位は agent なので、台帳と連鎖の照合から model を外した
3. 仮定と解釈: `closed` の結果コメントは開始記録の期間と一致する未編集のものがちょうど 1 件あるときだけ有効とし、複数なら推測せず人間に確かめる
4. 足りなかった情報・検証手段: なし。5 ラウンド以上の割合の目標比較を一旦 `下回っても` に直したが、レビューの nit で目標値が上限であると確かめ、最終的に「目標値に届かなくても（割合が目標値を上回っても）」に直した
5. 改善案: 交代理由を追加するときは、既存の失敗ごとの再委託・停止条件との境界を先に表にする

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`


## 実装者メモ（round 3 の nit 再対応）

対象 head: 6c79e861bdea3e286f987f54bf8e2c89492e7f99

1. 詰まった箇所: 5 ラウンド以上の割合の目標値の向き。小さいほど良い指標なので、目標値は上限であり、割合が目標値を上回る場合が未達である
2. 曖昧だった文: 試行後に採用しない判断が出たときの片付け。品質悪化時の巻き戻しと同じく除去する revert PR を通し、採用時は試行条件を外して通常運用の手順に書き直す PR を通すことにした
3. 仮定と解釈: 採用・不採用の判断が出るまで、期間外で適用されない試行の節を実装担当が勝手に削らない
4. 足りなかった情報・検証手段: なし
5. 改善案: 率の目標値を書くときは、良い向き（大きいほど良いか、小さいほど良いか）と上限・下限を受け入れ条件に書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`

## 実装者メモ（round 4）

対象 head: 091c53aaef573c06afc3b2d49b4191517f288a5e

1. 詰まった箇所: 抜き取り担当と主担当が重なったときの扱い。即席の代替担当にすると測定の意味が変わるため、独立した抜き取りは行わず、ラウンドサマリーに skip を残す形にした
2. 曖昧だった文: マージ後の修正・revert をどこまで追うか。両期間で同じ長さにする必要があるため、対象期間の開始日から終了日の 7 日後までの 21 暦日と決め、試行の最終結果は終了日の 8 日後以降に限るとした
3. 仮定と解釈: 比較期間の抜き取りは `sampling:` の行が無いため、高リスクでない通常の PR で PR 番号が 4 の倍数、sampling 担当のレビューが主担当とは別の `[review-request]` に結び付くものだけを抜き取りとみなす。区別できない PR は 0 件にせず `判定不能` にする
4. 足りなかった情報・検証手段: `TMPDIR=/ mise run verify` は `deny-check` で失敗した。`p521 0.14.0` の RUSTSEC-2026-0662 と `ecdsa 0.17.0`・`p521 0.14.0` の yanked 検出で、変更を stash した同じツリーでも `TMPDIR=/ mise run deny-check` が exit=1 で再現したため、この round の文書変更とは無関係の外部 advisory 更新と切り分けた。`deny.toml`・`Cargo.lock` はこの docs-only PR に混ぜず、push は詳細文書の手順に従って `PELWAY_AGENT_SKIP_VERIFY_GATE=1` を使う
5. 改善案: 期間比較の指標には、追跡窓の長さと役割の記録形式を受け入れ条件に書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`

