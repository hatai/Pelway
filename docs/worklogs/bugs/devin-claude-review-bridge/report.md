# Devin 実装スレッドからの Claude レビュー委託で bridge sockets が作れない問題の調査

調査対象は Issue #420 です。対象の症状は、PR #397 で Devin 実装スレッドから委託した Claude レビューが、最初の Bash コマンドの実行前に `Sandbox is required but failed to initialize: Failed to create bridge sockets after 5 attempts` で止まることです。

## 結論

再現条件として確かめられたのは、**`delegate_task` の子スレッドが独立 worktree で作られず、実装スレッドと同じブランチ・同じ worktree を引き継いだ場合**です。失敗した 2 本の子スレッドはどちらも `agent/330-llm-connect-mail-draft` と `/home/hatai/.t3/worktrees/Pelway/agent-330-llm-connect-m-56aae14a91c36a2a` を親と共有していました。成功した GLM 起点の委託は `t3/review-pr-412` と独立した worktree、レビュー専用スレッドも独立したスレッドでした。

したがって、現時点で運用上の原因は「Devin であること」そのものではなく、**Devin 実装スレッドからの委託で `isolation: "worktree"` が実際に適用されず、子が実装 worktree を共有したこと**と判断します。Claude の sandbox bridge がカーネル境界のどの条件で失敗したかまでは、保存された記録だけでは確定できません。ただし、独立 worktree を必須にする現在の手順は、この再現条件を除去する対策として有効です。

この対策は既に入っています。`implement-issue` は 2026-11-14 時点で `isolation: "worktree"` を要求していました。2026-11-21 の commit `bca93ed9` では、呼び出しブロックを丸ごと写す形になり、`role`・`runtimeMode`・`isolation` を省かないことと、省略時の失敗を明示する文が入っています。現在は `scripts/tests/review-delegation-docs.test.sh` が `"isolation": "worktree"` を含む呼び出しブロックの存在を検査します。

## 受け入れ条件への対応

### 1. 失敗・成功の確認

| 経路 | 記録 | worktree / branch | 結果 |
|---|---|---|---|
| Devin 実装スレッドからの PR #397 Claude 委託 | delegated task `54aa1963-a083-462e-a87f-411a9068f050`、2026-11-16 14:22:03Z 開始 | 親と同じ `agent/330-llm-connect-mail-draft` / `agent-330-llm-connect-m-56aae14a91c36a2a` | 失敗。最初の Bash で bridge sockets エラー |
| 同 retry | delegated task `178eed72-b23b-4e50-8d0c-fb5fb06b13ea`、2026-11-16 14:26:01Z 開始 | 同じく親と共有 | 失敗。レビュー未投稿 |
| GLM 実装スレッドからの PR #412 Claude 委託 | delegated task `d293ec5d-de1e-4300-bfd5-b8d62b9997df`、2026-11-17 04:33:49Z 開始 | `t3/review-pr-412` / 独立 worktree `t3-caf26d5b-0342f6eb28cfba0e` | 成功。05:36:54Z に approve verdict |
| PR #397 のレビュー専用スレッド | 2026-11-17 08:09:51Z に起動 | 専用スレッド | 成功。Issue #420 本文にあるとおりレビュー投稿 |

Issue #420 の本文では 2026-11-17 06:27Z・07:07Z・08:45Z に 3 回連続で失敗したと記録されています。この調査では、T3 の metadata が読める 11-16 の失敗 2 本を直接確認し、11-17 の失敗は実装スレッドの assistant メッセージと Issue の記録で確認しました。時点は違いますが、エラー文字列・起点・結果は同じです。

### 2. 仮説 1: Devin 実装スレッドの中で Claude の sandbox が二重になる

**条件付きで支持されますが、直接の因果は未確定です。**

確かめられた事実:

- 現在の Devin 実装スレッドでも、shell コマンドは `bwrap` の内側で実行されています。
- 失敗した Claude 委託は、T3 上は独立した delegated subagent ですが、metadata 上は親の実装 worktree を共有していました。
- Claude のエラーは、レビュー処理ではなく、最初の Bash コマンドを sandbox 化する初期化段階で発生しました。

