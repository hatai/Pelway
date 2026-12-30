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

round 1 では、これらの参照・キーワード・ファイル重なりを決定的な outcome event として数える形にした。round 1 のレビューは、この形が自然言語の意味をキーワードで採点する AGENTS.md の hard rule「LLM judges」に触れると指摘した。hatai の判断コメント https://github.com/hatai/Pelway/issues/1111#issuecomment-7589266771 は、案2の改良版「候補は広く拾い、判定は LLM judge」を選んだ。最終形は 3 段である。`scripts/review-extract` は構造化信号に加えてキーワード・正規表現の命中も候補に入れるが、候補を件数にしない。LLM judge が版管理した outcome 判定基準版 1 と較正例に従って `revert`・`fix_forward`・`not_outcome`・`cannot_judge` を判定する。`scripts/review-digest` は judge が `revert` または `fix_forward` と判定した候補だけを数える。

fix-forward の意味判定に日数の上限は置かない。先行 PR 起因の問題だと LLM judge が読み取れるなら、3 日を過ぎた修正も fix-forward である。3 日窓は、因果表現のない修正をファイル重なりで発見するときの候補抽出の区切りにだけ使う。14 日窓はこのリポジトリのマージ頻度では同一ファイルの誤帰属が増えるためである。このリポジトリではスクリプト・skill・運用文書が agent workflow の実装なので、それらの誤りや欠陥を直す PR も対象にし、因果関係のない改善は外す。fix-forward は率ではなく件数にする。小さい週では率が不安定で、Issue の受け入れ条件も件数を求めているためである。集計は remediation PR がマージされた週のイベント集計とし、原因 PR が週の外にあっても remediation PR が週の内なら数える。原因 PR の週へ遡って書き換える形にすると、archive 済みの週次機械記録が未来の PR で変わるため採用しない。

候補抽出では、GitHub 標準の revert、日本語の手動 rollback、ブランチ名や件名の戻す表現、修正語、因果参照、3 日以内の保守的な同一ファイル重なりを広く候補にする。`candidate_cause_prs` は judge へ渡す手がかりであり、確定した原因ではない。他リポジトリの参照はローカル PR に解決せず、解決できない GitHub 標準 revert も候補に残す。`cannot_judge` は outcome に入れず、judge の失敗も成功扱いにしない。

## 初回ベースライン（round 1・破棄）

この節は round 1 の決定的な heuristic と週の区切りの誤りに基づくため、最終値ではない。監査のため残し、round 2 の再測定が正とする値である。

対象期間は週次ダイジェストの 7 日区切りにそろえ、2026-11-13〜2026-12-09（UTC）の完了した 4 週とした。抽出は GitHub GraphQL の PR・files データを `scripts/review-extract` の outcome 判定と同じ入力形に写し、同じ `extract_outcomes` にかけた。REST を使う実抽出でも 2026-12-08 分を end-to-end で確認し、PR #1069 が `outcome-revert-pr-1058` として抽出されることを確かめた。この記録は初回ベースラインであり、Issue #1023 の週次投稿を再開したものではない。Issue 側の記録は https://github.com/hatai/Pelway/issues/1111#issuecomment-7586597835 。

| 週（UTC） | マージ PR | revert PR | revert 率 / 1,000マージ | fix-forward | 参照確認 | ファイル推定 | replay case |
|---|---:|---:|---:|---:|---:|---:|---|
| 2026-11-13〜2026-11-19 | 136 | 0 | 0.0 | 1 | 0 | 1 | 1 |
| 2026-11-20〜2026-11-26 | 98 | 0 | 0.0 | 1 | 0 | 1 | 1 |
| 2026-11-27〜2026-12-03 | 74 | 0 | 0.0 | 0 | 0 | 0 | 0 |
| 2026-12-04〜2026-12-09 | 29 | 1 | 34.5 | 0 | 0 | 0 | 1 |
| 合計 | 337 | 1 | 3.0 | 2 | 0 | 2 | 3 |

検出したイベント: fix-forward は PR #276（推定原因 PR #272、`scripts/agent-gh-resign` とそのテストの重なり）と PR #652（推定原因 PR #576、security-scan workflow・スクリプト・テストの重なり）。revert は PR #1069（明示原因 PR #1058）で、replay case id は `outcome-revert-pr-1058`。replay case id は fix-forward について `outcome-fix-forward-pr-272`・`outcome-fix-forward-pr-576` である。

## 失敗の筋（round 1 の最終）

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

## 失敗の筋の見直し（round 2）

- 失敗の筋: キーワード・正規表現に当たった候補を、LLM judge の確認なしに outcome 件数へ入れ、意味の誤判定がそのまま週次指標になる。
  確かめ方: 分割した digest 側 PR #1140 の `scripts/tests/review-digest.test.sh` で、候補が抽出にあっても `outcome_judgments` が無い・抜けている分類 JSON を拒否し、revert / fix-forward / not_outcome / cannot_judge の判定だけを件数に反映する。
- 失敗の筋: 候補抽出を構造化信号だけに狭め、`#1058 より前の版に戻す` 型の日本語手動 rollback が LLM judge に届かない。
  確かめ方: `scripts/tests/review-extract.test.sh` で日本語手動 rollback が `outcomes.candidates` に上がり、`docs/agents/review-finding-calibration.json` の較正例で judge が revert と原因 PR を返す形を固定する。
- 失敗の筋: 未解決・外部リポジトリ・巨大な番号の参照で抽出が落ちる、または別リポジトリの番号を同じ番号のローカル PR と混同する。
  確かめ方: 同じテストで巨大番号を無害に外し、外部リポジトリ参照をローカル原因へ解決せず、未解決の GitHub 標準 revert も候補に残す。
- 失敗の筋: archive 済みの outcome と再抽出した outcome がずれたまま digest 再開に進み、機械記録と公開 digest が分かれる。
  確かめ方: `scripts/tests/review-improvement.test.sh` で archive-only 再開時に再抽出の完全な抽出形を保ち、`outcomes` だけが archived record の値へ戻ることを確かめる。
- 失敗の筋: 初回ベースラインの週の区切りを誤り、完了していない 6 日間を 4 週目に数える。
  確かめ方: 2026-11-06〜2026-12-03（UTC）の完了した 7 日区切り 4 週で測り直し、Issue コメント・PR 本文・この作業ログを同じ値にそろえる。

## 初回ベースライン（round 2）

対象期間は hatai の判断コメントで訂正された、2026-11-06〜2026-12-03（UTC）の完了した 7 日区切り 4 週である。抽出は `scripts/review-extract` の outcome 候補抽出規則版 2 を使い、4 週とも GitHub REST からの full extraction で schema_version 3 の出力を作った。full extraction の `outcomes` が判定へ使う候補入力と一致することを 4 週とも確かめた。

判定は `opencode` / `zai-coding-plan/glm-5.4` を使い、較正 1 回と週ごとの判定 4 回を独立した session に分けた。較正入力・週ごとの候補入力は使い回しの判定出力のない場所に置き、judge には過去の outcome 判定・較正出力・ほかの週の入力・git 履歴・PR を読まないよう指示した。較正では `docs/agents/review-finding-calibration.json` 版 4 / outcome 判定基準版 1 の findings 3 件・reports 2 件・outcomes 9 件について、id ごとの judgment・findings の class・outcomes の cause_prs が canonical JSON 比較で一致した（`diff` 終了コード 0）。4 週とも outcome 判定基準版 1 で、候補 id と判定 id の集合が一致し、未知の候補 id・判定漏れ・重複はなかった。provider は利用量・費用を返さなかったため、judge の費用は未測定である。新しい鍵や追加課金は使っていない。Issue 側の記録は https://github.com/hatai/Pelway/issues/1111#issuecomment-7607798545 で、それ以前の中間値は破棄する。この記録は初回ベースラインであり、Issue #1023 の週次投稿を再開したものではない。

