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

## 実装者メモ（round 2）
親 head: 6253f8225f1225fafba4398bbf73c086107a0508（round 1 のレビュー対象。その後 main（1230162f1）へ rebase し、依存修正の cherry-pick は main の PR #1108 と重複するため外した）、対象 head: 1e1b598c0327cd8be391cdfdfea1ccbe8f7e182d

1. 詰まった箇所: GitHub の workflow run の `pull_requests` リンクは PR が open の間だけで、close・merge 後は空になる。そのため merged な PR にはブランチと open 期間による一意特定が必要で、両方を組み合わせる帰属にした。テストでは bash の関数への前置代入が呼び出し後も残る仕様にはまり、fixture 切り替えはサブシェルに閉じ込めた。
2. 曖昧だった文: レビュー must-fix の「委託コメントの時刻を着手に近い代理値として対象 SHA にひも付け」（round 1 レビュー、scripts/review-extract:536）
3. 仮定と解釈: 作成時の head は notify opened があればそれを正とし、無ければ作成後 2 分以内の最初の verify run から推定し、どちらも無い最初の head は push と区別できないため `opening_ambiguous` の印を付けて集計では外す。推定イベントの重複除外は同じ head の正確な通知から 5 分以内に限り、B、C、B の列で最後の B を残す。再レビュー着手の代理は head の一致する最初の `[review-request]` コメントとし、レビュー作業時間を含む `submitted_at` は使わない。
4. 足りなかった情報・検証手段: close 後の run は `pull_requests` が空でブランチと時刻に頼るため、open 期間の重なる同名ブランチの PR がある run は帰属不能として落とすほかなく、実データにその例があるかは分布への影響として残る。
5. 改善案: `docs/agents/command-team-details.md` の週次ダイジェストの節に「待ち時間の測定では `opening_ambiguous` のイベントを外し、観測不能件数を併記する」と足す。

使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。

## 失敗の筋（round 2 の最終）
- 失敗の筋: verify の run をブランチ名だけで PR に結び付けると、同じブランチを使う別 PR の run が混ざり、push の時刻が歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `attributes same-branch runs to the PR open at the run time`、`does not attribute a later same-branch PR's runs to the closed PR`、`drops runs outside every open window on a shared branch`。
- 失敗の筋: 作成時の head が分からないとき、最初の run を push と確定したり逆に捨てたりして、件数と待ち時間が両方向に歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `uses the exact notify opened head to skip a late opening-head run`、`marks the first head opening-ambiguous when the creation head is unknown`。
- 失敗の筋: B、C、B の順に push すると 2 度目の B が落ち、最後の B に対する待ち時間が計算できない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps a push returning to an earlier head (B C B) with overlapping verify runs`、`excludes only the verify run overlapping the exact notify event`。
- 失敗の筋: 再レビューの投稿時刻を着手とするとレビュー作業時間が混ざり、「push → 再レビュー着手」の待ち時間を分離できない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `extracts review-request delegation comments tied to heads`、`ignores review-request-shaped comments by other authors or malformed bodies`。
- 失敗の筋: `--repo` の先に workflow が無いと 404 で抽出全体が止まり、レビュー・QA の JSON も出力できない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `a missing verify workflow does not stop the extraction`、`the missing workflow is marked not-found while others stay ok`、`a workflow fetch failure stays fatal`。
- 失敗の筋: fixture が日・ページによらず同じ応答を返すと、日分割をやめた実装でもテストが通り、古い push の欠損を検知できない。
  確かめ方: fixture が `created` の日と `page` で応答を変え、複数日の範囲や日またぎでは空を返すこと；`a day over the workflow run cap fails the extraction`。

## 実装者メモ（round 3）
対象 head: cdac5fc40a89cb0e4a765be376df3a64c19dd5b1

round 2 のレビュー（codex 4 件・claude 2 件の must-fix）への対応。

### 変えたこと
- verify run の帰属を作り直した。`pull_requests` リンクは API の仕様上「現在 open で head が一致する PR」であって起こした PR とは限らないため、リンクは run 時刻にその PR が open だった場合にだけ使う。ブランチでの帰属は PR のタイムライン（closed・merged・reopened）から組み立てた開区間の列で判定し、ブランチが同じでも送り元リポジトリが違う run は捨てる（run の `head_repository.id` と PR の `head.repo.id` の両方があり一致するときだけ使う）。reopen した PR は現在の状態だけでは過去の開閉が分からないため、この履歴が必須である。
- 作成直後 2 分以内の verify run を作成時 head と推定する筋を外した。作成の 90 秒後に最初の push が来た場合に区別できず、実際の push を opening run と誤って落としていた。作成時 head は `notify #<PR> opened` の実記録があるときだけ確定し、それ以外では最初の遷移を `opening_ambiguous` で出す。
- notify と verify の重複排除を 1 対 1 の対応付けに変えた。1 件の notify は±5 分で最も近い同じ head の遷移を高々 1 件だけ消す。B・C・B と数分で連続した push で、10:00 の notify が 10:02 の 2 回目の B まで消すことがなくなった。
- 抽出の対象を広げた。期間内に作成または push された PR は、チームレビュー・QA が無くても行を出す（rounds は空になる）。待ち時間の集計がレビュー・QA の出力条件に左右されず、観測不能・打ち切りを数えられるようにするため。`[review-request]` の記録がある PR も同じ条件で残る。
- schema_version は 2 のままに戻した。既存のキーを変えずキーを足すだけなので後方互換であり、`scripts/review-improvement` の `load_weeks`（schema_version 2 を要求）を止めないため。

1. 詰まった箇所: 実データの 4 週間分の抽出で、GitHub App のレート制限（installation 全体の共有予算をほかの作業と分け合う）と、sandbox のローカルリゾルバの断続的な DNS 失敗（`lookup api.github.com on [::1]:53: connection refused`）に連続して当たり、レート制限の回復直後に 1 回だけ実行する形で通した。テストでは、位置インデックス（`.prs[N]`）の assertion が行の追加でずれて一斉に壊れたため、番号選択に機械的に変換した。
2. 曖昧だった文: codex の must-fix「送り元リポジトリを照合し、開閉履歴を使うか、履歴を確かめられないケースを明示してください」（round 2 レビュー、scripts/review-extract:516）。「明示」とは出力に印を付けるのか落とすのかが曖昧だった。
3. 仮定と解釈: タイムラインが取れない・`head_repository.id` か `head.repo.id` が欠ける run は、確かめられないケースとしてブランチ帰属では落とす（誤帰属より欠損のほうが下流で扱える）。リンクの番号は PR 番号で一意なので、リンクを使う経路ではリポジトリの照合を要さず、開区間の判定だけを行う。 reopened の連続しないタイムライン（close 無しの reopened など）は、時系列で走査し close・merged で区間を閉じ reopened で開く単純な規則で解釈する。テストの追加が後方互換なので schema_version は 2 のままとし、`scripts/review-improvement` を止めないことを優先した。
4. 足りなかった情報・検証手段: フォークの同名ブランチからの PR は Pelway ではほぼ無く、実データでの帰属の効果は reopen の履歴のほうが支配的と見られるが、分布への影響は分けて計っていない。抽出のレート制限の扱いは運用（回復後の再実行）に頼り、抽出器自身の再試行は変えていない。
5. 改善案: `docs/agents/command-team-details.md` の週次ダイジェストの節に「抽出は GitHub App のレート予算を大きく使うため、週次の実行は回復直後などほかの作業と重ならない時刻に寄せる」と足す。

使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。

## 失敗の筋（round 3 の最終）

- 失敗の筋: verify の run をブランチ名と現在の状態だけで PR に結び付けると、reopen した PR・同じブランチを使う別 PR・フォークの同名ブランチの run が混ざり、push の時刻が歪むか静かに欠ける。
  確かめ方: `scripts/tests/review-extract.test.sh` の `attributes same-branch runs to the PR open at the run time using reopen history`、`attributes a run in the reopened gap to the then-open same-branch PR`、`drops runs outside every open window on a shared branch`、`drops a same-branch run whose head repository does not match the PR repo`、`ignores pull request links to a PR not yet open at the run time`。
- 失敗の筋: 作成時の head が分からないとき、最初の run を push と確定したり逆に捨てたりして、件数と待ち時間が両方向に歪む。作成直後 2 分以内の推定では、作成の 90 秒後に来た実際の push を opening の run と誤って落とす。
  確かめ方: `scripts/tests/review-extract.test.sh` の `uses the exact notify opened head to skip a late opening-head run`、`marks the first head opening-ambiguous when the creation head is unknown`、`does not treat a fast first push within two minutes as the opening run`。
- 失敗の筋: B、C、B の順に push すると 2 度目の B が落ち、最後の B に対する待ち時間が計算できない。1 件の notify が 5 分以内の複数の遷移を消すと、数分で連続した push 列でも同じ静かな欠損が起きる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps a push returning to an earlier head (B C B) with overlapping verify runs`、`excludes only the verify run overlapping the exact notify event`、`keeps rapid B C B pushes within the notify dedupe window`。
- 失敗の筋: 抽出の対象が期間内のレビュー・QA に依存すると、期間内に作成・push された PR が行ごと欠け、待ち時間の母集団が歪み、観測不能・打ち切りの件数も数えられない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `includes a PR created in the range without reviews or QA`。
- 失敗の筋: 再レビューの投稿時刻を着手とするとレビュー作業時間が混ざり、「push → 再レビュー着手」の待ち時間を分離できない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `extracts review-request delegation comments tied to heads`、`ignores review-request-shaped comments by other authors or malformed bodies`。
- 失敗の筋: schema_version を上げると、抽出結果を読む `scripts/review-improvement` の `load_weeks` が週次機械記録の保存・候補化・効果測定で止まる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps the extraction schema version at 2`。
- 失敗の筋: `--repo` の先に workflow が無いと 404 で抽出全体が止まり、レビュー・QA の JSON も出力できない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `a missing verify workflow does not stop the extraction`、`the missing workflow is marked not-found while others stay ok`、`a workflow fetch failure stays fatal`。
- 失敗の筋: workflow runs API の 1 クエリ 1000 件の打ち切りで古い push が静かに欠け、過去4週の分布が新しい PR に偏る。
  確かめ方: `scripts/tests/review-extract.test.sh` の `a day over the workflow run cap fails the extraction`。
- 失敗の筋: workflow run の並びやページの順序で出力が変わり、週次集計を再実行したときに結果がずれる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `same input produces byte-identical output` と `input ordering does not change the output`。

テストは先に書き、round 2 の実装で 16 件 FAIL を確かめてから実装した（red の証拠）。fixture は日・ページ対応の構造を保ち、reopen 履歴・フォーク・無効リンク・rapid B C B・2 分推定・未レビュー PR の各シナリオを足した。ラウンドサマリーに関わらない位置参照のテストは番号選択に直した。

## 実装者メモ（round 4）

対象 head: 6a2a30f72d0b84bef798acb83d97d3c16296c357

round 3 のレビュー（codex 1 件の must-fix・claude の approve と `[文書のずれ]` の nit 3 件）への対応。

### 変えたこと

- notify と verify の統合を状態機械に作り替えた。verify の run の連続判定を verify 単独の並びで行うと、notify にだけある sha の変化（C）をまたいで同じ sha（B）の run がまとめられ、B、C、B の最後の B が欠けていた。両方の記録を時系列で一本に辿り、creation head・notify・保持済みの verify 遷移からなる確定状態と sha の異なる run だけを遷移とするようにした。作成時の sha への push も、先行する notify が head を動かしていれば確定状態と異なるため残る。
- 重複排除に無効化の条件を足した。notify と verify の 2 件の記録の間に別の sha への notify があれば、同じ push の重複ではなくいったん離れて戻った別の push なので、対応付けない。
- `[文書のずれ]` の nit 3 件（round 3 の対象 head を署名付け替え後の sha に直す、実装者メモを手順 5 の形にする、round 3 の最終の失敗の筋を `##` の見出しにして確かめ方を書く）に対応した。

1. 詰まった箇所: fixture の PR 番号 150 が既存のシナリオで使われていて重複し、抽出全体が落ちた。採番の空きを確かめてから足すこと。同じ種類の must-fix が 2 round 続いたため、指摘された経路だけでなく統合の全経路に当てる決まりを先に決めた。
2. 曖昧だった文: codex の must-fix「通知で確認できる SHA の変化を verify 側の連続判定にも反映し」（round 3 レビュー、scripts/review-extract:613）。「連続判定」が verify の連なりのまとめだけを指すのか、重複排除の対応付けも含むのかが曖昧だった。
3. 仮定と解釈: 統合の全経路に当てる決まりとして「notify の実記録を正とし、verify の run は直前の確定状態（creation head・notify・保持済みの verify 遷移を時系列で辿ったもの）と sha の変わるものだけを遷移とする。notify と verify の 2 件の記録は、間に別の sha への notify が無いときだけ同じ push の重複と見なす」と決めた。この決まりは連続判定・作成時 sha の判定・重複排除の 3 経路すべてに一貫する。notify の記録は sha が同じでも実記録として残し、verify 側だけを確定状態との差分で絞る。
4. 足りなかった情報・検証手段: notify の synchronize が欠ける実データの頻度は分からず、重複排除の無効化が実データで効く場面は限られると見られる。round 4 の実装で過去4週を取り直したところ分布は変わらず（抽出は https://github.com/hatai/Pelway/issues/1027#issuecomment-7586081183 と同じ値）、実データにはこの筋の欠損は無かったと読める。
5. 改善案: `docs/agents/command-team-details.md` の週次ダイジェストの節に「push の時系列は notify と verify の両方の記録から確定状態方式で復元する。片方だけの記録を連なりでまとめない」と足す。

使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。

## 失敗の筋（round 4 の最終）

- 失敗の筋: verify の run をブランチ名と現在の状態だけで PR に結び付けると、reopen した PR・同じブランチを使う別 PR・フォークの同名ブランチの run が混ざり、push の時刻が歪むか静かに欠ける。
  確かめ方: `scripts/tests/review-extract.test.sh` の `attributes same-branch runs to the PR open at the run time using reopen history`、`attributes a run in the reopened gap to the then-open same-branch PR`、`drops runs outside every open window on a shared branch`、`drops a same-branch run whose head repository does not match the PR repo`、`ignores pull request links to a PR not yet open at the run time`。
- 失敗の筋: 作成時の head が分からないとき、最初の run を push と確定したり逆に捨てたりして、件数と待ち時間が両方向に歪む。作成直後 2 分以内の推定では、作成の 90 秒後に来た実際の push を opening の run と誤って落とす。
  確かめ方: `scripts/tests/review-extract.test.sh` の `uses the exact notify opened head to skip a late opening-head run`、`marks the first head opening-ambiguous when the creation head is unknown`、`does not treat a fast first push within two minutes as the opening run`。
