# Issue #702 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 上限超えの PR が、無関係な Issue に残った旧形式の承認コメントとラベルだけで push ゲートを通る
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `gate_old_issue_marker_rejected`
- 失敗の筋: `pelway-dev` が hatai の承認コメントを編集して tree SHA を差し替え、編集済みでも承認として通る
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `edited_marker_rejected`
- 失敗の筋: 承認後に head の tree が変わっても、古い承認コメントが残っているため新しい diff が通る
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `wrong_tree_rejected` と `bash scripts/tests/agent-gh.test.sh` の `gate_wrong_tree`
- 失敗の筋: コメントが 100 件を超える PR で最初のページだけを読み、後ろのページの承認を見落として正当な例外を通せない
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `paginated_marker_accepted`
- 失敗の筋: push ゲート・レビュー委託前の判定・手動マージ補助で例外条件がずれ、片方だけ旧形式を通す
  確かめ方: `bash .agents/skills/implement-issue/required-checks.test.sh` と PR 本文での `scripts/conductor-merge-queue.sh` の引用確認

## 失敗の筋（最終）

- 失敗の筋: 上限超えの PR が、無関係な Issue に残った旧形式の承認コメントとラベルだけで push ゲートを通る
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `gate_old_issue_marker_rejected`
- 失敗の筋: `pelway-dev` が hatai の承認コメントを編集して tree SHA を差し替え、編集済みでも承認として通る
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `edited_marker_rejected`
- 失敗の筋: 承認後に head の tree が変わっても、古い承認コメントが残っているため新しい diff が通る
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `wrong_tree_rejected` と `bash scripts/tests/agent-gh.test.sh` の `gate_wrong_tree`
- 失敗の筋: コメントが 100 件を超える PR で最初のページだけを読み、後ろのページの承認を見落として正当な例外を通せない
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `paginated_marker_accepted`
- 失敗の筋: GitHub の応答が壊れている・PR が無い・コメントのページングが進まないときに、取得失敗を承認ありと読み違える
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `graphql_failure_closed`・`missing_pr_closed`
- 失敗の筋: push ゲート・レビュー委託前の判定・手動マージ補助で例外条件がずれ、片方だけ旧形式を通す
  確かめ方: `bash .agents/skills/implement-issue/required-checks.test.sh` と PR 本文での `scripts/conductor-merge-queue.sh` の引用確認

## 実装メモ

- 置いた仮定: 承認コメントの tree SHA は 40 桁の小文字 hex だけを有効とし、大文字・短縮 SHA・余分な key は承認にしない。本文先頭の marker のあとに理由を続けて書くことは許す。
- 置いた仮定: `lastEditedAt` が null のコメントだけを未編集とみなす。GitHub がこのフィールドを返せない・PR やコメントを読めない場合は fail-closed で拒否する。
- 置いた仮定: tree は head commit の tree だけに固定し、base（main）の SHA は固定しない。これは hatai が grilling で選んだ範囲。
- 直接の指示による default からの逸脱: hatai がこのスレッドで「Issue #702 の本文を write-issue 形式に書き直し、needs-human を外して実装を続ける」ことを明示したため、Issue 本文の書き直しと `needs-human` の除去を実装者が行った。範囲は Issue #702 とこの実装だけ。
- ルール変更の根拠: Issue #702 は `ready-for-agent` を持ち、本文で `pr-size-exception` ラベルを承認条件から外す変更を明示している。このため AGENTS.md の該当ルールも同じ PR で更新した。
- 先行調査: `pascalgn/size-label-action` と `CodelyTV/pr-size-labeler` はどちらも diff サイズに応じたラベル付けを自動化する方式だった。採用するのは「ラベルを人向けの表示として残す」点だけで、承認の根拠にはしない。承認を対象 PR の tree に結び付ける今回の方式に相当する先行実装は見つからなかった。
- 移行: 既存の open な例外 PR #866・#834 には経過措置を設けない。hatai が対象 PR に新形式で再承認する必要がある。PR 作成時点で把握している tree は #866 が `823b6bb5b8eb80393641c0baed104925d8b4217e`、#834 が `d17a1261540a11e67cbfd4c0f7fb819165da93b0`（どちらも再承認前に head が変わっていないことを確かめる）。

## 実装者メモ（round 1）

対象 head: 7bccbdc83c44451b8b0348f335d0bcb139e2c9dd

1. 詰まった箇所: 手順 6: 最初の実装コミットを素の `git commit` で作り、push の名義ゲートで止まった。`scripts/agent-gh dev git commit --amend --no-edit --reset-author` で作り直して push した。
2. 曖昧だった文: 「短い key=value」（T3 スレッドの Q7）。選択肢の説明にあった例 `<!-- pr-size-exception tree=<40hex> -->` をそのまま採用し、40 桁の小文字 hex と解釈した。
3. 仮定と解釈: tree は head commit の tree だけに固定し、base（main）は固定しない。marker のあとの理由文は許し、編集済み・大文字・短縮 SHA・余分な key は拒否する。ラベルは人向けの表示で承認条件ではないと解釈した。
4. 足りなかった情報・検証手段: `mise run verify` は `.agents/skills/verify-pelway/verify-run.test.sh` だけが失敗した。同じテストを main checkout（`/home/hatai/repos/hatai/Pelway`）でも実行すると同じ 6 件が失敗し、sandbox の `/tmp` が root 所有ではない環境起因と分かるため、`PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
5. 改善案: `.agents/skills/verify-pelway/verify-run.test.sh` の `make_run_dir`・`locks_dir_ready` の検査に、sandbox の `/tmp` が root 所有でない環境の区別を付ける。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、`grilling`、`ja-text-communication`
