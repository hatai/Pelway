# Issue #1111 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `#1058 より前の版に戻す` のような手動 revert が、GitHub 標準の `Revert` 件名だけを見る検出では抜け、revert 率が過小になる。
  確かめ方: `scripts/tests/review-extract.test.sh` に手動 revert の固定 PR を置き、`outcomes.events` の type・cause PR・replay case id を jq で確かめる。
- 失敗の筋: 依存の yank や外部障害の修正 PR を、原因になった先行 PR が無いのに fix-forward と数え、fix-forward 件数が過大になる。
  確かめ方: 同じテストで、参照もファイル重なりも無い修正風 PR が `outcomes.events` に出ないことを確かめる。
- 失敗の筋: 週の外側にマージされた修正を数えたり、抽出後の未来の PR に結果が依存したりして、archive 済みの週次機械記録が後追いで変わる。
  確かめ方: 同じテストで期間外の outcome PR を除外し、同じ入力の出力がバイト一致することを確かめる。
- 失敗の筋: マージ数の分母を間違え、または 0 で割って、revert 率が狂う。
  確かめ方: `scripts/tests/review-digest.test.sh` で `revert 率` の分子・分母と 0 件時の表示を固定入力で確かめる。
- 失敗の筋: outcome 情報が週次機械記録の archive で落ち、別 worktree へ復元した履歴から replay 評価のケース識別情報を辿れない。
  確かめ方: `scripts/tests/review-improvement.test.sh` で archive 後の機械記録に `outcomes` と replay case id が残ることを確かめる。
- 失敗の筋: replay case id が週や実行ごとに変わり、#1030 の評価セットから同じ outcome ケースを安定して指せない。
  確かめ方: `scripts/tests/review-extract.test.sh` で id の形と重複除去を固定入力で確かめる。
- 失敗の筋: 初回ベースラインを常設 Issue への定期投稿と混同し、分類環境の分離前に本番分類・定期投稿を再開したと見える記録の置き方をする。
  確かめ方: ベースラインは Issue #1111 のコメントとこの作業ログに記録し、Issue #1023 への週次投稿は行わないことを PR 本文で確認する。

## outcome 判定の設計

比較した先行例は 2 つ。`pingu1m/rust-template/docs/delivery-metrics.md` は revert 率と fix-forward 率をマージ PR 母数に対する outcome として数え、fix-forward を見ないと revert だけでは失敗を見落とすとしていた。`ychampion/ystack` の `review-metrics.ts` は、明示された PR 参照を優先し、無ければ同じファイルの重なりで直近の原因 PR を推定し、lockfile・changelog・多数の PR が触れるファイルを外していた。ここへ加えて、原因の実装ではなく記録へ後から触れるだけの重なりを避けるため、`docs/worklogs/` の時系列記録は同一ファイル推定から外す。さらに 1 ファイルだけの弱い重なりでは帰属せず、一意な共有ファイルが 2 件以上あるか、両方の実質的な変更が同じ 1 ファイルだけのときに限る。

採用する形は、ystack の「明示参照を優先し、同一ファイルは推定と明示する」帰属と、delivery-metrics の「revert は率、fix-forward も別に見る」指標化である。ただし ystack が使うブランチ名の信号は捨て、このリポジトリでは Issue の種別を示すだけのブランチ名が多いため件名とラベルに絞る。明示参照も、`#<番号> の修正` や `#<番号> が原因` のような明示の因果表現だけを原因に数える。fix-forward の窓は 3 日とする。14 日窓はこのリポジトリのマージ頻度では同一ファイルの誤帰属が増え、長期化した不具合は quick fix-forward より既存のバグ調査・すり抜け分類に近いためである。fix-forward は率ではなく件数にする。小さい週では率が不安定で、Issue の受け入れ条件も件数を求めているためである。

集計は remediation PR がマージされた週のイベント集計とし、原因 PR が週の外にあっても remediation PR が週の内なら数える。原因 PR の週へ遡って書き換える形にすると、archive 済みの週次機械記録が未来の PR で変わるため採用しない。revert は GitHub 標準の revert に加え、`#<番号>` 参照を伴う日本語のロールバック文と、状態や版を戻す件名を検出する。fix-forward は外部依存の yank など原因 PR に結び付かない修正を数えないよう、参照確認または保守的な同一ファイル推定で原因へ結び付いたものだけを数える。

## 初回ベースライン（過去4週）

対象期間は週次ダイジェストの 7 日区切りにそろえ、2026-11-13〜2026-12-09（UTC）の完了した 4 週とした。抽出は GitHub GraphQL の PR・files データを `scripts/review-extract` の outcome 判定と同じ入力形に写し、同じ `extract_outcomes` にかけた。REST を使う実抽出でも 2026-12-08 分を end-to-end で確認し、PR #1069 が `outcome-revert-pr-1058` として抽出されることを確かめた。この記録は初回ベースラインであり、Issue #1023 の週次投稿を再開したものではない。Issue 側の記録は https://github.com/hatai/Pelway/issues/1111#issuecomment-7586597835 。