| 週（UTC） | マージ PR | outcome 候補 | revert PR | revert 率 / 1,000マージ | fix-forward | 原因 PR 特定 | 原因 PR 未特定 | cannot_judge | replay case |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 2026-11-06〜2026-11-12 | 89 | 5 | 0 | 0.0 | 4 | 0 | 4 | 0 | 0 |
| 2026-11-13〜2026-11-19 | 136 | 8 | 0 | 0.0 | 6 | 0 | 6 | 0 | 0 |
| 2026-11-20〜2026-11-26 | 98 | 6 | 0 | 0.0 | 1 | 0 | 1 | 0 | 0 |
| 2026-11-27〜2026-12-03 | 74 | 3 | 0 | 0.0 | 1 | 0 | 1 | 0 | 0 |
| 合計 | 397 | 22 | 0 | 0.0 | 12 | 0 | 12 | 0 | 0 |

judge が fix-forward と判定した PR は、2026-11-06〜2026-11-12 が #68・#69・#79・#125、2026-11-13〜2026-11-19 が #260・#276・#469・#502・#508・#515、2026-11-20〜2026-11-26 が #704、2026-11-27〜2026-12-03 が #912 である。revert と判定された PR は無かった。残り 10 候補は not_outcome で、`cannot_judge` は無かった。12 件の fix-forward はいずれも PR 本文から直接の原因 PR 番号を読み取れず、judge 確認の原因 PR が無かったため、baseline 由来の replay case id は 0 件である。実測値を推測で埋めていない。

## 失敗の筋（round 2 の最終）

- 失敗の筋: キーワード・正規表現に当たった候補を、LLM judge の確認なしに outcome 件数へ入れ、意味の誤判定がそのまま週次指標になる。
  確かめ方: `scripts/tests/review-extract.test.sh` で抽出結果が候補配列だけを持ち件数用の event を持たないことを確かめ、counting・judge・cause の契約を `docs/agents/review-outcome-metrics.md` に固定する。
- 失敗の筋: 候補抽出を構造化信号だけに狭め、`#1058 より前の版に戻す` 型の日本語手動 rollback が LLM judge に届かない。
  確かめ方: `scripts/tests/review-extract.test.sh` で日本語手動 rollback が `outcomes.candidates` に上がり、`docs/agents/review-finding-calibration.json` の較正例で judge が revert と原因 PR を返す形を固定する。
- 失敗の筋: 文書・運用手順の修正を一律に外したり、逆に因果関係のない文書改善を入れたりして、agent workflow の実装に対する outcome が実態とずれる。
  確かめ方: `docs/agents/review-finding-calibration.json` で、先行 PR 起因の文書修正 `o6` を fix-forward、因果関係のない文書改善 `o7` を not_outcome、修正と改善の混在 `o8` を fix-forward とし、canonical JSON 比較が通ることを確かめる。
- 失敗の筋: 未解決・外部リポジトリ・巨大な番号の参照で抽出が落ちる、または別リポジトリの番号を同じ番号のローカル PR と混同する。
  確かめ方: `scripts/tests/review-extract.test.sh` で巨大番号を無害に外し、外部リポジトリ参照をローカル原因へ解決せず、未解決の GitHub 標準 revert も候補に残す。
- 失敗の筋: archive 済みの outcome と再抽出した outcome がずれたまま digest 再開に進み、機械記録と公開 digest が分かれる。
  確かめ方: `scripts/tests/review-improvement.test.sh` で archive-only 再開時に再抽出の完全な抽出形を保ち、`outcomes` だけを archived record の値へ戻し、分類・指摘 id・outcomes のずれを archive-conflict として止めることを確かめる。
- 失敗の筋: fix-forward の 3 日窓を意味判定の期限と混同し、明示された古い因果修正を外したり、逆にファイル推定を期間開始日に依存させたりする。
  確かめ方: `docs/agents/review-outcome-metrics.md` で 3 日窓が因果表現のない候補抽出だけに効くことを固定し、`scripts/tests/review-extract.test.sh` で窓外の明示因果が候補に残ることと窓の起点が修正候補のマージ時刻だけであることを確かめる。
- 失敗の筋: judge が過去の判定や較正の答えを読んで anchoring し、独立した意味判定にならない。
  確かめ方: `docs/agents/review-outcome-metrics.md` で outcome の根拠を当週の候補入力と基準だけに限定し、baseline では過去の出力のない入力場所と読み取り禁止の指示を使ったことをこの節の測定方法に記録する。
- 失敗の筋: extraction schema 3 が先に入り、digest 側の分類契約が schema 2 の移行期に archive が止まり、週次処理が親 PR だけで壊れる。
  確かめ方: `scripts/tests/review-improvement.test.sh` で outcome 候補を持つ schema 3 extraction と schema 2 classification の組でも archive が成功し、outcome 候補が機械記録に残ることを確かめる。

## 実装者メモ（round 2）

対象 head: 2bcfb9eb6fc6060188dbf6a380cea0e54e20a6b5

1. 詰まった箇所: 手順 4〜6: 最初の judge が判定用ディレクトリと他週の出力を読み blind ではなく、full extraction は REST rate limit で一度止まった。入力場所を分け、週ごとの独立 session でやり直した。
2. 曖昧だった文: 「fix-forward の判定基準（マージ後何日以内の修正を数えるか）は実装時に決め、根拠を記録する。」（Issue #1111 本文「受け入れ条件」）
3. 仮定と解釈: 3 日は意味判定の期限ではなく候補抽出だけの区切りと置き、期限とする解釈は取らなかった。script・skill・運用文書は agent-workflow implementation に含め、原因不明だけでは `cannot_judge` にしないと解釈した。
4. 足りなかった情報・検証手段: PR の本文だけでは多くの原因 PR を確かめられず、opencode/GLM は利用量と費用を返さなかった。verify は `/tmp` の所有者と権限で `verify-run.test.sh` が落ちるため、`TMPDIR` を作業ツリー外の検査を通る場所に向ける必要があった。
5. 改善案: `docs/agents/implement-issue-details.md` の「積み上げ PR」に、force push や rebase をせず親 PR へ子範囲を戻す commit を重ねてから子ブランチで再適用する分割手順を足す。

使ったスキル: implement-issue, write-pull-request, `.agents/skills/diagnosing-bugs`（verify の環境切り分け）

## 失敗の筋の見直し（round 3）

- 失敗の筋: archive-only の週の復元が再抽出した完全な extract を保存用の縮約形で上書きし、書き換えがハードリンクの別名まで及んで、digest の再開と週ディレクトリ外のデータを壊す。
  確かめ方: `scripts/tests/review-improvement.test.sh` で復元後の range・repo・PR 情報と archived `outcomes`、non_findings を含む週の digest の終了コード 0 と対象週の見出し、ハードリンクした外部ファイルが変わらないことを確かめる。
- 失敗の筋: 修飾された他リポジトリ参照を素の `#<番号>` と読み違え、ファイル重なりの原因候補が抽出期間の開始日に依存して、原因の帰属が週ごとの抽出で変わる。
  確かめ方: `scripts/tests/review-extract.test.sh` で日本語・英語の rollback と修正の因果参照に修飾参照を置いて原因候補にならないことを確かめ、原因 PR を期間開始の前日・修正 PR を開始日に置いた狭い期間と広い期間の `candidate_cause_prs`・`attribution_hint`・`shared_files` が一致することを確かめる。
- 失敗の筋: schema 3 extraction と schema 2 classification の移行期試験が候補 0 件のため、outcome 候補を落とす変更を見逃す。
  確かめ方: `scripts/tests/review-improvement.test.sh` で候補 1 件を通し、投稿された機械記録を JSON として読み戻して候補 ID・schema・`outcome_judgments` の不在を確かめる。

## 失敗の筋（round 3 の最終）

- 失敗の筋: archive-only の週の復元が再抽出した完全な extract を保存用の縮約形で上書きし、書き換えがハードリンクの別名まで及んで、digest の再開と週ディレクトリ外のデータを壊す。
  確かめ方: `scripts/tests/review-improvement.test.sh` で復元後の range・repo・PR 情報と archived `outcomes`、non_findings を含む週の digest の終了コード 0 と対象週の見出し、ハードリンクした外部ファイルが変わらないことを確かめる。