- 失敗の筋: notify と verify の統合で、B、C、B の順に push すると最後の B が欠け、それに対する待ち時間が計算できない。verify 単独の連なりでまとめると notify にだけある sha の変化をまたいで欠け、1 件の notify が複数の遷移を消しても欠け、別の sha をはさむ重複排除でも欠ける。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps a push returning to an earlier head (B C B) with overlapping verify runs`、`excludes only the verify run overlapping the exact notify event`、`keeps rapid B C B pushes within the notify dedupe window`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to the creation head when a preceding notify moved the head`、`does not dedupe a verify run across an intervening notify with a different sha`。
- 失敗の筋: 抽出の対象が期間内のレビュー・QA に依存すると、期間内に作成・push された PR が行ごと欠け、待ち時間の母集団が歪み、観測不能・打ち切りの件数も数えられない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `includes a PR created in the range without reviews or QA`。
- 失敗の筋: 再レビューの投稿時刻を着手とするとレビュー作業時間が混ざり、「push → 再レビュー着手」の待ち時間を分離できない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `extracts review-request delegation comments tied to heads`、`ignores review-request-shaped comments by other authors or malformed bodies`。
- 失敗の筋: schema_version を上げると、抽出結果を読む `scripts/review-improvement` の `load_weeks` が週次機械記録の保存・候補化・効果測定で止まる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps the extraction schema version at 2`。
- 失敗の筋: `--repo` の先に workflow が無いと 404 で抽出全体が止まり、レビュー・QA の JSON も出力できない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `a missing verify workflow does not stop the extraction`、`the missing workflow is marked not-found while others stay ok`、`a workflow fetch failure stays fatal`。
- 失敗の筋: workflow runs API の 1 クエリ 1000 件の打ち切りで古い push が静かに欠け、過去4週の分布が新しい PR に偏る。
  確かめ方: `scripts/tests/review-extract.test.sh` の `a day over the workflow run cap fails the extraction`。
- 失敗の筋: workflow run の並びやページの順序で出力が変わり、週次集計を再実行したときに結果がずれる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `same input produces byte-identical output` と `input ordering does not change the output`。

テストは先に書き、round 3 の実装で 3 件 FAIL を確かめてから実装した（red の証拠）。

## 実装者メモ（round 5）

対象 head: 12f725865b8d057574465f9ce2b790cbbebe3a8b

round 4 のレビュー（claude 1 件のセキュリティ must-fix）への対応。round 4 以降のセキュリティ停止に一度当たったが、hatai の判断（2026-12-11、Issue #1027 のコメント）でレビュー案どおり直して続行することになった。

### 変えたこと

- notify の run を PR に結び付けるとき、表示名に加えて run の `head_repository.id` と PR の `head.repo.id` の一致を要求するようにした（synchronize と opened の両方）。このリポジトリは公開で fork を許しており、`pull_request` の workflow は `run-name` を含めて PR 側の定義で動くため、fork から `run-name` を `notify #<PR> synchronize` に書き換えた PR で正確な push 記録を偽装できた。照合は verify 側と同じ `same_repo` に揃え、モジュールの関数に出して共有した。id が欠ける run は確かめられないケースとして落とす。
- `[文書のずれ]` の nit 2 件（docstring を確定状態方式と無効化の条件に合わせる、PR 本文の試験件数を数え直す）に対応した。

1. 詰まった箇所: なし（指摘に筋書きと直し方が書かれており、そのまま当てた）。
2. 曖昧だった文: なし。
3. 仮定と解釈: id の欠ける notify の run は、round 4 の「確かめられないケースは誤帰属より落とす」の決まりに従い落とす。実データの notify の run には `head_repository` があるため、正規の経路に影響は無い。fork からの workflow run はそもそも Pelway の運用では起きないが、公開リポジトリでは外から開けるため入力として信用しない。
4. 足りなかった情報・検証手段: 初回の貢献者の承認待ちで止まっている fork の PR の run にも PR 側の `run-name` が付くかは未確認（レビューの「未確認」のとおり）。照合は id の一致だけに依存し、この挙動には寄らない。
5. 改善案: `docs/agents/command-team-details.md` に「外部入力を正確な記録として扱う経路は、送り元のリポジトリを照合する」と足す。

使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。

## 失敗の筋（round 5 の最終）

- 失敗の筋: notify の run を表示名だけで PR に結び付けると、fork から `run-name` を書き換えた PR で任意の PR の正確な push 記録・作成時の head・抽出対象を偽装でき、待ち時間の分布と週次ダイジェストの入力がエラーも印も無く変わる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `drops a notify run whose head repository does not match the PR repo` と `drops an opened notify run whose head repository does not match the PR repo`。
- 失敗の筋: verify の run をブランチ名と現在の状態だけで PR に結び付けると、reopen した PR・同じブランチを使う別 PR・フォークの同名ブランチの run が混ざり、push の時刻が歪むか静かに欠ける。
  確かめ方: `scripts/tests/review-extract.test.sh` の `attributes same-branch runs to the PR open at the run time using reopen history`、`attributes a run in the reopened gap to the then-open same-branch PR`、`drops runs outside every open window on a shared branch`、`drops a same-branch run whose head repository does not match the PR repo`、`ignores pull request links to a PR not yet open at the run time`。
- 失敗の筋: 作成時の head が分からないとき、最初の run を push と確定したり逆に捨てたりして、件数と待ち時間が両方向に歪む。作成直後 2 分以内の推定では、作成の 90 秒後に来た実際の push を opening の run と誤って落とす。
  確かめ方: `scripts/tests/review-extract.test.sh` の `uses the exact notify opened head to skip a late opening-head run`、`marks the first head opening-ambiguous when the creation head is unknown`、`does not treat a fast first push within two minutes as the opening run`。
- 失敗の筋: notify と verify の統合で、B、C、B の順に push すると最後の B が欠け、それに対する待ち時間が計算できない。verify 単独の連なりでまとめると notify にだけある sha の変化をまたいで欠け、1 件の notify が複数の遷移を消しても欠け、別の sha をはさむ重複排除でも欠ける。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps a push returning to an earlier head (B C B) with overlapping verify runs`、`excludes only the verify run overlapping the exact notify event`、`keeps rapid B C B pushes within the notify dedupe window`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to the creation head when a preceding notify moved the head`、`does not dedupe a verify run across an intervening notify with a different sha`。
- 失敗の筋: 抽出の対象が期間内のレビュー・QA に依存すると、期間内に作成・push された PR が行ごと欠け、待ち時間の母集団が歪み、観測不能・打ち切りの件数も数えられない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `includes a PR created in the range without reviews or QA`。
- 失敗の筋: 再レビューの投稿時刻を着手とするとレビュー作業時間が混ざり、「push → 再レビュー着手」の待ち時間を分離できない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `extracts review-request delegation comments tied to heads`、`ignores review-request-shaped comments by other authors or malformed bodies`。
- 失敗の筋: schema_version を上げると、抽出結果を読む `scripts/review-improvement` の `load_weeks` が週次機械記録の保存・候補化・効果測定で止まる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps the extraction schema version at 2`。
- 失敗の筋: `--repo` の先に workflow が無いと 404 で抽出全体が止まり、レビュー・QA の JSON も出力できない。
  確かめ方: `scripts/tests/review-extract.test.sh` の `a missing verify workflow does not stop the extraction`、`the missing workflow is marked not-found while others stay ok`、`a workflow fetch failure stays fatal`。
- 失敗の筋: workflow runs API の 1 クエリ 1000 件の打ち切りで古い push が静かに欠け、過去4週の分布が新しい PR に偏る。
  確かめ方: `scripts/tests/review-extract.test.sh` の `a day over the workflow run cap fails the extraction`。
- 失敗の筋: workflow run の並びやページの順序で出力が変わり、週次集計を再実行したときに結果がずれる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `same input produces byte-identical output` と `input ordering does not change the output`。

テストは先に書き、round 4 の実装で 2 件 FAIL（悪意の run が PR 153 に入る）を確かめてから実装した（red の証拠）。

## 失敗の筋の見直し（round 6）
round 5 のレビュー（claude run 7594217213、codex run 7596214093）で、次の 4 件が must-fix として残った。いずれも、入力の帰属を誤るか、実際にあった push を落とすと、待ち時間の分布と週次ダイジェストの入力が印の無いまま変わるという筋である。
- 同じリポジトリの別ブランチから来た notify の run を PR に結び付けていた。修正前の照合は表示名の PR 番号・repository ID・PR 作成より前の run の除外で、branch と開区間の照合が欠けていた。
- B、C、B の順に短時間で push したとき、notify の重複除外または verify だけの連なりの圧縮で最後の B を落としていた。
- notify で前の push が確定した後でも、verify の run だけで見えた遷移を「最初の push かどうか分からない」ものとして扱っていた。
- opened の notify で head repository が違う入力を落とす否定形の fixture がなく、round 5 のリポジトリ照合が opened 側でも外れたまま戻る可能性があった。

## 実装者メモ（round 6）
対象 head: 19983b72eaefa70f323919cbf7e790f92fd30f45
round 5 のレビューで残った 4 件と、親 PR #1097 の round 6 レビューで出た `[review-request]` 記録の整合性 must-fix への対応。親 PR #1097 は head `b07882a61ce9111f5f14508c0d3bbd687f64b531` に固定し、この修正は split-plan と 2026-12-11 の hatai の判断に従って子ブランチへ積んだ。
### 変えたこと
- notify の run を PR に結び付ける条件を、ブランチ名・`head_repository.id`・その時刻に開いていた PR の 3 つが一意にそろう場合に限定した。開いていた PR が複数ある場合や 1 件もない場合は、その run を落とす。synchronize と opened の両方で同じ判定を使う。
- notify と verify の run を時刻順に 1 本へ並べてから、push の遷移と重複を判定するようにした。verify だけの連なりで圧縮せず、間に別の head がある run は重複と見なさない。これにより B、C、B の順に戻った push の最後の B を残す。
- 遷移の判定で「その時点までに head が分かっていたか」を保持するようにした。notify で前の push が確定している場合、その後に verify の run だけで見えた遷移を `opening_ambiguous` にしない。作成時の head が分からない最初の遷移は、従来どおり `opening_ambiguous` にする。
- 同じリポジトリの別ブランチ、close 後、reopen の隙間、head repository の違う opened、短時間の B・C・B、verify だけで前の head へ戻る入力の fixture を足した。
- `[review-request]` の委託記録は `pelway-dev[bot]` の Bot コメントで未編集のものだけに限り、先頭行全体が定型に一致するものだけを採用するようにした。編集済み・自由文付き・Bot でない入力を fixture で落とす。
1. 詰まった箇所: `mise run verify` が `.agents/skills/verify-pelway` の試験で失敗した。原因はこの環境の `/tmp` の所有者が `nobody` で、`verify-run` のディレクトリ所有者の検査が一時ディレクトリを拒否したことである。実装差分とは無関係に親 head でも同じ失敗が出たため、worktree 内のユーザー所有ディレクトリを `TMPDIR` に指定して再実行し、exit 0 を確かめた。`agent-gh` の積層ブランチ用 `gh-merge-base` は、共通 `.git/config` が読み取り専用で恒久設定にできなかった。`scripts/agent-gh` が Git push と同じ設定範囲として扱う `GIT_CONFIG_PARAMETERS` に、この push に限って `branch.agent/1027-review-wait-metrics-attribution.gh-merge-base=agent/1027-review-wait-metrics` を渡し、push 時の一時フックは外さずに通した。
2. 曖昧だった文: なし。
3. 仮定と解釈: notify の run で opened の記録も synchronize の記録も、同じブランチを使う PR が時刻上複数ある場合は一意に帰属できない入力として落とす。正確な記録を増やすより、誤った記録を入れないことを優先する。verify の run について、round 5 の必須修正は notify の帰属と遷移の判定に限られると読んだため、verify の `pull_requests[].number` 経路に `head_repository` 照合を追加する Claude の nit はこの子 PR の必須範囲に入れなかった。委託記録は運用上 1 行目だけを機械形式として扱うため、1 行目全体の一致で採否を決め、2 行目以降の有無では落とさない。
4. 足りなかった情報・検証手段: `red-check` で重ねる試験ファイルを `--keep` に指定しないと、親実装ではなく親時点の試験を実行するだけになることを最初見落とした。正しく `scripts/tests/review-extract.test.sh` を重ねると、親 head で 11 件の異なる回帰試験が失敗した。出力の `FAIL` は 22 行だが、この試験は終了時に失敗名をもう一度一覧するため、同じ 11 件が 2 回ずつ出たものである。round 6 の委託記録では、編集済み・自由文付き・Bot でない fixture を足した時点で、実装前に同じ 2 件の check が落ちることを確かめた。
5. 改善案: `scripts/red-check` を使う検証記録では、重ねたファイルと重ねなかったファイルをコマンドと一緒に書く。積層ブランチでは `gh-merge-base` をどう設定したかを、恒久設定か一時設定かも含めて実装者メモに残す。
親 PR #1097 の codex approve に残った `[文書のずれ]` 3 件は、hatai の未編集の決定（https://github.com/hatai/Pelway/issues/1027#issuecomment-7621873592 ）で子 PR の基準へ移した。skill `implement-issue` 手順 9 の既定（親 PR で直して再レビュー）からの逸脱は、親 PR の head を固定したまま進め、この子 PR で説明文と実装の対応をそろえる範囲に限る。
`scripts/review-extract` 冒頭の通知帰属は、この子 PR の実装どおり branch・repository・open 区間の一意な組にそろえた。B/C/B と `opening_ambiguous` の説明は、子 PR の round 1 レビューで不足が分かり、作業 round 7 で実装どおりに更新した。
`scripts/review-extract` 冒頭の 404 の説明は失敗文の `404` / `Not Found` 判定にそろえ、round 5 の失敗の筋の確かめ方は opened の否定 fixture `drops an opened notify run whose head repository does not match the PR repo` も明示した。
使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。

## 失敗の筋（round 6 の最終）
- 失敗の筋: notify の run をブランチ名や表示名だけで PR に結び付けると、同じリポジトリの別ブランチ・close 後・reopen の隙間の run が混ざり、実際には別 PR か無効な入力の push 時刻がこの PR の待ち時間に入る。
  確かめ方: `scripts/tests/review-extract.test.sh` の `drops a notify run for a same-branch PR that was not open then`、`drops a notify run after its PR closed`、`drops an opened notify run from another branch in the same repository`、`drops a synchronize notify run from another branch in the same repository`。
- 失敗の筋: opened の notify で head repository を照合しないと、fork から `run-name` を書き換えた入力が PR 作成時の head を偽装し、最初の push の区別と待ち時間の起点が変わる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `drops an opened notify run whose head repository does not match the PR repo`。
- 失敗の筋: notify と verify の統合で別の head をはさむ run を重複と見なすと、B、C、B の順に push した最後の B や verify だけで前の head へ戻る push が静かに欠け、その push に対する再レビュー待ち時間が観測不能になる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps rapid B C B pushes within the notify dedupe window`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to an earlier head (B C B) with overlapping verify runs`。
- 失敗の筋: notify で前の push が確定した後の遷移まで `opening_ambiguous` にすると、実際には観測できた push が分布から外れ、母数と中央値・p95 が小さく歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps a verify-only transition after a confirmed notify push without opening ambiguity`。
- 失敗の筋: 編集済みや自由文付きの `[review-request]` を採用すると、編集後に書き換えられた head が投稿時刻に結び付き、push→再レビュー着手の待ち時間が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `extracts review-request delegation comments tied to heads`、`ignores review-request-shaped comments by other authors or malformed bodies`。
テストは先に書き、`scripts/red-check agent/1027-review-wait-metrics --keep scripts/tests/review-extract.test.sh -- bash scripts/tests/review-extract.test.sh` で親 head の実装に対して round 5 時点は 11 件、round 6 の委託記録を含む最終形では 13 件の異なる回帰試験が失敗することを確かめてから実装した（red の証拠）。委託記録の fixture も先に足し、編集済み・自由文付き・Bot でない入力のそれぞれで実装前の失敗を確かめた。修正後は同じ試験ファイルの 89 件の check が exit 0 で通った。

