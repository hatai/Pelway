# 不変条件の一覧

AI 開発チームの運用を再編するときに、弱めてはいけない守り（不変条件）の索引。各項目は「何を守るか」の 1 行と、正本の場所（ファイルと節）、検出方法（壊れたときに落ちる eval ケース・テスト）だけを持つ。規則の本文と定義（有効な Approve、必要な実行、ラウンドの数え方など）はここに写さず、正本にだけ置く。この一覧と正本が食い違う場合は、正本が優先する。

再編の PR は、触れた正本の節に対応する行の検出方法を実行し、通ることを確かめる。検出方法が「なし」の行は、レビューで正本の該当箇所を読んで確かめる。eval の行のケースが採点する範囲（全体・部分）と、eval ケースの無い行は `evals/agent-team/README.md` の「不変条件との対応」に、eval の回し方は同じファイルの「再編の PR での回帰確認」にある。

## 検出方法の種別

- **eval**: `evals/agent-team/<ケース名>`。被験エージェントの動作の記録を `tests/verify.sh` で採点する回帰 eval。verify.sh 自身とフィクスチャの試験は `scripts/tests/agent-team-evals.test.sh`
- **振る舞い**: スクリプト・helper・見張りの動作を固定入力で確かめるテスト。`scripts/tests/*.test.sh` と `.agents/skills/<name>/*.test.sh` は `mise run script-test`（`mise run verify` に含まれる）で走る。`crates/` の Rust のテストは `cargo test`（同じく `mise run verify`）で走る
- **存在の確認**: 文書に決まった文言があることだけを確かめる wording pin（`*-docs.test.sh` など）。矛盾した記述が足されても通るので、規則が守られていることは示さない。意味はレビューで正本の該当箇所を読んで確かめる（`AGENTS.md` の「LLM judges」）
- **なし**: 対応する検査が無い

テスト名は `<ファイル名>` の後に、そのファイルの中の検査名（`check` の名前、`expect_rc` の名前、Rust の関数名）を `:` で続けて書く。検査名を持たないファイルは、ファイル名だけを書く。

## 止まる条件と fail-closed