- 失敗の筋: 修飾された他リポジトリ参照を素の `#<番号>` と読み違え、ファイル重なりの原因候補が抽出期間の開始日に依存して、原因の帰属が週ごとの抽出で変わる。
  確かめ方: `scripts/tests/review-extract.test.sh` で日本語・英語の rollback と修正の因果参照に修飾参照を置いて原因候補にならないことを確かめ、原因 PR を期間開始の前日・修正 PR を開始日に置いた狭い期間と広い期間の `candidate_cause_prs`・`attribution_hint`・`shared_files` が一致することを確かめる。
- 失敗の筋: schema 3 extraction と schema 2 classification の移行期試験が候補 0 件のため、outcome 候補を落とす変更を見逃す。
  確かめ方: `scripts/tests/review-improvement.test.sh` で候補 1 件を通し、投稿された機械記録を JSON として読み戻して候補 ID・schema・`outcome_judgments` の不在を確かめる。


## digest 側の失敗の筋（PR #1140）

- 失敗の筋: 抽出候補や `replay_case_candidates` を `outcome_judgments` の確認なしに件数や最終 replay case id に使い、LLM judge の意味判定を通っていない値が digest に出る。
  確かめ方: `scripts/tests/review-digest.test.sh` で候補が抽出にあっても `outcome_judgments` が無い・抜けている分類 JSON を拒否し、revert / fix_forward / not_outcome / cannot_judge の判定だけを件数に反映し、抽出段階の attribution hint を確定根拠として表示しないことを確かめる。
- 失敗の筋: 分母を間違えたり 0 件で割ったりして、週次ダイジェストの revert 率が狂う。
  確かめ方: `scripts/tests/review-digest.test.sh` で率の分子・分母と 0 件時の表示を固定入力で確かめる。
- 失敗の筋: judge が原因 PR を返さない outcome から replay case id を作り、推測のケースを #1030 へ渡す。
  確かめ方: `scripts/tests/review-digest.test.sh` で judge が確認した原因 PR だけから id を作り、抽出段階の `replay_case_candidates` をそのまま最終 id に使わないことを確かめる。

## digest 側の失敗の筋（最終）

- 失敗の筋: 抽出候補や `replay_case_candidates` を `outcome_judgments` の確認なしに件数や最終 replay case id に使い、LLM judge の意味判定を通っていない値が digest に出る。
  確かめ方: `scripts/tests/review-digest.test.sh` で `schema 2 is rejected when outcome candidates exist`、`missing outcome judgments key is rejected`、`incomplete outcome judgments are rejected`、`outcome judgments outside candidates are rejected`、`does not present extraction attribution hints as confirmed evidence` を確かめる。
- 失敗の筋: 分母を間違えたり 0 件で割ったりして、週次ダイジェストの revert 率が狂う。
  確かめ方: 同じテストで `renders outcome headline metrics`、`zero merges render a zero revert rate`、`legacy extraction without outcomes is explicit` を確かめる。
- 失敗の筋: judge が原因 PR を返さない outcome から replay case id を作り、推測のケースを #1030 へ渡す。
  確かめ方: 同じテストで `links outcome details and replay case identifiers` と、judge の `cause_prs` が空の入力で未特定の内数・詳細・replay id が契約どおりになること（`empty judge cause_prs renders unattributed count despite extraction hints`、`extraction candidate_cause_prs do not create replay case identifiers`）を確かめる。
- 失敗の筋: 小数・bool の schema 版を数値比較で通し、未対応の形の入力を archive・digest が受け入れる。
  確かめ方: 同じテストで `non-integer classification schema versions are rejected`・`boolean classification schema versions are rejected`・`inconsistent extraction` の各系と、`scripts/tests/review-improvement.test.sh` で `float classification schema is rejected by archive`・`float extraction schema is rejected by archive` を確かめる。
- 失敗の筋: 現行 schema の抽出から `outcomes` が欠けても旧抽出として扱い、schema 2 の分類と「データなし」の digest を通す。
  確かめ方: 同じテストで `inconsistent extraction (schema3-no-outcomes)`・`inconsistent extraction (schema3-null-outcomes)`・`inconsistent extraction (schema2-with-outcomes)` を確かめる。
- 失敗の筋: `merged_pr_count` が候補の異なる PR 数を下回る矛盾した入力を通し、分母が分子を下回る digest が出る。
  確かめ方: 同じテストで `merged_pr_count below the distinct candidate PR count is rejected` を確かめる。
- 失敗の筋: 同じ remediation PR が複数の種別の候補から同じ指標に確定したとき、候補 id ごとに数えて 1 PR を分子に 2 回入れる。
  確かめ方: 同じテストで `same PR confirmed as revert from two candidate types is counted once` を確かめる。
- 失敗の筋: 較正の実出力で `cause_prs` を欠いても空配列に読み替えられ、形の崩れた出力で較正が通る。
  確かめ方: `docs/agents/command-team-details.md` の較正の比較が `cause_prs` を配列そのもののまま比較し、欠落・`null`・`false` を空配列とみなさないことを確かめる。

## 実装者メモ（round 3）

対象 head: 679e9cffa26be16e8a1d4371b283e2e4ad75a722

1. 詰まった箇所: 手順 4〜6: archive-only 再開では完全な再抽出を保存用の縮約形へ戻すと digest の入力が変わるため、archived outcomes だけを移す形に直した。修飾参照は rollback・fix-forward の各経路で同じ owner/repo 判定が要り、最初の実装コミットを素の `git commit` で作って push の名義ゲートに止められたため、`scripts/agent-gh dev git commit` で作り直した。
2. 曖昧だった文: `docs/agents/review-outcome-metrics.md` の「修飾した他リポジトリの参照はローカル PR に解決しない」
3. 仮定と解釈: `owner/repo#123` の owner/repo が現在の repository と一致する修飾参照はローカル参照として扱い、他リポジトリだけを除外した。日本語・英語の rollback と修正の因果参照に同じ判定を当てた。archive 復元で分類は archived record に戻し、抽出は range・repo・PR 情報を残して outcomes だけを archived record に合わせると決めた。
4. 足りなかった情報・検証手段: `/tmp` の所有者と権限では `verify-run.test.sh` が落ちるため、`TMPDIR` を作業ツリー外の検査を通る場所に向ける必要があった。同じ remediation PR が revert と fix-forward の両方に上がる場合の件数の扱いは仕様に無く、must-fix でない nit のためこの round では変えていない。
5. 改善案: outcome candidate の重なり方（同じ PR が revert と fix-forward の両方に上がる場合の数え方）を `docs/agents/review-outcome-metrics.md` に明文化する。

使ったスキル: implement-issue, write-pull-request, `.agents/skills/diagnosing-bugs`（verify の環境切り分け）

## 失敗の筋の見直し（round 4）

- 失敗の筋: archive 復元がローカルの cache と入力ファイルを正しい信用境界で扱わず、別の保存先 Issue の outcomes を持ち込む・所有者専用の抽出内容を広げる・通常ファイル以外の入力で待ち続ける。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、別 state issue の cache を復元しないこと、復元 extract と再作成 cache の mode 600、通常ファイル以外の拒否を確かめる。

## 失敗の筋（round 4 の最終）

- 失敗の筋: archive 復元がローカルの cache と入力ファイルを正しい信用境界で扱わず、別の保存先 Issue の outcomes を持ち込む・所有者専用の抽出内容を広げる・通常ファイル以外の入力で待ち続ける。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、別 state issue の cache を復元しないこと、復元 extract と再作成 cache の mode 600、通常ファイル以外の拒否を確かめる。

## 実装者メモ（round 4）

対象 head: 5c56816eb96708bdc8a86444de59a5e7dbff4227

