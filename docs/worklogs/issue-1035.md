# Issue #1035 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: ドラフト状態の PR での synchronize で verify のジョブが起動し、コストが掛かる。
  確かめ方: `.github/workflows/verify.yml` の各ジョブの `if` の静的な読み取りと、この Issue の PR がドラフトの間の synchronize で verify のジョブが 1 件も起動しないこと（Actions の一覧）。
- 失敗の筋: `types` の追加で `synchronize` や `opened` まで消え、非ドラフトの PR で検査が抜ける。
  確かめ方: `types` に `opened` `synchronize` `reopened` `ready_for_review` の 4 つがあることの静的な読み取りと、PR を ready にした後の synchronize で検査が走ること。
- 失敗の筋: main への push で `cancel-in-progress` が効いたまま、連続マージで検査が打ち切られ、octocov のベースライン artifact が欠ける。
  確かめ方: `cancel-in-progress` が ref 条件付きになっていることの静的な読み取り。実際の挙動はマージ後の main push で確認する（PR 上では検証不可のため静的な確認に留める）。
- 失敗の筋: coverage の `if` を変えたことで main push でも coverage が走らず、octocov のベースライン保存が止まる。
  確かめ方: coverage の `if` が main push（と workflow_dispatch）を含む式であることの静的な読み取りと、集約 verify ジョブが coverage 不在（PR）でも成功で評価されること。
- 失敗の筋: 集約 verify ジョブの `needs` 評価で、coverage が PR でスキップされるようになった結果、needs の結果が success 以外になり必須チェックが落ちる。
  確かめ方: verify ジョブの needs 評価の静的な読み取り（skipped を success 扱いにする分岐の有無）と、この Issue の PR で `mise run verify` チェックが success になること。
- 失敗の筋: security-scan のドラフト抑止を verify とずらし、ドラフト PR で security-scan だけが走り続ける。
  確かめ方: 両ファイルのドラフト条件の静的な読み取りと、ドラフトの間の synchronize で security-scan のジョブも起動しないこと。
