# Issue #1030 の作業ログ（PR #1131 分）

## 失敗の筋（実装前）

- 失敗の筋: 集計スクリプトが LLM 判定の JSON を構文だけで信用し、対象外の行・重複・版情報の欠けを含んだまま適合率・再現率を出す。
  確かめ方: `scripts/tests/pullfrog-eval-report.test.sh` で、固定入力の欠けた行・重複・未知の判定を拒否し、正しい固定入力では期待どおりの件数と Markdown を出すことを確かめる。
- 失敗の筋: 評価ルーブリックが曖昧で、同じ指摘を期待指摘と誤検知のどちらに入れるかが実行ごとに変わる。
  確かめ方: `docs/research/pullfrog-replay-rubric.md` に判定単位・真値・対象クラス・重大な見落とし・版の記録の定義を置き、PR レビューで引用して確かめる。
- 失敗の筋: 実機確認の証拠を覚え書きで済ませ、console 起動・権限・文脈継続のどれをどの実行で確かめたか後から追えない。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` に、実行日時・対象 repo/PR/run URL・画面または出力の観察結果を項目ごとに記録する形を置く。

## 実装中の記録（round 4）

- 固定評価セットの入力 JSON をやめ、`scripts/pullfrog-eval-report` が正本 `docs/research/pullfrog-shadow-operations.md` の 35 件表を直接読むようにした。fixture も同じ表から 35 case を生成する。
- `execution.output_evidence_sha256` と match 段の `output_evidence_sha256` を必須にし、runs/judgment の execution 一致だけでは検出できない、別 run の出力で作った match 判定の使い回しを拒否するようにした。
- `[文書のずれ]` として指摘された rubric の 2 文を、欠けた実行や固定版と違う reviewed SHA が 1 件でもあれば評価全体を拒否する意味にそろえた。未印 nit の `<` escaping はこの round でも直していない。

## 失敗の筋（round 1 の最終）

- 失敗の筋: LLM judge の出力に fixed set に無い case、固定表と違う SHA、未知の分類・重大さ・採点区分、空の根拠、judge error が混ざると、誤った適合率・再現率が確定値に見える。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、これらの入力を拒否することと、judge error を集計に使わないことを確かめる。
- 失敗の筋: `範囲外` や補助指摘を主採点に入れると、対象版で採点できない問題が適合率・再現率を歪める。
  確かめ方: 同じテストで、`範囲外` の main 採点と対応づけ先との scoring 不一致を拒否し、`out-of-scope` の補助指摘が適合率に入らないことを確かめる。
- 失敗の筋: 同じ期待指摘への重複した Pullfrog 指摘をすべて TP にすると、再投稿の多い実行で適合率・再現率が実態より高く出る。
  確かめ方: 同じテストの `pr662` で、2 件目の重複指摘が FP になり、集計行が `TP=1 FP=1 FN=1` になることを確かめる。
- 失敗の筋: 実行ごとの版の組や対象 repo/PR が欠けると、同じ評価を再現できず、本体実行と copy repo 実行を取り違える。
  確かめ方: 同じテストで、`instructions_sha`・`action_version`・`model_id`・`taxonomy_version`・`run_url`・`started_at`・`target_repo`・`target_pr` の欠落や不正を拒否し、Markdown に版の組と `repo#PR` が出ることを確かめる。
