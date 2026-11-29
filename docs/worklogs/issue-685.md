# Issue #685 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `.github/workflows/` への変更を含む push を createCommitOnBranch で作り直そうとして失敗し、元ブランチが巻き戻ったまま残る。
  確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_workflow_guard` で、workflow 変更を含むコミットを push した後に ref 更新 API が呼ばれないことと、リモート先頭が動かないことを確かめる。
- 失敗の筋: 以前からブランチに残っている署名なしコミットまで対象に拾い、今回 push した範囲外のコミットを不完全に作り直す。
  確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_current_push_only` で、直前の人間コミットを基点に渡したとき mutation が今回の App コミット 1 件だけであることを確かめる。
- 失敗の筋: mutation の失敗後に復元処理へ頼るため、復元できない場合にブランチ内容が部分的に脱落する。
  確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_mutation_failure` で、失敗時に元ブランチへの PATCH が 0 回でリモート先頭が変わらないことを確かめる。
- 失敗の筋: 付け替え後の食い違いが標準エラーだけに残り、巡回側が検知できない。
  確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_postverify_alert` と `bash scripts/tests/conductor-watch-resign-alert.test.sh` で、キューへの通知と conductor-watch の出力・消費を確かめる。

## 実装者メモ（round 1）

対象 head: 644397e3387e53e8fddd2e57c8bb36c22c0a3161

1. 詰まった箇所: 手順 6 の `mise run verify`: 2 回ともホスト全体のディスク満杯で Rust のリンク段が `No space left on device` / Bus error で潰れ、コードの失敗と環境起因の失敗を分けるために空き容量とログを照合した。テスト番号の直し中にもディスク満杯でテスト末尾が欠け、直前の出力から復元して `bash -n` と対象テストで確かめた。
2. 曖昧だった文: 「re-sign で全コミットを忠実に再現できない場合は ref を動かさない」（Issue #685 の「解決方針」）
3. 仮定と解釈: 「全コミット」はブランチ上の全履歴ではなく、判断コメントで確定した「今回 push した App コミットのみ」と解釈した。author/committer が対象 App でないコミットは再現せず、push 全体を署名なしのまま残す解釈を取り、一部だけ再署名する解釈は採らなかった。
4. 足りなかった情報・検証手段: `agent-gh` から `agent-gh-resign` へ push 前のリモート SHA を渡す既存経路が無かったため、pre-push フックの入力行を一時ディレクトリに残す方法を追加した。conductor-watch のキュー置き場は `docs/agents/grokbot-runbook.md` の `/tmp/pelway-board-queue/` を正本として確かめた。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「手順 4」に「対象が push 後処理のときは、再現テストで成功後の ref 更新だけでなく失敗時の ref 不変も受け入れ条件ごとに観察する」と足す。

使ったスキル: triage、implement-issue、write-pull-request、pr-watch、`.agents/skills/diagnosing-bugs`（disk full の切り分けに相当する再現確認）
