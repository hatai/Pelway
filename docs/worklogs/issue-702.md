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
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `graphql_failure_closed`・`missing_pr_closed`・`null_cursor_closed`・`repeated_cursor_closed`・`empty_cursor_closed`・`multiple_json_closed`・`non_object_json_closed`・`malformed_payload_closed`・`page_limit_closed`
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

## 失敗の筋（round 4 の最終）

- 失敗の筋: 上限超えの PR が、無関係な Issue に残った旧形式の承認コメントとラベルだけで push ゲートを通る
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `gate_old_issue_marker_rejected`
- 失敗の筋: `pelway-dev` が hatai の承認コメントを編集して tree SHA を差し替え、編集済みでも承認として通る
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `edited_marker_rejected`
- 失敗の筋: 承認後に head の tree が変わっても、古い承認コメントが残っているため新しい diff が通る
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `wrong_tree_rejected` と `bash scripts/tests/agent-gh.test.sh` の `gate_wrong_tree`
- 失敗の筋: コメントが 100 件を超える PR で最初のページだけを読み、後ろのページの承認を見落として正当な例外を通せない
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `paginated_marker_accepted`
- 失敗の筋: hatai の未編集コメントでも、行の途中や 2 行目以降の行頭に置いた marker を本文先頭の承認と読み違える
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `inline_marker_rejected`・`second_line_marker_rejected` と `bash .agents/skills/implement-issue/required-checks.test.sh` の `exception_not_body_start`・`exception_second_line`
- 失敗の筋: GitHub の応答が壊れている・PR が無い・コメントのページングが進まないときに、取得失敗を承認ありと読み違える
  確かめ方: `bash scripts/tests/pr-size-exception-check.test.sh` の `graphql_failure_closed`・`missing_pr_closed`・`null_cursor_closed`・`repeated_cursor_closed`・`empty_cursor_closed`・`multiple_json_closed`・`non_object_json_closed`・`malformed_payload_closed`・`page_limit_closed`
- 失敗の筋: push ゲート・レビュー委託前の判定・手動マージ補助で例外条件がずれ、片方だけ旧形式を通す
  確かめ方: `bash .agents/skills/implement-issue/required-checks.test.sh` と PR 本文での `scripts/conductor-merge-queue.sh` の引用確認

## 実装者メモ（round 2）

対象 head: e8dcff791a520d4ac1490588503f992a033f4f1f

1. 詰まった箇所: `scripts/tests/agent-gh.test.sh`: main の #701 が偽 gh の応答を env 変数からファイル fixture に変え、#702 が同じ場所で GraphQL の応答を env 変数に足していたため衝突した。
2. 曖昧だった文: 「コンフリクトの解消を含まない main の取り込みだけで head が変わっても、新しいラウンドにしない」（`.agents/skills/implement-issue/SKILL.md` 手順 8）。レビュー未開始の衝突解消を round 1 と数えるかは読み取れず、レビュー round の番号はレビュー開始まで確定しないと解釈した。
3. 仮定と解釈: #701 の意図は shell 環境の注入を止めること、#702 の意図は tree 一致の承認に変えることなので、両立させる。本番側は両方の意図どおりに自動マージされたものを残し、テストだけは #701 のファイル fixture に #702 の GraphQL 応答を移した。
4. 足りなかった情報・検証手段: fixture の契約はテスト内のコメントだけだったため、`baa1eb3e`・`7531a270`・`scripts/agent-gh-clean-env` を読んで、env -i を通らない応答はファイルに置く必要があることを確かめた。
5. 改善案: `scripts/tests/agent-gh.test.sh` の偽 gh の説明に「ゲート内で使う応答は env ではなく `gh-fixtures/` のファイルに置く」と独立した 1 行で書く。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、`ja-text-communication`

## 実装者メモ（round 3）

対象 head: 95116679e1d47486c9a1a78cf125544305460a50

