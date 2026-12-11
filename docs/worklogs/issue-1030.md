# Issue #1030 の作業ログ（PR #1131 分）

## 実装中の記録

- 採点ルーブリック版 1 に、判定単位・期待指摘・対応づけ・分類と重大さ・採点範囲・版の組・expected/match 2 段の LLM judge 出力契約を定めた。期待指摘側の重複整理と Pullfrog 出力側の重複計数は分け、後者は対応づけ規則で 2 件目以降を FP にする。
- `scripts/pullfrog-eval-report` は固定評価セット・`runs.json`・最終 judgment JSON を照合し、schema/rubric version、case の固定 SHA、対象 repo/PR、実際にレビューした `reviewed_base_sha` / `reviewed_head_sha`、run URL、judge 両段の利用量を検査する。本体実行では target PR = source PR、copy 実行では `runs.json` の `copy_prs` と target PR の一致を要求する。
- テストは copy repo と本体 repo の正常系、決定的な集計、41 件の negative variant、runs 欠落・転記不一致、wrong reviewed base/head、copy map 欠落・本体 mode の map・swapped copy PR assignment を確かめる。各拒否では終了コードだけでなく stderr の理由も照合する。
- 改訂 split-plan（Issue #1030 comment 7608347025）に従い、評価記録の台紙 `docs/research/pullfrog-replay-evaluation.md` と時系列の詳しい作業ログは子 PR に分けた。この PR には採点契約・集計スクリプト・検査・この PR 分のメモだけを残す。
- Pullfrog console の 1 件目は誤って tour プロンプトが送られ BYOK 401 で agent が起動しなかったが、基盤 PR は進めてよいとの判断なので、この PR には失敗記録の本文を入れず、子 PR の評価記録に残す。
- 未印の nit だった Markdown 表の `<` escaping は implement-issue の「印のない nit は直さない」に従ってこの round の差分に入れなかった。

## 失敗の筋（PR #1131 の最終）

- 失敗の筋: LLM judge の出力に fixed set に無い case、固定表と違う SHA、未知の分類・重大さ・採点区分、空の根拠、judge error が混ざると、誤った適合率・再現率が確定値に見える。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、これらの入力を拒否し、judge error を集計に使わないことを確かめる。
- 失敗の筋: 実行記録に実際にレビューした base/head と独立した runs.json が無いと、別 PR・別 run・別の版で得た結果や、runs/judgment が同じ誤りを転記した結果を固定版の評価として集計できる。
  確かめ方: 同じテストで、runs に無い case、runs と違う execution、run・対象 PR の再利用、対象 repo と違う run URL、copy/main の wrong reviewed SHA、固定版と違う action/model/taxonomy を拒否することを確かめる。
- 失敗の筋: copy PR の対応表が無い・ずれていると、固定 SHA は正しくても別の複製 PR にレビューを当てた結果を集計できる。
  確かめ方: 同じテストで、copy mode の map 欠落・本体 mode の map・swapped copy PR assignment を拒否することを確かめる。
- 失敗の筋: expected/match の一方が欠けたり失敗したり、judge 両段の利用量合計がずれたりすると、判定不能または別の judge 実行の case が正しい入力に見える。
  確かめ方: 同じテストで、case ごとの `judge_stages` の欠落・失敗・calls/input/output tokens の合計不一致を拒否することを確かめる。
- 失敗の筋: 同じ期待指摘への重複した Pullfrog 指摘をすべて TP にすると、再投稿の多い実行で適合率・再現率が実態より高く出る。
  確かめ方: 同じテストの `pr662-round1` で、2 件目の重複指摘が FP になり、集計行が `TP=1 FP=1 FN=1` になることを確かめる。
- 失敗の筋: `範囲外` や補助指摘を主採点に入れると、対象版で採点できない問題が適合率・再現率を歪める。
  確かめ方: 同じテストで、`範囲外` の main 採点と対応づけ先との scoring 不一致を拒否し、`out-of-scope` の補助指摘が適合率に入らないことを確かめる。

## 実装者メモ（round 3、分割後）

対象 head: 13715d2684212c5cd2c2dafbe12cf72c57d6c504

1. 詰まった箇所: round 3 の未 push コミットが hatai 名義で push gate に止められたため、remote head から同じ tree を持つ実装コミットを pelway-dev[bot] 名義で作り直した。分割後の full verify は 1 回目が無関係な conductor-watch-patrol-state の case 10 で落ち、単独再実行は pass、2 回目の `TMPDIR=/dev/shm mise run verify` は exit 0（`script-test: 100 tests ok`、`Finished in 387.51s`）。
2. 曖昧だった文: 「worklog の残り（`docs/worklogs/issue-1030.md` の経緯・実装者メモの完全版）」
3. 仮定と解釈: PR #1131 には最終的な採点基盤を説明する短い記録とこのメモを置き、round 1〜3 の時系列と詳細な経緯は子 PR の完全版に残すと解釈した。受け入れ条件の帰属は変えていない。
4. 足りなかった情報・検証手段: 親 PR のマージ後に子 PR の base を main に確認する手順、BYOK 再設定後の console run、z.ai API key。
5. 改善案: split-plan に worklog を親子へ分けるときの配置例を足す。

使ったスキル: implement-issue, diagnosing-bugs
