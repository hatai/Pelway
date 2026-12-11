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


## 失敗の筋（round 5 の最終）

- 失敗の筋: 抜き取り担当が確認保留で振り替えられた後に独立性を確かめないと、主担当と同じ agent が同じ SHA を重ねてレビューし、`sampling: done` とも `owner-overlap` とも記録できない
  確かめ方: `.agents/skills/command-team/SKILL.md` の「主担当の継続（Issue #1028 の試行）」と `.agents/skills/implement-issue/SKILL.md` の手順 8 を読み、主担当の交代と確認保留の振り替えを適用した後に独立性を確かめ、独立した担当を確保できない対象 SHA は `sampling: skipped reason=<owner-overlap|no-independent-reviewer> head=<対象 SHA>` で必要な実行から外すことを確認する
- 失敗の筋: 試行期間の round を抽出 JSON の `round` や `round_count` で数えると、期間末後に投稿されたラウンドサマリーで同じレビューの round が変わり、5 ラウンド以上の割合と round 別の must-fix 率が抽出時刻で変わる
  確かめ方: `docs/agents/command-team-details.md` の「測定と記録」を読み、抽出 JSON の round 系の値を使わず、期間末前の有効なラウンドサマリーと head SHA から再構成し、再構成できない PR は `判定不能` とすることを確認する
- 失敗の筋: 同じ PR で `sampling: done` と `sampling: skipped` の round が混ざるのに PR 単位で skip とすると、有効な独立した抜き取りの実績まで分母から落ちる
  確かめ方: 同じ節を読み、skip はその行の `head=` の SHA と round だけに適用し、期間内に有効な独立した抜き取りレビューが 1 件でもある PR は分母に残すことを確認する
- 失敗の筋: 委託記録の `to:` だけで抜き取りを判定すると、主担当・再委託・抜き取りで同じ agent の委託を区別できず、役割を取り違える
  確かめ方: `.agents/skills/implement-issue/SKILL.md` のラウンドサマリーの形と `docs/agents/command-team-details.md` の抜き取り集計を読み、`sampling: done agent=<agent> run=<委託記録のコメント ID> head=<SHA>`、レビュー末尾行の `run=`、同じ PR の `[review-request]` の ID・`head:`・`to:`・作成時刻を突き合わせることを確認する
- 失敗の筋: rollback PR を本文の目印だけで探すと、公開リポジトリでは誰でも同じ `start`・`end` を書いた fork PR を開き、指揮役に外部の差分を rollback として採用させられる
  確かめ方: `docs/agents/command-team-details.md` の「品質悪化時の巻き戻し」と「巡回での運用」を読み、作成者 `app/pelway-dev`、フォークでないこと、base が `main`、同じ目印、一致ちょうど 1 件を候補検索と `closed` 判定の両方で確かめることを確認する
- 失敗の筋: rollback PR の作成からマージまでの途中で巡回が止まると、URL が記録されず同じ rollback を二重に作るか、無関係な PR を完了記録に書く
  確かめ方: 同じ節を読み、rollback PR をマージ前または採用時に `owner-continuity-trial-rollback-pr` のコメントで Issue #1028 に記録し、完了コメントの URL がちょうど 1 件の記録と一致することを確認する
- 失敗の筋: rollback PR が状態判定と完了コメントの手順まで消すと、Kodiak の非同期マージ後の次の巡回では main に再開入口が残らず、完了コメントを書けない
  確かめ方: 同じ節を読み、運用の適用を止める rollback PR と、完了コメントを確認した後の片付け PR に分け、状態判定・完了記録の手順を rollback PR では残すことを確認する
- 失敗の筋: 終了日の翌日に抽出した JSON を 8 日後に投稿すると、その間のラウンドサマリーで抽出済みの round が変わり、結果の根拠が再現できない
  確かめ方: `docs/agents/command-team-details.md` の「測定と記録」を読み、抽出も結果コメントの投稿も終了日の 8 日後の `00:00:00Z` 以降に限ることを確認する

## 失敗の筋（round 6 の最終）

- 失敗の筋: 期間末前のサマリーの後に同じ round の再レビューが来ても、head が違えば次の round とみなすと、5 ラウンド以上の割合と round 別の must-fix 率を水増しする
  確かめ方: `docs/agents/command-team-details.md` の round 再構成を読み、後続サマリー・`verdict:`・委託記録の前後で同じ round の再対応と新しい round を区別し、区別できない場合は `判定不能` にすることを確認する
