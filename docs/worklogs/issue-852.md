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

## 実装者メモ（round 3）

対象 head: `81a703550c43ea9b20e1ae682f7de08ba3daf085`

1. 詰まった箇所: codex・claude の request-changes は、split-plan の未編集条件、App 認証を保った再署名 retry の不在、board 操作の plain `gh` の読め方、pr-size gate の旧い承認者表示、`docs/worklogs/issue-852.md` の欠落を指していた。実装の再署名機構は変えず、文書と案内を現行実装に合わせた。
2. 曖昧だった文: 「`scripts/agent-gh-resign` を stderr の案内どおり再実行する」。直接再実行では App のトークンが渡らず、失敗しても同じ branch と head に対する retry に数えられない。現在は App 認証を保った手動 retry の経路が無いため、自動再署名に失敗したら retry せず `needs-human` で止まる文にした。
3. 仮定と解釈: `needs-decision` は conductor routing を伴う決定待ちで、実装担当の通常停止は `needs-human` と解した。PR だけに付いた `needs-decision` は conductor-watch が Issue 一覧を見る仕組みの 15 分の格上げの対象外とし、missing required reviewer は conductor-owned case として対象 PR に付ける文に揃えた。
4. 足りなかった情報・検証手段: round 3 の作業中に main が `d9e9e12bae1cabd456bfcdf693bcd39483c133c0` まで進み、`.agents/skills/command-team/SKILL.md` と `.agents/skills/implement-issue/SKILL.md` で conflict した。main 側の review exceptions の分割（`.agents/skills/implement-issue/review-exceptions.md`）を残しつつ、round 3 の再署名停止行・`needs-decision` の PR への適用・split-plan の未編集条件を合成した。`AGENTS.md` と `scripts/agent-gh` では前 round どおり main の current-push-only・fail-closed の変更を残した。
5. 改善案: App 認証を保った再署名 retry の運用経路は別 Issue で検討する余地がある（この Issue では対象外）。round 番号は、未編集の `pelway-dev[bot]` round summary が PR に無かったため、処理した 2 件のレビューとも round 1 として記録した。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`

### 検証メモ（round 3）

- `bash scripts/tests/pr-size-stop-docs.test.sh` → exit 0
- `bash scripts/tests/board-patrol-docs.test.sh` → exit 0
- `bash scripts/tests/agents-rules-split-docs.test.sh` → exit 0
- `bash scripts/tests/implement-issue-split-docs.test.sh` → exit 0
- `bash scripts/tests/review-delegation-docs.test.sh` → exit 0（main 取り込み後）
- `bash scripts/tests/agent-gh-resign.test.sh` → exit 0
- `bash scripts/tests/agent-gh-clean-env.test.sh` → exit 0
- `bash scripts/tests/conductor-watch-decision.test.sh` → exit 0
- `bash -n scripts/agent-gh` / `bash -n scripts/agent-gh-pr-size-gate` / `bash -n scripts/conductor-watch.sh` → exit 0
- `git diff --check` / `git diff --cached --check` → exit 0
- `git merge-base --is-ancestor origin/main HEAD` → exit 0（確認時の `origin/main` は `d9e9e12bae1cabd456bfcdf693bcd39483c133c0`）
- `export TMPDIR=/dev/shm MISE_JOBS=1; mise run verify` → exit 0（`Finished in 797.66s`。main `d9e9e12bae1cabd456bfcdf693bcd39483c133c0` 取り込み後の head で実行）
- `mise run pr-size` → exit 0（`pr-size: +129 / -37（追加の上限 800、削除の上限 2000）`）
- `scripts/agent-gh dev git push origin HEAD:agent/852-agents-md-clarity` → exit 0（`75e34d94bd724e1f5dc0e53f6588354aa6361c67` → `81a703550c43ea9b20e1ae682f7de08ba3daf085`）
- automatic re-sign は `今回 push した範囲に署名済みと署名なしのコミットが混在しているため、この push は署名なしのままにします` を出し、範囲を書き換えなかった。merge commit と main 側コミットを含む push の technical limitation であり、`PELWAY_AGENT_SKIP_RESIGN=1` は使わなかった
- `scripts/agent-gh dev pr view 1074 --json headRefOid` → `81a703550c43ea9b20e1ae682f7de08ba3daf085`

## 失敗の筋（round 3 の最終）

- 失敗の筋: 文書ごとに権限の主体（hatai・指揮役・実装担当）を違う意味に読める表現が残り、pr-size exception や split-plan を指揮役が単独承認すると読める。
  確かめ方: PR 本文「確認方法/検証」の 3 に引用した `AGENTS.md` の文と、`docs/superpowers/specs/agent-team.md`・`.agents/skills/command-team/SKILL.md` の該当文をレビュー担当が読んで意味を判定する。wording pin は `scripts/tests/pr-size-stop-docs.test.sh` で presence check として実行済み。
- 失敗の筋: plain `gh` の例外を広く書きすぎ、board 操作・conductor marker・`actions.lock` 以外まで例外と読める。
  確かめ方: PR 本文「確認方法/検証」の 4 に引用した `AGENTS.md` と `docs/superpowers/specs/agent-team.md` の文をレビュー担当が読んで判定する。
- 失敗の筋: split-plan の目印を hatai 作でも編集後のものまで信頼し、分割表の範囲を投稿後に変えられる。
  確かめ方: PR 本文「確認方法/検証」の 4 に引用した未編集条件と、`.agents/skills/implement-issue/SKILL.md` の REST 照合をレビュー担当が読んで判定する。
- 失敗の筋: `needs-decision` を実装担当の通常停止のラベルと読める記述が残る。
  確かめ方: PR 本文「確認方法/検証」の 5 に引用した operational-label の表の行をレビュー担当が読んで判定する。
- 失敗の筋: `PELWAY_AGENT_SKIP_RESIGN=1` を無条件の回避手段と読める文が残る。
  確かめ方: PR 本文「確認方法/検証」の 6 に引用した `AGENTS.md` の文と、`.agents/skills/implement-issue/SKILL.md` の停止条件・evidence の手順をレビュー担当が読んで判定する。
- 失敗の筋: main の #877 で再署名が current push range に限定されたあとも、実行できない retry を案内し、認証のない失敗を 2 回目の失敗に数えて署名省略を許す。
  確かめ方: PR 本文「確認方法/検証」の 6 に引用した retry の運用をレビュー担当が読み、`scripts/agent-gh` の stderr の案内と突き合わせる。

## 実装者メモ（round 3 の nit 再対応）

対象 head: `f2f14ab82bac0da2e3e2ba2154eec2d0ee5f895f`

1. 詰まった箇所: `.agents/skills/command-team/SKILL.md`: push 前の pr-size gate とレビュー時の例外承認で「現在の head」の指す対象が違うのに、同じ表現で書かれていた。push 前は送信コミットの tree、レビュー時は PR 上の head の tree と分けた。
2. 曖昧だった文: 「pr-size の失敗が許されるのは、push 先のリポジトリとブランチを head とする開いた PR で、その PR に、hatai が、本文先頭が `<!-- pr-size-exception tree=<現在の head の tree SHA> -->` の未編集のコメントで超過を認めた理由を書き、その tree が現在の head の tree と一致するときだけ」（`.agents/skills/command-team/SKILL.md` の「マージ」）
3. 仮定と解釈: `scripts/agent-gh-pr-size-gate` は送信するコミットの tree を照合し、reviewer は PR 上の現在の head の tree を照合すると解した。`needs-decision` の 15 分の格上げには、指揮役の巡回と conductor-watch の 2 経路があり、どちらの経路も Issue に付いたラベルを対象にすると解した。
4. 足りなかった情報・検証手段: 意味の確認は grep ではなく、レビュー本文の指摘と `docs/agents/grokbot-runbook.md` の `DECISION overdue`・定期巡回の表、`scripts/agent-gh-pr-size-gate` の `pr_size_exception_ok` 呼び出しを照合した。
5. 改善案: 例外承認の tree を書く文では、push 前・レビュー時・メモコミットのどの head を指すかを名詞で明示する。ラベル表では自動格上げの主体と対象（Issue/PR）を Set by/Removed by の両方に書く。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`