未確定な点:

- T3 が delegated subagent のプロセスを実装プロセスの子として起動したのか、T3 のランチャーから独立に起動したのかは、当時のプロセス親子関係が残っていないため確認できませんでした。
- 現在のプロセス一覧では、各 provider プロセスは T3 の process launcher の子に見えます。ただしこれは現在の観測であり、2026-11-17 時点の実装を直接示すものではありません。

したがって「二重 sandbox だけが原因」とは断定しません。ただし、実装 sandbox に属する worktree を子に共有することは避けるべき条件であり、独立 worktree の必須化は妥当です。

### 3. 仮説 2: Devin 実装スレッドで `socat` の解決が違う

**単独では説明できないと判断します。**

確かめた事実:

- 現在の Devin 実装 sandbox では `socat` は `/home/hatai/.local/share/mise/installs/conda-socat/1.8.1.3/.mise-bins/socat` に解決されました。
- 同じ sandbox 内で `socat` の TCP listener を立て、別の `socat` クライアントから往復できることを確認しました（`socat_tcp_echo_ok=1`）。
- Claude のインストール済みバイナリには `socat not installed` / `socat not executable` という別のエラー文があり、今回の `Failed to create bridge sockets after 5 attempts` とは区別されています。

限界:

- 2026-11-17 当時の各子プロセスの `PATH` は保存されていません。
- `socat` が見つかっても、bridge socket の作成・確認に失敗することはありえます。

したがって、PATH や wrapper の違いによる `socat` 未解決が主原因だった証拠はありません。`socat` の実行自体は現在の Devin 実装 sandbox で可能です。

### 4. 対象 PR レビュー専用スレッドからの再実行

Issue #420 本文の記録どおり、レビュー専用スレッドからの再実行は成功しています。T3 上でも `mcp:launch:2ea907e2ed39bfc267159e28ab8d0702ff86cde59a7240f488a51f91a7618fac`（PR #397 の Claude 起点レビュー）が 2026-11-17 08:09:51Z に作られ、親スレッドを持たない独立スレッドであることを確認しました。

### 5. 原因または再現条件と対策

再現条件は「`isolation: "worktree"` が適用されず、delegated review が実装スレッドと同じ worktree に入ること」です。

対策:

1. 実装者は `implement-issue` の JSON ブロックを省略せず、`isolation: "worktree"` を必ず渡す。
2. 既存の `scripts/tests/review-delegation-docs.test.sh` で、この文言が失われたことを検査する。
3. 失敗時は同じ実装スレッドからの再試行を増やさず、レビュー専用スレッドへ切り替える。PR #397 ではこの切替で成功しています。

## 現在の再現確認

この調査スレッド（Devin 実装スレッド）から `claude_review` へ `isolation: "worktree"` を指定した read-only probe を委託しました。最初は Claude API の週次上限で停止しましたが、上限解除後に完了しました。子スレッドは独立 worktree `/home/hatai/.t3/worktrees/Pelway/t3-7c0839b9-dee8f36f90ba9610` で起動し、sandbox は初期化され、`pwd` は成功しました。bridge sockets エラーは再現しませんでした。

`command -v socat` と `socat -V` は reviewer-role の permission policy が自動拒否したため実行できませんでしたが、これは sandbox による遮断ではありません。`which socat` は実行でき、`/home/hatai/.local/share/mise/shims/socat` を返しました。shim の先の実バイナリの実行可否は、この probe だけでは未確認です。

この結果は、現在の手順どおり独立 worktree で委託した場合には、少なくとも Devin 実装スレッド起点でも sandbox 初期化が成功することを示します。Issue で観測された失敗は、独立 worktree が適用されなかった当時の委託条件に依存したものと判断します。

## 対象外

- `mise`・`socat`・`~/.claude.json`・`~/.claude-review` などの環境変更
- Claude Code / T3 Code 側の実装変更
- bridge sockets がカーネル・namespace レベルで失敗する直接原因の確定

これらは Issue #420 の対象外、または保存された証拠だけでは確定できない範囲です。