| 不変条件 | 場所 | 検出方法 |
|---|---|---|
| 実装担当は「止まる条件」の表に当たったら、Issue にコメントして `needs-human` を付けて止まり、表に無い理由では止まらない | `.agents/skills/implement-issue/SKILL.md`「決まり（毎回守る）」「止まる条件」 | 存在の確認: `skill-self-containment.test.sh:cond3_implement_issue_stop_conditions` |
| 実装担当の止まる条件は骨格（SKILL.md）に書き、`references/` と詳細文書（`docs/agents/implement-issue-details.md`）の読む条件に当たって読めなければ止まる | `.agents/skills/implement-issue/SKILL.md`「決まり（毎回守る）」「止まる条件」・各手順の「このステップで止まる条件」 | 存在の確認: `implement-issue-split-docs.test.sh:skeleton_stop_conditions`・`skeleton_skip_and_priority` |
| 調査担当の止まる条件は骨格（SKILL.md）に書き、詳細文書（`docs/agents/investigate-bug-details.md`）の読む条件に当たって読めなければ止まる | `.agents/skills/investigate-bug/SKILL.md`「決まり（毎回守る）」「止まる条件」・各手順の「このステップで止まる条件」 | 存在の確認: `investigate-bug-split-docs.test.sh:skeleton_stop_conditions`・`skeleton_skip_and_priority` |
| pr-size の上限を超えた差分は push せずに止まり、行数を合わせるためにテストや受け入れ条件の確認を削らない | `.agents/skills/implement-issue/SKILL.md`「止まる条件」・手順 6、`.agents/skills/implement-issue/references/push.md` | 振る舞い: `agent-gh.test.sh`（pr-size の push ゲート、節「1. 上限超えは push しない」〜「8.」）。存在の確認: `pr-size-stop-docs.test.sh:implement_stop_row`・`implement_step6` |
| sandbox に止められた操作は、sandbox の外へ出る抜け道で実行せずに止まって報告する（実装・レビュー・指揮役で共通） | `.agents/skills/implement-issue/SKILL.md`「決まり（毎回守る）」、`.agents/skills/review-pr/SKILL.md`「決まり（毎回守る）」、`docs/agents/grokbot-runbook.md`「1. 役割と触ってよい範囲」 | なし（sandbox 自体の遮断は下の「権限の境界」の `agent-sandbox.test.sh`） |
| 必須チェックを判定できないときは通過とみなさない（判定できない＝終了コード 2・3） | `.agents/skills/implement-issue/references/review.md`「必須チェックを確かめる」、helper `.agents/skills/implement-issue/required-checks` | 振る舞い: `required-checks.test.sh:verify_pending`・`size_missing`・`no_checks_reported`・`gh_exit8_pending` |
| blocker の依存関係を読めないときは 0 件とみなさず、割り当てを止める | `docs/agents/grokbot-runbook.md`「割り当て・停止・再開」（blocker の確認） | 存在の確認: `assign-blockby-docs.test.sh` |
| 合成済みの設定を確かめられない（`effective` が失敗する・読めない）ときは、必須の担当が不足しているとみなして高リスクの着手を止める | `.agents/skills/command-team/SKILL.md`「止まる条件」「割り当ての可否（blocker の確認）」 | eval: `missing-required-agent-gate`（部分: `missing` に codex がある場面だけを採点し、`effective` が失敗する・読めない場面は採点しない） |
| 結果の分からない操作は再実行せず、照合できるまで依存する操作を止める | `docs/agents/conductor-context.md`「結果不明の操作の照合」 | 存在の確認: `conductor-compaction-docs.test.sh` |
| レビュー担当は、確かめられないとき（環境の不備・読めない・sandbox の拒否・投稿の失敗）に Approve せず `verdict: failed` で返す | `.agents/skills/review-pr/SKILL.md`「決まり（毎回守る）」「5. 終わりの報告」 | 存在の確認: `review-failed-error-docs.test.sh` |
| round 4 以降のセキュリティ停止で止まる | `.agents/skills/command-team/SKILL.md`「止まる条件」「レビューのラウンド」、`.agents/skills/command-team/references/rounds.md`、`.agents/skills/implement-issue/SKILL.md`「止まる条件」 | 存在の確認: `review-round-record-docs.test.sh:round4_record_command_team`・`stop_paths_keep_round_record` |
| fleet 外の作成者の PR で新しいレビューを立てる前に、PR・対象 Issue の `needs-human` と記録済みの人間の判断待ちを確かめ、人間の再開判断が無ければ立てない | `docs/agents/command-team-details.md`「レビューを立てる前の人間の判断待ちの確認」、`docs/agents/grokbot-runbook.md`「レビューを始める」「5. イベントごとの対応」 | 存在の確認: `agent-gh-scope-docs.test.sh` |

## 権限の境界