### 検証メモ（round 3 の nit 再対応）

- `bash scripts/tests/pr-size-stop-docs.test.sh` → exit 0
- `bash scripts/tests/doc-drift-nit-docs.test.sh` → exit 0
- `bash scripts/tests/conductor-watch-decision.test.sh` → exit 0
- `git diff --check` → exit 0
- `git merge-base --is-ancestor acdc95aa3f25b19aaae54193f3ac0f93532eb69d HEAD` → exit 0
- `export TMPDIR=/dev/shm MISE_JOBS=1; mise run verify` → exit 0（`Finished in 670.08s`）
- `mise run pr-size` → exit 0（`pr-size: +180 / -39（追加の上限 800、削除の上限 2000）`）
- `scripts/agent-gh dev git push origin HEAD:agent/852-agents-md-clarity` → exit 0（8e4c5ea72ac31cf98fb57c49b8d11a97a8de2c59 を push し、automatic re-sign で f2f14ab82bac0da2e3e2ba2154eec2d0ee5f895f に付け替え。`PELWAY_AGENT_SKIP_RESIGN=1` は使わなかった）

## 失敗の筋（round 3 の nit 再対応の最終）

- 失敗の筋: 文書ごとに権限の主体（hatai・指揮役・実装担当）を違う意味に読める表現が残り、pr-size exception や split-plan を指揮役が単独承認すると読める。
  確かめ方: 「確認方法/検証」の 3 に引用した `AGENTS.md` の文と、`docs/superpowers/specs/agent-team.md`・`.agents/skills/command-team/SKILL.md` の該当文をレビュー担当が読んで意味を判定する。wording pin は `scripts/tests/pr-size-stop-docs.test.sh` で presence check として実行済み。