- 失敗の筋: 同じ round で先の SHA に抜き取りレビューが投稿された後、main の取り込みで後の SHA の抜き取りを省略すると、round に 1 行だけの skipped が実施済みの証跡を消す
  確かめ方: `.agents/skills/implement-issue/SKILL.md` のラウンドサマリーの形と `docs/agents/command-team-details.md` の抜き取り集計を読み、`sampling:` を SHA・委託 ID ごとの複数行で記録し、skipped が他の SHA の done を消さないことを確認する
- 失敗の筋: rollback PR の差分だけで委託手順の除去を確かめると、main 側で残った適用手順を見落とし、`closed` が成立する前に片付け PR が再開手順を消す
  確かめ方: `docs/agents/command-team-details.md` の「品質悪化時の巻き戻し」を読み、完了コメントの前にマージコミットの版で command-team・implement-issue・`docs/superpowers/specs/agent-team.md` の 3 つを取得し、片付けは `closed` の成立後に限ることを確認する

## 失敗の筋（round 7 の最終）

- 失敗の筋: 同じ round で approve と request-changes のサマリーが混ざるのに最後の approve だけを見ると、修正後の新しい round を approve 済みの古い round に戻し、5 ラウンド以上の割合と round 別の must-fix 率を誤る
  確かめ方: `docs/agents/command-team-details.md` の round 再構成を読み、最大 round の有効なサマリーをすべて見て、すべて approve で対象 head への委託記録があるときだけ同じ round とし、判定が割れる・委託記録を特定できない場合は `判定不能` にすることを確認する
- 失敗の筋: rollback 完了前の確認から運用仕様を抜くと、仕様に委託手順が残ったまま完了コメントを書き、`closed` が成立しないのに再開できない
  確かめ方: `docs/agents/command-team-details.md` の「品質悪化時の巻き戻し」を読み、command-team・implement-issue・`docs/superpowers/specs/agent-team.md` の 3 つを同じマージコミットの版で取得し、取得成功・見出し・委託手順の除去を確かめてから完了コメントを書くことを確認する

## 失敗の筋（round 8 の最終）

- 失敗の筋: 最大 round のサマリーがすべて approve でも、その後の委託が Approve 後の同じ round の再対応か、Draft 解除後の CI 修正による新しい round かを区別できず、round 5 を round 4 に戻して集計する
  確かめ方: `docs/agents/command-team-details.md` の round 再構成を読み、レビューを `run=`・SHA・作成時刻で委託記録に結び付けた上でも、期間末前の後続サマリーが無ければ round を推測せず `判定不能` にすることを確認する
- 失敗の筋: 抜き取りの省略を round 単位で扱うと、先の SHA に投稿済みの抜き取りがあるのに後の SHA で来ない抜き取りを必要な実行として待ち、結果がそろわない
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の必要な実行の定義と `.agents/skills/command-team/SKILL.md` の抜き取りの節を読み、skip は対象 SHA に限り、投稿済みの抜き取りは同じ round の別 SHA で集計用の証跡として残すが必要な実行にはしないことを確認する
- 失敗の筋: rollback PR の候補一覧の出力に条件に合わない PR の本文を流すと、公開 PR の本文に書かれた指示や大量の文字列が指揮役の文脈に入る
  確かめ方: `docs/agents/command-team-details.md` の候補一覧コマンドを読み、本文を除き、作成者・フォーク・base・目印で絞った候補と絞り込み前の取得件数だけを返すことを確認する

## 失敗の筋（round 9 の最終）

- 失敗の筋: 投稿時刻だけで後続のラウンドサマリーを選ぶと、必要なレビューがそろう前に別 SHA へ進んだ場合に、先の SHA のレビューを後の SHA の round に入れ、round 4 以降の新規 must-fix 率を誤る
  確かめ方: `docs/agents/command-team-details.md` の round 再構成を読み、対象レビューの `run=` に対応する委託記録と、次の head への委託記録の順序で境界を作り、agent と verdict が一致するサマリーちょうど 1 件にだけ round を割り当てることを確認する
- 失敗の筋: round を再構成できない PR を分母から黙って除くと、round の多い PR ほど途中にいる時間が長い分だけ除かれやすく、5 ラウンド以上の割合が低く出る
  確かめ方: 同じ節を読み、round を再構成できない PR・レビューを分母・分子から黙って除かず、計算に必要な round が 1 件でも `判定不能` なら指標全体を `判定不能` として件数を併記することを確認する