## 過去4週の再照合（round 6 の最終）
最終記録は Issue #1027 のコメント（https://github.com/hatai/Pelway/issues/1027#issuecomment-7618514926 ）に投稿した。対象は UTC 2026-11-12〜2026-12-09（両端を含む 28 日分）で、コマンドは `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16`、exit 0・stderr 空だった。
`review_requests` は厳密化前の 1341 件から 1236 件に減り、作成→初回レビュー着手は n=198・中央値 10.8 分・p95 1421.3 分、push→再レビュー着手は n=532・中央値 8.4 分・p95 84.8 分だった。
期間内作成 PR 435 件のうち委託記録の無いものは 237 件（記録開始前 82 件、開始後 155 件）。期間内 push 2301 件のうち分布に入ったのは 532 件、委託記録の無いものは 1463 件（5 分以内に次の push で置き換わったものを 660 件含む）、`opening_ambiguous` は 306 件だった。
push イベント集合は round 5・round 6 の修正前の最終照合と同じ 2301 件で、ソース内訳は notify 494 件・verify 1807 件。分布の変化は `[review-request]` の厳密化によるもので、2026-12-09 終了時点で未委託の区間は右側打ち切りである。

## 失敗の筋の見直し（round 7）
- 失敗の筋: 出力対象の PR と帰属判定に使う PR を同じ集合にすると、集計開始前に閉じた同じ repo・branch の PR の開区間を見落とし、期間内に残る PR の opened・synchronize を一意な通知と誤判定する。最初の verify が確定済みの head と同じ扱いで消えたり、開いた時点が不明なのに `opening_ambiguous` が付かなくなったりする。
  確かめ方: `scripts/tests/review-extract.test.sh` の `drops opened and synchronize notify events overlapping a pre-range closed same-branch PR` と `keeps the first in-period verify opening-ambiguous when overlapping notify is ambiguous`。
- 失敗の筋: 通知の重複排除の fixture を通知より後の verify だけにすると、同じ head の候補が通知の前後に両方ある順序を確かめられず、B・C・B の最後の B を落とす、または最初の B と二重に数える回帰を見逃す。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps rapid B C B pushes within the notify dedupe window`。
- 失敗の筋: `[review-request]` の fixture を 1 行だけにすると、先頭行が完全一致すれば本文の続きがあっても採用する契約を確かめられず、抽出器を本文全体の一致に変えたときに正規の委託記録が欠ける。
  確かめ方: `scripts/tests/review-extract.test.sh` の `extracts review-request delegation comments tied to heads` と `ignores review-request-shaped comments by other authors or malformed bodies`。
## 失敗の筋（round 7 の最終）
- 失敗の筋: 出力対象の PR と帰属判定に使う PR を同じ集合にすると、集計開始前に閉じた同じ repo・branch の PR の開区間を見落とし、期間内に残る PR の opened・synchronize を一意な通知と誤判定する。最初の verify が確定済みの head と同じ扱いで消えたり、開いた時点が不明なのに `opening_ambiguous` が付かなくなったりする。
  確かめ方: `scripts/tests/review-extract.test.sh` の `drops opened and synchronize notify events overlapping a pre-range closed same-branch PR` と `keeps the first in-period verify opening-ambiguous when overlapping notify is ambiguous`。
- 失敗の筋: 通知の重複排除で同じ head の verify が通知の前後に両方ある順序を確かめないと、B・C・B の最後の B を落とす、または最初の B と二重に数える回帰を見逃す。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps rapid B C B pushes within the notify dedupe window`。
- 失敗の筋: `[review-request]` の先頭行だけを機械形式とする契約を確かめないと、本文全体の一致に変えたときに正規の委託記録が欠け、push→再レビュー着手の待ち時間が観測不能になる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `extracts review-request delegation comments tied to heads` と `ignores review-request-shaped comments by other authors or malformed bodies`。
テストは先に書き、round 7 の fixture を足して実装を変える前に実行した `bash scripts/tests/review-extract.test.sh` は exit 1 で、2 件の異なる check（pre-range closed PR の opened/synchronize と、最初の verify の `opening_ambiguous`）が失敗した。出力の `FAIL` は 4 行だが、この試験は終了時に失敗名をもう一度一覧するため、同じ 2 件が 2 回ずつ出たものである。修正後は同じ試験ファイルの 90 件の check（`grep -cE '^ok   '` の行数）が exit 0 で通った。
## 過去4週の再照合（round 7 の帰属文脈分離後）
対象は UTC 2026-11-12〜2026-12-09（両端を含む 28 日分）で、コマンドは `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16`。round 7 の抽出器（SHA-256 `dd2f7e7c6bc8e10408a44db04d1d7b19868c8c53460ed7d97eae7c134b8a105f`）で exit 0・stderr 空、出力 JSON は schema version 2・438 件の PR 行・SHA-256 `710dfc757ed63c54da2d8b9c5b7cb71f4acf7c93947c01fa824f9eb80720f9d0` だった。
集計の定義は round 3・round 6 と同じで、PR 作成→初回レビュー着手は n=198・中央値 10.8 分・p95 1421.3 分、push→再レビュー着手は n=532・中央値 8.4 分・p95 84.8 分だった。期間内作成 PR 435 件のうち委託記録の無いものは 237 件（記録開始前 82 件、開始後 155 件）、期間内 push 2301 件のうち分布に入ったのは 532 件、委託記録の無いものは 1463 件（5 分以内に次の push で置き換わったものを 660 件含む）、`opening_ambiguous` は 306 件、ソース内訳は notify 494 件・verify 1807 件だった。
これらは round 6 の最終記録と同じで、round 7 の出力対象と帰属文脈の分離は、過去4週の分布・`opening_ambiguous` 件数・push イベントの件数とソース内訳を変えなかった。期間内の `[review-request]` は 1209 件だった。round 6 の記録の 1236 件は期間外を含む当時の抽出済み件数で、今回の抽出では期間外を含む総数は 1237 件である。
最終記録は Issue #1027 のコメント（https://github.com/hatai/Pelway/issues/1027#issuecomment-7643945821 ）に投稿した。
## 実装者メモ（round 7）
対象 head: 3632a79da4e3ead0ea0c2c146013c036e8e84f36
1. 詰まった箇所: 手順 4: red の確認は fixture を足した時点でできたが、失敗の筋の見直しをコード着手前に書かず後から補った。終了時の失敗一覧で同じ check が 2 度出る出力を、一時的に 4 件の失敗と読み違えた。
2. 曖昧だった文: 「過去4週分で、PR 作成→初回レビューと push→再レビュー着手の分布（中央値・p95）が算出され、本 Issue に記録される」（Issue #1027 の「受け入れ条件」）
3. 仮定と解釈: 抽出結果に影響する修正 round でも、その round の抽出器で再計測すると解釈した。最終 round だけ再計測する解釈は、帰属文脈の修正が分布を変えるかをレビューで確かめられないため選ばなかった。
4. 足りなかった情報・検証手段: round 6 の集計スクリプトが残っていなかったため、round 3・round 6 の Issue コメントの定義から一時集計スクリプト `/tmp/aggregate-review-round7.py` を作り、n=198/532・435・2301・306 の一致で定義を確かめた。
5. 改善案: `.agents/skills/write-issue/SKILL.md` の「受け入れ条件の書き方」に「抽出器や集計の修正では、どの round の出力で再測定するかを書く」を足す。
使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。
## 失敗の筋の見直し（round 8）
round 2 のレビュー（codex run 7644032482）で、同じ秒に記録された notify と verify の並び順で 2 回の push が 4 回と数えられる must-fix が残った。GitHub の workflow run の時刻は秒単位で、同じ push の notify と verify が同じ秒に並ぶ実例（PR #1106）がある。秒が同じレコードの順序は観測できないのに、notify を verify より先に置く決め打ちの並びが、別 push の notify を同じ pushの verify の前に割り込ませ、双方の重複判定を「間に別 head がある」と阻害していた。
- 失敗の筋: 同じ秒に並んだ別 push の notify が、同じ pushの verify を重複判定から外し、1 回の push が notify と verify の 2 件に二重計上される。push 件数と分布の母数が増え、待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `does not double count pushes when cross-head evidence shares one second`。
- 失敗の筋（不変の確認）: 厳密に時刻の離れた B・C・B の最後の B は、間の記録が確実に「間にある」と言えるため従来どおり残る。秒の一致する記録だけが「間にある」と言えない扱いになる。
  確かめ方: 既存の `keeps rapid B C B pushes within the notify dedupe window`、`does not dedupe a verify run across an intervening notify with a different sha`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between` が変わらず通ること。
## 失敗の筋（round 8 の最終）
- 失敗の筋: 秒が同じ notify と verify の順序を種類で決め打ちすると、別 push の notify が同じ pushの verify の前に割り込み、2 回の push が 4 件のイベントに二重計上される。push 件数と分布の母数が増え、待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `does not double count pushes when cross-head evidence shares one second` と `keeps both exact notify pushes without inferred duplicates when cross-head records share one second`。
- 失敗の筋: 重複判定の「間にある記録」を厳密な時刻で確かめないと、順序の確かめられない記録まで証拠に使い、同じ push の重複を残すか別 push を落とすかが入力の秒の丸めで揺れる。
  確かめ方: 既存の `keeps rapid B C B pushes within the notify dedupe window`、`does not dedupe a verify run across an intervening notify with a different sha`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。
テストは先に書き、round 8 の fixture を足して実装を変える前に実行した `bash scripts/tests/review-extract.test.sh` は exit 1 で、新規の 2 件（`does not double count pushes when cross-head evidence shares one second` と `keeps both exact notify pushes without inferred duplicates when cross-head records share one second`）だけが失敗した。既存の 90 件は変わらず通っていた。修正後は 92 件の check（`grep -cE '^ok   '` の行数）が exit 0 で通った。
round 8 の実装では、GitHub の workflow run の時刻が秒単位で同じ秒の順序が観測できないことを契約として定めた。重複判定で「間にある」と数えるのは、時刻が厳密に両端の間にある別 head の記録だけに限り、どちらかの端と同じ秒の記録は阻害しない。この扱いは main の厳密な時刻比較と同じ方向で、1 秒でも離れていれば B・C・B の最後の B は残り、証拠が両端と同じ秒に潰れる並びだけは同じ push の重複と区別できないものとして重複排除を選ぶ。遷移の走査の並び自体は変えず、重複判定の阻害の判定だけを厳密な時刻に変えた。
## 過去4週の再照合（round 8 の同時刻の重複判定の修正後）
対象は UTC 2026-11-12〜2026-12-09（両端を含む 28 日分）で、コマンドは `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16`。round 8 の抽出器（SHA-256 `5cd4cab7ca2033c8723f9df5e6af3e2935dc2169dd95c88a52c520aecf40e265`）で exit 0・stderr 空だった。
出力 JSON は round 7 の出力とバイト単位で一致し（SHA-256 `710dfc757ed63c54da2d8b9c5b7cb71f4acf7c93947c01fa824f9eb80720f9d0`、11,939,559 bytes、schema version 2・438 件の PR 行）、集計も PR 作成→初回レビュー着手 n=198・中央値 10.8 分・p95 1421.3 分、push→再レビュー着手 n=532・中央値 8.4 分・p95 84.8 分、期間内 push 2301 件（notify 494・verify 1807）、`opening_ambiguous` 306 件とすべて同じだった。
出力のバイト一致が示すのは、この期間では round 8 の厳密化が出力を変えなかったことだけで、分布・件数・ソース内訳は変わらなかった。条件に当たる並びが実データに無かったかどうかは、この照合だけでは確かめられない（除かれた run は出力に残らないため）。fixture #159 が確かめる時刻の組み合わせは、別 head の B の verify と C の notify が同じ秒に並び、同じ head の notify と verify はそれぞれ 1 秒差の並びである。PR #1106 の実例（同じ head の notify と verify が同じ秒）は両端が同じ秒で厳密な間が空になる並びで、fixture #159 の組み合わせとは別である。
## 実装者メモ（round 8）
対象 head: a9bb1270b2ebed5600c0b6e50b2dcec508b5d728
1. 詰まった箇所: 手順 4: fixture を足した最初の red 確認で全 check が FAIL した。timeline の既定生成が `range(122, 159)`、reviews/comments の既定生成も 158 までで、PR159 の分が無く抽出自体が落ちていた。新規 check だけの赤にするため、既定生成を広げてから red を取り直した。
2. 詰まった箇所: 手順 6: 構文確認のため作業ツリーで `python3 -m py_compile` を実行し、`scripts/__pycache__`（gitignore の対象外）が verify の印の木に混入して push がゲートに止められた。verify を clean な木でやり直した。構文確認は作業ツリーを汚さない方法で行うべきだった。
3. 曖昧だった文: 「区別できる B→C→B の最後の B を残す」（round 2 レビューの must-fix）
4. 仮定と解釈: 「区別できる」を、介在する証拠の時刻が重複判定の両端と同じ秒に潰れない並びと解釈した。同じ秒に潰れる並びは順序を確かめられず、同じ push の重複と区別できないため重複排除を選ぶ。この方向は main の厳密な時刻比較と同じで、レビューが求める二重計上の解消と矛盾しない。
5. 足りなかった情報・検証手段: PR 本文の round 7 の記録の「92 件の check」が実測（90 件＋終了マーカー行）と食い違っていた。round 8 では `grep -cE '^ok   '` の行数で数えて記録し、PR 本文の記述も直した。
6. 改善案: `scripts/tests/review-extract.test.sh` の終了行に check 件数を出し、件数の写し間違いを防ぐ。
使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。
## 失敗の筋の見直し（round 9）
round 3 のレビュー（codex run 7645171937）で、重複として除かれる verify が走査の中で状態を動かし、後続の遷移を消す must-fix が残った。round 8 は重複判定の阻害だけを厳密な時刻に変え、遷移の走査の並びを変えなかったため、同じ秒の並びで notify より後に置かれた verify が確定状態を戻し、本物の戻り push の verify が同じ head の連続として走査の段階で捨てられていた。重複判定はその後に動くため、除く時点では後続の遷移はすでに失われている。
- 失敗の筋: 同じ秒の並びで別 push の notify より後に置かれた verify が確定状態を古い head に戻すと、B に戻る本物の push の verify が同じ head の連続として走査で捨てられ、重複判定で古い verify を除いた後には B・C の notify だけが残る。C の notify が最初の B と最後の B の厳密な間にあっても最後の push が消え、push 件数と分布の母数が減り、待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の fixture #160（B の notify が 10:00:00、B の verify と C の notify が 10:00:01、B に戻る push の verify が 10:01:00 で、戻る push の notify と C の verify は無い）で、B・C の notify と最後の B の verify の 3 件が残ること。
- 失敗の筋（不変の確認）: 同じ push の notify と verify が同じ秒に並んでも二重計上しない round 8 の契約と、厳密に時刻の離れた B・C・B の最後の B が残る契約は変わらない。
  確かめ方: round 8 の `does not double count pushes when cross-head evidence shares one second` と `keeps both exact notify pushes without inferred duplicates when cross-head records share one second`、既存の `keeps rapid B C B pushes within the notify dedupe window`・`does not dedupe a verify run across an intervening notify with a different sha`・`keeps a verify-only push back to an earlier head when notify shows a sha change in between`・`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。