1. 詰まった箇所: jq の正規表現ではフラグなしの `^` が本文先頭ではなく行頭に効くため、レビューどおり 2 行目以降の marker を通していた。`\A` に変え、helper と required-checks の両方で行の途中・2 行目を拒否する fixture を足した。
2. 曖昧だった文: 「`scripts/pr-size-exception-check <owner>/<repo> <PR 番号>` が終了コード 0」（round 1 レビューの引用）。review-pr 自身は `scripts/agent-gh review ...` 以外の実行を許さず、レビュー環境の素の `gh` も認証を持たないため、そのままでは実行できない手順だった。
3. 仮定と解釈: split-plan の marker も AGENTS.md の hard rule と同じく未編集を要求する側にそろえた。未編集を外す緩和は hard rule の変更に当たるため選ばなかった。
4. 足りなかった情報・検証手段: `jq -n` で複数行文字列を確かめ、`capture("^...")` が 2 行目の marker に一致することを再現してから直した。
5. 改善案: jq の正規表現を書くレビューでは、`^` が行頭なのか文字列先頭なのかを 1 行の fixture で確かめる。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、`receiving-code-review`

## 実装者メモ（round 4）

対象 head: 8d5986ab7e75900b37f7da2f04c5a9e26efac569

1. 詰まった箇所: GLM のレビュー本文は `Reviewed: f5a1446...` と古いが、GitHub の `commit_id` は現在の head だった。本文先頭の marker の must-fix は round 3 で直し済みだったため、現在の head の fixture を確かめてから、残るページング・応答の破損の fixture だけを足した。
2. 曖昧だった文: 「`graphql_failure_closed` は gh の転送失敗だけを見ており……それぞれ終了コード 2 になる fixture を足す」（round 1 の GLM レビュー）。応答の型が欠けた JSON を終了コード 1 と 2 のどちらにすべきかは明示が無かったが、判定不能なので fail-closed の 2 と解釈し、helper の型検査も強めた。
3. 仮定と解釈: Devin と GLM は同じ round 1 のレビューなので、次のラウンドサマリーも `<R>=1` の再対応とする。実装者メモの番号は既存の連番を壊さないため round 4 とした。`docs/agents/human-actions.md` の `パス:行番号` は基準コミットの引用なので、今の行番号に合わせず基準コミットのまま残す。
4. 足りなかった情報・検証手段: `hasNextPage`・`endCursor`・コメント配列の型を jq の `type` で確かめる必要があり、欠損時に `null` が黙って no approval になることを読み切る必要があった。
5. 改善案: レビュー委託の指示に「投稿前に現在の head で指摘の前提が残っているかを確かめる」と明記し、進行中に head が進んだレビューでは `Reviewed:` と `commit_id` の食い違いを本文で説明する。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、`receiving-code-review`

## 実装者メモ（round 5）

対象 head: 8c456316f1b81172ae83470736c7a8a819536188

1. 詰まった箇所: approve の `[文書のずれ]` nit は、直すと head が動いて Approve が無効になる。それでも implement-issue の「Approve のとき」は `pr ready` の前に直す手順なので、文書だけを直して再レビューに回す。
2. 曖昧だった文: 「`[文書のずれ]` の nit だけを直す round は、レビューのラウンド数に数えない」（`.agents/skills/implement-issue/SKILL.md`）。ラウンドサマリーは直前と同じ `<R>=1` とし、実装者メモの番号は作業の連番として round 5 に分けた。
3. 仮定と解釈: `失敗の筋（round 4 の最終）` は round 4 時点の記録だが、見出しは「最終」なので、round 4 で足した fixture 名を省略しない一覧にそろえる。
4. 足りなかった情報・検証手段: 最初の verify 実行は bwrap の内側にログを置いてしまい、外から結果を読めなかった。プロセスを止めて、外側の `/tmp` にログを取る形で実行し直した。
5. 改善案: `docs/agents/human-actions.md` か implement-issue に、bwrap 内で検証を実行するときはログのリダイレクトを bwrap の外側に付ける注意を書く。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、`receiving-code-review`
