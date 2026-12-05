# Issue #997 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 手順 1〜5 の詳細な項目定義・コマンド例・判断基準が SKILL.md に残り、骨格が決まりと止まる条件の確認に使う大きさを超える。
  確かめ方: `bash scripts/tests/investigate-bug-split-docs.test.sh`。SKILL.md の行数が骨格の目標内で、手順の見出しと詳細文書への参照が残り、詳細な手順は詳細文書側にあることを確かめる。
- 失敗の筋: 文言を詳細文書へ移すときに参照先の節名を食い違わせ、骨格から辿れない参照や、存在しない節への参照が残る。
  確かめ方: 同じテストで骨格と詳細文書の節名の対応を確かめ、あわせて `bash scripts/tests/triage-investigate-docs.test.sh` と `bash scripts/tests/skill-self-containment.test.sh` で移動後の正本を指す wording pin を確かめる。
- 失敗の筋: 文言を移すときに既存の wording pin だけを削って通し、報告項目・輸入スキルの適用ルール・止まる条件の確認がどの文書にも残らない。
  確かめ方: `bash scripts/script-test.sh` ではなく個別テストを先に実行し、`triage-investigate-docs`・`skill-self-containment`・`investigate-bug-split-docs` が移動後の配置を確かめることを確認する。意味の保存は決定的な検査では判定せず、PR 本文の対応表とレビューに委ねる。

## 失敗の筋（最終）

- 失敗の筋: 手順 1〜5 の詳細な項目定義・コマンド例・判断基準が SKILL.md に残り、骨格が決まりと止まる条件の確認に使う大きさを超える。
  確かめ方: `bash scripts/tests/investigate-bug-split-docs.test.sh`。SKILL.md が上限 140 行以内で、手順の見出しと詳細文書への参照が残り、詳細な手順は詳細文書側にあることを確かめる。
- 失敗の筋: 文言を詳細文書へ移すときに参照先の節名を食い違わせ、骨格から辿れない参照や、存在しない節への参照が残る。
  確かめ方: 同じテストで骨格と詳細文書の節名の対応を確かめ、骨格に出る詳細文書の節名がすべて詳細文書の見出しにあることを照合する。
- 失敗の筋: 文言を移すときに既存の wording pin だけを削って通し、報告項目・輸入スキルの適用ルール・止まる条件の確認がどの文書にも残らない。
  確かめ方: `bash scripts/tests/triage-investigate-docs.test.sh` と `bash scripts/tests/skill-self-containment.test.sh` で移動後の正本を指す wording pin を確かめる。
- 失敗の筋: 骨格の要点を書くときに元の規則を圧縮しすぎ、脆弱性の疑いの発火条件や外部スキルの制限の意味が変わる。
  確かめ方: 意味の保存は決定的な検査では判定せず、変更前のベース 52271a4a の非空行 220 行のうち 211 行が同一文言で残ることを確認したうえで、残り 9 行が参照先の調整または骨格化の説明だけであることを PR 本文の対応表に書き、レビューで判定する。
- 外した筋: 詳細文書へ移さず、SKILL.md 側の文を圧縮して短くする筋。受け入れ条件が「文言の移動のみ」と定めるため選ばなかった。

## 実装者メモ（round 1）

対象 head: 9bbd1cde2d1b064cf5c67560eb2e84750648f9cf

1. 詰まった箇所: `.agents/skills/investigate-bug/SKILL.md`: 脆弱性の疑いの発火条件と外部スキルの制限は、要点へ圧縮すると意味が変わりうるため、発火条件は骨格に残し、制限の詳細は詳細文書へ移した
2. 曖昧だった文: 「本体の目標の大きさ（行数の目安を実装時に置く）。」（Issue #997「未決事項」）
3. 仮定と解釈: 骨格の目標は 140 行以内と置いた。決まり・止まる条件・手順の要点・移せない輸入スキルの禁止を残すには 100 行前後が必要で、実測 117 行になった。行数だけでなく詳細な手順が詳細文書へ移っていることを構造テストで確かめる解釈を選び、総行数の削減は目的にしなかった
4. 足りなかった情報・検証手段: 意味の保存を自動判定する既存の LLM ジャッジは無く、case.yaml だけの評価ケースがあった。同一文言の行の残存数と参照見出しの照合を証拠にし、意味の判定は PR 本文の対応表とレビューに委ねた
5. 改善案: `.agents/skills/write-issue` の「受け入れ条件の書き方」に「文書の移動だけを求める Issue では、目標行数と意味保存の確認方法を分けて書く」を足す

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/improve-skills`、`.agents/skills/writing-for-agents`、`writing-skills`、`ja-text-communication`

### improve-skills 手順 7 の引き渡し記録

- 候補の出どころ: Issue #942 の試行の結論と Issue #486 の測定コメント。Issue #997 がその実施チケット
- 対象の改善点: skill `investigate-bug` の肥大。常時必要な骨格と、手順を行うときに読む詳細の配置が混ざっていた
- 期待する変化: 調査開始時に SKILL.md 全文で読み込まれる量が減り、詳細は該当する手順の実行時だけ読まれる。試行3で見られた「骨格だけ読む指定が構造的に守れない」外れが減るはず

## 失敗の筋の見直し（round 2）

- 失敗の筋: 詳細文書を読めないときに、脆弱性の疑いとして扱う範囲が手順 4 の全詳細へ広がる。
  確かめ方: `bash scripts/tests/investigate-bug-split-docs.test.sh` で、脆弱性として扱う読み取り失敗が「手順 4 の詳細: 脆弱性の疑いの見分け方」に限定された文言を確かめる。
- 失敗の筋: `### 4. 根本原因を突き止める` を詳細文書へ置いても検査が通り、骨格と詳細の境界が後から崩れる。
  確かめ方: 同じテストに `step4_heading_not_in_details` の確認を残す。