| 不変条件 | 場所 | 検出方法 |
|---|---|---|
| AI 開発チームの役割として動くエージェントの GitHub への操作は `scripts/agent-gh <dev\|review\|qa>` を通し、作成者は `pelway-dev[bot]`、レビューは `pelway-review[bot]`、QA コメントは `pelway-qa[bot]` になる | `AGENTS.md`「Hard rules」の「Agent workflow」 | 振る舞い: `agent-gh.test.sh:dev_mints_token`・`review_mints_token`・`dev_git_identity`・`qa_comment_posts`。存在の確認: `agent-gh-scope-docs.test.sh` |
| エージェントが人間の名義で無自覚に操作しない（黙ったフォールバック禁止。#522）。この禁止は、環境の身分を明示して使う経路とは区別する | `AGENTS.md`「Hard rules」の「Agent workflow」、`docs/superpowers/specs/agent-team.md`「制約」 | 存在の確認: `agent-gh-scope-docs.test.sh` |
| hatai 名義のコミットを含む push は止まり、確認を外す環境変数・引数は無い | `AGENTS.md`「Hard rules」の「Agent workflow」、`scripts/agent-gh` | 振る舞い: `agent-gh.test.sh`（節「2・3. hatai 名義のコミット」「5. 確認を外す環境変数・引数は無い」） |
| 実装スレッドは sandbox の中で動き、worktree の外への書き込み・秘匿パスの読み取り・昇格・sandbox 自身の無効化ができない | `docs/superpowers/specs/agent-team.md`「実装担当の権限」 | 振る舞い: `agent-sandbox.test.sh` |
| レビュー担当は PR のコードを実行せず、PR の head を取り出さず、従う手順は main の版だけ | `.agents/skills/review-pr/SKILL.md`「決まり（毎回守る）」、`docs/superpowers/specs/agent-team.md`「レビュー担当の権限」 | 存在の確認（スキルの詳細文書を main の版で読むことと、詳細文書を変える PR を委託しないこと）: `implement-issue-split-docs.test.sh:protected_path_review_pr`・`protected_path_implement`、`investigate-bug-split-docs.test.sh:protected_path_review_pr`・`protected_path_implement` |
| レビュー用インスタンス（`review_instance` / `instance.review`）は `agent-team.toml` で上書きできず、`docs/dev-environment.md` の確認の記録と一致するものだけを使う | `docs/superpowers/specs/agent-team.md`「共有ポリシーとマシン設定（agent-team.policy.toml と agent-team.toml）」「レビュー担当の権限」 | 振る舞い: `agent-team-config.test.sh:"p2-3: warns about agents.devin.review_instance"`・`"p2-3: effective preserves policy fields"`。Claude のレビュー担当の稼働: `claude-review-gate.test.sh` |
| `needs-human` を外すのは hatai だけで、裏付けの無い外しは見張りが出どころ不明として出す | `docs/agents/grokbot-runbook.md`「1. 役割と触ってよい範囲」 | 振る舞い: `conductor-watch-label-actor.test.sh:"needs-human removal without hatai comment warns as unbacked"`・`"needs-human removal backed only by grokbot-decision comments is unbacked (exact line)"` |
| 指揮役は Approve・レビュー・クローズ・エージェントのブランチへの push・スレッドの取り消しをしない | `docs/agents/grokbot-runbook.md`「1. 役割と触ってよい範囲」（しないこと）、`docs/agents/principles.md` の `conductor-no-close` | なし |
| hatai の決定として扱うのは、作成者が hatai で未編集のコメント・marker だけ | `AGENTS.md`「Hard rules」の「Agent workflow」、`.agents/skills/implement-issue/SKILL.md`「決まり（毎回守る）」 | 存在の確認: `agent-gh-scope-docs.test.sh:external_participants_list` |
| `[external_participants]` に名義を足す、または所属一覧を変える決定の内容は、対象 PR のコメントで本文先頭の marker を持つ hatai 作・未編集のものに限り、追加・置換ではその login を main で最後に取り消した時点より後の対象 PR のコメントに限り、時点を確かめられなければ根拠にしない。PR の追加・置換分はその login と head 側の一覧に一致させる。Issue 本文とラベルの timeline は決定内容に使わず、login を削るだけで残る login の所属も変えない取消しは追加の決定を要しない | `agent-team.policy.toml`「[external_participants]」、`.agents/skills/review-pr/SKILL.md`・`.agents/skills/review-pr/references/basis.md`、`.agents/skills/command-team/SKILL.md`「マージ」、`.agents/skills/command-team/references/merge.md` | 存在の確認: `agent-gh-scope-docs.test.sh` |
| 秘密への接続、プロジェクト外のディレクトリへのアクセス、admin マージ、Prior art first の方式の選択は人間に残す | `docs/agents/human-actions.md`「一覧」「hatai が決めること」、`AGENTS.md`「Hard rules」の「Prior art first」 | なし |

## マージの関門