1. 詰まった箇所: `scripts/review-improvement`: 復元元の provenance、atomic 置換後の権限、通常ファイルの検査が同じ復元経路に集まっていた。先に書いた 4 件の回帰テストは実装修正前に終了コード 1 で失敗し、修正後は 58 件とも通った。
2. 曖昧だった文: 「対象週の機械記録だけがすでにあり、ローカルに extract.json だけがあるときは、cache の classification.json をその週の入力に復元する。」（`docs/agents/command-team-details.md`「候補化と効果測定の記録」）
3. 仮定と解釈: cache は復元権威ではなく、現在の `--repo`・`--state-issue` から取得して作成者・未編集・完全性を確認した機械記録だけを復元元にすると置いた。ローカルの機械記録は非公開リポジトリ由来の本文を含みうるため、既存ファイルが広い権限でも 0600 を超えない atomic 置換にし、従来の umask 互換より strict 側を選んだ。
4. 足りなかった情報・検証手段: 既存ファイルの mode だけでは、利用者が意図して広げた権限か以前の writer が残した権限かを区別できなかった。GitHub の必須チェックは Draft 抑止で未実行のため、引き続きローカル verify が検証根拠になる。
5. 改善案: `docs/agents/command-team-details.md`の「候補化と効果測定の記録」に「復元元は cache ではなく現在の repo/state issue から検証した完全な機械記録」と足す。

使ったスキル: implement-issue, write-pull-request

## 実装者メモ（round 5）

対象 head: fdf5de138b4f99986bc0776d90f58ee033541b56

1. 詰まった箇所: `docs/agents/review-outcome-metrics.md`: pr-size が上限ちょうどのため、集計時期と参照接頭辞の説明を同じ行数の文へ置き換えた。
2. 曖昧だった文: 「週次手順を扱う PR #1140 で両方の記述をそろえてください。」（PR #1128 review 6299536131・6296250553）
3. 仮定と解釈: `docs/agents/command-team-details.md` は split-plan で PR #1140 の範囲なので、この PR では触らず、レビュー担当が指定した PR #1140 で正本をそろえると解釈した。それ以外の `[文書のずれ]` はこの PR で直す。
4. 足りなかった情報・検証手段: `mise run verify` は yank された `owned_ttf_parser 0.25.1` の `deny-check` で止まり、変更を退避した同じツリーでも再現した。Issue #1148 の修正待ちなので、push は `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で行う。
5. 改善案: `docs/agents/implement-issue-details.md`の「修正依頼の round」に「レビュー担当が nit の修正先を別 PR と指定したときは、ラウンドサマリーに帰属を書く」と足す。

使ったスキル: implement-issue, receiving-code-review

## 実装者メモ（main 取り込み round 6）

対象 head: b4820b594aed9573a1775ae08d379316f0bcc1a9（origin/main の merge commit）

1. 詰まった箇所: `scripts/tests/review-extract.test.sh`: main の notify/verify fixture（PR 143–176）と outcome fixture（PR 150–185）が同じ PR 番号帯を使っていたため、両方を残すと pulls.json に同じ番号の別内容 PR が並び抽出が壊れた。outcome 側を +100（250–285）へ振り直し、fixture 本文の因果参照（`#150` など）・`files-N.json`・空 reviews/comments/timeline・断言・replay case id を一体で移した。`Closes #NNN`・`example/other#`・`other/tool-#` など解決しない参照は据え置いた。
2. 曖昧だった文: skill implement-issue「両立する変更は両側残す。片方を採るときは、落とした側と理由を round サマリーに書く」
3. 仮定と解釈: 片方を落とした箇所は 2 件。(a) outcome fixture の番号: main 側の番号を残し outcome 側を移した。main 側は notify の open-interval・head repo 照合の基盤で触ると意味が変わり、outcome 側は番号が識別子でしかないため移しても意味が変わらないと判断した。(b) schema version の pin: main は workflow_runs 追加で schema を 2 に据えたが、outcome 追加で schema 3 への意図的な bump がすでにあるため、pin を 3 に更新した（pin の意図＝不用意な変更の検出は保たれる）。
4. 足りなかった情報・検証手段: main の window fixture（PR 900/901）は timeline を書かず、main 取り込み後の抽出器が timeline を取るため `same-files cause lookup does not depend on the extraction start` が fatal で落ちた。window fixture に空の timeline-900/901 を足して直した。client/ は main 側で大きく育っており、bun の cache を worktree の外（/dev/shm）に置かないと hk-check が cache 内のファイルを trailing-whitespace で落とす。
5. 改善案: `docs/agents/implement-issue-details.md` の main 取り込みの節に「fixture の PR 番号帯が衝突したら、意味を持たない側を一体で振り直す」と足す。

使ったスキル: implement-issue

push の状態: `TMPDIR=/dev/shm mise run verify` は exit 0（`script-test: 107 tests ok`、`Finished in 594.62s`）。push は pr-size ゲートが +817/-32（上限 +800）で止めた。pr-size 例外は取らず PR を分ける 12/14 の hatai 決定に従うため、分割案を別途出す。

## 実装者メモ（分割 round 7）

対象 head: 9898f7a48f6db1d278f2daa52fc61b17f3405abd（切り分けコミット + origin/main 取り込み後）

1. 詰まった箇所: 切り分けではないが、main 取り込み時に `scripts/review-improvement` を main 版に戻すコミット（`231613b71`）を先に入れたため、main（61800fa6d）の merge は競合なしで済んだ。コミットが抽出系と archive 系の両方を触っていたためファイル単位の切り戻しを選び、履歴の書き換えはしなかった。
2. 曖昧だった文: 改訂 split-plan（2026-12-18 23:16 JST）の「`scripts/review-improvement` とそのテストは `main` 版に戻すコミットを 1 件足す」
3. 仮定と解釈: 「main 版」は取り込み対象の最新 main（61800fa6d、#1238 含む）の版と解釈した。main 側はこのファイルを触っていないため、どの main 版でも同じ内容だった。メモの round 1–6 は PR-A に残す（分割案の表どおり）。
4. 足りなかった情報・検証手段: PR 本文は分割前の範囲（archive 統合を含む）のままなので、push 後に PR-A の範囲へ書き換える。本文更新が verify を必要としないため、検証は切り分け後の head に対する `TMPDIR=/dev/shm mise run verify`（exit 0、`script-test: 108 tests ok`、`Finished in 600.08s`）とする。
5. 改善案: `docs/agents/implement-issue-details.md` の分割の節に「切り戻しコミットを main 取り込みより先に入れると merge の競合を減らせる」と足す。

使ったスキル: implement-issue

## 実装者メモ（レビュー対応 round 8）

対象 head: レビュー対応コミット（pullfrog review 6412612876 への対応）

1. 詰まった箇所: schema 3 受け入れの試験週を `2026-11-06-2026-11-12` に置いたら、fixture が state issue 1023 に archive 済みの週（9 週の index 4）と同じ期間で、内容の差が `archive-conflict` になりテストが落ちた。止まる条件の検証には記録の無い週（`2027-02-01-2027-02-07`）を使う必要があった。
2. 曖昧だった文: 改訂 split-plan「`scripts/review-improvement` とそのテストは `main` 版に戻すコミットを 1 件足す」
3. 仮定と解釈: pullfrog の must-fix（PR-A 単独の着地で main 版 `review-improvement` の `archive`・`candidates`・`measurements` が schema 不一致で終了コード 1 に死ぬ）を実際に再現して確認した。split-plan は「それぞれ単体で壊れない」ことも要求しており両立しないため、「範囲の境目でファイルの帰属に迷う場合は表の趣旨に沿って実装担当が決め PR 本文に記録してよい」の条項に従い、extraction schema の受け入れを `in (2, 3)` に緩める最小限の shim（1 行）と試験 3 件だけを PR-A に入れると決めた。outcome の archive 保存・復元境界の本体は PR-B の範囲のまま動かさない。shim では縮約 extract が schema 2 として作り直されるため、移行期に archive された週の機械記録に outcome は残らないが、週次手順は現在停止中で、再開は PR-B 着地後を想定する。受け入れ条件の帰属は変えていない。
4. 足りなかった情報・検証手段: `JA_TITLE_ROLLBACK_RE` が `JA_BROAD_TITLE_ROLLBACK_RE` の厳密な部分集合であることを、末尾パターン 7 通りの包含確認と生成した 2000 入力（広い側の取りこぼし 0）で確かめてから狭い側を削った。同じ PR の revert・fix-forward の両属は、候補と判定が種別ごとに独立で原因 PR が異なりうるため、それぞれの指標に 1 件ずつ数えると `docs/agents/review-outcome-metrics.md` に明記した（round 4 の改善案どおり）。
5. 改善案: `docs/agents/implement-issue-details.md` の分割の節に「分けた PR の片側だけが main に入る期間について、main 側の手順が止まらないかを分ける前に確かめる」と足す。