- 失敗の筋: push 前のゲートとレビュー時の例外承認で「現在の head」の指す対象を取り違え、送信コミットの tree と PR 上の head の tree を混同する。
  確かめ方: 「確認方法/検証」の 3 に引用した `AGENTS.md`・command-team・`docs/agents/triage-labels.md`・`docs/agents/invariants.md`・`docs/agents/decisions.md` の照合対象をレビュー担当が読んで判定する。wording pin は `scripts/tests/pr-size-stop-docs.test.sh` で presence check として実行済み。
- 失敗の筋: plain `gh` の例外を広く書きすぎ、board 操作・conductor marker・`actions.lock` 以外まで例外と読める。
  確かめ方: 「確認方法/検証」の 4 に引用した `AGENTS.md` と `docs/superpowers/specs/agent-team.md` の文をレビュー担当が読んで判定する。
- 失敗の筋: split-plan の目印を hatai 作でも編集後のものまで信頼し、分割表の範囲を投稿後に変えられる。
  確かめ方: 「確認方法/検証」の 4 に引用した未編集条件と、`.agents/skills/implement-issue/SKILL.md` の REST 照合をレビュー担当が読んで判定する。
- 失敗の筋: `needs-decision` を実装担当の通常停止のラベルと読める記述、または Issue の格上げ経路と PR-only の対象外が分からない記述が残る。
  確かめ方: 「確認方法/検証」の 5 に引用した operational-label の表の行をレビュー担当が読んで判定する。
- 失敗の筋: `PELWAY_AGENT_SKIP_RESIGN=1` を無条件の回避手段と読める文が残る。
  確かめ方: 「確認方法/検証」の 6 に引用した `AGENTS.md` の文と、`.agents/skills/implement-issue/SKILL.md` の停止条件・evidence の手順をレビュー担当が読んで判定する。
- 失敗の筋: main の #877 で再署名が current push range に限定されたあとも、実行できない retry を案内し、認証のない失敗を 2 回目の失敗に数えて署名省略を許す。
  確かめ方: 「確認方法/検証」の 6 に引用した retry の運用をレビュー担当が読み、`scripts/agent-gh` の stderr の案内と突き合わせる。
- 失敗の筋: `scripts/agent-gh` が再署名 helper の終了コードを外に返さないのに、実装担当が「再署名の終了コード」を記録しようとして、停止時の evidence が取れないか実際の終了コードと食い違う。
  確かめ方: 「確認方法/検証」の 6 に引用した停止条件と evidence の文をレビュー担当が読み、`scripts/agent-gh` の再署名失敗時の終了コード 4 と stderr の案内と突き合わせる。