| 週（UTC） | マージ PR | revert PR | revert 率 / 1,000マージ | fix-forward | 参照確認 | ファイル推定 | replay case |
|---|---:|---:|---:|---:|---:|---:|---|
| 2026-11-13〜2026-11-19 | 136 | 0 | 0.0 | 1 | 0 | 1 | 1 |
| 2026-11-20〜2026-11-26 | 98 | 0 | 0.0 | 1 | 0 | 1 | 1 |
| 2026-11-27〜2026-12-03 | 74 | 0 | 0.0 | 0 | 0 | 0 | 0 |
| 2026-12-04〜2026-12-09 | 29 | 1 | 34.5 | 0 | 0 | 0 | 1 |
| 合計 | 337 | 1 | 3.0 | 2 | 0 | 2 | 3 |

検出したイベント: fix-forward は PR #276（推定原因 PR #272、`scripts/agent-gh-resign` とそのテストの重なり）と PR #652（推定原因 PR #576、security-scan workflow・スクリプト・テストの重なり）。revert は PR #1069（明示原因 PR #1058）で、replay case id は `outcome-revert-pr-1058`。replay case id は fix-forward について `outcome-fix-forward-pr-272`・`outcome-fix-forward-pr-576` である。

## 失敗の筋（最終）

- 失敗の筋: `#<番号>` の一般的な背景参照や、状態をよくする `戻す` を outcome の因果として拾い、revert・fix-forward が過大になる。
  確かめ方: `scripts/tests/review-extract.test.sh` で、無因果の `PR #N` 参照、`green に戻す`、失敗の筋としての巻き戻し記述、`must-fix`、`fix-forward`、`修正ラウンド` を含む件名が outcome event にならないことを確かめる。
- 失敗の筋: revert の幅を GitHub 標準形式だけに絞ると、`#<番号> より前の状態に戻す` や依存版を戻す日本語の rollback を見落とす。
  確かめ方: 同じテストで手動 rollback の固定 PR と、実データの PR #1069 を想定した版 rollback の件名が `cause_prs` と replay case を持つことを確かめる。
- 失敗の筋: 明示参照が 3 日窓の外にある修正、または作業記録や 1 ファイルだけの弱い重なりを持つ修正を、無関係な同一ファイル変更へ付け替え、ファイル推定が誤帰属になる。
  確かめ方: 同じテストで、窓外の明示原因だけを持つ修正 PR と、`docs/worklogs/` だけが重なる修正 PR と、実装ファイルでも 1 件の弱い重なりだけを持つ修正 PR が event にならないことを確かめる。
- 失敗の筋: 外部依存の yank や原因 PR に結び付かない修正を outcome に数え、レビュー outcome ではなく外部障害を混ぜる。
  確かめ方: 同じテストで、因果参照と一意なファイル重なりの両方が無い修正風 PR が event にならないことを確かめる。
- 失敗の筋: 原因 PR の週へ遡って数えたり、抽出時点の未来の PR に依存したりして、archive 済みの週次機械記録が後から変わる。
  確かめ方: remediation PR のマージ週へ数える設計を `docs/agents/review-outcome-metrics.md` に固定し、同じテストで期間外 event の除外と出力のバイト一致を確かめる。
- 失敗の筋: 分母を間違えたり 0 件で割ったりして、週次ダイジェストの revert 率が狂う。
  確かめ方: `scripts/tests/review-digest.test.sh` で率の分子・分母と 0 件時の表示を固定入力で確かめる。
- 失敗の筋: outcome event と replay case が週次機械記録の archive で落ち、後の #1030 評価セットへ安定識別子を渡せない。
  確かめ方: `scripts/tests/review-improvement.test.sh` で archive 済み機械記録に `outcomes` と replay case id が残ることを確かめる。

## 実装者メモ（round 1）

対象 head: 1c664bef0b5ee34a2225884302c74acc904feb6d

1. 詰まった箇所: `scripts/review-extract` の実データ測定で、同一ファイル推定が作業記録や 1 ファイルだけの弱い重なりまで原因に付けすぎたため、回帰テストを足して因果参照・無因果参照・弱い重なりの境界を絞り直した。
2. 曖昧だった文: 「#1030 の replay 評価セットへ outcome 由来のケースを追加できる形（ケースの識別情報）が用意される。」（Issue #1111「受け入れ条件」）
3. 仮定と解釈: replay 用の識別情報は週や実行に依存しない原因 PR 基準の id と解釈し、重複する remediation では 1 件に dedupe する。集計は原因 PR の週へ遡らず remediation PR の週のイベントとし、fix-forward の窓は未決事項の許可に従って 3 日とした。
4. 足りなかった情報・検証手段: outcome の既知正例集が無く、REST の rate limit も尽きたため、GraphQL で同じ `extract_outcomes` に掛けた 4 週測定と、REST 抽出の 2026-12-08 end-to-end 確認を併用した。
5. 改善案: `docs/agents/implement-issue-details.md` の「verify の失敗が自分の変更と無関係に見えるとき」に、`mktemp` の所有者検査で失敗するときは `TMPDIR` を作業ツリー外の検査を通る場所にして再現を切り分ける手順を足す。

使ったスキル: implement-issue、write-pull-request