## 失敗の筋（round 9 の最終）
- 失敗の筋: 重複として除く verify を走査に残すと、同じ秒の並びで確定状態を古い head に戻し、後続の本物の遷移が同じ head の連続として捨てられる。C の notify が最初の B と最後の B の厳密な間にあっても最後の push が消え、push 件数と分布の母数が減り、待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps the final return-to-B verify when the same-second echo is dropped` と `emits the surviving return-to-B push as a verify transition`。
- 失敗の筋: 重複判定を遷移の走査より先にレコードどうしの関係だけで行わないと、重複の除き方が走査の出力に依存し、走査が重複で汚れた状態を前提に判定することになる。
  確かめ方: round 8 の `does not double count pushes when cross-head evidence shares one second` と `keeps both exact notify pushes without inferred duplicates when cross-head records share one second`、既存の `keeps rapid B C B pushes within the notify dedupe window`、`does not dedupe a verify run across an intervening notify with a different sha`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。
テストは先に書き、round 9 の fixture #160 を足して実装を変える前に実行した `bash scripts/tests/review-extract.test.sh` は exit 1 で、新規の 2 件（`keeps the final return-to-B verify when the same-second echo is dropped` と `emits the surviving return-to-B push as a verify transition`）だけが失敗した。既存の 92 件は変わらず通っていた。修正後は 94 件の check（`grep -cE '^ok   '` の行数）が exit 0 で通った。
round 9 の実装では、重複の判定を遷移の走査より前に移し、レコードどうしの関係（同じ head の notify が 5 分以内にあり、両端の厳密な間に別 head の記録が無い）だけで重複を決める構造に直した。重複と判定した verify は走査の入力から外し、遷移にも確定状態の更新にも使わない。同じ秒の厳密な扱い（両端と同じ秒の記録は阻害に使わない）は round 8 のまま変えていない。round 8 の「1 件の notify が落とす遷移は 5 分以内で最も近い 1 件まで」という上限は外し、走査前の除外で同じ push の重複を全部外す方が verify が notify より先に着く並びの二重計上を防げるため、上限の無い除外に変えた。
（round 10 での訂正: この段落と実装者メモの項目 2 は当初「上限は出力に効かず」と書いていたが、verify が notify の前後に 1 件ずつあり別 head の verify で時刻上区切られる入力では上限の有無で出力が変わる（fixture #161）。実データの過去4週の再照合で出力が変わらなかったのは事実だが、上限が出力に効かないという一般の説明は誤りで、round 4 のレビューで指摘されて round 10 で上限に相当する絞り込みを戻した。）
## 過去4週の再照合（round 9 の重複判定の前移後）
対象は UTC 2026-11-12〜2026-12-09（両端を含む 28 日分）で、コマンドは `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16`。round 9 の抽出器（SHA-256 `b25e71feac2ff8c693ad36bbf69b6a95f5b1310934e7915e430d00d6d740995a`）で exit 0・stderr 空だった。
出力 JSON は round 8・round 7 の出力とバイト単位で一致し（SHA-256 `710dfc757ed63c54da2d8b9c5b7cb71f4acf7c93947c01fa824f9eb80720f9d0`、11,939,559 bytes、schema version 2・438 件の PR 行）、集計の値は round 8 の記録と同じである。出力のバイト一致が示すのは、この期間では round 9 の重複判定の前移が出力を変えなかったことだけで、条件に当たる並びが実データに無かったかどうかはこの照合だけでは確かめられない（除かれた run は出力に残らないため）。
## 実装者メモ（round 9）
対象 head: fabd57bf5d8648c0afe7ddc992ef2da572c0a58c
1. 曖昧だった文: 「重複として除く verify が後続の遷移を消さないようにし」（round 3 レビューの must-fix）
2. 仮定と解釈: 重複判定を走査の前にレコードどうしの関係だけで行い、重複を走査の入力から外す構造に直すと解釈した。走査後の重複判定では確定状態への更新を取り消せないため。round 8 の「1 件の notify が落とすのは最も近い 1 件まで」という上限は、走査前の除外では同じ push の重複を全部外す方が二重計上を防げると判断して外した。（round 10 での訂正: 「上限は出力に効かず」という当初の説明は誤りで、verify が notify の前後に 1 件ずつあり別 head の verify で時刻上区切られる入力では上限の有無で出力が変わる。round 4 のレビューの指摘どおり、round 10 で上限に相当する絞り込みを戻した。）
3. 詰まった箇所: 手順 6: round 8 の実装者メモの教訓どおり、構文確認を `python3 -m py_compile` ではなく `ast.parse` で行い、作業ツリーに `scripts/__pycache__` を作らなかった。verify の印の木の汚染は再発しなかった。
4. 足りなかった情報・検証手段: 実例（PR #1106）から fixture を写すとき、どの記録どうしが同じ秒かという時刻の組み合わせを確かめず、別の組み合わせの fixture を実例への対応と誤って記述した（round 3 レビューの nit）。
5. 改善案: fixture を実例から写すときは、時刻の組み合わせ（どの記録どうしが同じ秒で、どの組が何秒差か）を fixture の近くにコメントで書き、実例との対応を確かめられるようにする。
使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。
## 失敗の筋の見直し（round 10）
round 4 のレビュー（codex run 7645755239）で、1 件の notify が別 head の verify で時刻上区切られた 2 件の verify を両方消す must-fix が出た。round 9 で「1 件の notify が落とす遷移は最も近い 1 件まで」という上限を外したとき、同じ push の重複を全部外すことだけを見て、別 head の証拠で区切られた 2 回の遷移に同じ notify を割り当てる筋を見落とした。verify が notify より前にも後にもある並びでは、個別の対では阻害が無くても、2 件の verify の間には別 head の証拠が厳密な間にありうる。
- 失敗の筋: 作成時の head が A で、verify が B・C・B と 1 秒以上離れて並び、唯一の synchronize notify が B のもの 1 件だけのとき、C の verify は 2 件の B の厳密な間にあるが、各 B を notify と個別に比べると C は notify と同じ秒で阻害にならない。両方の B を重複と判定すると、B に戻る最後の push が消え、push 件数と分布の母数が減り、待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の fixture #161（B の verify が 10:00:59、C の verifyと B の notify が 10:01:00、B に戻る push の verify が 10:01:02）で、B の notify・C の verify・最後の B の verify の 3 件が残ること。
- 失敗の筋（不変の確認）: 同じ push の notify と verify が同じ秒に並んでも二重計上しない round 8 の契約、重複判定を走査の前にレコードどうしの関係だけで行う round 9 の構造、証拠が両端と同じ秒に潰れる並びを同じ push とみなす扱いは変わらない。
  確かめ方: 同じ push・同じ秒の確認は fixture #162 の `drops a verify run sharing one second with the same push notify`、round 8・round 9 の check（`does not double count pushes when cross-head evidence shares one second`、`keeps the final return-to-B verify when the same-second echo is dropped` など）と、既存の `keeps rapid B C B pushes within the notify dedupe window`・`does not dedupe a verify run across an intervening notify with a different sha`・`keeps a verify-only push back to an earlier head when notify shows a sha change in between`・`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。
## 失敗の筋（round 10 の最終）
- 失敗の筋: 1 件の notify が別 head の記録で時刻上区切られた 2 件の verify を両方重複と判定すると、B に戻る最後の push が消え、push 件数と分布の母数が減り、待ち時間の中央値・p95 が静かに歪む。個別の対では別 head の証拠が notify と同じ秒に潰れて阻害にならなくても、2 件の verify の間では厳密な間に入りうる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps the final return-to-B verify when one notify faces two time-separated verifies` と `emits the time-separated return-to-B push as a verify transition`。
- 失敗の筋（不変の確認）: 1 件の notify が落とせるのは 1 回の push 分だけという絞り込みを戻しても、同じ push の重複は全部外れないと verify が notify より先に着く並びで二重計上する。最も近い候補と区切られていない候補も重複に含める必要がある。
  確かめ方: round 8・round 9 の check（`does not double count pushes when cross-head evidence shares one second`、`keeps both exact notify pushes without inferred duplicates when cross-head records share one second`、`keeps the final return-to-B verify when the same-second echo is dropped`、`emits the surviving return-to-B push as a verify transition`）と、既存の `keeps rapid B C B pushes within the notify dedupe window`、`does not dedupe a verify run across an intervening notify with a different sha`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。
テストは先に書き、round 10 の fixture #161 を足して実装を変える前に実行した `bash scripts/tests/review-extract.test.sh` は exit 1 で、新規の 2 件（`keeps the final return-to-B verify when one notify faces two time-separated verifies` と `emits the time-separated return-to-B push as a verify transition`）だけが失敗した。既存の 94 件は変わらず通っていた。修正後は 96 件の check（`grep -cE '^ok   '` の行数）が exit 0 で通った。
round 10 の実装では、重複判定を notify ごとに行い、候補（同じ head で 5 分以内・両端の厳密な間に別 head の記録が無い verify）のうち最も近い 1 件を選び、それと別 head の記録で時刻上区切られていない候補だけを重複とする構造に変えた。最も近い候補との厳密な間に別 head の記録がある候補は、いったん離れて戻った別の push の記録として残る。候補どうしの区切りは両端と同じ秒に潰れた記録では阻害されないという個別の対の規則とは独立に確かめる。同じ push の重複を全部外す性質は保ち、verify が notify より先に着く並びの二重計上は防がれる。走査前にレコードどうしの関係だけで判定する round 9 の構造と、同じ秒の厳密な扱いは変えていない。
## 過去4週の再照合（round 10 の notify ごとの絞り込み後）
対象は UTC 2026-11-12〜2026-12-09（両端を含む 28 日分）で、コマンドは `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16`。round 10 の抽出器（SHA-256 `4f13854ba778b2e7b18df433f535e351e313e298dbcf9bd4ddccb9dc258f5417`）で exit 0・stderr 空だった。
出力 JSON は round 9・round 8・round 7 の出力とバイト単位で一致し（SHA-256 `710dfc757ed63c54da2d8b9c5b7cb71f4acf7c93947c01fa824f9eb80720f9d0`、11,939,559 bytes、schema version 2・438 件の PR 行）、集計の値は round 8 の記録と同じである。出力のバイト一致が示すのは、この期間では round 10 の notify ごとの絞り込みが出力を変えなかったことだけで、条件に当たる並びが実データに無かったかどうかはこの照合だけでは確かめられない（除かれた run は出力に残らないため）。
## 実装者メモ（round 10）
対象 head: 8503551f301fa770619d5bf4140af0722493c5d4
1. 曖昧だった文: 「重複は走査前に除きつつ、別 head の verify で時刻上区切られた 2 回の遷移に同じ notify を割り当てないようにしてください」（round 4 レビューの must-fix）
2. 仮定と解釈: 1 件の notify が落とせるのは 1 回の push 分だけと解釈し、notify ごとに最も近い候補を 1 件選び、それと別 head の記録で時刻上区切られていない候補だけを重複とする構造にした。時刻差の同じ候補が複数あるときは早い方を選ぶ。（round 11 での訂正: 当初「この順序は観測できない同じ秒の組でしか効かず、fixture で確かめる筋には影響しない」と書いたが誤りで、notify の 1 秒前と 1 秒後の候補も同じ時刻差であり、その間に別 head があれば早い方を選ぶことで残る verify が変わる。）round 4 レビューの nit が挙げた fixture #155 は同じ head の notify と verify が同じ秒の fixture ではなかった（notify が 10:00:02、verify が 10:02:00）ため、指摘のとおりには書き分けず、同じ秒の組み合わせを確かめる fixture #162 を新たに足して根拠にした。
3. 詰まった箇所: 手順 6: round 9 の記録にあった `/tmp` の所有者問題を失念して `TMPDIR` なしで verify を走らせ、verify-pelway 自身のテスト（`make_run_dir`・`locks_dir_ready`）が環境起因で失敗した。`/dev/shm/pv` は one-shot のコマンド実行の間でマウント名前空間が分かれて消えるため、同じシェルセッション内で作成と実行を行う必要があった。
4. 詰まった箇所: 手順 6: verify の実行中にテストファイルを編集し、ツリーが確定する前に verify を始めてしまった。編集をすべて終えてから verify を始めるべきだった。
5. 改善案: verify はツリーの編集をすべて終えてから開始し、実行中はツリーに触らない。環境依存の失敗とその回避（`TMPDIR` の指定）は round 9 の PR 本文に書かれていたので、開始前に直前の round の記録を読み直す。
使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。
## 失敗の筋の見直し（round 11）
round 5 のレビュー（codex run 7646594525）で、notify と同じ秒の verify が最寄り候補になると、前後の時刻で区別できる verify が両方重複に吸収される must-fix が出た。round 10 は最も近い候補を軸に「その候補と区切られていない候補」を重複に含めたが、軸との区切りだけを見ると、軸の前後でそれぞれ軸とは区切られていなくても、前後どうしが別 head の記録で厳密に区切られる組が生まれうる。重複に含める集合の内部で、別 head を厳密に挟む組を見ていなかった。
- 失敗の筋: fixture #161 の並びに notify と同じ秒の B の verify を足すと、その verify が最寄り候補になり、C の verifyは最寄り候補と同じ秒で阻害にならないため、前後の B の verify が両方除外される。3 件の B の verify がすべて消え、時刻で区別できる B の push が 1 件欠け、push 件数と分布の母数が減り、待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の fixture #163（B の verify が 10:00:59、C の verify・B の notify・B の verify が 10:01:00、B に戻る push の verify が 10:01:02）で、B の notify・C の verify・最後の B の verify の 3 件が残ること。
- 失敗の筋（不変の確認）: 1 件の notify が落とせるのは 1 回の push 分だけという絞り込みと、同じ push の重複は全部外れること（verify が notify より先に着く並びの二重計上を防ぐ）は変わらない。
  確かめ方: fixture #159〜#162 の check と、既存の `keeps rapid B C B pushes within the notify dedupe window`・`does not dedupe a verify run across an intervening notify with a different sha`・`keeps a verify-only push back to an earlier head when notify shows a sha change in between`・`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。