- 失敗の筋: 作業ログの最終版の失敗の筋と PR 本文の失敗の筋が食い違い、レビュー担当がどちらを最終版として読むか判断できず、同じ文書のずれが次の round に残る。
  確かめ方: `docs/worklogs/issue-852.md` の `## 失敗の筋（round 3 の nit 再対応の最終）` と PR 本文の「失敗の筋」が同じ項目を持つことをレビュー担当が読んで判定する。

## 実装者メモ（round 3 の nit 再対応（2 回目））

対象 head: `31b1a29dbe033339bf0cc082d2dcb07f9f75386c`

1. 詰まった箇所: `AGENTS.md` の pr-size exception はレビュー時の PR head の tree の話なのに、push 前の gate が送信コミットの tree を照合する境界が書かれていなかった。`.agents/skills/implement-issue/SKILL.md` は `scripts/agent-gh` が外に返さない helper の終了コードを記録させていた。`docs/worklogs/issue-852.md` の最終版「失敗の筋」は PR 本文より少なかった。また、最初の実装コミットを素の `git commit` で作り、push の名義ゲートに止められた。未 push のコミットを `scripts/agent-gh dev git commit --amend --no-edit --reset-author` で同じ tree のまま作り直した。
2. 曖昧だった文: 「その tree SHA が PR head tree と一致する」とだけ書くと、push 前とレビュー時のどちらの照合か分からない。また「再署名の終了コード」は helper の終了コードとも wrapper の終了コードとも読めた。
3. 仮定と解釈: push 前の gate は送信コミットの tree、レビュー時と必須チェックは PR 上の現在の head の tree と解した。記録できる evidence は `scripts/agent-gh` の終了コードと再署名失敗の stderr に限ると解した。ラウンドサマリーの `<R>` は skill implement-issue の `[文書のずれ]` nit 再対応の決まりに従い、直前と同じ round 2 を使うと解した。
4. 足りなかった情報・検証手段: 意味の確認は `scripts/agent-gh-pr-size-gate` の `lsha^{tree}`、`scripts/agent-gh` の再署名失敗時の終了コード 4、レビュー本文の指摘を照合した。wording pin は presence check として更新し、LLM judge は足していない。
5. 改善案: tree を書く文では push 前かレビュー時かを先に書く。外部に返らない helper の値を evidence に求めない。最終版の失敗の筋を更新するときは PR 本文と同じ項目かを diff で確かめる。コミットは最初から `scripts/agent-gh dev git commit` で作る。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`

### 検証メモ（round 3 の nit 再対応（2 回目））

- `bash scripts/tests/pr-size-stop-docs.test.sh` → exit 0
- `bash scripts/tests/implement-issue-split-docs.test.sh` → exit 0
- `git diff --check` → exit 0
- `git merge-base --is-ancestor acdc95aa3f25b19aaae54193f3ac0f93532eb69d HEAD` → exit 0
- `export TMPDIR=/dev/shm MISE_JOBS=1; mise run verify` → exit 0（`Finished in 692.43s`）
- `mise run pr-size` → exit 0（`pr-size: +245 / -41（追加の上限 800、削除の上限 2000）`）
- `scripts/agent-gh dev git push origin HEAD:agent/852-agents-md-clarity` → 1 回目 exit 1（素の `git commit` で作った `470582e4ee7fbd47b9451a178f91bcb9fe0bba73` が `author=hatai` のため名義ゲートで停止。未 push のため `scripts/agent-gh dev git commit --amend --no-edit --reset-author` で `ef9d986a7d3b704e99b9680edb4af9fb5605d454` に作り直し）
- `scripts/agent-gh dev git push origin HEAD:agent/852-agents-md-clarity` → exit 0（`ef9d986a7d3b704e99b9680edb4af9fb5605d454` を push し、automatic re-sign で `31b1a29dbe033339bf0cc082d2dcb07f9f75386c` に付け替え。`PELWAY_AGENT_SKIP_RESIGN=1` は使わなかった）
- `scripts/agent-gh dev pr view 1074 --json headRefOid` → `31b1a29dbe033339bf0cc082d2dcb07f9f75386c`