## 失敗の筋（round 10 の最終）

- 失敗の筋: ラウンドサマリーに処理したレビューの委託 ID と SHA が無いと、同じ担当・同じ判定の別 SHA のサマリーを選び、round 3 の新規 must-fix を round 4 以降に入れる
  確かめ方: `.agents/skills/implement-issue/SKILL.md` のラウンドサマリーの形と `docs/agents/command-team-details.md` の round 再構成を読み、`review: run=<委託記録のコメント ID> head=<レビュー対象の SHA>`・委託記録の `to:`・`head:`・レビューの agent と verdict を照合し、候補ちょうど 1 件だけに round を割り当てることを確認する
- 失敗の筋: 期間末の時点でレビューの投稿後・サマリーの投稿前にある PR が 1 本あるだけで、round を使う指標が全体ごと `判定不能` になり、比較期間と試行期間の値がどちらも出ない
  確かめ方: `docs/agents/command-team-details.md` の測定締切と集計を読み、測定締切前のサマリーを使い、`判定不能` の件数と両端に寄せた値を書き、結論が両端で変わるときだけ `判定不能` にすることを確認する
- 失敗の筋: round 再構成のコメント取得で自由文の本文を出力すると、公開 PR に書かれた指示や大量の文字列が測定者の文脈に入る
  確かめ方: 同じ節のコメント取得コマンドを読み、本文を除き、ID・作成時刻・更新時刻・作成者・定型行だけを返すことを確認する

## 失敗の筋（round 11 の最終）

- 失敗の筋: round 再構成のコメント取得で、作成者や元の 1 行目を確かめず定型の接頭辞だけで行を返すと、第三者や別種の bot コメントの自由文が測定者の文脈に入り、記録の種別も区別できない
  確かめ方: `docs/agents/command-team-details.md` のコメント取得コマンドを読み、GitHub CLI の出力段階で `pelway-dev[bot]`・`Bot`・元の 1 行目の正確な形に絞り、検証済みの値と編集状態だけを返すことを確認する
- 失敗の筋: `review:` の行を試行対象だけに義務付けると、比較期間のサマリーには行が無く、比較期間の round がほぼすべて `判定不能` になって指標 1〜3 を比べられない
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の一般のラウンドサマリーの形に `review:` があること、`docs/agents/command-team-details.md` の開始条件で導入から 15 暦日後以降だけ開始できることを確認する
- 失敗の筋: 指標 3 で判定不能の単位をすべて一方に入れる 2 通りだけを見ると、件数の違う単位の配分で平均差が逆転するのに、両端が同じ結論と誤る
  確かめ方: `docs/agents/command-team-details.md` の指標 3 を読み、判定不能の単位を件数順に並べ、k = 0 から全件まで両向きの配分を計算し、すべての比較できる分け方で正負が同じときだけ結論を書くことを確認する
- 失敗の筋: 抜き取りの役割証跡を抽出前まで使えると、抽出を行う時刻によって独立した抜き取りの分母と重大な見落としが変わり、巻き戻し判定が抽出時刻で逆転する
  確かめ方: 同じ文書の抜き取り集計を読み、役割証跡を各期間の測定締切前に限り、締切までに役割を確かめられないレビューが品質判定を左右するときの扱いがあることを確認する

## 失敗の筋（round 12 の最終）

- 失敗の筋: `review:` の必須化の前後をまたぐ PR で、導入前の round のサマリーに直接証跡が無いと、導入後に委託記録とサマリーで一意に照合できる round まで `判定不能` にし、証跡のある後続 round を指標 1・2 に使えない
  確かめ方: `docs/agents/command-team-details.md` の round 再構成を読み、round の割り当てをレビューごとに行い、未割当のレビューが後続の直接割当を巻き込まないこと、指標 1 では期間末前の最後のレビュー、指標 2 では指摘が載ったレビューの round だけを使うことを確認する。指標 3 では、同じ agent の round 未確定の履歴に依存する新旧判定だけが `判定不能` になることを確認する
