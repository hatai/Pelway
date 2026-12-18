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

## 実装者メモ（round 1）

対象 head: 3a9018ae675305dbba069ef58e69696cd3ae1dd5

1. 詰まった箇所: 手順 6: `mise run verify` が actions-lock-check（pullfrog.yml の unpinned uses）・hk trailing-whitespace（同じく pullfrog.yml）・verify-run.test.sh で失敗。いずれも `scripts/red-check origin/main` で main 単体に再現することを確かめ、自分の変更と無関係の既存の失敗と切り分けた。新規テストを executable bit 付きでコミットしたため agent-gh-resign が表現できず署名なしの push になり、mode を 644 に直す修正コミットを足した（main には hatai の署名なしコミットも既にあり、署名必須ではないと判断）。
2. 曖昧だった文: 「変更を退避した同じツリーで再現する失敗は環境起因として、verify の内訳と再現確認を PR 本文の「確認方法/検証」に書いて先へ進めてよい」（docs/agents/implement-issue-details.md「verify の失敗が自分の変更と無関係に見えるとき」）。「退避した同じツリー」は stash による退避を指すと読めるが、red-check で origin/main 単体に再現させる方が厳密なためそちらで代用した。
3. 仮定と解釈: 差分が workflow の YAML とドキュメントとシェルのテストだけで Rust のコードに触れないため、cargo の lint / test のローカル完走は検査対象として意味を持たないと判断し、変更面を覆う静的検査（jactionlint・shellcheck・script-test）の個別実行で担保する解釈を取った。coverage の needs 非含有は集約ジョブの定義を読んで確かめた。
4. 足りなかった情報・検証手段: ドラフト抑止の実挙動（skipped ジョブが必須チェックをどう満たすか）は PR を Draft で運用するこの PR 自身でしか確かめられず、push 前に完全な検証はできない。
5. 改善案: docs/agents/implement-issue-details.md の「verify の失敗が自分の変更と無関係に見えるとき」に「red-check で前の実装（または origin/main）に当てて再現を確かめる方法でもよい」旨を足す。scripts/tests/ のテストは実行ビットを付けない決まりであることが scripts/script-test.sh かスキルに書かれていると今回の mode のやり直しを防げる。

使ったスキル: implement-issue、diagnosing-bugs（verify 失敗の切り分け）

## 失敗の筋（最終）

- 失敗の筋: ドラフト状態の PR での synchronize で verify のジョブが起動する。確かめ方: この PR が Draft の間の push で verify・security-scan のジョブが起動しないこと（Actions の一覧）と、ジョブの if の静的な pin（verify-trigger.test.sh）。
- 失敗の筋: types の追加で非ドラフト PR の検査が抜ける。確かめ方: types の pin と、この PR を ready にした後の synchronize / ready_for_review で検査が走ること。
- 失敗の筋: main で cancel-in-progress が効いたまま検査が打ち切られる。確かめ方: 条件式の pin（PR 上では実挙動を確かめられないため静的な確認。実挙動はマージ後の main push で確かめる）。
- 失敗の筋: coverage が main push で走らずベースライン保存が止まる、または PR で走り続ける。確かめ方: if の pin と、この PR で coverage ジョブが現れないこと。
- 失敗の筋: ドラフト抑止で集約 verify が skipped の needs を失敗と評価して赤くなる。確かめ方: 集約にも同じ抑止を付けたことの pin と、ドラフト中に `mise run verify` のチェックが失敗として現れないこと。
- 外した筋: security-scan の main での自己キャンセル。理由: 必須チェックではなくベースライン計測も持たないため、打ち切られても再スキャンの機会が PR と main の両方に残る。対象外とした。

## 失敗の筋の見直し（round 2）

- 追加: push イベントを ref でグループ化すると、main で実行中の run がある間の待機 run が後続の push に置き換えられ、中間コミットの検査とベースライン保存が欠ける（両レビューの must-fix）。確かめ方: concurrency のグループ式の pin（verify-trigger.test.sh が yq で照合）と、dev-environment.md の挙動表。
- 追加: workflow_dispatch を ref 無制限で通すと、作業ブランチの手動実行で 45 分枠の計測ビルドが走る。確かめ方: coverage の if の pin（main ref 限定）。
- 追加: ジョブの if をファイル全体の件数で確かめるテストは、条件の付け替えを検出できない。確かめ方: yq でジョブごとに照合する書き直しと、static と coverage の if を入れ替えた変異での red 確認（exit=1）。
- 変化なし: ドラフト抑止・types・集約の skipped 対応の筋（round 1 のまま）。

## 実装者メモ（round 2）

対象 head: d64208ea05b4cc6c2b3e62f3664f38a2f3df3710

1. 詰まった箇所: 手順 9: 両レビューの must-fix が concurrency の待機 run 置き換え問題を指摘し、ref グループ化+cancel-in-progress 条件式の自分の設計が不十分だった（待機中の run が置き換えられる仕様を知らなかった）。push は sha グループ化に変えた。claude の must-fix（skipping の扱いの手順不整合）は review-pr を変更するとレビュー委託ができなくなるため、hatai に選択を確認し「この PR で直す」が選ばれた。
2. 曖昧だった文: 「`bucket` の `skipping` を pass、`cancel` を fail に数えることと、閉じる Issue をリポジトリと番号の組で照会することは helper だけの規則で、helper の冒頭のコメントに書いてある」（.agents/skills/implement-issue/SKILL.md 手順 8）。skipping を pass に数える根拠が書かれておらず、レビューに「CI 無しでレビューに回る」と読まれた。合格ではなく委託の可否の判断である旨を明文化した。
3. 仮定と解釈: workflow_dispatch の coverage は「main での手動実行」に限定した（「手動実行を残すか外すか」は hatai の決定と言われればコストが掛かるため、厳しい側に倒した。main の検証用途は残る）。verify-run.test.sh の失敗は round 1 と同じ既存のものとして扱った（origin/main で再現）。
4. 足りなかった情報・検証手段: GitHub Actions の concurrency の「実行中 1 件 + 待機 1 件」の仕様はレビューの引用した公式文書で初めて確認した。実挙動（main の連続 push）はマージ後でないと実測できない。
5. 改善案: docs/agents/implement-issue-details.md に「GitHub Actions の concurrency は待機 run を後続に置き換える」旨の注意を足すと、同じ設計ミスを防げる。scripts/tests/ の雛形に yq によるジョブ単位の照合の例を置くと、件数 grep の弱い pin を防げる。

使ったスキル: implement-issue、write-pull-request
