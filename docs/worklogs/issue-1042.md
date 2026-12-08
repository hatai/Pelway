# Issue #1042 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `pullfrog` job に timeout が無く、停止しない手動実行が runner minutes を使い続ける。
  確かめ方: `jactionlint` の missing-timeout が差分で解消することを PR チェックで確かめる
- 失敗の筋: action のタグ参照が static 検査に反し、全 PR の static チェックを失敗させる。
  確かめ方: `jactionlint` の unpinned-uses が差分で解消することを PR チェックで確かめる
- 失敗の筋: actions.lock の entry が欠けたり古かったりしてタグの移動に追従する、または root action が実行時に npm の最新版へ追従して、意図しない版を実行する。
  確かめ方: `.github/workflows/actions.lock` の entry が `actions/checkout@v6.1.0` と `pullfrog/pullfrog@v0.1.166` のタグ参照先の commit SHA を記録すること、`actions-lock-check` と `jactionlint` が通ること、`pullfrog/pullfrog/pinned@v0.1.166` が実行時の npm 版をその commit の `package.json` の版に凍結することを上流の `pinned/entry.ts` で確かめる

## 失敗の筋（最終）

- 失敗の筋: `pullfrog` job に timeout が無く、停止しない手動実行が runner minutes を使い続ける。
  確かめ方: `jactionlint` の missing-timeout が差分で解消することを PR チェックで確かめる
- 失敗の筋: action のタグ参照が static 検査に反し、全 PR の static チェックを失敗させる。
  確かめ方: `jactionlint` の unpinned-uses が差分で解消することを PR チェックで確かめる
- 失敗の筋: actions.lock の entry が欠けたり古かったりしてタグの移動に追従する、または root action が実行時に npm の最新版へ追従して、意図しない版を実行する。
  確かめ方: `.github/workflows/actions.lock` の entry が `actions/checkout@v6.1.0` と `pullfrog/pullfrog@v0.1.166` のタグ参照先の commit SHA を記録すること、`actions-lock-check` と `jactionlint` が通ること、`pullfrog/pullfrog/pinned@v0.1.166` が実行時の npm 版をその commit の `package.json` の版に凍結することを上流の `pinned/entry.ts` で確かめる

## 実装者メモ（round 1）

対象 head: f3cac43c653932094e58159674ccf829713a0463

1. 詰まった箇所: 手順 6: main 版の trailing whitespace を保ったままだと pre-commit が止まり、pullfrog の変更を #1024 から完全には外せなかった
2. 曖昧だった文: 「別の PR・Issue に分けてください」（T3 Code 経由の修正指示）
3. 仮定と解釈: timeout と SHA 固定は #1024 から外し、独立 Issue #1042・PR #1040 で扱う意味と解釈した。`ready-for-agent` 未付のまま着手する default からの逸脱は、この分離指示の範囲に限定する
4. 足りなかった情報・検証手段: 上流タグの指す commit SHA の照合結果を再現できる形で残す手段
5. 改善案: `docs/agents/command-team-details.md` の「レビュー指摘の週次ダイジェスト」に「範囲外の workflow 修正は独立 Issue に分ける」を足す

使ったスキル: write-issue, implement-issue

## 実装者メモ（round 2）
対象 head: 63c204d35b4fa09c4fcfdea7df1584fde0a1b2d1
1. 詰まった箇所: root action の SHA 固定だけでは、実行時に npm registry の最新 0.1.x を取得することがレビューで分かった。上流の `pinned` サブパスを使い、`scripts/agent-gh dev actions-lock` で lock も作り直した
2. 曖昧だった文: 「別の PR・Issue に分けてください」（T3 Code 経由の修正指示）
3. 仮定と解釈: `ready-for-agent` 未付の Issue #1042 への着手は default からの逸脱とし、許可した指示は #1024 の round 5 修正を求めた T3 Code 経由の運用メッセージ、範囲は PR #1040 の workflow 修正だけと記録する。発信者の個人名は T3 の記録から確認できない
4. 足りなかった情報・検証手段: `pullfrog/pullfrog/pinned` が推移的な依存まで凍結するかは上流 npm パッケージの中身を実行せずには確かめられない。ただし固定 commit の `package.json` に runtime dependencies は無く、CLI は `dist/` に同梱されている
5. 改善案: runtime を別経路で取得する action は、SHA 固定とは別に「実行時取得を凍結するか」をレビュー観点に入れる

使ったスキル: implement-issue


## 実装者メモ（round 3）

対象 head: 12fd996b59f90545b7f8586ff813ab60e77b8ded

1. 詰まった箇所: `scripts/agent-gh dev actions-lock` は workflow の `uses:` を canonical tag に書き戻し、Issue #1042 の「差分で完全な commit SHA を確認できる」と衝突した。lock 再生成後に `uses:` を照合済み SHA へ戻し、`actions-lock-check` と `jactionlint` が通ることを確かめた
2. 曖昧だった文: 「lock を作り直すことを検討してください」（round 1 の nit）
3. 仮定と解釈: actions.lock は workflow の onboard とタグ参照先の記録として残し、実行参照そのものは Issue の受け入れ条件どおり workflow 内の full-length commit SHA で固定する。lock 生成コマンドが書き戻した tag 参照は採用しない
4. 足りなかった情報・検証手段: `gh actions-lock` が workflow ファイル自体を書き換える副作用の事前の記述
5. 改善案: `docs/agents/human-actions.md` の H13 に「`gh actions-lock` は `uses:` を canonical tag に書き戻すことがあるため、full-length SHA を使う workflow では生成後に workflow 側の参照を再確認する」を足す

使ったスキル: implement-issue

## 実装者メモ（round 4）

対象 head: e5d8f3457ef2e5bed758ab1c221c412977badc28

1. 詰まった箇所: round 3 では `gh actions-lock` の canonical tag への書き戻しを受け入れ条件と衝突するものとして戻したが、濱田さんの指示（2026-12-05 14:15 JST「1040 action lock 使うようにさせて」）で actions.lock 方式を採用する方針に変わった
2. 曖昧だった文: 「action lock がサブパス付きの参照をどう記録するかを確かめる」（同指示）
3. 仮定と解釈: `pullfrog/pullfrog/pinned@v0.1.166` のサブパスは lock entry に残らず、`pullfrog/pullfrog@v0.1.166` としてリポジトリと ref 単位で記録される。`jactionlint --explain actions-lock` は sub action はリポジトリで lock されると説明し、`actions-lock-check` が pass するため、actions.lock と `pinned` サブパスは両立すると解釈した。受け入れ条件は濱田さんの指示に従って Issue #1042 で actions.lock 方式へ整理し直した
4. 足りなかった情報・検証手段: `gh actions-lock` が workflow を書き換えることと、sub action を lock entry の見た目だけで判断できないこと
5. 改善案: skill `implement-issue` の workflow 変更の注意に「actions.lock 方式では `uses:` は生成されたタグ参照のままにし、SHA に手で戻さない」を足す

使ったスキル: implement-issue