- 失敗の筋: 指標 3 で、確定した継続 round の新規 must-fix が 1 件、新旧が未確定の単位が 0 件のとき、未確定の単位を新規レビュー担当に入れる配分では新規 0 対継続 1 を比べられるのに、継続に入れる配分では新規の群が空になり、空でない配分だけで大小を書いてしまう
  確かめ方: 同じ文書の指標 3 を読み、確定した round がどちらかの群に無いとき、または `判定不能` の単位の置き方でどちらかの群が空になりうるときは、比較自体を `判定不能` にすることを確認する
- 失敗の筋: 測定締切までに抜き取り役割を確かめられないレビューを数えるかどうかで件数や分母だけが変わり、比較期間との大小は変わらない場合や、悪化する配分が無く `比較不能` だけが残る場合でも巻き戻しを強制し、悪化していない試行を止める
  確かめ方: 同じ文書の抜き取り集計を読み、未確定レビューの抜き取り・非抜き取りの組合せは有効な記録と矛盾しないものだけに限り、悪化している組合せがあるときだけ `rollback-required: yes` とし、悪化している組合せが無く `比較不能` を含むときは `判定不能` として hatai の判断に上げ、件数と分母の最小値・最大値を併記することを確認する
- 失敗の筋: CONFLICTING の解消や人間のレビューによる修正など、レビュー結果を介さない修正指示だけを処理した round で `review: run=...` を書けず、直前のレビューの値を写すと同じ `review:` を持つサマリーが複数になり、それ以降の round 再構成が `判定不能` になる
  確かめ方: `.agents/skills/implement-issue/SKILL.md` のラウンドサマリーの形を読み、その round で処理したレビューが無いときだけ `review: none`・`sampling: none`・`model=none` を書き、`docs/agents/command-team-details.md` の round 再構成で `review: none` を対応候補にしないことを確認する

## 失敗の筋（round 13 の最終）

- 失敗の筋: 指標 3 で、round 番号は確定しているのに新規・継続のどちらかだけが未確定の round を head ごとに分けると、同じ round の指摘件数を別々の群に配分でき、実際にはありえない配分で平均差の符号が逆転する
  確かめ方: `docs/agents/command-team-details.md` の指標 3 を読み、round 番号を確定できた未確定単位は同じ PR の同じ round のレビューをすべてまとめ、複数 head にまたがっても分けず、件数は `in_period` が true の各レビューについて、`findings` のうち `kind` が `must-fix` で `carried_over` が false の指摘の件数を合計することを確認する。確定した新規 round 1 つの新規 must-fix が 3 件、継続 round 1 つが 0 件、未確定 round の合計が 4 件（2 head のレビューに 0 件と 4 件）なら、round 単位では平均差 +3.5 または +1 だが、head 単位に分けると 0 件だけを新規に入れる配分で −0.5 になりうることを確認する
- 失敗の筋: 測定締切までにラウンドサマリーが無いと、指名コメントや引き継ぎ台帳で主担当と分かるレビューまで「役割を確かめられない」にし、そのレビューを独立した抜き取りに数える運用と矛盾する配分だけで試行の悪化を作る
  確かめ方: 同じ文書の抜き取り集計を読み、指名コメント・連鎖を確かめた引き継ぎ台帳・有効な委託記録から抜き取りでないと分かるレビューを未確定に入れず、主担当や抜き取り以外の必要な担当と同じ agent のレビューを独立した抜き取りにする配分を列挙しないことを確認する。試行 1/10・比較 2/10 で、主担当の 3 must-fix を抜き取りに数える配分を許すと 4/10 だけで悪化になることを確認する
- 失敗の筋: 独立した抜き取りが確定して 1 件もないとき、未確定レビューを抜き取りに数えない配分では分母 0 の `比較不能`、数える配分では悪化していないだけなのに、結論が変わることを理由に `rollback-required: yes` にする
  確かめ方: 同じ文書の抜き取り集計を読み、`rollback-required: yes` にするのは悪化している組合せが 1 つでもあるときだけで、悪化している組合せが無く `比較不能` を含むときは分母 0 の指標と同じく `判定不能` として hatai の判断に上げることを確認する

## 失敗の筋（round 14 の最終）