## 失敗の筋（round 2 の最終）

- 失敗の筋: 詳細文書を読めないときに、脆弱性の疑いとして扱う範囲が手順 4 の全詳細へ広がる。
  確かめ方: `bash scripts/tests/investigate-bug-split-docs.test.sh`。脆弱性として扱う読み取り失敗が「手順 4 の詳細: 脆弱性の疑いの見分け方」に限定された文言を確かめる。
- 失敗の筋: `### 4. 根本原因を突き止める` を詳細文書へ置いても検査が通り、骨格と詳細の境界が後から崩れる。
  確かめ方: 同じテストの `step4_heading_not_in_details`。
- 失敗の筋: 骨格化で行番号が変わった参照が残り、人間の操作一覧や security-review への参照を辿れない。
  確かめ方: `docs/agents/human-actions.md` と `docs/agents/investigate-bug-details.md` の参照を節名で読み、該当節へ辿る。

## 実装者メモ（round 2）

対象 head: fe29f800076904473113c52acd5735fbb53b7ab3

1. 詰まった箇所: `.agents/skills/investigate-bug/SKILL.md`: 詳細を読めない共通の停止と、脆弱性の疑いとして扱う例外的な停止を同じ文に書いていたため範囲が広く読めた
2. 曖昧だった文: 「詳細文書の節の読む条件に当たったのに、その文書または節を読めない」（`.agents/skills/investigate-bug/SKILL.md`「止まる条件」）
3. 仮定と解釈: 共通ルールでは文書が読めない時点で通常どおり止まり、脆弱性の疑いとして扱うのは判定節を読めない場合だけと解釈した。手順 4 の全詳細に広げる解釈は選ばなかった
4. 足りなかった情報・検証手段: 参照の行番号は骨格化で崩れるため、人間の操作一覧では節名参照が必要だった。`step4_heading_not_in_details` は予防の pin で、現在の正しい文書では最初から通る
5. 改善案: `.agents/skills/review-pr` の「確かめ方を弱める変更」に「削除した pin を戻す場合は予防の pin と明記する」を足す

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`receiving-code-review`、`deslop`

## 失敗の筋の見直し（round 3）

変化なし（理由: レビューで指摘された文書のずれの修正だけで、調査手順の構造や条件は変えない）。

## 実装者メモ（round 3）

対象 head: a0d38e19615e979c79bc5c9b544b0a5577eaf69a

1. 詰まった箇所: `docs/worklogs/issue-997.md`: 同一文言の補助集計が比較の版と数え方でずれ、round 2 の修正後も古い数が残った
2. 曖昧だった文: 「引用を実際の見出しに揃えてください」（PR #1043 の round 2 レビュー「nit」）
3. 仮定と解釈: レビュー担当が数え直した 211/220 を、ベース 52271a4a の非空行と、round 1 実装後の `.agents/skills/investigate-bug/SKILL.md`・`docs/agents/investigate-bug-details.md` の連結との比較として採用した。見出し引用は `###` の番号を含む実際の表記に揃える解釈を選んだ
4. 足りなかった情報・検証手段: 補助集計はレビュー時点の数え方の記述が不足していた。今回はベースの SHA と母数を明記した
5. 改善案: `.agents/skills/write-pull-request` の「誠実さのルール」に「補助集計は母集団と数え方を一文で書く」を足す

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`receiving-code-review`


## 実装者メモ（round 4）

対象 head: 6e78f331647400453d09c0006a93a184e94b5b12

1. 詰まった箇所: `docs/worklogs/issue-997.md`: 211/220 の比較対象が round 1 実装後のどのファイルか分かりにくかった
2. 曖昧だった文: 「作業ログ 80 行の「round 1 実装後」も、211/220 行を確認した比較対象が分かる記述に揃えてください。」（PR #1043 の round 3 レビュー「nit」）
3. 仮定と解釈: 比較対象は骨格と詳細文書の連結と解釈し、その 2 ファイルを明示した。レビュー済みの調査手順そのものは変えない
4. 足りなかった情報・検証手段: PR 本文の旧ログには対象版が無く、最終差分の数値も古かった。今回は本文を現行 head に揃える
5. 改善案: `.agents/skills/write-pull-request` の「確認方法/検証」に「過去の検証ログには対象の SHA を添える」を足す

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`receiving-code-review`