使ったスキル: implement-issue, receiving-code-review

## 実装者メモ（レビュー対応 round 9）

対象 head: レビュー対応コミット（review 6414063379 への対応）

1. 詰まった箇所: fixture の週をまたぐ files 取得は、fix 候補そのものだけでなく 3 日窓に入る先行 PR にも及ぶため、新しい revert fixture（286・287）に files fixture が無いと抽出全体が終了コード 1 で落ちた。空の files を足して直した。
2. 曖昧だった文: review 6414063379 must-fix「本文の照合済み参照やコミットで対象が解決したときはその結果を使い、件名照合だけで原因候補を出す場合は一意に解決できるようにすること」
3. 仮定と解釈: 照合済み参照（`Reverts #N`・`This reverts commit`）に加え、GitHub が生成する引用件名末尾の `(#N)` も番号の特定と同じ段に置き、これらで 1 件でも解決したときは件名の一致を使わないと決めた。件名の一致は照合済み参照が無いときだけ、一致が 1 件のときに限る。同一件名の先行 PR を持つ fixture で、本文参照ありの PR は指定された対象だけ、本文参照なしの PRは候補に残るが原因を持たないことを確かめた。
4. 足りなかった情報・検証手段: 既存 fixture の plain PR #258 の件名を #259 と同じに変えるだけで同名衝突を作れた。件名は原因解決以外で使われないため、他の断言への影響は無い。
5. 改善案: `docs/agents/implement-issue-details.md` に「fixture の週次抽出では、窓に入る先行 PR の files fixture も要る」と足す。

使ったスキル: implement-issue, receiving-code-review

## archive 境界の修正（PR #1149）

この節内の round は PR #1149 のレビュー round を指す。

### 失敗の筋（実装前）

- 失敗の筋: 別リポジトリで抽出した週の input を現在の `--repo` の週次機械記録に保存する、または保存済みの分類を別リポジトリの抽出へ復元し、公開境界と週の帰属を崩す。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、extract の `repo` が `--repo` と違う週は archive の投稿も restore の classification 復元も行われないことを確かめる。
- 失敗の筋: digest ディレクトリの上位が symlink のときにパス文字列で読み書きし、検証した作業ディレクトリの外にあるファイルを読み込み、または書き換える。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、symlink した親経由の digest では分類が復元されず、エラーに symlink と出ることを確かめる。

### 失敗の筋（最終）

- 失敗の筋: 別リポジトリで抽出した週の input を現在の `--repo` の週次機械記録に保存する、または保存済みの分類を別リポジトリの抽出へ復元し、公開境界と週の帰属を崩す。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、extract の `repo` が `--repo` と違う週は archive の投稿も restore の classification 復元も行われないことを確かめる。
- 失敗の筋: digest ディレクトリの上位が symlink のときにパス文字列で読み書きし、検証した作業ディレクトリの外にあるファイルを読み込み、または書き換える。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、symlink した親経由の digest では分類が復元されず、エラーに symlink と出ることを確かめる。

### 実装者メモ（round 1）

対象 head: d9d59c9d2af1503d814a5bbda2792bfd1899bb97

1. 詰まった箇所: `scripts/review-improvement`: main の restore は cache を読む形のままで、親 PR の archived record 復元と outcomes が無い。round 5 の 2 件だけに絞り、cache を復元権威にする既存の意味はこの PR で変えなかった。
2. 曖昧だった文: 「digest・cache・week ディレクトリを検証したディレクトリ記述子で開き、その記述子を基点に JSON の読み取りと atomic 置換を行う extract パス固定」（Issue #1111 の改訂 split-plan）
3. 仮定と解釈: main では extract 自体を復元で書き換えないため、実際に行う JSON の読み取りと cache・classification の書き込みをすべてディレクトリ記述子基点にすると置いた。extraction-only の週を含め、どれか 1 週でも `repo` が違えば投稿前に止めると解釈した。
4. 足りなかった情報・検証手段: 親 PR の outcomes 復元と競合したときの最終形は、親マージ後に main を取り込むまで確かめられない。Draft 中は GitHub の必須チェックが走らず、ローカル verify が検証根拠になる。
5. 改善案: `docs/agents/implement-issue-details.md` の「積み上げ PR」に「main 基準の security 子 PR では、親 PR が直す既存の問題を子 PR で直さず、親マージ後の競合解決で統合する」と足す。

使ったスキル: implement-issue, write-pull-request

### 失敗の筋（round 2 の最終）

- 失敗の筋: 保存先リポジトリを切り替えたあと、現在の `--repo` の保存先 Issue に無い週の cache が残り、その分類を同じ週名の抽出へ復元する。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、cache にだけある別リポジトリの週が restore されないことを確かめる。
- 失敗の筋: digest と cache の親を別々に開くあいだに親が差し替わり、cache の書き込み先が digest と別の実ディレクトリになる。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、親の差し替えを差し込んでも digest と cache が同じ親に留まることと、所有者の書き込み権限の無い親を拒否することを確かめる。
- 失敗の筋: digest ディレクトリの中から `--digest-dir .` を渡すと、現在のディレクトリを開けずに candidates・measurements が止まる。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、digest ディレクトリに入って `--digest-dir .` の candidates が JSON を返すことを確かめる。

### 実装者メモ（round 2）

対象 head: 10cb15073dea3609fb130897f10d85ada98e08d6

1. 詰まった箇所: `scripts/review-improvement`: cache は毎回 archived record から書き直すが、現在の repo に無い週は残るため、restore を archived の週に限った。
2. 曖昧だった文: 「復元元を現在のリポジトリの保存先 Issue で確認できた記録に限定するなど、出所を照合してください。」（PR #1149 review 6299541474）
3. 仮定と解釈: restore 前に sync が archived 週の cache を書き直すので、cache の分類自体を再照合せず、archived に無い週を読まない形で出所を固定すると置いた。cache をやめて record を直接読む形は親 PR との統合を大きくするため選ばなかった。
4. 足りなかった情報・検証手段: 別利用者が親を入れ替える race は CLI の外から決定的に再現できず、`scripts/tests/patrol-state-update.test.sh` と同じく OS 呼び出しを差し替える fault injection で確かめた。
5. 改善案: `docs/agents/implement-issue-details.md`の「手順 6 の詳細」に「パス競合の fault injection は patrol-state-update.test.sh の import 形式を参照する」と足す。

使ったスキル: implement-issue, receiving-code-review, tdd（seam: `scripts/review-improvement` の CLI と検証済みディレクトリ記述子の境界）

### 失敗の筋の見直し（round 3）

- 失敗の筋: cache を経由した復元が、同じ親ディレクトリを共有する並行する別の保存先の run の cache 更新と重なり、現在の保存先 Issue で確認した記録と違う分類を同じ週名の抽出へ復元する。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、cache に別の保存先の分類が残る状態を再現し、復元内容が現在の保存先の記録と一致することを確かめる。
- 失敗の筋: `--digest-dir` に cache と同じ実ディレクトリを指定すると、cache 同期が入力の `extract.json` を縮約形で上書きし、`repo` を失った入力が次回の照合で拒否される。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、cache ディレクトリを digest として指定した run が入力を変えずに拒否されることを確かめる。
- 失敗の筋: 週名の形に一致するが暦上無効な名前の通常ファイルや空ディレクトリで `archive` が `ValueError` で止まり、`--apply` では GitHub への投稿後に途中停止する。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、無効な名前を置いても archive が終了コード 0 で有効な週を復元することを確かめる。

### 失敗の筋（round 3 の最終）