- 失敗の筋: 実機確認や judge 実行を未実施のまま結果表を埋めると、未検証の数字が CI 移行判断に残る。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` の状態表が未確認項目を未確認のまま示し、結果・推奨が未実行と書かれていることを PR レビューで読む。

## 失敗の筋（round 2 の最終）

round 1 の最終で挙げた筋に加え、修正後の差分では次を確かめる。

- 失敗の筋: 最終 judgment JSON の `execution` だけを転記で検査すると、別 PR・別 run・別の版で得た結果を固定版の評価として集計できる。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、runs に無い case、runs と違う execution、run・対象 PR の再利用、対象 repo と違う run URL、本体実行の target 不一致を拒否することを確かめる。
- 失敗の筋: expected/match の一方が欠けたり失敗したりしたまま合成すると、判定不能の case が空の指摘リストとして集計される。
  確かめ方: 同じテストで、case ごとの `judge_stages` の欠落・失敗・利用量合計の不一致を拒否することを確かめる。
- 失敗の筋: JSON の bool/float が版 `1` として通り、`match_expected` の key 欠落が明示的な対応なしと区別できないと、壊れた判定が正しい版の入力に見える。
  確かめ方: 同じテストで、bool/float の版と `match_expected` key の欠落を拒否することを確かめる。

## 失敗の筋（round 3 の最終）

round 2 の最終で挙げた筋に加え、修正後の差分では次を確かめる。実装前の実機記録の筋は、評価記録の台紙を子 PR へ移したため round 3 以降のこの PR の最終版から外した。

- 失敗の筋: 実行記録に実際にレビューした base/head が無いと、runs.json と judgment が同じ誤った実行を転記していても固定版の評価として通る。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、copy 実行の wrong reviewed head と本体実行の wrong reviewed base を、runs と judgment が一致していても拒否することを確かめる。
- 失敗の筋: copy PR の対応表が無い・ずれていると、固定 SHA は正しくても別の複製 PR にレビューを当てた結果を集計できる。
  確かめ方: 同じテストで、copy mode の map 欠落・本体 mode の map・swapped copy PR assignment を拒否することを確かめる。
- 失敗の筋: 期待指摘側と Pullfrog 出力側の重複ルールが矛盾すると、同じ再投稿を 1 件にするか別件にするかが実行ごとに変わる。
  確かめ方: rubric が期待指摘の整理と出力の計数を分けていることをレビューで読み、同じテストの重複指摘が 2 件目だけ FP になることを確かめる。
- 失敗の筋: output tokens の照合に negative fixture が無いと、利用量検査の片方だけが壊れたときに退行を見逃す。
  確かめ方: 同じテストで、output tokens だけを変えた negative variant を拒否することを確かめる。

## 失敗の筋（round 4 の最終）

round 3 の最終で挙げた筋に加え、修正後の差分では次を確かめる。

- 失敗の筋: run の実行記録だけを差し替えると、古い出力で作った match 判定を新しい実行の結果として再利用できる。
  確かめ方: 同じテストで、execution と match 段の `output_evidence_sha256` が違う入力を拒否することを確かめる。
- 失敗の筋: 比較基準を正本ではない写しにすると、runs・judgment・写しが同じ間違った SHA を持ち、固定表と違う版の実行を正しい評価として集計できる。
  確かめ方: 同じテストで、正本の固定表と違う SHA を runs と judgment の両方にそろえた入力を拒否することを確かめる。

## 実装者メモ（round 3、分割後）

対象 head: 13715d2684212c5cd2c2dafbe12cf72c57d6c504

1. 詰まった箇所: round 3 の未 push コミットが hatai 名義で push gate に止められたため、remote head から同じ tree を持つ実装コミットを pelway-dev[bot] 名義で作り直した。分割後の full verify は 1 回目が無関係な conductor-watch-patrol-state の case 10 で落ち、単独再実行は pass、2 回目の `TMPDIR=/dev/shm mise run verify` は exit 0（`script-test: 100 tests ok`、`Finished in 387.51s`）。
2. 曖昧だった文: 「worklog の残り（`docs/worklogs/issue-1030.md` の経緯・実装者メモの完全版）」
3. 仮定と解釈: PR #1131 には最終的な採点基盤を説明する短い記録とこのメモを置き、round 1〜3 の時系列と詳細な経緯は子 PR の完全版に残すと解釈した。受け入れ条件の帰属は変えていない。
4. 足りなかった情報・検証手段: 親 PR のマージ後に子 PR の base を main に確認する手順、BYOK 再設定後の console run、z.ai API key。
5. 改善案: split-plan に worklog を親子へ分けるときの配置例を足す。

使ったスキル: implement-issue, diagnosing-bugs

## 実装者メモ（round 4）

対象 head: 6e921130ace1f2778e1933a41590f5ae244f2499

1. 詰まった箇所: cases JSON と正本の固定表を別入力にすると同じ写し間違いをそろえて通せたため、正本の Markdown を直接読む形に変えた。fixture が 2 case では固定表全体を確かめられないため、正本から 35 case を生成する形にした。実装コミットの full `TMPDIR=/dev/shm mise run verify` は exit 0（`script-test: 100 tests ok`、`Finished in 354.34s`、log: `.eval-workspace/issue-1030/verify-r4-implementation.log`）。push 後に実装コミットは `agent-gh-resign` で署名付き `6e921130ace1f2778e1933a41590f5ae244f2499` に付け替わり、tree は検証時と同じ `809e4c51852ca30c6d2f900e51ed95394b6c02d4` だった。
2. 曖昧だった文: 「実行の出力を識別する値」と「正本または正本から確定した版」
3. 仮定と解釈: 出力証拠は collector が保存したファイルの SHA-256 と解釈し、正本は生成 JSON ではなくリポジトリ内の Markdown 固定表そのものと解釈した。round 1・2 の最終版は行数制限内に収まったため親 PR に戻し、時系列の詳細は従来どおり子 PR の完全版に残す。
4. 足りなかった情報・検証手段: 実際の Pullfrog 出力証拠ファイルを collector がどう保存するかの live データ、BYOK 再設定後の console run、z.ai API key。
5. 改善案: implement-issue に「分割 PR で round ごとの失敗の筋を 800 行以内に残す圧縮例」を足す。

使ったスキル: implement-issue
