# Issue #1157 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: T3 設定で有効化した MCP サーバーの対象外リストの正本が無く、レビュー担当が `checklane` と未知の MCP サーバーを区別できない。
  確かめ方: `bash scripts/tests/review-delegation-docs.test.sh` で、`docs/dev-environment.md` に対象サーバー名の正本・`checklane`・`mcp__<server>__<tool>` の照合方法・使用禁止が書かれていることを確かめる。意味の判定は PR 本文の引用とレビューに委ねる。
- 失敗の筋: skill `review-pr` の例外範囲が広すぎて、T3 本体の `t3-code`・`t3-code-direct` や表に無い MCP サーバーまで対象外にする。
  確かめ方: 同じテストで、例外が `docs/dev-environment.md` の表に載るサーバーだけで、T3 本体のサーバーを例外に含めない文言を確かめる。意味の判定は PR 本文の引用とレビューに委ねる。
- 失敗の筋: Codex・Claude・Devin CLI の節だけが個別に書かれ、 fail-closed の扱いがレビュー担当ごとにずれる。
  確かめ方: 同じテストで、3 節が共通の正本を参照し、Devin CLI の条件が `t3-code` と表のサーバーだけを許す文言を確かめる。
- 失敗の筋: `command-team`・`implement-issue` の要約が「書き込み系ツールはすべて設定の不備」と読め、例外を認める `review-pr` と矛盾する。
  確かめ方: 同じテストで、両方の要約が表に載るサーバー由来のツールを一覧上は対象外にしつつ使用禁止とする文言を確かめる。
- 失敗の筋: 既存の文言 pin が新しい文言に追随せず、文言を変えたときに検査が意味を持たなくなる。
  確かめ方: 実装前に `bash scripts/tests/review-delegation-docs.test.sh` が新しい pin で失敗し、実装後に同じコマンドが成功すること。あわせて `bash scripts/tests/review-failed-error-docs.test.sh` と `bash scripts/tests/implement-issue-split-docs.test.sh` が既存の制約を保つこと。

## 失敗の筋（最終）

- 失敗の筋: 対象サーバー名の正本が無く、`checklane` と未知の MCP サーバーを区別できない。
  確かめ方: `bash scripts/tests/review-delegation-docs.test.sh` で正本表・`checklane`・照合方法・使用禁止の文言を確かめ、意味は PR 本文の引用を読んで確認する。
- 失敗の筋: 例外が T3 本体の `t3-code`・`t3-code-direct` や表に無い MCP サーバーまで広がる。
  確かめ方: 同じテストで skill `review-pr` の例外範囲の文言を確かめ、PR 本文の引用で T3 本体と表外のサーバーが例外に入らないことを確認する。
- 失敗の筋: Codex・Claude・Devin CLI の節だけが個別に書かれ、fail-closed の扱いがレビュー担当ごとにずれる。
  確かめ方: 同じテストで 3 節が共通の正本を参照し、Devin CLI の条件が `t3-code` と表のサーバーだけを許す文言を確かめる。
- 失敗の筋: `command-team`・`implement-issue`・runbook・仕様の要約が「書き込み系ツールはすべて設定の不備」と読め、例外を認める `review-pr` と矛盾する。
  確かめ方: 同じテストで `command-team`・`implement-issue` の要約の文言を確かめ、runbook・仕様の差分を PR 本文で確認する。

外した筋: 実際の T3 設定をレビュー担当が直接読む筋は、レビュー担当がセッション内で T3 Code の設定を読めない前提と合わないため外した。意味を grep テストに置き換える筋は、詳細文書の禁止どおりテスト化せず、wording pin は文言の存在確認に限定し、意味は PR 本文の引用とレビューに委ねる。

## 実装者メモ（round 1）

対象 head: f2ee090fd2ef5e96a5881c52b38152e97ee31236

1. 詰まった箇所: 手順 4: 受け入れ条件が文書確認型で、詳細文書は意味を grep テストに置き換えることを禁じていたため、実装前の不在確認と既存 wording pin の追随に分けた。`/tmp` が nobody 所有のホストでは `verify-run.test.sh` が赤になり、`TMPDIR` だけを変えて環境起因と切り分けた。
2. 曖昧だった文: 「どのサーバーが対象かをレビュー担当がセッション内でどう確かめるか（ツール名の `mcp__<server>__` の形と、対象サーバー名の正本の置き場）も決めて書く」（Issue #1157「受け入れ条件」）
3. 仮定と解釈: 対象サーバー名の正本は実際の T3 設定ファイルではなく main に入る `docs/dev-environment.md` の表と解釈し、現在値は `checklane` だけに限定した。Devin CLI では個別のツール名ではなく `mcp_list_tools`・`mcp_list_servers` のサーバー名で照合すると決めた。Issue が名指ししない runbook・spec の要約も同じ fail-closed 文だったため、矛盾を残さない範囲で同じ例外だけを足した。
4. 足りなかった情報・検証手段: `~/.t3/userdata/settings.json` はこの環境に存在せず、Codex・Claude で `checklane` のツール名が実際にどう表示されるかは実測できなかった。意味の確認は PR 本文に引用する最終文言とレビューに委ねる。
5. 改善案: `docs/dev-environment.md` の「T3 設定で有効化した MCP サーバーの扱い」に「新しいサーバーを足すときは、Codex・Claude・Devin CLI で実際に見えるツール名とサーバー名を作業ログに記録する」

使ったスキル: implement-issue、writing-for-agents、writing-skills、ja-text-communication、stop-ai-slop-jp、diagnosing-bugs、write-pull-request、pr、deslop