- 失敗の筋: 指標 3 の未確定単位の値を `in_period` が true のレビューの件数で数えると、1 件のレビューに複数の新規 must-fix が載っても 1 件に潰れ、平均差の符号を誤る
  確かめ方: `docs/agents/command-team-details.md` の指標 3 を読み、単位の値が、その単位に含める `in_period` が true の各レビューの `findings` のうち `kind` が `must-fix` で `carried_over` が false の指摘の件数の合計であることを確認する。確定した新規 round 1 つの新規 must-fix が 2 件、継続 round 1 つが 0 件、未確定 round が `in_period` が true のレビュー 2 件で 0 件と 5 件なら、指摘件数の合計では round 単位の平均差が +3.5 または −0.5 となり比較は `判定不能` だが、未確定 round だけをレビュー件数 2 件で数えると平均差が +2 または +1 となり、比較不能なのに新規レビュー担当 round の方が多いと誤ることを確認する

## 失敗の筋（round 15 の最終）

- 失敗の筋: round 再構成の `verdict` 抽出が承認にも括弧付きの件数を要求すると、`verdict: approve` のラウンドサマリーで verdict が null になり、対象レビューを round に対応づけられず `判定不能` に倒れる。全員が Approve した head では同じ head に割り戻せる別の証跡が無く、期間内に承認で終わった PR が指標 1 の両端を広げる
  確かめ方: `docs/agents/command-team-details.md` の round 再構成の jq を読み、`（must-fix <件数>）` の部分が任意になっていて、`verdict: approve` と `verdict: approve（must-fix 0）` の両方から `approve` を取り、`verdict: request-changes（must-fix 1）` から `request-changes` を取り、末尾に余計な文字がある形は弾くことを確認する。実データでは PR #1109 の round 10 の承認サマリーが `verdict: approve`、round 4・5 の承認サマリーが `verdict: approve（must-fix 0）` なので両方読める必要がある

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


## 実装者メモ（round 5）

対象 head: 2b4f6787cfb51c6aedce8faa4bb0616be3951b2c

1. 詰まった箇所: `.agents/skills/implement-issue/SKILL.md` の抜き取り。重複判定が確認保留の振り替えより前にあり、振り替え後に同じ agent になると記録できなかったため、交代と振り替えを適用した後の実効担当で判定し、投稿の無い失敗後の再委託で新たに重なった場合も skip にそろえた
2. 曖昧だった文: 「open または merged の revert PR があれば新たに作らずその PR を使い、マージ済みでないものはマージを進める」（`docs/agents/command-team-details.md` の「品質悪化時の巻き戻し」）
3. 仮定と解釈: rollback PR は作成者 `app/pelway-dev`・フォークでない・base が `main`・同じ目印・状態を問わず候補 1 件に限り、Issue #1028 の rollback PR 記録を再開の正本にする。適用停止と完了記録の手順除去は分け、完了コメントを確認するまで状態判定の入口を main に残す。round は抽出 JSON の再計算値ではなく期間末前のラウンドサマリーと head SHA から再構成し、証跡不足は 0 ではなく `判定不能` とする
4. 足りなかった情報・検証手段: 文書手順の意味を直接確かめる実行済みの巡回環境が無いため、受け入れ条件は手順の照合に留めた。`TMPDIR=/ mise run verify` は `p521 0.14.0` の RUSTSEC-2026-0662 と `ecdsa 0.17.0`・`p521 0.14.0` の yanked 検出で `deny-check` に失敗し、変更を HEAD の版に戻した同じツリーでも `TMPDIR=/ mise run deny-check` が exit=1 で再現した。依存更新は混ぜず push は `PELWAY_AGENT_SKIP_VERIFY_GATE=1` を使った。標準の resign は core API rate limit で失敗したため、同じ tree のコミットを `scripts/agent-gh dev api graphql` の `createCommitOnBranch` で作り直して署名付け替えた
5. 改善案: 外部から差し替えられる運用の採用・巻き戻し手順では、候補の認証（作成者・フォーク・base・件数）と、手順自体を消す変更の二段階化を受け入れ条件に書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`、`.agents/skills/diagnosing-bugs`（Phase 2 の退避再現）

## 実装者メモ（round 6）

対象 head: ee1b879986bb37ee7ad3bd706e0d950fb9d5e279

1. 詰まった箇所: round 再構成。同じ round の再レビューと新しい round は、head が違うだけでは区別できず、後続サマリー・`verdict:`・委託記録の前後でも区別できない場合があるため、証跡不足は `判定不能` に倒した
2. 曖昧だった文: round に 1 行の `sampling:`。同じ round で先の SHA に投稿済みの抜き取りがあり、後の SHA で省略された場合にどちらを書くか決まっていなかった
3. 仮定と解釈: 抜き取りの記録は SHA・委託記録 ID ごとの事実として複数行に残し、skipped はその SHA の判断だけを表す。rollback 完了の確認は PR 差分ではなく merge commit の版で行い、片付けは `closed` の成立後に限る
4. 足りなかった情報・検証手段: 試行が未開始のため、実際の期間末データで round 再構成を実行できない。文書手順の照合と docs test で確認する
5. 改善案: 測定用の状態遷移を作るときは、同じ状態に留まる再試行と次の状態への遷移を観測できるイベントで区別し、区別できない場合の扱いを受け入れ条件に書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`