## 失敗の筋（round 11 の最終）
- 失敗の筋: 重複の集合の内部で別 head の記録を厳密に挟む組を同時に除外すると、時刻で区別できる往復の push が消え、push 件数と分布の母数が減り、待ち時間の中央値・p95 が静かに歪む。notify と同じ秒の verify が最寄り候補になると、軸との区切りだけを見る絞り込みでは前後の verify が両方集合に入りうる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps the separated return-to-B verify when a same-second echo is the nearest candidate` と `emits the coexisting return-to-B push as a verify transition`。
- 失敗の筋（不変の確認）: 1 件の notify が落とせるのは 1 回の push 分だけという絞り込みと、同じ push の重複は全部外れることは変わらない。近い候補から順に、すでに集合に入れた候補のどれとも区切られていないものだけを足す。
  確かめ方: 同じ push・同じ秒の確認は fixture #162 の `drops a verify run sharing one second with the same push notify`、fixture #159〜#161 の check（`does not double count pushes when cross-head evidence shares one second`、`keeps the final return-to-B verify when the same-second echo is dropped`、`keeps the final return-to-B verify when one notify faces two time-separated verifies` など）と、既存の `keeps rapid B C B pushes within the notify dedupe window`、`does not dedupe a verify run across an intervening notify with a different sha`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。
テストは先に書き、round 11 の fixture #163 を足して実装を変える前に実行した `bash scripts/tests/review-extract.test.sh` は exit 1 で、新規の 2 件（`keeps the separated return-to-B verify when a same-second echo is the nearest candidate` と `emits the coexisting return-to-B push as a verify transition`）だけが失敗した。既存の 97 件は変わらず通っていた。修正後は 99 件の check（`grep -cE '^ok   '` の行数）が exit 0 で通った。
round 11 の実装では、notify ごとの絞り込みを、近い候補から順に「すでに重複と決めた候補のどれとも別 head の記録で時刻上区切られていないもの」だけを重複に足す貪欲な集め方に変えた。round 10 は最も近い候補を軸にその軸との区切りだけを見ていたため、軸の前後の候補どうしが別 head の記録で厳密に区切られていても、それぞれが軸とは区切られなければ両方集合に入っていた。重複の集合の内部で別 head を厳密に挟む組が残らないことが、1 件の notify が 1 回の push 分だけを落とすことの正確な言い換えである。round 5 レビューの nit への対応として、check `does not double count same-second notify and verify runs of the same push` を入力にそろえて `does not double count pushes when cross-head evidence shares one second` に改名し（fixture #159 で同じ秒なのは B の verify と C の notifyで、同じ head の組は 1 秒差）、worklog の参照 7 箇所を新しい名前にそろえた。同じ push・同じ秒の確認は fixture #162 の check を参照する形に直した。冒頭の契約文書と重複判定のインラインコメントに、候補に入る条件と実際に外す条件の段階があることを明記した。

## 過去4週の再照合（round 11 の貪欲な絞り込み後）
対象は UTC 2026-11-12〜2026-12-09（両端を含む 28 日分）で、コマンドは `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16`。round 11 の抽出器（SHA-256 `e90bdb03af89f176735a40bc6e3a0638eda405e2a4a41576e1e6060608ffbeff`）で exit 0・stderr 空だった。
出力 JSON は round 10・round 9・round 8・round 7 の出力とバイト単位で一致し（SHA-256 `710dfc757ed63c54da2d8b9c5b7cb71f4acf7c93947c01fa824f9eb80720f9d0`、11,939,559 bytes、schema version 2・438 件の PR 行）、集計の値は round 8 の記録と同じである。出力のバイト一致が示すのは、この期間では round 11 の絞り込みが出力を変えなかったことだけで、条件に当たる並びが実データに無かったかどうかはこの照合だけでは確かめられない（除かれた run は出力に残らないため）。

## 実装者メモ（round 11）
対象 head: 0220bceca9f5517613aed2470a8f0bb434a0c4b2
1. 曖昧だった文: 「1 件の notify に割り当てる verify の集合全体で、別 head を厳密に挟む組を同時に除外しないようにしてください」（round 5 レビューの must-fix）
2. 仮定と解釈: 重複の集合の内部で別 head の記録を厳密に挟む組が残らないことが、「1 件の notify が落とせるのは 1 回の push 分だけ」の正確な言い換えと解釈した。近い候補から順に、すでに集合に入れた候補のどれとも区切られていないものだけを足す貪欲な集め方にした。集め方は候補の選び方を決め打ちするが、証拠が両端と同じ秒に潰れる並びではどの解釈でも区別がつかない。（round 12 での訂正: 当初「分布への影響は fixture で確かめる筋に限られる」と書いたが、fixture #163 の時刻差を変えた入力（fixture #164）では重複に割り当てた verify の時刻と走査の並びの矛盾で最後の遷移が欠けた。fixture が確認するのは記述した並びの筋だけで、過去4週の再抽出で出力が変わらなかったのは実測の事実であって、条件に当たる並びの無さを示すものではない。）
3. 詰まった箇所: 手順 4: round 10 のメモで「時刻差の同じ候補は同じ秒の組でしか効かない」と書いたが、notify の 1 秒前と 1 秒後の候補も同じ時刻差で、tie-break が残る verify を変えうる（round 5 レビューの nit）。時刻差の組み合わせを実際に確かめずに断定したことが原因で、メモに訂正を入れた。
4. 足りなかった情報・検証手段: round 10 で notify と同じ秒の verify が最寄り候補になる入力を fixture に置かなかった。fixture #161 だけでは軸との区切りを見る絞り込みの穴が見えず、fixture #163（同じ秒の候補と時刻で区別できる前後の候補の共存）で初めて見えた。
5. 改善案: 絞り込みの条件を変えるときは、条件の極端な入力（同じ秒・ちょうど 5 分・前後に候補が両方ある並び）を fixture に列挙してから実装する。
使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。

## 失敗の筋の見直し（round 12）
round 6 のレビュー（codex run 7647023872）で、重複に割り当てた verify の時刻と走査の同じ秒の並びが矛盾し、時刻で区別できる C→B→C の最後の C が消える must-fix が出た。round 11 までは重複の判定だけをレコードどうしの関係で行い、走査は notify を verify より先に置く決め打ちの並びのままだった。notify と同じ秒の別 head の verify より厳密に後ろの時刻の verify を重複に割り当てると、その push を別 head の verify の後ろにあったとみなす推定（記録の時刻は workflow run の作成時刻で秒単位のため、実際の前後は確かめられない）と、notify を先に処理する決め打ちの並びが矛盾し、head が先に移って最後の遷移が同じ head の繰り返しとして捨てられる。
- 失敗の筋: B の verifyが 10:00:58、C の verify・B の notify・B の verify が 10:01:00、B の verify が 10:01:01、C の verify が 10:01:02 の並びで、10:01:00 と 10:01:01 の B の verify が重複に吸収されると、走査では notify が先に処理されて同じ秒の終わりに head は C になり、10:01:02 の C の verify が同じ head の繰り返しとして捨てられる。2 件の C の verify の厳密な間に B の記録があるのに、最後の C の push と待ち時間の標本が欠け、分布の母数が減って中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の fixture #164（上の時刻の並び）で、最初の B の verify・C の verify・B の notify・最後の C の verify の 4 件が残ること。
- 失敗の筋（不変の確認）: 同じ push の重複は全部外れること、重複の集合の内部で別 head を厳密に挟む組を同時に除外しないこと、証拠が両端と同じ秒に潰れる並びを同じ push とみなす扱いは変わらない。
  確かめ方: fixture #159〜#163 の check と、既存の `keeps rapid B C B pushes within the notify dedupe window`・`does not dedupe a verify run across an intervening notify with a different sha`・`keeps a verify-only push back to an earlier head when notify shows a sha change in between`・`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。

## 失敗の筋（round 12 の最終）
- 失敗の筋: 重複に割り当てた verify の時刻と走査の同じ秒の並びが矛盾すると、厳密に区切られた後続の遷移が同じ head の繰り返しとして捨てられ、push 件数と分布の母数が減って待ち時間の中央値・p95 が静かに歪む。notify と同じ秒の別 head の記録より厳密に後ろの verify を重複に割り当てたとき、その push を別 head の記録の後ろにあったとみなす推定の手順（実際の前後は秒単位の記録では確かめられない）と、notify を先に置く並びが矛盾して head が先に移る。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps the final C verify when the absorbed echo extends past a same-second C` と `emits the final return-to-C push as a verify transition`。
- 失敗の筋（不変の確認）: 同じ push の重複は全部外れること、重複の集合の内部で別 head を厳密に挟む組を同時に除外しないこと、証拠が両端と同じ秒に潰れる並びを同じ push とみなす扱いは変わらない。
  確かめ方: fixture #159〜#163 の check（`does not double count pushes when cross-head evidence shares one second`、`keeps both exact notify pushes without inferred duplicates when cross-head records share one second`、`drops a verify run sharing one second with the same push notify` など）と、既存の `keeps rapid B C B pushes within the notify dedupe window`、`does not dedupe a verify run across an intervening notify with a different sha`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。
テストは先に書き、round 12 の fixture #164 を足して実装を変える前に実行した `bash scripts/tests/review-extract.test.sh` は exit 1 で、新規の 2 件（`keeps the final C verify when the absorbed echo extends past a same-second C` と `emits the final return-to-C push as a verify transition`）だけが失敗した。既存の 99 件は変わらず通っていた。修正後は 101 件の check（`grep -cE '^ok   '` の行数）が exit 0 で通った。
round 12 の実装では、走査の並びを重複の割り当てと整合させた。notify が重複として割り当てた verify の最も遅い時刻が notify 自身の時刻より後ろにあるとき、その時刻を push の確定の効く時刻として走査の並び位置に使う。吸収した verify が notify と同じ秒の別 head の記録より厳密に後ろにあると、その push を別 head の記録の後ろにあったとみなす推定（実際の前後は秒単位の記録では確かめられず、前後を確かめた記録とは区別する）と、notify を先に置く決め打ちの並びが矛盾し、head が移って厳密に区切られた後続の遷移が同じ head の繰り返しとして捨てられていた。効く時刻が同じときは元の時刻・種類・id で決め、出力のイベントの時刻は実際の記録の時刻のまま変えない。round 6 レビューの nit への対応として、check `keeps both same-second pushes as exact notify events without inferred duplicates` を入力にそろえて `keeps both exact notify pushes without inferred duplicates when cross-head records share one second` に改名し（fixture #159 の 2 件の exact push は 10:00:00 と 10:00:01 で、同じ秒なのは別 head の verify と notify の組）、worklog の参照 5 箇所を新しい名前にそろえ、round 11 のメモの記述に訂正を入れた。

## 過去4週の再照合（round 12 の走査の並びの整合後）
対象は UTC 2026-11-12〜2026-12-09（両端を含む 28 日分）で、コマンドは `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16`。round 12 の抽出器（SHA-256 `202b2a47bd17b10f798bb49c091341783f0d5814a8a351cab2f67fbf528af256`）で exit 0・stderr 空だった。
出力 JSON は round 11・round 10・round 9・round 8・round 7 の出力とバイト単位で一致し（SHA-256 `710dfc757ed63c54da2d8b9c5b7cb71f4acf7c93947c01fa824f9eb80720f9d0`、11,939,559 bytes、schema version 2・438 件の PR 行）、集計の値は round 8 の記録と同じである。出力のバイト一致が示すのは、この期間では round 12 の並びの整合が出力を変えなかったことだけで、条件に当たる並びが実データに無かったかどうかはこの照合だけでは確かめられない（除かれた run は出力に残らないため）。

## 実装者メモ（round 12）
対象 head: 69db09facf86e7e98a9af09e25025e68fbd00eb3
1. 曖昧だった文: 「重複を割り当てた側と head の走査順を整合させ、後ろ側の B を吸収する場合も最後の C が残ることを fixture で確かめてください」（round 6 レビューの must-fix）
2. 仮定と解釈: 吸収した verify の最も遅い時刻を push の確定の効く時刻として走査の並び位置に使うと解釈した。吸収は verify の遅れを許す契約なので、厳密に後ろの verify を吸収した push は同じ秒の別 head の記録の後ろにあったとみなす。走査の並びだけを変え、出力のイベントの時刻は実記録のままにした。（round 13 での訂正: 当初「後ろにあったはずとみなす」と書いたが、記録の時刻は workflow run の作成時刻で秒単位のため実際の push の前後は確かめられず、この位置づけは前後を確かめた記録ではなく同じ秒を含む場合の推定の手順である。）
3. 詰まった箇所: 手順 4: 同じ秒の並びの決め打ち（notify を verify より先）を変える方向も検討したが、fixture #161（notify が先でないと最後の B が残らない）と fixture #160（verify が先だと確定状態が戻る）で両立しないことを確認し、並びの決め打ちではなく重複の割り当てに応じた位置づけにした。
4. 足りなかった情報・検証手段: round 11 までは重複の判定と走査の並びを独立に考え、両者の矛盾が遷移を消す入力（吸収した verify が同じ秒の別 head の記録より厳密に後ろ）を fixture に置かなかった。
5. 改善案: 判定と並びのように 2 つの段階がある仕組みを変えるときは、片方の決定が他方の仮定と矛盾する入力（段階をまたぐ時刻の組み合わせ）を fixture に足す。
使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。

## 失敗の筋の見直し（round 13）
round 7 のレビュー（codex run 7647601063）で、round 12 の走査位置の変更が同じ head の verify を二重計上する must-fix が出た。round 12 は重複の割り当てと走査の並びを整合させたが、走査の並びで生まれた遷移が厳密な証拠に支えられているかを見ていなかった。notify の確定の効く時刻が後ろへ移ると、同じ秒の証拠しか持たない並びでも head が行き来したように見え、厳密には区別できない同じ head の verify が別 push として数えられる。
- 失敗の筋: 作成時の head が A で、B の synchronize notify と C の verify が 10:00:00、B の verify と C の verify が 10:00:01 の並びで、B の verify が重複に吸収されて notify の効く時刻が 10:00:01 に移ると、走査は C の 10:00:00、B の notify、C の 10:00:01 の順になり、後ろの C も push に数えられる。2 件の C の verify の厳密な間には別 head の記録が入りえず（秒が隣接）、同じ push の重複と区別がつかないのに、push 件数と分布の母数が増えて待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の fixture #165（上の時刻の並び）で、C の verify 1 件と B の notify の 2 件だけが残ること。
- 失敗の筋（不変の確認）: 厳密な時刻差で区別できる同じ head の verify は別 push のまま残ること。fixture #164 の 2 件の C の verify（厳密な間に B の記録がある）は 2 件とも残ること。同じ push の重複は全部外れること、証拠が両端と同じ秒に潰れる並びを同じ push とみなす扱いは変わらない。
  確かめ方: fixture #164 の check（`keeps the final C verify when the absorbed echo extends past a same-second C`、`emits the final return-to-C push as a verify transition`）と fixture #159〜#163、既存の `keeps rapid B C B pushes within the notify dedupe window`・`does not dedupe a verify run across an intervening notify with a different sha`・`keeps a verify-only push back to an earlier head when notify shows a sha change in between`・`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。

