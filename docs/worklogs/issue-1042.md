# Issue #1042 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `pullfrog` job に timeout が無く、停止しない手動実行が runner minutes を使い続ける。
  確かめ方: `jactionlint` の missing-timeout が差分で解消することを PR チェックで確かめる
- 失敗の筋: action のタグ参照が static 検査に反し、全 PR の static チェックを失敗させる。
  確かめ方: `jactionlint` の unpinned-uses が差分で解消することを PR チェックで確かめる
- 失敗の筋: 固定した SHA が上流タグとずれ、または実行時に npm の最新版へ追従して、意図しない版を実行する。
  確かめ方: `actions/checkout@v6` と `pullfrog/pullfrog@v0` のタグ参照先を GitHub API で照合し、`pullfrog/pullfrog/pinned@<sha>` が実行時の npm 版をその commit の `package.json` の版に凍結することを上流の `pinned/entry.ts` で確かめる

## 失敗の筋（最終）

- 失敗の筋: `pullfrog` job に timeout が無く、停止しない手動実行が runner minutes を使い続ける。
  確かめ方: `jactionlint` の missing-timeout が差分で解消することを PR チェックで確かめる
- 失敗の筋: action のタグ参照が static 検査に反し、全 PR の static チェックを失敗させる。
  確かめ方: `jactionlint` の unpinned-uses が差分で解消することを PR チェックで確かめる
- 失敗の筋: 固定した SHA が上流タグとずれ、または実行時に npm の最新版へ追従して、意図しない版を実行する。
  確かめ方: `actions/checkout@v6` と `pullfrog/pullfrog@v0` のタグ参照先を GitHub API で照合し、`pullfrog/pullfrog/pinned@<sha>` が実行時の npm 版をその commit の `package.json` の版に凍結することを上流の `pinned/entry.ts` で確かめる

## 実装者メモ（round 1）

対象 head: f3cac43c653932094e58159674ccf829713a0463

1. 詰まった箇所: 手順 6: main 版の trailing whitespace を保ったままだと pre-commit が止まり、pullfrog の変更を #1024 から完全には外せなかった
2. 曖昧だった文: 「別の PR・Issue に分けてください」（T3 Code 経由の修正指示）
3. 仮定と解釈: timeout と SHA 固定は #1024 から外し、独立 Issue #1042・PR #1040 で扱う意味と解釈した。`ready-for-agent` 未付のまま着手する default からの逸脱は、この分離指示の範囲に限定する
4. 足りなかった情報・検証手段: 上流タグの指す commit SHA の照合結果を再現できる形で残す手段
5. 改善案: `docs/agents/command-team-details.md` の「レビュー指摘の週次ダイジェスト」に「範囲外の workflow 修正は独立 Issue に分ける」を足す

使ったスキル: write-issue, implement-issue