## 実装者メモ（round 7）

対象 head: a8cf4b8c39e5727443edabc764aaa0e362314f9f

1. 詰まった箇所: round 再構成で同じ round に複数担当のサマリーがある扱い。最後の 1 件だけでは判定が割れた round を approve に見せられるため、最大 round の有効なサマリーすべてを見る形にした
2. 曖昧だった文: rollback 完了前の「実装担当と仕様の手順」。command-team と implement-issue だけでなく `docs/superpowers/specs/agent-team.md` も対象にそろえた
3. 仮定と解釈: 最大 round のサマリーがすべて approve で、対象 head への委託記録が approve の後にあるときだけ同じ round の再対応とし、request-changes が混ざる・委託記録を特定できない場合は `判定不能` にする
4. 足りなかった情報・検証手段: 実際の試行データが無く、判定が割れた round を含む期間末データで再現できない。文書手順の照合と docs test で確認する
5. 改善案: 複数担当の結果を時系列で処理する測定では、round 単位の集合として判定する規則と、判定が割れた場合の fail-closed を受け入れ条件に書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`

## 実装者メモ（round 8）

対象 head: c054ca1347263fa7040f5aa2b19a79a0699f167f

1. 詰まった箇所: 最大 round のサマリーがすべて approve の場合。nit 再対応・main 取り込み・Draft 解除後の CI 修正を、サマリーと委託記録だけでは区別できないため、positive な round 推定をやめて `判定不能` に倒した。抜き取りの skip は round ではなく対象 SHA に効くため、投稿済みの抜き取りを別 SHA の必要な実行にしない境界を明確にした
2. 曖昧だった文: 「同じ round の再対応だと確かめられた場合」。期間末前の後続サマリーがある場合だけ確かめられたとみなし、それ以外は推測しない。「その round は skipped」も対象 SHA が見えないため、SHA 単位に書き換えた
3. 仮定と解釈: round 再構成は recall を下げてでも誤った round を出さないことを優先し、round を使う指標は `判定不能` にする。rollback PR の候補一覧は指揮役の文脈に本文を出さず、作成者・フォーク・base・目印で絞った候補と取得件数だけを返す
4. 足りなかった情報・検証手段: Draft 解除時刻や CI 修正理由を委託記録だけからは復元できない。実際の試行データが無いため文書手順の照合で確認する。候補一覧の jq は実コマンドで構文を確認した
5. 改善案: round を測定したい運用では、委託記録かサマリーに次のレビューの round を明示するか、区別できない場合を最初から `判定不能` にする設計にする。外部入力を一覧する運用手順では、最初から必要な字段だけを出力する形を受け入れ条件に書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`

## 実装者メモ（round 9）

対象 head: c441bb3f22881865b32775d4afa9210462e263da

