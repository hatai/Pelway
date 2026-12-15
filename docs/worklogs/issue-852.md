# Issue #852 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 文書ごとに権限の主体（hatai・指揮役・実装担当）を違う意味に読める表現が残り、pr-size exception や split-plan を指揮役が単独承認すると読める。
  確かめ方: PR 本文で canonical docs の該当文を引用し、レビュー担当が意味を読んで判定する。wording pin は presence check としてだけ使う。
- 失敗の筋: plain `gh` の例外を広く書きすぎ、board 操作・conductor marker・`actions.lock` 以外まで例外と読める。
  確かめ方: PR 本文で例外集合と `gh search` の wrapper 経路を引用し、レビュー担当が判定する。
- 失敗の筋: `needs-decision` を実装担当の通常停止のラベルと読める記述が残る。
  確かめ方: 通常停止 `needs-human` と conductor routing の `needs-decision` を引用して判定する。
- 失敗の筋: `PELWAY_AGENT_SKIP_RESIGN=1` を無条件の回避手段と読める文が残る。
  確かめ方: 条件・主体・evidence の記録先を引用して判定する。

## 引き継ぎ後の事前確認（round 1）

- `AGENTS.md` に `### Ownership` は無く、先頭の `## Ownership` は hard rule / default の分類に入っていない。
- `AGENTS.md` のツール列挙は `(the conductor, T3 Code, opencode, Codex, Claude)` で、roster の正本にある Devin CLI を欠いている。
- `AGENTS.md` の pr-size の項は conductor's approval と読め、現行の tree-SHA 目印に対する hatai の決定・指揮役の記録の関係を 1 通りに書いていない。
- `docs/agents/triage-labels.md` の operational-label の表に `needs-decision` の行は無い（`needs-human` の行内の言及だけ）。
- `PELWAY_AGENT_SKIP_RESIGN=1` について、AGENTS.md は条件なしの `To stop re-signing, use ...` とだけ書いている。
- `docs/superpowers/specs/agent-team.md` に、agent の GitHub 操作・人間の手操作・board 操作・marker comment・`gh search` の関係を束ねる項は無い。


## 実装者メモ（round 1・停止）

1. 詰まった箇所: 手順 6: 作業中に `origin/main` が進み、現行 main の pr-size exception は tree-SHA marker protocol になっていた。hatai の決定コメントは旧前提の label + Issue comment protocol を前提にしており、docs だけの bounded cascade では解決できない。
2. 曖昧だった文: 「pr-size exception の運用の例外の仕組みの変更（#702 で扱う）」（Issue #852「対象外」）
3. 仮定と解釈: 実行中の gate・reviewer・tests が tree-SHA marker を要求する以上、この差を docs だけで吸収すると仕組みの変更になると解した。hatai は「いったん停止して整理する」を選んだ。
4. 足りなかった情報・検証手段: 着手時の調査は旧 main に基づいており、#702/#895 系で入った現行 protocol との関係を再整理する必要がある。
5. 改善案: Issue #852 を現行 main の tree-SHA protocol を前提に更新し、#702 との境界を明確にする。

使ったスキル: `.agents/skills/implement-issue`

### 検証メモ（停止時）

- `bash scripts/tests/pr-size-stop-docs.test.sh` → exit 0（conflict resolution 後）
- `bash scripts/tests/board-patrol-docs.test.sh` → exit 0（conflict resolution 後）
- `bash scripts/tests/implement-issue-split-docs.test.sh` → exit 0
- `bash scripts/tests/agents-rules-split-docs.test.sh` → exit 0
- `git diff --check` / `git diff --cached --check` → exit 0
- `mise run verify` → exit 1。失敗は RUSTSEC-2026-0620。当時の branch は `origin/main` より古く、fast-forward 後の検証には進んでいない

## 実装者メモ（round 1）

