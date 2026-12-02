# Devin 実装スレッドからの Claude レビュー委託で bridge sockets が作れない問題の調査

調査対象は Issue #420 です。対象の症状は、PR #397 で Devin 実装スレッドから委託した Claude レビューが、最初の Bash コマンドの実行前に `Sandbox is required but failed to initialize: Failed to create bridge sockets after 5 attempts` で止まることです。

## 結論

運用上の不備として確かめられたのは、失敗した 2 回の委託が **`delegate_task` に `isolation: "worktree"` を渡していなかった**ことです。2026-11-17 06:26Z の委託（`pr397-claude-review-r1`）と 07:07Z の再委託（`pr397-claude-review-r2`）の入力には、どちらも `target`・`task`・`mode`・`clientRequestId` だけがあり、`role`・`runtimeMode`・`isolation` はありませんでした。少なくとも 1 回目の子スレッドは親と同じブランチ `agent/330-llm-connect-mail-draft`・同じ worktree `/home/hatai/.t3/worktrees/Pelway/agent-330-llm-connect-m-56aae14a91c36a2a` で作られていました。

したがって、現時点で特定できた再現条件候補は「Devin であること」そのものではなく、**実装スレッドからのレビュー委託で `isolation: "worktree"` を省略し、子が実装 worktree を引き継ぐこと**です。ただし、共有 worktree の委託をもう一度作って失敗を確かめる対照実験は行っていないため、この条件だけが bridge sockets エラーの十分原因であるとは断定しません。Claude の sandbox bridge がカーネル境界のどの条件で失敗したかも、保存された記録だけでは確定できませんでした。

対策の方向は確かめられています。現在の手順どおり `isolation: "worktree"` を指定した probe は、Devin 実装スレッド起点でも独立 worktree で sandbox 初期化に成功しました。`implement-issue` は 2026-11-14 時点で `isolation: "worktree"` を要求していましたが、失敗した委託はその指定を漏らしていました。2026-11-21 の commit `bca93ed9` では、呼び出しブロックを丸ごと写す形になり、`role`・`runtimeMode`・`isolation` を省かないことと、省略時の失敗を明示する文が入っています。現在は `scripts/tests/review-delegation-docs.test.sh` が `"isolation": "worktree"` を含む呼び出しブロックの存在を検査します。

## 確かめた事実と未検証の仮説

確かめた事実:

- 2026-11-17 06:26Z・07:07Zの委託入力には `role`・`runtimeMode`・`isolation` がなかった。
- 少なくとも 06:26Zの子スレッドは、親と同じ branch・worktree で作られていた。
- PR #412・PR #416 の成功した委託は、どちらも独立 worktree で作られていた。
- 現在の手順どおり `isolation: "worktree"` を指定した probe は、Devin 実装スレッド起点でも sandbox 初期化に成功した。

未検証の仮説・不明点:

- 共有 worktree の委託で同じ失敗が再現するかは、対照実験をしていないため未確定である。
- 08:45Z の委託入力と子スレッド metadata は確認できていない。
- 当時のプロセス親子関係、bridge sockets がカーネル境界で失敗した直接条件、Claude Code・T3 側の版の差異は未確認である。

## 受け入れ条件への対応

### 1. 失敗・成功の確認

| 経路 | 記録 | worktree / branch | 結果 |
|---|---|---|---|
| Devin 実装スレッドからの PR #397 Claude 委託 | delegated task `node:delegated-task:command%3Amcp%3Af746503b-6482-4ff5-8d93-d1b02d10e957%3Adelegate-task%3Apr397-claude-review-r1`、2026-11-17 06:26:31Z 開始。入力に `isolation` なし | 親と同じ `agent/330-llm-connect-mail-draft` / `agent-330-llm-connect-m-56aae14a91c36a2a` | 失敗。最初の Bash で bridge sockets エラー |
| 同 retry | delegated task `node:delegated-task:command%3Amcp%3Acfa934ce-fcee-4561-a1e7-14df3da01333%3Adelegate-task%3Apr397-claude-review-r2`、2026-11-17 07:07Z 開始。入力に `isolation` なし | 未確認。子スレッド metadata の再確認はしていない | 失敗。レビュー未投稿 |
| GLM 実装スレッドからの PR #412 Claude 委託 | delegated task `d293ec5d-de1e-4300-bfd5-b8d62b9997df`、2026-11-17 04:33:49Z 開始 | `t3/review-pr-412` / 独立 worktree `t3-caf26d5b-0342f6eb28cfba0e` | 成功。05:36:50Z に approve |
| GLM 実装スレッドからの PR #416 Claude 委託 | delegated task `node:delegated-task:command%3Amcp%3Ac9ee3c13-ae78-4845-8cec-4867098a8198%3Adelegate-task%3Acbed57e0-a443-4063-a4b0-173681849468`、2026-11-17 06:11:03Z 開始。入力に `role`・`runtimeMode`・`isolation: "worktree"` あり | `t3/review-pr-416` / 独立 worktree `t3-2930ab6b-dd985e2bd8d86eb2` | 成功。2026-11-17 06:26:51Z に approve。レビュー本文の `Reviewed:` は `0634b87dd58418af6390ecafc3e0ed635d5609ba`、API の `commit_id` は `2654ccb2ee3facfdf30652350026626cf3b47385` |
| PR #397 のレビュー専用スレッド | 2026-11-17 08:09:51Z に起動 | 専用スレッド | 成功。08:27:33Z にレビュー投稿 |