- 失敗の筋: cache を経由した復元が、同じ親ディレクトリを共有する並行する別の保存先の run の cache 更新と重なり、現在の保存先 Issue で確認した記録と違う分類を同じ週名の抽出へ復元する。
  確かめ方: `scripts/tests/review-improvement.test.sh` の `restore uses the verified record when the cache holds another state issue classification` で、cache に別の保存先の分類が残る状態を再現し、復元内容が現在の保存先の記録と一致することを確かめる。
- 失敗の筋: `--digest-dir` に cache と同じ実ディレクトリを指定すると、cache 同期が入力の `extract.json` を縮約形で上書きし、`repo` を失った入力が次回の照合で拒否される。
  確かめ方: `scripts/tests/review-improvement.test.sh` の `archive refuses a digest dir that is the cache dir` で、cache ディレクトリを digest として指定した run が入力を変えずに拒否されることを確かめる。
- 失敗の筋: 週名の形に一致するが暦上無効な名前の通常ファイルや空ディレクトリで `archive` が `ValueError` で止まり、`--apply` では GitHub への投稿後に途中停止する。
  確かめ方: `scripts/tests/review-improvement.test.sh` の `week-shaped names with invalid dates are skipped` で、無効な名前を置いても archive が終了コード 0 で有効な週を復元することを確かめる。

### 実装者メモ（round 3）

対象 head: fc8fe4cbf66b537f4b9547817bc569b7ee99dac3

1. 詰まった箇所: `scripts/review-improvement`: round 2 では sync の cache 書き直しで復元の出所が固定できると置いたが、同じ親を共有する別の保存先の run と cache 更新が重なりうるため、復元は検証済みの record の分類を直接使う形に変えた。
2. 曖昧だった文: 「両方の保存先に同じ週がある場合も、復元内容が現在の保存先の記録と一致することを確かめてください。」（PR #1149 review 6300404369）
3. 仮定と解釈: cache は週次分類の入力へ広げる読み取り専用の写しにとどめ、復元の権威ではないと置いた。単一の run では sync の書き直しで cache が記録と一致するため、欠陥は並行実行の重なりでのみ現れると解釈し、cache 更新を無効化する fault injection で確かめた。暦上無効な週名は入力の検証ではなく復元の探索側の問題と解釈し、検証済みの記録の週名で照合する形に変えた。
4. 足りなかった情報・検証手段: 実際の並行実行はタイミングに依存し決定的に再現できない。verify の木の印には untracked の `scripts/__pycache__` が入るため、push ゲートの前に消す必要があることを確認した。
5. 改善案: `docs/agents/implement-issue-details.md` の「手順 6 の詳細」に「verify の前に `python3 -m py_compile` などで `__pycache__` を作ったときは消してから verify する」と足す。

使ったスキル: implement-issue, receiving-code-review, tdd（seam: `scripts/review-improvement` の cache 更新と復元の境界）

### 失敗の筋の見直し（round 4）

- 失敗の筋: 初回の走査のあと復元の読み取りの前に抽出元が別リポジトリへ差し替わり、復元側の照合が無ければ別リポジトリの抽出へ分類を書き込む。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、走査後に抽出元を差し替える fault injection を行い、終了コードの失敗と分類を書き込まないことを確かめる。
- 失敗の筋: cache のルートや週ディレクトリが symlink だと、cache の書き込みが検証した作業ディレクトリの外へ出る。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、cache のルートと週をそれぞれ symlink にして、拒否されることとリンク先が変わらないことを確かめる。

### 失敗の筋（round 4 の最終）

- 失敗の筋: 初回の走査のあと復元の読み取りの前に抽出元が別リポジトリへ差し替わり、復元側の照合が無ければ別リポジトリの抽出へ分類を書き込む。
  確かめ方: `scripts/tests/review-improvement.test.sh` の `restore rejects an extraction whose repo changes after the initial scan`。復元直前の照合を外す変異でこの試験が失敗することを確かめた。
- 失敗の筋: cache のルートや週ディレクトリが symlink だと、cache の書き込みが検証した作業ディレクトリの外へ出る。
  確かめ方: `scripts/tests/review-improvement.test.sh` の `archive rejects a symlinked cache root` と `archive rejects a symlinked cache week`。`open_child_dir` から `O_NOFOLLOW` を外す変異で両方の試験が失敗することを確かめた。

### 実装者メモ（round 4）

対象 head: 6bd97bd32f3be6a2ce38e43ed624d3631f2ae0c6

1. 詰まった箇所: `scripts/tests/review-improvement.test.sh`: 復元時の repository 照合は既存の試験が初回の走査で止まる形しか確かめておらず、復元側の照合が無くても通っていた。cache 開放の symlink 拒否も同じで、防御はあるが試験が支えていなかった。
2. 曖昧だった文: 「初回の走査後に復元対象の抽出元が変わる条件で、復元側が終了コードで失敗を返し、分類を書き込まないことを確かめてください。」（PR #1149 review 6301601578）
3. 仮定と解釈: 単一の run の内側で入力が変わる条件は並行する書き換えでのみ起きると解釈し、`load_weeks` を包む fault injection で走査後の差し替えを再現した。試験の追加が目的の指摘なので、変異検証で試験が防御を捉えることを確かめるまでを対応と置いた。
4. 足りなかった情報・検証手段: mutation testing の仕組みは repo に無く、防御を一時的に外して試験が落ちることを手で確かめる形にとどまる。
5. 改善案: `docs/agents/implement-issue-details.md` の「手順 6 の詳細」に「防御の試験を足す指摘では、防御を外す変異で試験が落ちることを確かめ、確かめたことを PR 本文に書く」と足す。

使ったスキル: implement-issue, receiving-code-review, tdd（seam: `scripts/review-improvement` の復元と cache 開放の境界）

### 実装者メモ（round 5・main 取り込み）

対象 head: d338ff314a4cb5c84a2b2beab1506a727593c4ad（origin/main の merge commit）

1. 詰まった箇所: `scripts/review-improvement` の `load_weeks`: このブランチは digest 走査を検証済みディレクトリ記述子の基点に書き換えており、main は extraction schema 3 を受け入れる変更（`a04559a48`）を同じ関数に入れていた。merge-base から main 側の差分を確かめると schema 受け入れだけだったため、fd 基点の構造を残したまま schema の判定だけを `(2, 3)` にそろえる形で両立させた。
2. 曖昧だった文: 「最新の main を取り込みコンフリクトを解消し」（見張りからの継続指示）
3. 仮定と解釈: `docs/worklogs/issue-1111.md` の add/add は、outcome 側（main）を正史として先に置き、このブランチの記録は「archive 境界の修正（PR #1149）」の節に見出しを一段下げて連結すると置いた。round 番号が両側で重なるため、節の頭で round は PR #1149 のレビュー round を指すと明記した。落とした側は無い。
4. 足りなかった情報・検証手段: hk の pre-commit が `client/apps/desktop` の依存未インストールで止まり、`bun install` は既定の cache ディレクトリが read-only で失敗した。`BUN_INSTALL_CACHE_DIR` を書ける場所に向けて入れ直すと通った。
5. 改善案: `docs/agents/implement-issue-details.md` の main 取り込みの節に「bun の cache が read-only のときは `BUN_INSTALL_CACHE_DIR` で書ける場所に向ける」と足す。

使ったスキル: implement-issue


## 実装者メモ（digest 側 round 1・main 取り込み）

対象 head: 11848d12fd18bbb1f9c15d49fc0785cff3bcfa18（origin/main の merge commit）