1. 詰まった箇所: verify は最初、mbx の出力欠落に見えるコンパイル失敗と client/type-ratchet の時間切れで失敗した。さらに sandbox で TMPDIR が未設定だと `/tmp` の所有者が nobody となり、verify-run.test の安全なディレクトリ検査が常に失敗した。`TMPDIR=/dev/shm` を export して `mise run verify` を実行すると exit 0 になった。
2. 曖昧だった文: 旧前提の pr-size の「ラベルと Issue コメント」の方式は、2026-12-08 に更新された Issue の前提に従って取り込まず、現行の tree-SHA の PR コメントに合わせた。前スレッドの staged diff と worklog は read-only の参考としてだけ使い、旧 worktree と stash は変更していない。
3. 仮定と解釈: `needs-decision` は実装担当の通常停止ではなく、conductor routing を伴う決定待ちの限定ラベルと解した。missing required reviewer は conductor-owned case なので、command-team と runbook の「人間に上げる」表現を conductor-owned の決定待ちに合わせた。
4. 足りなかった情報・検証手段: 意味の判定は grep ではなく PR 本文に引用した箇所をレビュー担当が読む方式に従う。新しい LLM judge は作らなかった。
5. 改善案: sandbox の verify では TMPDIR の前提を dev-environment 側で明確にする余地がある（この Issue では対象外）。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`

### 検証メモ（round 1）

- `bash scripts/tests/pr-size-stop-docs.test.sh` → exit 0
- `bash scripts/tests/board-patrol-docs.test.sh` → exit 0
- `bash scripts/tests/agents-rules-split-docs.test.sh` → exit 0
- `bash scripts/tests/implement-issue-split-docs.test.sh` → exit 0
- `git diff --check` → exit 0
- `mise run verify` → 最初の実行は mbx 由来と見えるコンパイル出力欠落で exit 101、2 回目は client/type-ratchet の時間切れで exit 1、TMPDIR 未設定の再試行は verify-run.test の失敗で exit 1。`export TMPDIR=/dev/shm` のうえで `mise run verify` → exit 0

## 実装者メモ（round 2）

対象 head: `75e34d94bd724e1f5dc0e53f6588354aa6361c67`

1. 詰まった箇所: 手順 6: main の #877 で再署名が current push range に限定され fail-closed になったため、旧い「同じ branch/head で再度 push」という retry 表現が新しい実装に合わなかった。
2. 曖昧だった文: 「docs/worklogs/issue-852.md はコミットしない。」（再開指示）
3. 仮定と解釈: その round の merge と push に適用する指示と解し、履歴を書き換えずに worklog を main に対する最終差分から外した。再開指示は current-push-only の main 側変更を落とさないことも求めていたため、retry の文は `scripts/agent-gh-resign` の再実行に合わせた。
4. 足りなかった情報・検証手段: merge commit を含む push は `createCommitOnBranch` で再現できず、re-sign されない見込みだった。実際は automatic re-sign が「署名済みと署名なしのコミットが混在しているため、この push は署名なしのままにします」を出し、head は unsigned のまま残った。
5. 改善案: `docs/agents/implement-issue-details.md` の「ローカルのブランチ名が PR ブランチと違うとき」に、push 後の upstream 確認を書く余地がある（この Issue では対象外）。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`

### 検証メモ（round 2）

- `bash scripts/tests/pr-size-stop-docs.test.sh` → exit 0
- `bash scripts/tests/board-patrol-docs.test.sh` → exit 0
- `bash scripts/tests/agents-rules-split-docs.test.sh` → exit 0
- `bash scripts/tests/implement-issue-split-docs.test.sh` → exit 0
- `git diff --check origin/main...HEAD` → exit 0
- `git merge-base --is-ancestor acdc95aa3f25b19aaae54193f3ac0f93532eb69d HEAD` → exit 0
- `git merge-base --is-ancestor origin/main HEAD` → exit 0（確認時の `origin/main` は `9e24bb907788e6091c2bebaab954fc865a87f79f`）
- `export TMPDIR=/dev/shm MISE_JOBS=1; mise run verify` → exit 0（`Finished in 648.10s`）
- `mise run pr-size` → exit 0（`pr-size: +37 / -31（追加の上限 800、削除の上限 2000）`）
- `scripts/agent-gh dev git push origin HEAD:agent/852-agents-md-clarity` → exit 0。automatic re-sign は混在を警告し、`PELWAY_AGENT_SKIP_RESIGN=1` は使わなかった