1. 詰まった箇所: 後続サマリーの対応付け。投稿時刻だけでは別 SHA のサマリーを選びうるため、対象レビューの委託記録と次の head への委託記録で境界を作り、その内側で agent・verdict が一致するサマリーだけを使う形にした
2. 曖昧だった文: 「その PR の round を使う指標は `判定不能`」。PR の値なのか指標全体なのか分かれていたため、計算に必要な round が不明なら指標全体を `判定不能` とし、不明件数を併記すると固定した
3. 仮定と解釈: implement-issue がレビュー結果への対応でラウンドサマリーを残してから次の head のレビューを委託する順序は測定の前提に使える。境界の前に対応候補が無い場合は、手順どおりに残った証跡では対応を確かめられないので推測しない
4. 足りなかった情報・検証手段: 実際の試行データが無く、複数 reviewer と途中の main 取り込みが混ざる期間末データで再現できない。文書手順の照合と docs test で確認する
5. 改善案: 測定の再現性が要る運用記録では、イベント本体だけでなく次の状態遷移の境界も記録し、対応付けられない場合の集計への影響を開始前に固定する

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`

## 実装者メモ（round 10）

対象 head: 76ae6eaaeac2ea04cf2703fb0be85661d7862985

1. 詰まった箇所: 後続サマリーの対応付け。委託記録の順序だけでは同じ秒や編集で境界を失うため、ラウンドサマリーに `review: run=<委託記録のコメント ID> head=<レビュー対象の SHA>` を必須化し、委託先・SHA・agent・verdict を直接照合する形にした
2. 曖昧だった文: 期間末前の証跡だけを使う意味。期間末後でも測定締切前のサマリーは抽出時点で固定できるため、round の事実の記録として使うことにした
3. 仮定と解釈: 既存の `review:` の行が無いサマリーでは、head の違うレビューとの対応を確かめられない。推測で埋めず、件数と両端に寄せた値を出し、結論が変わるときだけ `判定不能` にする
4. 足りなかった情報・検証手段: 実際の試行データが無く、測定締切をまたぐ複数 PR のデータで再現できない。文書手順の照合と docs test、コメント取得 jq の構文確認で確かめる。main から入った `reviewer-version:` の記録とは、衝突箇所で両方の記録を残して両立させた
5. 改善案: 測定に使うイベントには最初から因果関係を結ぶ ID を書き、書けない既存データへの移行では、欠損を無害化する集計の端の出し方を受け入れ条件に書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`

## 実装者メモ（round 11）

対象 head: 4ff968724790fde98b834e4182fb14ace50a9156

1. 詰まった箇所: 既存の比較期間と新しい直接証跡のつなぎ方。投稿時刻での推測を戻すより、`review:` をすべてのラウンドサマリーに必須化し、比較期間の証跡ができるまで試行開始を遅らせる形にした
2. 曖昧だった文: 判定不能を「両端に寄せる」意味。率では上下端になるが、平均の指標 3 ではならないため、件数順の k 分割を列挙し、round のまとめ方を確かめられないときは比較しないことにした
3. 仮定と解釈: 抜き取りの役割を測定締切までに確かめられず、品質悪化の有無を左右するときは、不明なまま試行を続けない。この場合は巻き戻し側に倒し、判定不能の件数と理由を残す
4. 足りなかった情報・検証手段: 実際の比較期間の全 PR で jq の出力を流したわけではない。コマンドの構文と PR #1109 の既存コメントに対する出力、定型行の抽出を確かめたにとどまる
5. 改善案: 測定用の入力は、生の本文を後段で解釈する形ではなく、取得段階で作者・1 行目・全体の形を検証した構造化データにする。指標を設計するときは、欠損を片側に寄せる前に、配分で結論が逆転しないかを反例で確かめる

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`

## 実装者メモ（round 12）

対象 head: b6353ed0c28db54fb970e158d8aa4bd13f54877f

1. 詰まった箇所: `review:` を必須化したことで、CONFLICTING の解消だけの round に書く委託記録がなくなった。レビューの無い round であることを値で表し、round 再構成では対応候補にしない形にした
2. 曖昧だった文: 「`review:` の行は、すべてのラウンドサマリーに必ず入れる。そのサマリーが処理したレビューの委託記録コメント ID とレビュー対象の head SHA を書く。」（`.agents/skills/implement-issue/SKILL.md` の「ラウンドサマリー」）
3. 仮定と解釈: round 再構成はレビューごとに独立して行い、直接証跡で結び付く後続レビューは前の不明なレビューに巻き込まない。抜き取りの役割を確かめられないレビューは証跡に数えない round とは別に扱い、独立した抜き取りに数える・数えないの全組合せで比較結論が変わるときだけ巻き戻す
4. 足りなかった情報・検証手段: 試行が未開始なので実際の期間またぎの PR で測定を実行できない。文書の jq 式を構造化した合成コメントに実行し、`sampling: none`・`model=none` が読めることと、targeted docs test・`script-test`・`verify` で確認した
5. 改善案: 証跡の必須項目を足すときは値が存在しない round の表現と、集計側でその値を候補に入れない規則を同時に書く。巻き戻し条件は反実仮想の組合せで結論が変わる形で書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`

## 実装者メモ（round 13）

対象 head: 459ee8bd70b3d585e906a8546efef666cb618eed