1. 詰まった箇所: digest 実装時のメモが無かったため、この round で実装と main 取り込みを併せて記す。main 取り込みは conflict なく進み、`docs/agents/command-team-details.md` と `docs/worklogs/issue-1111.md` は自動で両側が残った。
2. 曖昧だった文: 「週次手順の schema 整合を確認して」（見張りからの継続指示）
3. 仮定と解釈: 整合の確認は、抽出が出す schema 3（`outcomes.candidates`）と digest が fail-closed に検証する分類契約（schema 3・`outcome_rubric_version: 1`・候補ごとの `outcome_judgments`）、較正ファイルの形、週次手順の記述の 4 点が互いに食い違わないことと置いた。週次手順が書く archive 復開時の outcomes の写し取りは PR-B（review-improvement の archive 復元統合）の実装を前提とする先行的な記述で、本番分類と定期投稿は分類環境の分離まで止まっているため、この PR では文書どおりの運用が始まらないと解釈した。
4. 足りなかった情報・検証手段: 抽出の `rules_version` は digest・週次手順のどこからも検証されず、意味判定は rubric 版だけを見る形が現行の契約である。`rules_version` の不一致を digest が拒否すべきかは仕様に無く、現行どおり検証しないままにした。
5. 改善案: `docs/agents/review-outcome-metrics.md` に extraction の `rules_version` と rubric 版の対応（どちらを何が検証するか）を書く節を足す。

使ったスキル: implement-issue

## 実装者メモ（digest 側 round 2・archive shim）

対象 head: 97c915f1b3c35aec4e87449a9c2b20ffe727f20e（署名なし。理由は round 3 のメモを参照）

1. 詰まった箇所: なし。hatai の決定（2026-12-19 23:58 JST、Issue #1111 のコメント）どおり、(a) schema 3 分類を archive が通す最小限の shim をこの PR に入れ、週次手順の outcomes の写し取り・照合の記述を PR-B 前提の予定の記述に調整し、小さい指摘 3 件を併せて直した。
2. 曖昧だった文: 「週次手順の outcomes の写し取り・照合の記述を『PR-B で有効になる』予定の記述に調整する」（決定コメント）
3. 仮定と解釈: 調整は写し取り・照合を実効のある手順として残したまま注記を足すのではなく、現行で実効の無い outcomes の写し取り・照合の記述それぞれを「PR-B で有効になる予定の記述」と明示し、実効の記述からは outcomes を外す形と解釈した。現行の週次機械記録は outcomes を保存しない（`machine_week` が落とす）ため、復元される分類は outcome を持たず、outcomes を持つ抽出の週は digest が schema 不一致で止まる。よって再開経路は PR-B まで outcomes を持つ週には使えないことを明記した。outcome の archive 保存・復元は決定どおり PR-B の範囲のままとし、shim は `classification_rows` の schema 受け入れを (2, 3) に広げるだけに留めた。
4. 足りなかった情報・検証手段: pullfrog が挙げた fail-closed 分岐のうち、`outcome_rubric_version` の `true`・`1.0` 素通しは実際の欠陥だったため digest 側を厳格化し（整数かつ bool でない 1 のみ受け入れ）、重複 outcome 判定・不正な `cause_prs`（bool・負数）・空白 `basis`・非整数の rubric 版・不正な `merged_pr_count`（負数・bool）の拒否を試験に固定した。schema 3 分類が archive・candidates・measurements・読み取り専用 archive を止めないことも試験に固定した。
5. 改善案: PR-B で outcome の archive 保存・復元を実装するとき、週次手順の PR-B 予定の記述を実効の記述に戻し、復元分類が schema 3 を保つことを試験で固定する。

使ったスキル: implement-issue

## 実装者メモ（digest 側 round 3・#1149 着地後の main 取り込み）

対象 head: 1f00f9e1c64b8f85545b29d3bd2ff0b3490145cb（署名なし。merge commit を含む混合範囲のため再署名スキップ）

1. 詰まった箇所: なし。PR #1149 が main にマージされ conflict になったため、決定（「後にマージする側で解消する」）どおりこのブランチで解消した。
2. 曖昧だった文: 「後にマージする側で解消する」（hatai の決定コメント、Issue #1111、2026-12-19 23:58 JST）
3. 仮定と解釈: `scripts/review-improvement` は自動マージで両立した（#1149 の fd 基点の構造と repo 境界の検査を保ちつつ、この PR の `classification_rows` の schema (2, 3) 受け入れも残る）。`docs/worklogs/issue-1111.md` の add/add は main（#1149 側）を正史として先に置き、このブランチの digest 側メモをあとに連結した。落とした側は無い。outcome の archive 保存・復元は #1149 側にも無く、PR-B の範囲のまま変わらないことを確かめた。
4. 足りなかった情報・検証手段: 作業用の `/tmp/pelway-1140` の worktree が /tmp の掃除で消えていた。コミットはオブジェクトストアに残っていたため `git worktree prune` と再 add で復元し、ロスは無かった。round 2 のコミット `97c915f1b` は author メールの id を誤って `219542741+pelway-dev[bot]@users.noreply.github.com` とした（正しくは `354990214+pelway-dev[bot]@users.noreply.github.com`）ため、agent-gh-resign が再現を拒否し、署名なしのまま残っている。単一コミットの範囲だったため正しいメールなら署名付きにできた。force push は打てないため、この round のサマリーと PR に明記する。
5. 改善案: `docs/agents/implement-issue-details.md` のコミット手順に、App のメールアドレスを `scripts/agent-gh-resign` の対象 App 表示か git log の既存コミットから確かめてから使う一文を足す。`/tmp` の worktree は掃除されうるため、長期の作業はホーム直下か定期的にコミットを積む運用にする注意を足す。

使ったスキル: implement-issue

## 実装者メモ（digest 側・レビュー対応 round 1）

対象 head: 5d452705c665173064dc46429b0376a5686a2a0d

1. 詰まった箇所: なし。codex review 6424931369 の must-fix 7 件はいずれも実在の欠陥で、退行検出のある試験を先に書いてから直した。judge の `cause_prs` が空の試験 fixture を最初に書いたとき、dual 用の分類を汚染した変数から写して fail したため、元の分類ファイルから読み直す形に直した。
2. 曖昧だった文: must-fix「現行 schema では `outcomes` オブジェクトを必須にし、互換経路を実際の旧抽出に限る」
3. 仮定と解釈: 「実際の旧抽出」は schema 2 で outcomes を持たない抽出と解釈し、schema 3 では outcomes オブジェクトを必須、schema 2 では outcomes の存在を不正入力として拒否する形に置いた。schema 2 で outcomes を持つ組み合わせは抽出器が生成したことがなく、fail-closed の契約に反する緩さになるため。同じ PR の重複確定は、指標ごとに（種別, PR）で一意化し、集計単位は候補ではなく remediation PR であることを `docs/agents/review-outcome-metrics.md` に明記した。重複した判定の原因 PR は round 1 では表示に残る行だけを見ており落ちる筋があったため、round 2 の指摘で重複なく合算する形に直した。較正の `cause_prs` は、比較前の検証コマンドを足すのではなく、jq の投影から `// []` を外して配列そのものを比較する形に置いた。欠落は投影で `null` になり、`null` と `false` はそれぞれそのまま投影に残る。いずれも期待側の配列と必ず食い違うため、差分として検出され較正が止まる。必須フィールドの検証と同じ効果を比較そのものに持たせる方が手順が単純になると判断した。
4. 足りなかった情報・検証手段: devin の round 1 レビューは投稿されないまま終了したため、指揮役の指示で codex の指摘だけに対応した。devin 側の観点が未確認のままである。
5. 改善案: `scripts/review-digest` の入力検証はスクリプト横断で「整数かつ bool でない」の形が増えたため、共通のヘルパーに寄せると読みやすい。

使ったスキル: implement-issue, receiving-code-review

## 実装者メモ（digest 側・レビュー対応 round 2）

対象 head: round 2 サマリー（https://github.com/hatai/Pelway/pull/1140#issuecomment-7887295803）に記録した `9544349c965b9d9d844c107523e369aa01baf643`。メモは自身を収録するコミットの sha を持てないため、確定した head はラウンドサマリーへの参照で示す