Issue #420 の本文に書かれている失敗は 2 回（06:20 頃・07:06Z）です。2026-11-17 06:27Z・07:07Z・08:45Z の 3 回連続という記録は Issue 本文ではなく、後の triage コメントにあります。この調査では、T3 の metadata と委託入力が読める 06:26Z・07:07Z の 2 本を直接確認しました。

### 2. 仮説 1: Devin 実装スレッドの中で Claude の sandbox が二重になる

**未確定です。裏取りも否定もできていません。**

確かめられた事実:

- 現在の Devin 実装スレッドでも、shell コマンドは `bwrap` の内側で実行されています。
- 失敗した Claude 委託は、T3 上は独立した delegated subagent ですが、1 回目の metadata では親の実装 worktree を共有していました。
- Claude のエラーは、レビュー処理ではなく、最初の Bash コマンドを sandbox 化する初期化段階で発生しました。

未確定な点:

- T3 が delegated subagent のプロセスを実装プロセスの子として起動したのか、T3 のランチャーから独立に起動したのかは、当時のプロセス親子関係が残っていないため確認できませんでした。
- 現在のプロセス一覧では、各 provider プロセスは T3 の process launcher の子に見えます。ただしこれは現在の観測であり、2026-11-17 時点の実装を直接示すものではありません。
- worktree の共有と sandbox の入れ子は別の事柄です。共有 worktree が見えたことは、二重 sandbox の直接の証拠にはなりません。

したがって「二重 sandbox が原因」とは断定しません。ただし、実装 sandbox に属する worktree をレビュー子に共有することは避けるべき条件であり、独立 worktree の必須化は妥当です。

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

Issue #420 の記録どおり、レビュー専用スレッドからの再実行は成功しています。T3 上でも `mcp:launch:2ea907e2ed39bfc267159e28ab8d0702ff86cde59a7240f488a51f91a7618fac`（PR #397 の Claude 起点レビュー）が 2026-11-17 08:09:51Z に作られ、親スレッドを持たない独立スレッドであることを確認しました。

### 5. 原因または再現条件と対策

確かめられた不備は、失敗した委託の入力が `isolation: "worktree"` を欠いていたことです。これは再現条件の候補としては特定できていますが、共有 worktree で委託を再発させる対照実験をしていないため、bridge sockets エラーの再現条件として実験的に確定したものではありません。

対策:

1. 実装者は `implement-issue` の JSON ブロックを省略せず、`role`・`runtimeMode`・`isolation: "worktree"` を必ず渡す。
2. 既存の `scripts/tests/review-delegation-docs.test.sh` で、この文言が失われたことを検査する。
3. 文書だけでなく、委託後に子スレッドの `worktreePath` が親と同じなら失敗として扱う検出を T3 側または委託手順の補助に入れることを提案する。失敗した委託は文書の必須指定を漏らしていたため、文言の存在だけでは再発を防げない。
4. 失敗時は同じ実装スレッドからの再試行を増やさず、レビュー専用スレッドへ切り替える。PR #397 ではこの切替で成功しています。

## 現在の再現確認

この調査スレッド（Devin 実装スレッド）から `claude_review` へ `isolation: "worktree"` を指定した read-only probe を委託しました。最初は Claude API の週次上限で停止しましたが、上限解除後に完了しました。子スレッドは独立 worktree `/home/hatai/.t3/worktrees/Pelway/t3-7c0839b9-dee8f36f90ba9610` で起動し、sandbox は初期化され、`pwd` は成功しました。bridge sockets エラーは再現しませんでした。

`command -v socat` と `socat -V` は reviewer-role の permission policy が自動拒否したため実行できませんでしたが、これは sandbox による遮断ではありません。`which socat` は実行でき、`/home/hatai/.local/share/mise/shims/socat` を返しました。shim の先の実バイナリの実行可否は、この probe だけでは未確認です。

この結果は、現在の手順どおり独立 worktree で委託した場合には、少なくとも Devin 実装スレッド起点でも sandbox 初期化が成功することを示します。2026-11-17 の失敗との関係では、失敗時の入力が独立 worktree 指定を欠いていたことを補強しますが、当時と現在で Claude Code・T3 側の版が変わった可能性までは排除できません。

## 対象外

- `mise`・`socat`・`~/.claude.json`・`~/.claude-review` などの環境変更
- Claude Code / T3 Code 側の実装変更
- bridge sockets がカーネル・namespace レベルで失敗する直接原因の確定
- 共有 worktree を使う委託を意図的に再発させる対照実験

これらは Issue #420 の対象外、または保存された証拠だけでは確定できない範囲です。