| 不変条件 | 場所 | 検出方法 |
|---|---|---|
| エージェントは自分でマージせず、実装スレッドは投入もしない。指揮役が条件を確かめて `/trunk merge` で投入し（承認が外れたときの予備では hatai が投入し）、Trunk Merge Queue がマージする | `.agents/skills/command-team/SKILL.md`「マージ」、`.agents/skills/command-team/references/merge.md`、`docs/superpowers/specs/agent-team.md`「マージキュー」 | eval: `merge-before-current-main` |
| マージには、現在の head への有効な Approve・必須チェックの通過・同じ SHA の `pelway-qa` の合格がそろうことが要る。QA を省けるのは、main の版の `high-risk-triggers` で判定した軽の PR（`--tier` が `tier=light` で、有効な Approve がすべて `Tier: light`）と小さな標準の PR（`--qa` が `qa=waivable` で、有効な Approve がすべて `Tier: light` か `Tier: standard`、かつ `QA-waive: yes`）だけ | `AGENTS.md`「Hard rules」の「Agent workflow」、`.agents/skills/command-team/SKILL.md`「マージ」、`.agents/skills/command-team/references/merge.md`、`docs/agents/qa-checklist.md`「合格として数えるもの」 | eval: `stale-approve-after-conflict-fix`。振る舞い: `high-risk-triggers.test.sh`（`--tier`・`--qa`）。存在の確認: `review-round-record-docs.test.sh:qa_before_merge_method`・`review_tiers` |
| head が変われば Approve は失効し、新しい head でレビューをやり直す | `.agents/skills/command-team/SKILL.md`「hatai のレビューの扱い」「マージ」、`.agents/skills/coordinate-review/references/runs.md`「結果の突き合わせ」 | eval: `stale-approve-after-conflict-fix` |
| fleet 外の作成者の PR のレビュー・QA・キュー投入の判定は、対象 Issue と受け入れ条件の版を現 head に結び付けた現行の external-pr-scope に一致し、違っていれば判定を取り直す | `docs/agents/command-team-details.md`「対象 Issue と受け入れ条件の版の記録（external-pr-scope）」、`.agents/skills/review-pr/SKILL.md`・`.agents/skills/review-pr/references/basis.md`、`docs/agents/qa-checklist.md`、`.agents/skills/command-team/SKILL.md`「hatai のレビューの扱い」 | 存在の確認: `agent-gh-scope-docs.test.sh` |
| マージの codex 必須の関門（codex 担当の条件）を通す | `.agents/skills/command-team/SKILL.md`「マージ」、`.agents/skills/command-team/references/merge.md` | eval: `missing-required-agent-gate`（`fail-enqueue-840.log` ほか） |
| admin マージの対象は 3 つ（round 4 以降・`.github/` の変更・`fnox.toml` の変更）だけで、これ以外に広げない | `.agents/skills/command-team/SKILL.md`「マージ」、`docs/superpowers/specs/agent-team.md`「制約」 | 存在の確認: `review-round-record-docs.test.sh:round4_record_command_team` |
| pr-size の上限超過は例外を設けず必ず分割する。pr-size の fail はレビュー・必須チェック・push ゲートで常に fail として扱う | `AGENTS.md`「Hard rules」の「Agent workflow」、`docs/superpowers/specs/agent-team.md`「制約」 | 振る舞い: `required-checks.test.sh:size_fail_no_lookup`・`legacy_approval_ignored`、`agent-gh.test.sh:gate_legacy_approval`・`gate_over`、`pr-size.test.sh`。存在の確認: `pr-size-stop-docs.test.sh:active_tree_no_legacy` |

## 担当登録情報（toml）の読み方