1. 詰まった箇所: なし。codex review 6430261222 の must-fix 3 件はいずれも round 1 の修正の残りで、実在の欠陥と確認した。schema 2 の明示的な `null` は `.get()` ではキー不在と区別できないため、キーの有無で検査する形に直した。重複判定の原因は、round 1 で入れた「候補種別が一致する行を残す」選択が judge 確定の原因を落とす筋を自分の fixture で再現して確かめ、重複なく合算する形に直した。
2. 曖昧だった文: must-fix「集計のキーは維持し、同じ種別に確定した判定の原因を保持する」
3. 仮定と解釈: 「保持する」は、同じ指標に確定した重複判定の `cause_prs` を重複なく合算して残る 1 件に載せる意味と解釈した。判定ごとに原因が食い違う場合も、いずれも judge が確定した直接の原因であるため双方を残す。異なる原因の重複と、同じ PR が revert・fix-forward の別指標に 1 件ずつ入る場合を別の試験で固定した。docs の記載揃えの nit では、較正の投影で `false` は `null` にならずそのまま残るため、round 1 メモの説明文を実際の jq の動きに合わせた。
4. 足りなかった情報・検証手段: 作業用の `/tmp/pelway-1140` の worktree が再び /tmp の掃除で消えていた。head は push 済みでロスは無く、`git worktree prune` と再 add で復元した。掃除の対象にならない `~/.cache/agent-sandbox/` 配下に作業場を移した。devin の round 2 レビューはこの対応の時点では未到着である。
5. 改善案: `implement-issue` の作業場の手順に、/tmp は reboot なしでも掃除されうるため worktree はホーム配下の永続パスに置く一文を足す。

使ったスキル: implement-issue, receiving-code-review

## 実装者メモ（digest 側・レビュー対応 round 3）

対象 head: round 3 サマリーに記録する確定後の head を参照（メモは自身を収録するコミットの sha を持てないため、ラウンドサマリーへの参照で示す運用とした）

1. 詰まった箇所: なし。codex review 6430372523 の must-fix は試験の独立性の指摘で、変異テスト（round 2 時点の実装に戻す）で新しい試験が FAIL になることを確かめてから採用した。
2. 曖昧だった文: nit「同じコミットの SHA の代わりに『対応した head』を記録済みのラウンドサマリーへの参照を置ける」
3. 仮定と解釈: 「置ける」は提案であり、sha を直接記す方式のまま次 round で埋める運用より、メモの時点で確定している情報（サマリーの URL）を書く方がプレースホルダーが残らないと判断し、参照方式を採用した。round 2 メモにも遡って同じ形で記入した。schema 3 の欠落・`null` 例は分類の判定を要求する経路と同じ終了コードになるため、抽出側のエラー文を各例で確かめる形にした。schema 2 の `null` は legacy 分類と組み合わせ、拒否が無ければ終了コード 0 になる入力で独立に固定した。
4. 足りなかった情報・検証手段: devin の round 3 レビューはこの対応の時点では未到着である。
5. 改善案: 抽出と分類のどちらの検証で止まったかを区別できない終了コードだけの試験は、エラー文の pin を最初から書く習慣にすると、この種の弱さを実装時に防げる。

使ったスキル: implement-issue, receiving-code-review

## PR-B の失敗の筋（archive 保存・復元）

- 失敗の筋: schema 3 の抽出・分類を週次機械記録へ正規化するとき、outcome 候補・replay case・outcome 判定・rubric 版が落ち、archive 済みの週から outcome 指標を再構成できない。
  確かめ方: `scripts/tests/review-improvement.test.sh` の `archive preserves outcome candidates and replay case identifiers`・`archive preserves outcome judgments and rubric version`・`archive cache preserves outcome extraction and classification`。
- 失敗の筋: archive だけが残った週を別 worktree で再開するとき、再抽出の outcomes が archive 時点と食い違ってもそのまま使われ、週の値が未来の再抽出で変わる。
  確かめ方: 同じテストの `archive-only restore uses archived outcomes over a divergent re-extract`・`restored schema 3 week renders a digest`。
- 失敗の筋: outcome を持たない古い週次機械記録の再開で、再抽出の outcome を混ぜて旧週の意味を変える。
  確かめ方: 同じテストの `archive-only restore keeps legacy weeks without outcomes`。
- 失敗の筋: すでに archive した週のローカル再抽出で outcomes だけが書き換わっても、分類と指摘 id が同じなら競合なしで通り、正本と違う outcome が残る。
  確かめ方: 同じテストの `divergent outcomes stop archive as a conflict`。
- 失敗の筋: outcome 判定の候補 id 不一致・判定漏れ・重複・不正な `cause_prs`・空の `basis` を archive が通し、判定前や壊れた判定が正本に保存される。
  確かめ方: 同じテストの `invalid outcome judgment missing is rejected by archive`・`invalid outcome judgment unknown is rejected by archive`・`invalid outcome judgment duplicate is rejected by archive`・`invalid outcome judgment bad-cause is rejected by archive`・`invalid outcome judgment empty-basis is rejected by archive`・`invalid outcome judgment bad-judgment is rejected by archive`・`invalid outcome judgment bad-rubric is rejected by archive`。
- 失敗の筋: 抽出側の outcomes メタデータ・候補の原因リスト・replay case 参照が壊れていても archive が通り、正本だけが digest の入力検証より緩い。
  確かめ方: 同じテストの `invalid outcome extraction missing-metadata is rejected by archive`・`invalid outcome extraction bad-merged-count is rejected by archive`・`invalid outcome extraction missing-cause-list is rejected by archive`・`invalid outcome extraction bad-replay-candidate is rejected by archive`・`invalid outcome extraction schema2-outcomes is rejected by archive`。
- 失敗の筋: extraction schema 3 と classification schema 2 の未完成の週を正本に保存し、復元しても digest が読めず、後から outcome 判定を足すこともできない。
  確かめ方: 同じテストの `schema 3 extraction with schema 2 classification is rejected by archive`。

## PR-B レビュー round 1 の修正

- 旧い schema 2 の週次機械記録と、outcome を持つ schema 3 の再抽出・再分類が同じ意味の週を指すときは、旧正本が保存していない outcome と版情報を照合しない。これで outcome 導入前の記録が残る週の再実行が `archive-conflict` で止まらない。schema 3 の正本では outcomes・rubric 版・outcome 判定を従来どおり完全一致で照合し、outcome 判定だけを変えた再実行は `archive-conflict` にする。
- extraction schema 3 と classification schema 2 の週は digest が読めない未完成の正本になるため、archive の保存・照合では拒否する。candidates・measurements の読み取り専用の計画では従来どおり指摘分類を読める。hatai の 2026-12-19 の決定が求めた shim は schema 3 classification を通すことであり、schema 3 extraction と schema 2 classification の組を正本にすることではない。PR-A の shim が書いた縮約 record は schema 2 だったため、この組を残す既存の正本移行は要らないと解釈した。schema 3 classification の `outcome_rubric_version` は digest と同じく 1 だけを受け付ける。
- outcome を保存する試験は、分割された週次機械記録を JSON に組み立て直し、outcomes・outcome 判定・原因 PR・replay case id を入力と exact に比べる。復元後の digest でも原因 PR と replay case id を確かめる。

確かめ方: `scripts/tests/review-improvement.test.sh` の `schema 3 re-extract of a legacy archived week stays already archived`、`divergent outcome judgments stop archive as a conflict`、`schema 3 extraction with schema 2 classification is rejected by archive`、`invalid outcome judgment bad-rubric is rejected by archive`、`archive preserves exact outcome extraction judgments causes and replay cases`、`restored schema 3 week renders a digest`。

## PR-B レビュー round 2 の修正

- 正本がすでにある週では、ローカル入力が extraction schema 3・classification schema 2 の移行期の形でも、保存済みの項目だけを照合して正本を使う。未保存の週を新しく正本にするときだけ、この schema の組を拒否する。これで旧い schema 2 の記録が残る週のローカル JSON を消さなくても、`archive --apply`・`candidates --apply`・`measurements --apply` が止まらない。

確かめ方: `scripts/tests/review-improvement.test.sh` の `schema 3 extraction with schema 2 classification beside a legacy archived week stays already archived`、`schema 3 extraction with schema 2 classification beside a legacy archived week does not stop apply scans`。未保存の週では従来どおり `schema 3 extraction with schema 2 classification is rejected by archive`。