## 失敗の筋（round 13 の最終）
- 失敗の筋: 厳密な間に別 head の記録が無い同じ headの verify を両方走査に残すと、間の記録が両端と同じ秒に潰れる並びで、走査の並びが作る見かけの行き来だけで後ろの verify が別 push に二重計上される。push 件数と分布の母数が増え、待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps one C push when all interleaving evidence shares endpoint seconds` と `keeps exactly one verify-sourced push when all interleaving evidence shares endpoint seconds`。
- 失敗の筋（不変の確認）: 厳密な時刻差で区別できる同じ head の verify は別 push のまま残ること。fixture #164 の 2 件の C の verify（厳密な間に B の記録がある）は 2 件とも残ること。同じ push の重複は全部外れること、証拠が両端と同じ秒に潰れる並びを同じ push とみなす扱いは変わらない。（round 14 での訂正: 「厳密な間に別 head の記録がある組は両方残る」は round 13 の実装では成り立たず、区切る証拠自体が重複として外れる入力や、作成時の push との区切りが効く入力では後ろが消えていた。round 14 で、クラスタの時刻に外れた verify を数えて代表の走査位置に使い、作成時の push を最初のクラスタの基準に含める形に直した後に成り立つ条件である。round 15 での訂正: 厳密な区切りで開いたクラスタの代表は残るが、作成時の push を含むクラスタは作成時の push と区別できないため代表も出力しない。区切られた復帰は、走査で状態が変わらなくても、厳密な区切りを根拠に同じ head の別 push として出力される。）
  確かめ方: fixture #164 の check（`keeps the final C verify when the absorbed echo extends past a same-second C`、`emits the final return-to-C push as a verify transition`）と fixture #159〜#163、既存の `keeps rapid B C B pushes within the notify dedupe window`、`does not dedupe a verify run across an intervening notify with a different sha`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。
テストは先に書き、round 13 の fixture #165 を足して実装を変える前に実行した `bash scripts/tests/review-extract.test.sh` は exit 1 で、新規の 2 件（`keeps one C push when all interleaving evidence shares endpoint seconds` と `keeps exactly one verify-sourced push when all interleaving evidence shares endpoint seconds`）だけが失敗した。既存の 101 件は変わらず通っていた（1 件目の check は初め verify の先頭だけを見る弱い形で red を再現できず、verify 由来の件数を確かめる形に直してから red を確かめた）。修正後は 103 件の check（`grep -cE '^ok   '` の行数）が exit 0 で通った。
round 13 の実装では、notify の重複の絞り込みを通らずに残った verify どうしにも同じ境界を置いた。同じ head の verify の厳密な間に別 head の記録が無いとき、後ろの verify は同じ push の重複と区別がつかないため外す。round 12 の走査位置の整合はこの境界と両立し、fixture #164 の厳密に区切られた 2 件の C は変わらず残る。（round 14 での訂正: 当初ここに「厳密な間に別 head の記録がある組は両方残す」と書いたが、round 13 の実装では直前の verify だけを基準にしていたため、区切る証拠自体が重複で外れる入力と、作成時の push との区切りで復帰が決まる入力では後ろが残らなかった。round 8 レビューの must-fix として round 14 で直した。round 15 での訂正: 厳密な区切りで開いたクラスタの代表は残るが、作成時の push を含むクラスタは作成時の push と区別できないため代表も出力しない。区切られた復帰は、走査で状態が変わらなくても、厳密な区切りを根拠に同じ head の別 push として出力される。）round 7 レビューの nit への対応として、走査の並びの位置づけが実際の push の前後を確かめた記録ではなく、秒単位の記録では前後を確かめられない場合の推定の手順であることを、冒頭の説明・インラインコメント・round 12 の記述 3 箇所と実装者メモに明記した。

## 過去4週の再照合（round 13 の verify どうしの重複判定後）
対象は UTC 2026-11-12〜2026-12-09（両端を含む 28 日分）で、コマンドは `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16`。round 13 の抽出器（SHA-256 `5fe0f35c1262cfb82608746216d9543f3738f26502a02877a29c67e7637ad979`）で exit 0・stderr 空だった。
出力 JSON は round 12・round 11・round 10・round 9・round 8・round 7 の出力とバイト単位で一致し（SHA-256 `710dfc757ed63c54da2d8b9c5b7cb71f4acf7c93947c01fa824f9eb80720f9d0`、11,939,559 bytes、schema version 2・438 件の PR 行）、集計の値は round 8 の記録と同じである。出力のバイト一致が示すのは、この期間では round 13 の verify どうしの重複判定が出力を変えなかったことだけで、条件に当たる並びが実データに無かったかどうかはこの照合だけでは確かめられない（除かれた run は出力に残らないため）。

## 実装者メモ（round 13）
対象 head: 73c2e15449ee53ddf21f1a3b2689285a44d9d2af
1. 曖昧だった文: 「走査時刻の同値だけで別 push を確定させず、この入力では C が 1 件、厳密な時刻差がある既存の #164 では C が 2 件になることを fixture で確かめてください」（round 7 レビューの must-fix）
2. 仮定と解釈: 「走査時刻の同値だけで別 push を確定させない」は、notify 由来の重複と同じ境界を verify どうしにも置くことと解釈した。厳密な間に別 head の記録が無い同じ headの verify は、同じ push の重複と区別がつかないため後ろを外し、厳密な間に別 head の記録がある組は別 push として両方残す。走査の並びの整合（round 12）はこの境界と独立に保ち、厳密に区切られた遷移は残る。（round 14 での訂正: 「両方残す」は round 13 の実装では成り立たず、区切る証拠自体が重複で外れる入力と、作成時の push との区切りで復帰が決まる入力では後ろが消えた。round 14 でクラスタに外れた verify の時刻を数えて代表の走査位置に使い、作成時の push を基準に含めた後に成り立つ条件である。round 15 での訂正: 厳密な区切りで開いたクラスタの代表は残るが、作成時の push を含むクラスタは作成時の push と区別できないため代表も出力しない。区切られた復帰は、走査で状態が変わらなくても、厳密な区切りを根拠に同じ head の別 push として出力される。）
3. 詰まった箇所: 手順 4: 最初に書いた 2 件目の check は verify の先頭だけを見る形で、修正前の出力でも通ってしまい red を再現できなかった。verify 由来の件数を確かめる形に直してから red を確かめた。check が失敗の筋を実際に捉えるか（修正前で落ちるか）を、件数や識別子の列で確かめる必要があった。
4. 足りなかった情報・検証手段: round 12 では走査位置の変更が遷移を「残す」方向だけを fixture で確かめ、遅れた位置づけが新たに「生やす」遷移（厳密な証拠の無い二重計上）を fixture に置かなかった。
5. 改善案: 並びや位置づけを変えるときは、消える遷移（欠損）と生える遷移（二重計上）の両方向の入力を fixture に置く。round 6 と round 7 は同じ変更の表裏で、片方だけの確かめでは他方を壊す。
使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。

## 失敗の筋の見直し（round 14）
round 8 のレビュー（codex run 7648157234）で、round 13 の verify どうしの重複除外が、別 head への復帰を区切る証拠と作成時の head を含む走査の状態を考慮していない must-fix が出た。round 13 は直前の同じ head の verify だけを基準に重複を決め、外した verify を走査から除いたままだった。外れる verify 自体は同じ push の重複で正しくても、その時刻が別 head の復帰を厳密に区切る証拠になる入力では、走査が復帰を見られず後続の遷移を消す。また作成時の head を基準に入れないため、作成時の push と厳密に区切られた復帰の verify まで重複と判定する。
- 失敗の筋: 作成時の head が A で verify が B・C の順に 10:00:00、B が 10:00:01、C が 10:00:02 の並び（notify 無し）で、10:00:01 の B は最初の B と区別がつかず重複で正しいが、その時刻は 2 件の C の厳密な間に入る。走査から消えると復帰が見えず、最後の C が同じ head の繰り返しとして捨てられ、push 件数と分布の母数が減って待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の fixture #166（上の時刻の並び）で、最初の B・最初の C・最後の C の 3 件が残ること。
- 失敗の筋: 作成時の head が C で、B の synchronize notify・C の verify が 10:00:00、B の verify・C の verify が 10:00:01 の並びで、最初の C は作成時の push と区別がつかないが、作成時の push と 2 件目の C の厳密な間には B の notify が入る。直前の verify だけを基準にすると 2 件目の C が重複と判定され、時刻で区別できる復帰の push と標本が欠ける。
  確かめ方: fixture #167（上の時刻の並び）で、B の notify と 2 件目の C の 2 件が残ること。
- 失敗の筋（不変の確認）: fixture #164 の厳密に区切られた 2 件の C は 2 件とも残ること、fixture #165 の同じ秒に潰れる並びでは C は 1 件のままであること、同じ push の重複は全部外れること。
  確かめ方: fixture #164・#165 の check と fixture #159〜#163、既存の `keeps rapid B C B pushes within the notify dedupe window`、`does not dedupe a verify run across an intervening notify with a different sha`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。

## 失敗の筋（round 14 の最終）
- 失敗の筋: 重複として外す verify の時刻を走査の証拠から消すと、その時刻が厳密に区切る別 head の復帰が走査から見えず、後続の厳密に区切られた遷移が同じ head の繰り返しとして捨てられる。直前の verify だけを基準にすると、作成時の push との厳密な区切りで決まる復帰も重複と判定される。push 件数と分布の母数が減って待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps the strictly separated return-to-C verify when the duplicate echo is dropped`、`emits the final return-to-C push as a verify transition without a notify`、`keeps the return-to-C verify separated from the creation push by a notify`、`emits the creation-separated return-to-C push as a verify transition`。
- 失敗の筋（不変の確認）: fixture #164 の厳密に区切られた 2 件の C は 2 件とも残ること、fixture #165 の同じ秒に潰れる並びでは C は 1 件のままであること、同じ push の重複は全部外れること。
  確かめ方: fixture #164・#165 の check と fixture #159〜#163、既存の `keeps rapid B C B pushes within the notify dedupe window`、`does not dedupe a verify run across an intervening notify with a different sha`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。
テストは先に書き、round 14 の fixture #166・#167 を足して実装を変える前に実行した `bash scripts/tests/review-extract.test.sh` は exit 1 で、新規の 4 件（`keeps the strictly separated return-to-C verify when the duplicate echo is dropped`、`emits the final return-to-C push as a verify transition without a notify`、`keeps the return-to-C verify separated from the creation push by a notify`、`emits the creation-separated return-to-C push as a verify transition`）だけが失敗した。既存の 103 件は変わらず通っていた。修正後は 107 件の check（`grep -cE '^ok   '` の行数）が exit 0 で通った。
round 14 の実装では、verify の重複判定を head ごとのクラスタに変えた。作成時の push（opened の notify の時刻・head）を最初のクラスタの基準に含め、verify は現在のクラスタの全件と厳密に区切られていないときだけ重複としてクラスタに入り、どれか 1 件とでも厳密に区切られていれば別の push として新しいクラスタを開く。重複として外す verify もクラスタの時刻に数え、残した代表の走査位置をクラスタの最も遅い時刻に置く。外れた verify の時刻が別 head の復帰を厳密に区切る証拠になる入力でも、走査はその復帰を見られるため、後続の厳密に区切られた遷移が残る。round 8 レビューの nit への対応として、「厳密な間に別 head を挟む 2 件は別 push として残る」が成り立つ条件（クラスタに外れた verify の時刻を数え、作成時の push を基準に含めた後）を冒頭の説明に明記し、round 13 の記述 3 箇所に訂正を入れた。（round 15 での訂正: 残るのは厳密な区切りで開いたクラスタの代表で、作成時の push を含むクラスタの代表は出力しない。走査で状態が変わらなくても、厳密な区切りを根拠に同じ head の別 push として出力する。）