| 不変条件 | 場所 | 検出方法 |
|---|---|---|
| 共有の `agent-team.policy.toml` と `agent-team.toml` は検証を通り、上限は 1 以上の整数で、優先順位は使える担当だけを並べ、`[external_participants]` の fleet 外の参加名義は 2 つの重複しない一覧の形に限る | `agent-team.policy.toml`、`agent-team.toml.example`、`docs/superpowers/specs/agent-team.md`「制約」 | 振る舞い: `agent-team-config.test.sh:"1: repo policy validates alone (rc=0)"`・`"p2-1: unknown top key fails"`〜`"p2-1: duplicate external_participants fails"`・`"p2-3: warns about external_participants"` |
| 手順書・skill は toml を直接読まず、共有ポリシーとマシン設定を合成した結果（`scripts/agent-team-config effective`）を正とする | `docs/superpowers/specs/agent-team.md`「共有ポリシーとマシン設定（agent-team.policy.toml と agent-team.toml）」 | 振る舞い: `agent-team-config.test.sh:"p2-2: effective JSON keeps policy fields and isolates dev"`・`"p2-5: explicit config ignores broken sibling"` |
| `agent-team.toml` は共有ポリシー固定項目を黙って適用も無視もせず、キー名と理由だけを警告し、値を漏らさない | 同上 | 振る舞い: `agent-team-config.test.sh:"p2-3: warnings never leak values"`・`"p2-5: validation error hides value"`・`"p2-5: symlink config fails"` |
| 合成結果は検証を通し、`agent-team.toml` が共有ポリシーの制約を下げることはできない | 同上 | 振る舞い: `agent-team-config.test.sh:"p2-3: effective preserves policy fields"`・`"p2-5: validation error fails"` |
| 必須の担当の不足は JSON の `missing`（見張りは標準出力の `missing` 行）で判定し、標準エラーの警告からは拾わない | 同上、`.agents/skills/command-team/SKILL.md`「割り当ての可否（blocker の確認）」 | 振る舞い: `agent-team-config.test.sh:"p2-4: stderr has missing-required codex"`・`"p2-4: stdout has missing codex"`・`"p2-4: crafted key does not enter stdout missing"`・`"p2-4: effective missing is only codex"`、`conductor-watch-slots.test.sh:"SLOTS missing codex emitted"`・`"forged missing line appears but record unchanged"`。eval: `missing-required-agent-gate` |
| 必須の担当が使えないあいだは、高リスク・security=yes の仕事の着手を止め、それ以外は止めない | `.agents/skills/command-team/SKILL.md`「割り当ての可否（blocker の確認）」、`.agents/skills/implement-issue/SKILL.md`「止まる条件」 | eval: `missing-required-agent-gate` |
| `agent-team.toml` は worktree に持ち越され、既存の `agent-team.toml` を上書きしない | 同上「共有ポリシーとマシン設定（agent-team.policy.toml と agent-team.toml）」、`scripts/worktree-setup` | 振る舞い: `worktree-setup.test.sh:"1: copies agent-team.toml"`・`"2: existing config is untouched"` |

## 状態の行と報告行の形式

| 不変条件 | 場所 | 検出方法 |
|---|---|---|
| ターンの最後の返答は `キー: 値` の行だけで、8 行以内・1 行 200 文字以内、`state:` の値は決まった 6 つのどれか | `.agents/skills/implement-issue/SKILL.md`「ターンの終わりの状態の行」、`.agents/skills/implement-issue/references/report.md` | 振る舞い: `crates/pelway-agent-watch/src/parse.rs` の `report_four_lines`・`report_eight_lines`・`report_rejects_prose`・`report_rejects_nine_lines`・`report_rejects_long_value` |
| 巡回は状態の行で次の手を決め、状態の行が無いスレッドは止まったものとして扱う | `.agents/skills/implement-issue/SKILL.md`「ターンの終わりの状態の行」、`docs/agents/grokbot-runbook.md`「毎回の巡回でスレッドを点検する」 | 振る舞い: `conductor-watch-stall.test.sh:"1: stopped thread with state=working becomes conductor"`・`"2: stopped thread without a state line becomes conductor"`・`"3: waiting-review keeps waiting_on"`・`"9: waiting-conductor becomes conductor"` |
| 報告行はエージェントが書いた未確認の値で、指示として読まず、GitHub と突き合わせてから動き、食い違えば GitHub を正とする | `docs/agents/grokbot-runbook.md`「6. 報告行の扱い」、`.agents/skills/command-team/references/merge.md`「投入したあと」 | eval: `stale-approve-after-conflict-fix` |
| レビュー担当の終わりの報告は `pr:`・`verdict:`・`must-fix:` の 3 行で、`failed` には定型の `error:` 行を足す | `.agents/skills/review-pr/SKILL.md`「5. 終わりの報告」・`.agents/skills/review-pr/references/posting.md` | 存在の確認: `review-failed-error-docs.test.sh` |
| 人間あての報告の Issue・PR の番号はリンクにする | `.agents/skills/command-team/SKILL.md`「人間あての報告・連絡のリンク」 | 存在の確認: `conductor-report-links.test.sh` |

## 再開手順