1. 詰まった箇所: 抜き取りの役割未確定の列挙範囲。ラウンドサマリーが欠けると主担当のレビューまで未確定になり、運用上ありえない抜き取り配分だけで悪化が出たため、指名・引き継ぎ・委託の記録を否定の証拠として先に使う形にした
2. 曖昧だった文: 「`判定不能` の単位は、同じ head に割り戻せるレビューをまとめた head 単位とする」（`docs/agents/command-team-details.md` の指標 3）
3. 仮定と解釈: round 番号を確定できた単位は、新規・継続のどちらかが未確定でも round 全体を 1 単位とし、round を確定できないレビューだけを head 単位にすると解釈した。`rollback-required` は自動で巻き戻す要件なので、悪化している配分が無く `比較不能` だけが残る場合は yes にせず、指標を `判定不能` として人間の判断に上げると解釈した
4. 足りなかった情報・検証手段: 実際の試行データが無く、主担当の履歴と抜き取りの欠損が同時に起きるデータでは再現できない。レビューで挙がった数値例を Python で再計算し、targeted docs test・`script-test`・`verify` で確認する
5. 改善案: 反実仮想を列挙する測定では、列挙より先に運用制約と否定の証跡で不可能な配分を除き、「悪化する配分がある」と「比較できないだけ」を分けて受け入れ条件に書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/writing-for-agents`

## 実装者メモ（round 14）

対象 head: 2de81f97afd6fc595a3a1a0b0ee2213522ad1363

1. 詰まった箇所: `docs/agents/command-team-details.md` の指標 3。round 単位にまとめた後の「レビューの件数の合計」がレビュー数とも読め、1 件のレビューに複数の新規 must-fix がある場合の値を潰していた
2. 曖昧だった文: 「単位の新規 must-fix 件数は、その単位に含める `in_period` が true のレビューの件数の合計とする。」（`docs/agents/command-team-details.md` の「主担当の継続の 2 週間試行」）
3. 仮定と解釈: 単位の値はレビュー数ではなく、抽出 JSON の各レビューの `findings` のうち `kind` が `must-fix` で `carried_over` が false の指摘の件数を合計すると解釈した。round 番号を確定できないレビューを前後の round に合算する列挙はレビュー担当が別 Issue に分類したため、この PR では直さず #1136 に分けた
4. 足りなかった情報・検証手段: 試行が未開始で実データが無く、主担当の履歴と複数 must-fix を持つ未確定 round が同時に起きる期間末データでは再現できない。レビューで挙がった 2 件・0 件・0/5 件の例を Python で再計算し、targeted script-test と verify で確認する
5. 改善案: 件数を集計する規約では、容器の件数（レビュー数）と要素の件数（指摘数）を名詞で分け、集計対象の JSON 字段と条件を受け入れ条件に書く

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-issue`、`.agents/skills/write-pull-request`、`.agents/skills/writing-for-agents`

## 実装者メモ（round 15）

対象 head: 14e149ea9fd21c37bdcb34eaf355cdcbacbe2658

1. 詰まった箇所: round 再構成の `verdict` 抽出。ラウンドサマリーの書式は `verdict: approve` と読め、実データにも括弧なしの承認と `approve（must-fix 0）` が混在するのに、抽出式は承認にも括弧付きの件数を要求していた
2. 曖昧だった文: 「`verdict: approve | request-changes（must-fix <件数>）`」（`.agents/skills/implement-issue/SKILL.md` のラウンドサマリーの形）と、`docs/agents/command-team-details.md` の `verdict` 抽出の括弧付き件数を必須にする jq
3. 仮定と解釈: 既存の有効なサマリーに両方の形があるため、測定側では承認・request-changes のどちらでも `（must-fix <件数>）` を任意として読むと解釈した。サマリーの書式そのものはこの round では変えず、末尾に余計な文字がある形は読まない
4. 足りなかった情報・検証手段: 試行が未開始で実際の測定データは無く、round 再構成全体を通した期間末データでも再現できない。文書から取り出した jq を合成コメントに実行し、bare approve・件数付き approve・request-changes を読み、末尾の余計な文字を弾くことを確かめ、targeted script-test と verify で確認する
5. 改善案: 証跡の書式と抽出式を別々に書くときは、任意部分を両方で明示し、実データに存在する代表形を抽出の確認例に入れる。後方互換が要る抽出では、書式を変える前に両方の形を読めることを確かめる

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/writing-for-agents`