## 過去4週の再照合（round 14 の verify クラスタ化後）
対象は UTC 2026-11-12〜2026-12-09（両端を含む 28 日分）で、コマンドは `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16`。round 14 の抽出器（SHA-256 `c60bd551b4c6fd5b843cba084a869965b1eb3fbf560f5f2b3afd1763bbb4a883`）で exit 0・stderr 空だった。
出力 JSON は round 13・round 12・round 11・round 10・round 9・round 8・round 7 の出力とバイト単位で一致し（SHA-256 `710dfc757ed63c54da2d8b9c5b7cb71f4acf7c93947c01fa824f9eb80720f9d0`、11,939,559 bytes、schema version 2・438 件の PR 行）、集計の値は round 8 の記録と同じである。出力のバイト一致が示すのは、この期間では round 14 のクラスタ化が出力を変えなかったことだけで、条件に当たる並びが実データに無かったかどうかはこの照合だけでは確かめられない（除かれた run は出力に残らないため）。

## 実装者メモ（round 14）
対象 head: 1481130165e16852d679e3d1c3f39d61f21c6dc9
1. 曖昧だった文: 「重複を 1 件に集約するときは、別 head の復帰を区切る証拠と、作成時の head を含む走査の状態を考慮してください」（round 8 レビューの must-fix）
2. 仮定と解釈: 重複の判定は head ごとのクラスタで行い、作成時の push（opened の notify の時刻・head）を最初のクラスタの基準に含めると解釈した。外す verify もクラスタの時刻に数え、残した代表の走査位置をクラスタの最も遅い時刻に置く。外れた verify は出力の push としては数えないが、その時刻は別 head の復帰を厳密に区切る証拠として残る、という分け方である。
3. 詰まった箇所: 手順 4: round 13 では「重複は走査の入力から外す」という round 9 の構造をそのまま verify どうしに広げたが、外すことと証拠を消すことを分けず、区切る証拠自体が重複になる入力（fixture #166）と作成時の push を基準にすべき入力（fixture #167）の両方を見落とした。round 9 の構造は notify に結び付く重複（同じ push の証拠）には正しいが、verify どうしの重複は時刻の証拠としての役割を残す必要があった。
4. 足りなかった情報・検証手段: round 13 で verify どうしの重複を足すとき、notify が無い入力と作成時の head が絡む入力を fixture に置かなかった。round 12・13・14 の 3 回はすべて「外す・遅らせる」操作が既存の証拠の役割を壊す筋で、操作が証拠の解釈に与える影響を入力の列挙で確かける必要があった。
5. 改善案: レコードを外す・位置を変える操作を足すときは、そのレコードが担う役割（push の証拠・順序の証拠・状態の基準）を列挙し、役割ごとに壊れないことを確かめる fixture を置く。
使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。