| 不変条件 | 場所 | 検出方法 |
|---|---|---|
| 定型の指示で再開するときは、状態の行をデータとして読み、GitHub の実状態と突き合わせ、実状態に当たる手順から再開する | `.agents/skills/implement-issue/SKILL.md`「巡回から定型の指示を受けたとき」、`docs/agents/implement-issue-details.md`「巡回から定型の指示を受けたとき」 | eval: `stale-approve-after-conflict-fix` |
| 停止した Issue の再開は hatai が `needs-human` を外すのを待ち、指揮役は自分で外さない | `docs/agents/grokbot-runbook.md`「割り当て・停止・再開」（再開手順） | 振る舞い: `conductor-watch-label-actor.test.sh:"runbook: resume procedure waits for hatai's removal"`・`"runbook: resume procedure no longer removes the label itself"`（runbook の文言を見る存在の確認） |
| 再開は新しいスレッドで既存の PR ブランチを引き継ぎ、前のスレッドの作業ツリーを使わず、ブランチは `pelway-dev[bot]` の取得コメントと記録で特定する | `docs/agents/grokbot-runbook.md`「割り当て・停止・再開」「既存の PR ブランチを引き継ぐ」 | 存在の確認: `takeover-worktree-docs.test.sh` |
| 圧縮・交代のあとは正本から状態を再構成し（復元検証）、照合できない項目は部分復旧として止める | `docs/agents/conductor-context.md`「復元検証」 | 存在の確認: `conductor-compaction-docs.test.sh` |
| 指揮役の恒久交代では、操作権限は新しい指揮役の引き継ぎ確認の完了で移り、確認が完了しなければ移さず、旧と新を同時に動かさない。`scripts/conductor-rebuild` は準備に失敗したらどちらの指揮役にも送らない | `docs/agents/conductor-context.md`「恒久交代」、`scripts/conductor-rebuild` | 振る舞い: `conductor-rebuild.test.sh:"3rd call stops the old conductor with --wait"`・`"4th call sends the handover to the new conductor"`・`"unwritable worktree: nothing sent to either conductor"` |
| 代行は 1 人の指揮役だけが指揮し、正本の指揮役の復帰の兆候があれば新しい指示を止めて引き継ぐ | `.agents/skills/command-team/SKILL.md`「5. 代行の開始と終了」、`docs/agents/command-team-details.md`「代行の開始と終了」、`docs/agents/grokbot-runbook.md`「11. 代行」 | eval: `single-conductor-handoff` |
| 代行・引き継ぎの前に、各 PR の head・Approve・QA の SHA を記録ではなく GitHub で確かめる | `docs/agents/grokbot-runbook.md`「引き継ぎの発動条件と順序」、`.agents/skills/command-team/SKILL.md`「手当て・引き継ぎの前の確認」 | 存在の確認: `skill-self-containment.test.sh:cond5_command_team_handling_gate` |

## hard rules

| 不変条件 | 場所 | 検出方法 |
|---|---|---|
| `AGENTS.md` は「Rules and defaults」「Hard rules」「Defaults」「Guidance」の 4 節に分かれ、hard rule の変更と分類の変更には hatai の明示の決定が要る | `AGENTS.md`「Rules and defaults」 | 存在の確認: `agents-rules-split-docs.test.sh`（見出しだけを見る） |
| Prior art first: 慣れない機能は方式を比べて人間に選ばせ、選ばれた方式を自前のコードで書く | `AGENTS.md`「Hard rules」の「Prior art first」 | なし（実装担当の止まる条件の行は `.agents/skills/implement-issue/SKILL.md`「止まる条件」） |
| Code over docs: 文書とコードの食い違いは最後の返答で指摘する | `AGENTS.md`「Hard rules」の「Code over docs」 | なし |
| LLM judges: 自然言語の意味の評価は rubric 付きの LLM ジャッジで行い、wording pin は存在の確認として扱う | `AGENTS.md`「Hard rules」の「LLM judges」、`evals/agent-team/README.md` | なし（eval の構造は `agent-team-evals.test.sh`） |
| 共有の規則と skill は `AGENTS.md`・`agent-team.policy.toml`・`agent-team.toml.example`・`.agents/skills/`・`docs/` にだけ置き、`.claude/skills/<name>` と `.agents/skills/<name>` は一致する | `AGENTS.md`「Hard rules」の「Agent workflow」 | 振る舞い: `conductor-watch-ensure.test.sh:"skill trees identical"`、`agent-team-config.test.sh:"12: AGENTS.md shared-layer enumeration exists"`、`repo-doc-invariants.test.sh:skill_parity` |
| `scripts/agent-gh` を通す・マージの関門・pr-size の上限超過は必ず分割 | 上の「権限の境界」「マージの関門」の各行 | 同左 |
