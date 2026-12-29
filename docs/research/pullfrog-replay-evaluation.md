# Pullfrog replay 評価

Issue #1030 と Issue #1271 の評価記録。評価セットと選定根拠は `docs/research/pullfrog-shadow-operations.md`、採点ルーブリックの正本は `docs/research/pullfrog-replay-rubric.md` に記録した版のファイルとする。影の運用なので、測定結果は本番 PR に投稿しない。

## 状態

- 本格的な replay 評価: **実行済み**。固定 35 件に対し、基線測定と、校正したプロンプトによる再測定を実施した。基線の結果は [Issue #1030 comment](https://github.com/hatai/Pelway/issues/1030#issuecomment-7802413653) と[追補](https://github.com/hatai/Pelway/issues/1030#issuecomment-7805011754)、再測定の結果は [Issue #1271 comment](https://github.com/hatai/Pelway/issues/1271#issuecomment-7824217255)に記録されている。
- 測定の扱い: hatai の決定では、Pullfrog を補助レビューとして使い、関門には使わず、測定をここで終える（[Issue #1271 comment](https://github.com/hatai/Pelway/issues/1271#issuecomment-7828530531)）。
- 評価判定閾値: 適合率 0.80、再現率 0.70 を下限とする。どちらの測定でも、Wilson 95% 区間の上限が下限に届かなかった。
- LLM judge: `glm-5.4`、temperature 0、reasoning effort `high`。judge のエラーは合格にしない。費用は z.ai Coding Plan の固定プランで、API は呼び出しごとの USD 価格を返さない。したがって費用の記録は入出力トークン数と呼び出し回数で行う。
- 運用中の workflow が参照する Pullfrog action の版は `.github/workflows/pullfrog.yml` で確認する。この文書には現在版を写さない。測定では、測定ごとに事前登録した版を実行記録と集計引数に残す。

## 評価セットと版

固定評価セットは `docs/research/pullfrog-shadow-operations.md` の 35 件である。正解ラベルは凍結正解ラベル版8 `docs/research/pullfrog-oracle-labels.json`（SHA-256 `6aa34903be3e41a14e59dc11b3d8833d11215cb4654679f3d1dc4093e2753cd9`）で、major 64 件、minor 140 件、除外または未確定 3 件を含む。この SHA-256 のバイト列を測定の正解として固定した。ファイル内の `status` は作成時の候補表示のまま残るが、測定の再現性ではファイルのバイト列と SHA-256 を正とする。検査結果は `docs/research/pullfrog-oracle-labels-validation.json` に記録されている。

測定に使った版の組は次のとおりである。`taxonomy_version` はどの測定でも `1`、実行モデルの記録はどの測定でも `glm-5.4` である。

| 測定 | Pullfrog action | Pullfrog へ渡したプロンプト | judge のルーブリック | 判定対象 |
|---|---|---|---|---|
| 基線 | `v0.1.187` | v2r3 | 版2 | 固定 35 件の replay 出力 |
| 対照実行 | `v0.1.187` | v2r3 | 版3 | 基線と同じ replay 出力を版3で判定し直したもの |
| 再測定 | `v0.1.189` | v3 | 版3 | 固定 35 件を再実行した replay 出力 |

対象は `hatai/Pelway` の元 PR に固定した base/head である。結果は PR に投稿せず、structured output と GitHub Actions の run log から回収した。採用した run では、固定 base/head の fetch、固定 diff の参照、Review mode の選択、投稿系 tool を呼んでいないこと、出力 JSON が `COMPLETED_CONSOLE_ONLY` であることを run log で照合した。

## 集計の手順と定義

1. 各 case の実行で、`target_repo`、`target_pr`、`reviewed_base_sha`、`reviewed_head_sha`、`instructions_sha`、`action_version`、`model_id`、`taxonomy_version`、`run_url`、`run_attempt`、`started_at`、`output_evidence_sha256` を記録する。
2. 凍結正解ラベルを LLM を呼ばない決定的変換で expected findings に変換する。分類の写像は「試験の欠け→テスト不足」「実装・仕様の欠陥／実装の欠陥→設計」「文書整合／文書のずれ→その他」とし、元の分類名を `basis` に残す。
3. match judge が凍結済みの期待指摘、対象版 patch、Pullfrog 出力を読み、Pullfrog 指摘の分類・重大さ・対応づけを返す。match judge に期待指摘を追加させない。
4. `scripts/pullfrog-eval-report` で TP・FP・FN と点推定の適合率・再現率を数える。版は測定ごとに明示する。例えば再測定の入力を集計するときの形は次のとおりである。

```sh
scripts/pullfrog-eval-report --runs runs.json --judgments judgments.json \
  --action-version v0.1.189 --rubric-version 3 \
  --model-id glm-5.4 --taxonomy-version 1
```

`scripts/pullfrog-eval-report` が実装する主集計は版1の定義である。適合率は major と minor を合算した TP/(TP+FP) で、対応づけの無い main scoring の指摘は severity を問わず FP に入る。再現率は、対応づいた major の main scoring 期待指摘 / major の main scoring 期待指摘である。同じ期待指摘への重複対応は 2 件目以降を FP にする。

版2と版3は、minor について「正解外だが正しい」「FP」「未確認」の区別を追加するが、結果の表の TP/FP/FN は測定間で比較できるように版1の定義で示す。基線で報告された major だけの適合率 0.958 は、この版1の合算適合率 0.528 とは別の補助指標である。0.958 は major TP 23 件と major FP 1 件から計算した値で、minor の TP/FP を分母にも分子にも入れない。

Wilson 95% 区間と閾値に対する 3 値判定は、測定作業領域の `tools/eval-report.py` で計算した。リポジトリ内の `scripts/pullfrog-eval-report` は点推定までを決定的に再計算する集計器であり、Wilson 区間と関門判定は実装していない。

旧い集計器が `rubric_version: 1` だけを受け付けたため、測定作業領域に残る判定 JSON には実際の版ではなく `1` と書かれたものがある。再集計するときは、そのメタデータを実際に使った版（基線は 2、対照実行と再測定は 3）に直した写しを作り、同じ版を `--rubric-version` に渡す。

## 結果

| 測定 | TP / FP / FN | 適合率（分子/分母）と Wilson 95% 区間 | 関門 0.80 との比較 | 再現率（分子/分母）と Wilson 95% 区間 | 関門 0.70 との比較 |
|---|---|---|---|---|---|
| 基線 | 38 / 34 / 41 | 0.528（38/72）[0.414, 0.639] | 届かない（上限 0.639 が 0.80 未満） | 0.359（23/64）[0.253, 0.482] | 届かない（上限 0.482 が 0.70 未満） |
| 対照実行 | 38 / 33 / 41 | 0.535（38/71）[0.420, 0.646] | 届かない | 0.359（23/64）[0.253, 0.482] | 届かない |
| 再測定 | 16 / 12 / 54 | 0.571（16/28）[0.391, 0.735] | 届かない（上限 0.735 が 0.80 未満） | 0.156（10/64）[0.087, 0.264] | 届かない（上限 0.264 が 0.70 未満） |

参考の major-only 適合率は、基線 0.958（23/24）[0.798, 0.993]、再測定 0.833（10/12）[0.552, 0.953] である。関門 0.80 はどちらの区間の内側にもあるため、この補助指標だけでは 1 回の実行の合否を断定できない。再現率はもともと major だけの定義であり、版1と版2で変わらない。

再測定で Pullfrog の出力は 35 run 合計 28 件になり、基線の 75 件から減った。指摘 0 件の case は 19 件だった。プロンプト v3 が must-fix 以外を出さない指示である一方、基線で major の期待指摘に対応した 23 件の Pullfrog 指摘のうち 20 件は、Pullfrog 自身が medium または low と付けた層だった。この層が出力から外れたことは、major の検出数が 23 件から 10 件へ下がったことの説明になる。

採用した再測定 35 run のうち 11 件には、時間内に読み終えられなかったファイルや確認の記載があった。801 行以上の差分では、再測定で major を 1 件も見つけられなかった。これらは集計を変えるものではないが、再現率の低さを読むときの条件である。

## judge と Pullfrog の利用量

judge の呼び出し回数とトークン数は次のとおりである。集計 JSON の `judge.calls` は入力契約に合わせて、各 case の決定的変換 1 回を呼び出し数に含める。したがって LLM を実際に呼んだ回数とは 35 件分ずれる。

| 測定 | 実 LLM 呼び出し | 集計 JSON の calls | input tokens | output tokens | 費用 |
|---|---:|---:|---:|---:|---|
| 基線 | 38 | 73 | 1,341,874 | 217,568 | z.ai Coding Plan 固定。呼び出しごとの USD 価格なし |
| 対照実行 | 41 | 76 | 1,474,953 | 305,929 | 同上 |
| 再測定 | 39 | 74 | 1,371,446 | 153,624 | 同上 |

再測定で採用した 35 run の Pullfrog 側トークン使用量は合計 29,055,133（input 2,847,006、cache_read 25,368,896、cache_write 0、output 839,231）だった。基線で採用した 35 run は合計 22,664,744 だった。どちらも z.ai Coding Plan の固定プランで、従量課金の金額は分からない。

## CI 移行への推奨

Pullfrog を主レビューや merge 関門の代替に使わない。hatai の決定どおり補助レビューとして扱い、人または既存のレビュー体制が最終判断を持つ。CI に組み込む場合も、結果は補助信号として表示し、不合格にする関門にはしない。測定は終了したため、この文書の値を根拠に追加の replay 測定を予定しない。