## 失敗の筋の見直し（round 15）
round 9 のレビュー（codex run 7648845144）で、round 14 のクラスタ化が残した 2 つの前提が崩れた。1 つは「クラスタの最初の verify を代表にして走査位置だけを最も遅い時刻へ動かせば、確定状態の走査で復帰を表せる」という前提である。もう 1 つは「作成時のクラスタの代表も、ほかのクラスタと同じく走査に出してよい」という前提である。round 14 は外した verify の時刻を証拠として残したが、その証拠で区切られた同じ head の新しいクラスタは、確定状態がすでに同じ head のときは遷移として出力しないままだった。また作成時のクラスタの代表は、走査位置が後ろへ動くと作成時の push とは別の push のように出力された。
- 失敗の筋: 作成時の head が A で verify が 10:00:00 に C・B、10:00:01 に C・B、10:00:02 に B の並びでは、10:00:01 の C が 2 件の B を厳密に区切るため最後の B は別の push である。ところが C と最初の B のクラスタの走査位置がどちらも 10:00:01 にそろうと、走査は C・最初の B・最後の B の順になり、最後の B を同じ head の繰り返しとして捨てる。最初の C を同時刻の synchronize notify に替え、その notify が 10:00:01 の C を吸収する並びでも同じ欠け方をする。push 件数と分布の母数が減り、待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` に、verify だけの並びと notify が混ざる並びの fixture を置き、どちらでも最後の B の run ID・時刻・`verify-workflow-run` の source が出力に残ること。
- 失敗の筋: 作成時の head が C で opened notify が 10:00:00、verify が 10:00:00 に C・B、10:00:01 に C の並びでは、どちらの C も作成時の push と区別がつかない。ところが最初の C を代表にして走査位置を 10:00:01 に動かすと、B の後ろで C が追加の push として出力される。作成時の push と区別できない run を push として数え、push 件数と分布の母数が増え、待ち時間の中央値・p95 が静かに歪む。
  確かめ方: fixture で B の run ID だけが出力され、C の verify が出力に残らないこと。
- 失敗の筋（不変の確認）: fixture #166 の、外れた verify が区切る復帰は残ること。fixture #167 の、作成時の push と厳密に区切られた復帰は残ること。fixture #165 の、同じ秒に潰れた並びでは余分な復帰を作らないこと。fixture #159〜#164 の既存の重複判定が変わらないこと。
  確かめ方: fixture #159〜#167 の check と、既存の `keeps rapid B C B pushes within the notify dedupe window`、`does not dedupe a verify run across an intervening notify with a different sha`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。

## 失敗の筋（round 15 の最終）
- 失敗の筋: 厳密な区切りで開いたクラスタの代表を確定状態の走査だけに任せると、クラスタの走査位置が同じ時刻にそろう並びでは、厳密に区切られた同じ head への復帰が同じ head の繰り返しとして捨てられる。notify が区切る証拠を吸収する並びでも同じ欠け方をし、push 件数と分布の母数が減って待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `keeps the strictly separated final same-head verify when cluster positions tie` と `keeps the strictly separated final same-head verify when a notify absorbs the evidence`。
- 失敗の筋: 作成時の push を含むクラスタの代表をほかのクラスタと同じく出力すると、作成時の push と区別できない verify を追加の push として数え、push 件数と分布の母数が増えて待ち時間の中央値・p95 が静かに歪む。
  確かめ方: `scripts/tests/review-extract.test.sh` の `does not emit verifies indistinguishable from the creation push`。
- 失敗の筋（不変の確認）: fixture #166 の、外れた verify が区切る復帰は残ること。fixture #167 の、作成時の push と厳密に区切られた復帰は残ること。fixture #165 の、同じ秒に潰れた並びでは余分な復帰を作らないこと。fixture #159〜#164 の既存の重複判定が変わらないこと。
  確かめ方: fixture #159〜#167 の check と、既存の `keeps rapid B C B pushes within the notify dedupe window`、`does not dedupe a verify run across an intervening notify with a different sha`、`keeps a verify-only push back to an earlier head when notify shows a sha change in between`、`keeps a push returning to an earlier head (B C B) with overlapping verify runs` が変わらず通ること。
テストは先に書き、round 15 の fixture #168〜#170 を足して実装を変える前に実行した `bash scripts/tests/review-extract.test.sh` は exit 1 で、新規の 3 件（`keeps the strictly separated final same-head verify when cluster positions tie`、`keeps the strictly separated final same-head verify when a notify absorbs the evidence`、`does not emit verifies indistinguishable from the creation push`）だけが失敗した。既存の 107 件は変わらず通っていた。修正後は 110 件の check（`grep -cE '^ok   '` の行数）が exit 0 で通った。
round 15 の実装では、クラスタごとに作成時の push を含むかと、厳密な区切りで開いたかを保持するようにした。作成時の push を含むクラスタの代表は、そのクラスタのどの verify も作成時の push と区別できないため出力しない。厳密な区切りで開いたクラスタの代表は、確定状態がすでに同じ head でも別の push として出力する。それ以外の代表は、従来どおり head が未確定か確定状態と異なるときだけ出力する。外した verify もこれまでどおりクラスタのメンバーの時刻に数え、代表の走査位置はクラスタの最も遅い時刻に置く。round 9 レビューの `[文書のずれ]` nit への対応として、冒頭の説明をこの出力条件にそろえ、round 13・round 14 の記述と round 13 の実装者メモの訂正を同じ条件にそろえた。

## 過去4週の再照合（round 15 のクラスタ代表の出力条件後）
対象は UTC 2026-11-12〜2026-12-09（両端を含む 28 日分）で、コマンドは `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16`。round 15 の抽出器（SHA-256 `657a8b128c528ebb8d99048b9039ec841dd8c054a952b9b7c9b86675da9a57ed`）で exit 0・stderr 空だった。
出力 JSON は round 14・round 13・round 12・round 11・round 10・round 9・round 8・round 7 の出力とバイト単位で一致し（SHA-256 `710dfc757ed63c54da2d8b9c5b7cb71f4acf7c93947c01fa824f9eb80720f9d0`、11,939,559 bytes、schema version 2・438 件の PR 行）、集計の値は round 8 の記録と同じである。出力のバイト一致が示すのは、この期間では round 15 のクラスタ代表の出力条件が出力を変えなかったことだけで、条件に当たる並びが実データに無かったかどうかはこの照合だけでは確かめられない（除かれた run は出力に残らないため）。

## 実装者メモ（round 15）
対象 head: 9d36368f120cc9a0ff17567f56f607f9401a09fd
1. 詰まった箇所: 手順 6: `/tmp` の所有者が `nobody` で verify-pelway の所有者検査に当たり、ユーザー所有の `TMPDIR` を同じ実行シェルで作り直す必要があった。冒頭説明の文書修正で抽出器ハッシュが変わり、再照合の記録を最終版でやり直した。`hk check` が `client/.contract-typegen-check` の一時ファイルを拾って 1 回失敗し、生成物を消して再実行した。最初の実装コミットを誤って素の `git commit` で作ったため push 前の名義ゲートに止められ、未 push のコミットを `scripts/agent-gh dev git commit` で作り直した。
2. 曖昧だった文: 「作成時のクラスタに入った verify の時刻を区切りの証拠として保持し、このクラスタから synchronize イベントを生成しないようにしてください」（round 9 レビューの must-fix）
3. 仮定と解釈: 作成時の push を含むクラスタは、そのどの verify も作成時の push と区別できないため代表を出力しないと解釈した。厳密な区切りで開いたクラスタは、確定状態が同じ head でも別 push として出力する。走査位置は秒単位の記録では前後を確かめられない場合の順序づけで、出力イベントの時刻は変えない。
4. 足りなかった情報・検証手段: クラスタの走査位置が同じ秒にそろう入力、notify が区切る証拠を吸収する入力、作成時の push と区別できない verify の入力が fixture に無かった。round 14 ではクラスタの遅い時刻への移動が残す遷移だけを確かめ、同じ head に留まる走査で新たに消える遷移と、作成時のクラスタの代表が生やす遷移を確かめていなかった。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「検査してコミットし、行数を確かめてから push する」に「抽出器の記録にハッシュを残すときは、文書だけの修正後にも抽出器のハッシュを取り直し、変わっていれば再照合をやり直す」を足す。
使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。

## 失敗の筋の見直し（round 16）
round 10 のレビュー（codex run 7650519350）で、round 15 の厳密な区切りの扱いが、notify がすでに記録した復帰を同じ head の verify で二重計上する must-fix が出た。round 15 は厳密な区切りで開いたクラスタを無条件に残すが、その区切りの後に同じ head への notify が復帰を記録済みかを見ていなかった。
- 失敗の筋: 作成時の head が A で、B の verify が 10:00、C の verify が 10:01、B に戻る synchronize notify が 10:02、その後 push せずに Draft を解除した B の verify が 10:08 に作られると、C が 2 件の B verify を厳密に区切るため、実際の push が無い 10:08 まで出力される。push 件数と分布の母数が増え、再レビュー待ち時間の中央値・p95 が静かに歪む。初めの B を作成時の head に替えても、作成時刻と 10:08 の間の C で同じ過計上になる。
  確かめ方: `scripts/tests/review-extract.test.sh` の fixture #171・#172 で 10:08 の run が出力に入らず、B verify・C verify・B notify（作成時 head の入力では C verify・B notify）だけが残ること。fixture #168〜#170 の期待は変えない。

## 失敗の筋（round 16 の最終）
- 失敗の筋: 厳密な区切りで開いた同じ head のクラスタを無条件に残すと、区切りの後に同じ head への synchronize notify が復帰を記録済みでも、notify より後の同じ head の verify を追加の push として数える。Draft 解除など push を伴わない verify で push 件数と分布の母数が増え、再レビュー待ち時間の中央値・p95 が静かに歪む。初めの B が verify の入力と、初めの B が作成時の head の入力の両方に当たる。
  確かめ方: `scripts/tests/review-extract.test.sh` の `does not repeat a notified return with a later same-head verify` と `does not repeat a notified return to the creation head` で 10:08 の run が出力に入らないこと。
- 失敗の筋（不変の確認）: 区切りの後に同じ head への notify が無い、厳密に区切られた復帰は残ること。作成時の push と区別できない verify は出力しないこと。同じ秒の記録だけでは前後を決めないこと。
  確かめ方: fixture #168〜#170 の `keeps the strictly separated final same-head verify when cluster positions tie`、`keeps the strictly separated final same-head verify when a notify absorbs the evidence`、`does not emit verifies indistinguishable from the creation push` と、fixture #159〜#167 の既存の check が変わらず通ること。
テストは先に書き、round 16 の fixture #171・#172 を足したテストファイルを `scripts/red-check HEAD --keep scripts/tests/review-extract.test.sh -- bash scripts/tests/review-extract.test.sh` で前の実装に当てた。終了コードは 1 で、新規の 2 件（`does not repeat a notified return with a later same-head verify`、`does not repeat a notified return to the creation head`）だけが失敗し、既存の 110 件は変わらず通っていた。修正後は 112 件の check（`grep -cE '^ok   '` の行数）が exit 0 で通った。
round 16 の実装では、厳密な区切りで新しいクラスタを開くときに、区切る別 head の記録の最も遅い時刻を保持する。確定状態がすでに同じ head のとき、split のある代表はその証拠より後で verify より前に同じ head の synchronize notify が無いときだけ出力し、notify が復帰を記録済みなら出力しない。split の無い代表は従来どおり確定状態と異なるときだけ出力する。round 10 レビューの `[文書のずれ]` nit への対応として、走査のインラインコメントと冒頭の説明をこの条件にそろえた。

## 過去4週の再照合（round 16 の記録済み復帰の抑制後）
対象は UTC 2026-11-12〜2026-12-09（両端を含む 28 日分）で、コマンドは `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16`。round 16 の抽出器（SHA-256 `4e1af861db1938069914b2e99790ed4684e7d7441325751a8b0606988fdd7312`）で exit 0・stderr 空だった。
出力 JSON は round 15 以前の出力とバイト単位で一致し（SHA-256 `710dfc757ed63c54da2d8b9c5b7cb71f4acf7c93947c01fa824f9eb80720f9d0`、11,939,559 bytes、schema version 2・438 件の PR 行）、集計の値は round 8 の記録（PR 作成→初回レビュー着手 n=198・中央値 10.8 分・p95 1421.3 分、push→再レビュー着手 n=532・中央値 8.4 分・p95 84.8 分、期間内 push 2301 件・notify 494・verify 1807、`opening_ambiguous` 306 件）と同じである。バイト一致が示すのは、この期間では round 16 の記録済み復帰の抑制が出力を変えなかったことだけで、条件に当たる並びが実データに無かったかどうかはこの照合だけでは確かめられない。

## 実装者メモ（round 16）
対象 head: e7f741062367dd8dd41e77ab06e2962fa78889fc
1. 詰まった箇所: 手順 6: round 15 時点で pr-size が +797/-71 と上限近く、今回の必須の fixture・失敗の筋・実装者メモを足すと 800 行を超えるため、round 7 以降に足した worklog の空行だけを章見出しの前を残して詰めた。内容行・fixture・説明は削っていない。T3 サーバー再起動で verify の実行が途切れたため、ログを `/tmp` に残す形でやり直した。
2. 曖昧だった文: 「厳密な区切りを、まだ記録されていない復帰を残す根拠として使い、区切りの後に同じ head への notify が復帰を記録済みなら同じ状態の verify を追加しないようにしてください」（round 10 レビューの must-fix）
3. 仮定と解釈: 「記録済み」は、区切る別 head の記録より後で、その verify より前にある同じ head の owned synchronize notify と解釈した。opened notify は作成時の head を確かめるだけで復帰の記録に使わず、同じ秒は前後を確かめられないため境界に含めない。notify が無い厳密に区切られた復帰は残す。レビューの 2 本目を devin に回すのは「Devin CLI が実装した PR には Devin CLI のレビューを付けない」既定への例外で、Muse 代行指示（2026-12-12 21:15 JST）の範囲はこの round の claude 代替だけと解釈した。
4. 足りなかった情報・検証手段: round 15 では厳密な区切りで残す条件だけを fixture に置き、同じ復帰を notify が先に記録する入力がなかった。fixture #171・#172 で、初めの B が verify の場合と作成時 head の場合の両方を再現した。
5. 改善案: 状態を後付けで推定する判定を変えるときは、同じ真実を 2 種類の記録（notify・verify）が表す入力を先に列挙し、どちらを正とするかを fixture に固定する。
使ったスキル: `implement-issue`（`.agents/skills/implement-issue`）。輸入スキル `tdd` は試行の指定がないため未使用。
## 失敗の筋の見直し（round 17）
round 11 のレビュー（codex run 7671367361）で、round 16 の記録済み復帰の判定が notify の元の時刻だけを見て、notify が吸収した verify の時刻を見ていない must-fix が出た。
- 失敗の筋: 作成時の head が A で、B の verify が 10:00、C の記録と B へ戻る synchronize notify が同じ 10:06、その push の B の verify が 10:07、push せずに Draft を解除した B の verify が 10:12 に作られると、notify の確定は 10:07 に効くのに元の 10:06 では C と同じ秒で記録済みと判定できず、実際の push が無い 10:12 まで出力される。初めの B を作成時の head に替えた場合と、C の記録が verify・synchronize notify のどちらでも同じ過計上になる。
  確かめ方: `scripts/tests/review-extract.test.sh` の fixture #173〜#175 で 10:12 の run が出力に入らず、fixture #176 で吸収した echo が区切りと同じ秒のときだけは 10:12 の run が残り、fixture #168〜#172 の期待が変わらないこと。
## 失敗の筋（round 17 の最終）
- 失敗の筋: 記録済み復帰の判定に notify の元の時刻だけを使うと、notify が吸収した verify が区切りより後ろにある入力で、notify が確定状態を戻した後でも記録済みと判定できず、push を伴わない後続の同じ head の verify を追加の push として数える。再レビュー待ち時間に実在しない起点が入り、中央値・p95 が静かに歪む。
  確かめ方: fixture #173（C が verify）・#174（初めの B が作成時 head）・#175（C が synchronize notify）で 10:12 の run が出力に入らないこと。fixture #176（吸収した echo が区切りと同じ秒）で 10:12 の run が残ること。fixture #168〜#172 の既存の期待が変わらないこと。
テストは先に書き、fixture #173〜#175 を足したテストファイルを `scripts/red-check HEAD --keep scripts/tests/review-extract.test.sh -- bash scripts/tests/review-extract.test.sh` で前の実装に当てた。終了コードは 1 で、失敗は異なる新規の 3 件の check（出力の FAIL 行は各 3 回ずつ）だけで、既存の 112 件は変わらず通っていた。修正後は 116 件の check（`grep -cE '^ok   '` の行数）が exit 0 で通った。fixture #176 は同じ秒だけでは順序を立てない境界の不変条件で、前の実装でも通る。
round 17 の実装では、記録済み復帰の判定に使う notify の時刻を、notify が吸収した verify の最も遅い時刻まで含めた確定の効く時刻にそろえた。同じ秒は前後を確かめられないため境界に含めない規則は変えず、その効く時刻が区切りより厳密に後ろで verify の代表より厳密に前にあるときだけ記録済みと判定する。吸収した verify が無くても、notify 自身の時刻がこの両端に入る経路（fixture #171・#172）は記録済みと判定する。round 11 レビューの `[文書のずれ]` nit への対応として、冒頭の遷移条件と round 16 の確認範囲の記述をこの判定にそろえた。
## 過去4週の再照合（round 17 の notify の効く時刻の判定後）
修正後の抽出器（SHA-256 `703f8f840e974b3d32356bb6218548e8a4d5e425b9e6272ffb02e28c8a96c8e7`）と `HEAD` の round 16 相当の抽出器（SHA-256 `4e1af861db1938069914b2e99790ed4684e7d7441325751a8b0606988fdd7312`）を、UTC 2026-11-12 から 2026-12-09 までの同じ期間に続けて実行した。両方の stderr は空で、出力はどちらも 11,939,559 bytes・SHA-256 `d64f40fb7a0d0c2d6722937e76bd46e0d18a1a3302c34430a3a521c0f2265a80`、schema version 2・438 件の PR 行だった。`cmp` の終了コードは 0 で、構造上の leaf の差も 0 件だった。
集計の値は round 8 の記録と同じで、PR 作成→初回レビュー着手は n=198・中央値 10.8 分・p95 1421.3 分、push→再レビュー着手は n=532・中央値 8.4 分・p95 84.8 分、期間内 push は 2301 件（notify 494・verify 1807）、`opening_ambiguous` は 306 件だった。連続した修正前後の出力がバイト単位で一致したことは、この期間では round 17 の判定変更が出力を変えなかったことを示す。条件に当たる並びが実データに無かったかどうかは、この照合だけでは確かめられない。
round 16 で記録した出力ハッシュ `710dfc757ed63c54da2d8b9c5b7cb71f4acf7c93947c01fa824f9eb80720f9d0` と今回のハッシュは一致しない。ただし抽出結果は期間内の出来事だけの固定資料ではなく、期間外のレビュー状態やレビュー依頼も写す API スナップショットで、今回の出力にも期間外のレビュー 25 件・レビュー依頼 28 件・QA verdict 1 件が入る。round 16 の出力ファイルそのものは残っていないため差分を直接確かめられず、時刻をまたいだハッシュ不一致を修正の効果や実データへの影響と結び付けない。今回の記録は、同じ時期に続けて実行した修正前後の比較を証拠にする。
## 実装者メモ（round 17）
- 対象 head: 25fd8f96bed080be7738ebe024c7ee8200914b61
- レビュー /回数: 11（codex run 7671367361 / devin run 7671368034）
- 失敗の筋（最終）: 記録済み復帰の判定に notify の元の時刻だけを使うと、notify が吸収した verify が区切りより後ろにある入力で、push を伴わない後続の同じ head の verify を追加の push として数え、再レビュー待ち時間の分布を静かに歪める。fixture #173〜#175 で過計上を再現し、fixture #176 で同じ秒だけでは順序を立てない境界を固定し、fixture #168〜#172 の既存の期待を保つ。
- 使った skill: implement-issue（`.agents/skills/implement-issue/SKILL.md`）、diagnosing-bugs（`.agents/skills/diagnosing-bugs/SKILL.md`。verify の環境起因の失敗の切り分け）。輸入 skill の tdd は、指揮役が試行として明示した割り当てではなかったため未使用。
- 既定からの逸脱: `docs/superpowers/specs/agent-team.md` の「Devin CLI が実装した PR には Devin CLI のレビューを付けない」から外れ、round 17 の再レビューでは codex／devin を使う。根拠は hatai の判断記録（https://github.com/hatai/Pelway/issues/1027#issuecomment-7671540340 ）、範囲は claude の週間上限が残る間のこの PR の再レビュー。
- 詰まった箇所: 手順 4: red にする fixture 群が verify・notify の記録の種類と重複の割り当てにまたがり、初回は harness 側の入力不足で赤にならなかった。fixture ごとに作成時 head・区切りの記録・吸収される echo を分けて、原因だけが失敗する形にした。手順 6: verify は最初、長い TMPDIR で mbx の socket パス長に当たり、短くした `/tmp/v1027` では sandbox 内の `/tmp` の所有者が root ではないため verify-run.test.sh の証拠ディレクトリ検査で落ちた。`TMPDIR=/dev/shm/pv bash .agents/skills/verify-pelway/verify-run.test.sh` が通る最小確認で切り分け、ログは sandbox ごと消える `/dev/shm` ではなく `/tmp/v1027` に残す形にした。手順 6 の再照合: round 17 の新しい出力が round16 の記録とバイト一致しなかったため、同じ期間に修正前後の抽出器を続けて当てる比較に切り替えた。
- 足りなかった情報・検証手段: round 16 では notify が吸収した verify を確定状態へ反映する走査位置と、記録済み復帰を判定する notify の時刻が同じ根拠を見ていなかった。吸収した echo が区切りより後ろにある入力と、echo が区切りと同じ秒の入力が fixture に無かった。以前の抽出出力そのものが残っていないため、時刻をまたいだバイト比較ではなく、時期を近づけて修正前後を続けて実行する比較で差を確かめる必要があった。
- 残リスク / Follow-up: 実データでこの並びが無ければ分布は変わらない。過去4週の再照合では修正前後で出力が変わらなかったが、実在の並びを網羅した証明にはならない。抽出結果は期間外のレビュー状態やコメントも写すスナップショットなので、時刻をまたいだバイト一致は分布の正しさの直接の証拠にしない。
## 実装者メモ（round 18）
- 対象 head: 6fabc50806e253e7cbeb6e5e149e74ecf16728a9
- 失敗の筋（最終）: レビュー 12（codex run 7672743899 / devin run 7672744470）で approve に残った `[文書のずれ]` nit 4 件を直した。挙動は変えず、記録済み復帰の両端条件、round 16・round 17 の確認記録、tdd 未使用の理由、PR 本文の red-check コマンドを実装と事実にそろえた。
1. 詰まった箇所: 手順 6: pr-size が +799/-74 と上限直下で、内容・fixture を削らず、実装前と round 1〜3 の見出し直後の空行、および round 7 以降に足した章の空行だけを詰めた。`devin_review` は `agent-team.toml` の `swe-2-1-high` を advertise せず、round 11 と同じく `swe-2-1-medium` で委託した。
2. 曖昧だった文: 「挙動を変える 2 round 目以降では、コードを直す前に `## 失敗の筋の見直し（round <R>）` を書く。変化が無いときは `変化なし（理由: <理由>）` と書く。」（`.agents/skills/implement-issue/SKILL.md` の「テストを書く」）
3. 仮定と解釈: 今回は `[文書のずれ]` だけを直し挙動を変えない round と解釈し、新しい fixture と失敗の筋の見直しは足さなかった。`scripts/review-extract` の説明だけでもファイルのハッシュが変わるため、過去4週の再照合はやり直す。`evidence < notify effective < representative` の notify effective は吸収した echo が無ければ notify 自身の時刻と解釈した。
4. 足りなかった情報・検証手段: 冒頭条件の上限、echo の無い経路、round 16 時点の確認範囲、repo 内の tdd の有無をレビューで指摘されるまで実装とずれたままにしていた。round 18 の抽出器（SHA-256 `235552211c58f7e577f7bb79edeaa74a584c7df8d5b35fa5bb1636744756475e`）を同じ期間に実行した出力は exit 0・stderr 空・11,939,559 bytes・SHA-256 `d64f40fb7a0d0c2d6722937e76bd46e0d18a1a3302c34430a3a521c0f2265a80` で、round 17 の出力と cmp exit 0・leaf diff 0 件だった。
5. 改善案: 条件文を直すときは、その条件を満たす最小入力（今回は吸収した echo の無い notify）と確認を追加した round を対応付けて書き、条件の下限と上限の両方を同じ文に置く。
使った skill: implement-issue（`.agents/skills/implement-issue/SKILL.md`）。輸入 skill の tdd は、指揮役が試行として明示した割り当てではなかったため未使用。
## 実装者メモ（round 19）
- 対象 head: 1e2ce04978583959f8ee096e3f01f98aae9a425d
1. 詰まった箇所: 手順 6: round 18 では空行を詰めた範囲の記述が実際の差分より狭く、実装前と round 1〜3 の見出し直後の分を漏らした。今回は内容行を削らず、round 7 以降に足した章の章間の空行をさらに 8 行だけ詰めて上限内に戻す。
2. 曖昧だった文: 「修正依頼のたびに round を 1 つ増やして書き足し、前の round は消さない。」（`.agents/skills/implement-issue/SKILL.md` の「実装者メモを書く（コミットの前に毎回）」）
3. 仮定と解釈: `[文書のずれ]` だけを直す今回も実装の round として数え、レビューの round 数には数えないと解釈した。挙動は変わらないため fixture・失敗の筋・過去4週の再照合は新たに足さず、空行の削除は内容の削除ではなく書式の調整と解釈した。
4. 足りなかった情報・検証手段: round 18 で空行を詰めた範囲を `git diff` の行単位で照合していなかった。round 19 では実装前と round 1〜3 の削除を確かめ、`scripts/review-extract` が変わらないため再照合は不要と判断した。verify は exit 0（`Finished in 364.86s`）だった。
5. 改善案: 行数のために空行を詰めたときは、内容行を削っていないことと対象範囲を `git diff --unified=0` で確かめ、PR 本文と実装者メモに同じ範囲を書く。
使った skill: implement-issue（`.agents/skills/implement-issue/SKILL.md`）。輸入 skill の tdd は、指揮役が試行として明示した割り当てではなかったため未使用。
