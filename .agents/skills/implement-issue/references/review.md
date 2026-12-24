# レビューを委託する

skill `implement-issue` の手順 8で読む。「決まり」「止まる条件」「手順 N」「ターンの終わりの状態の行」は `SKILL.md` の節を指し、「詳細文書」は `docs/agents/implement-issue-details.md` を指す。止まる条件の正本は `SKILL.md` である。

## 未署名コミットを照合する

レビューを委託する前に、skill `command-team` の「マージ」の「未署名コミットの既定の扱い」の照合を行う。対象外または確認不能な未署名コミットがあれば委託せず、hatai の判断に戻す。

## 委託しない差分

差分が `scripts/agent-gh` を変えるとき、または `.claude/`・`.mcp.json`・`.codex/`・`.devin/`・`.cursor/`・`.cursorrules`・`.windsurf/`・`.windsurfrules`・`.agents/skills/review-pr/`・`.agents/skills/security-review/`・`.agents/skills/pr-watch/`・`.agents/skills/coordinate-review/`・`docs/agents/implement-issue-details.md`・`docs/agents/investigate-bug-details.md`・どのディレクトリの `AGENT.md`・`AGENTS.md`・`AGENTS.local.md`・`AGENTS.override.md`・`CLAUDE.md` を足す・変えるときはレビューを委託しない（後者はレビュー担当のツールの設定や従う手順を、委託の子が読む PR の版で差し替えうるため。`.devin/` は Devin CLI がプロジェクト層として読む config・hooks・rules・skills、`.windsurf/`・`.windsurfrules`・`AGENT.md`・`AGENTS.local.md`・`.cursor/`・`.cursorrules` は互換で読まれる経路、`.agents/skills/pr-watch/` は `review-pr` が待ち方の手順として従わせるスキル、`.agents/skills/coordinate-review/` は `review-pr` が反論・撤回の台帳・Reviewer 行と投稿確認の手順として従わせるスキル、`docs/agents/implement-issue-details.md` はこの skill の手順として読まれる定義を持つ詳細文書、`docs/agents/investigate-bug-details.md` は skill `investigate-bug` の手順として読まれる定義を持つ詳細文書）。指揮役が main から立てるレビュースレッドに回るのを待ち、最後の返答を「ターンの終わりの状態の行」の `state: waiting-conductor` にして終える（委託の子の worktree は PR の head の checkout になるため、レビュー担当が PR の版の `scripts/agent-gh` を実行してしまう）。

## 分けて出した PR と積み上げ PR

分けて出した PR と積み上げ PR（手順 6）は、次の条件がそろうまでレビューを委託しない。そろうのを待つあいだは `waiting-conductor` で終め、`next:` に待っているものを書く。分けて出した PR では hatai が書いた未編集の `<!-- split-plan -->` が Issue に入るのを、積み上げ PR では親 PR のマージを指揮役が検知して「続きをやり直す」を送るのを待つ。自分では委託も `watch_pull_request` もしない。

- 分けて出した PR: Issue に hatai が書いた未編集の `<!-- split-plan -->` のコメントがあること（手順 6 の pr-size の項）。`scripts/agent-gh dev api --paginate repos/hatai/Pelway/issues/<N>/comments --jq '.[] | select(.user.login == "hatai" and .created_at == .updated_at and (.body | startswith("<!-- split-plan -->"))) | .body'` で、行頭が `<!-- split-plan -->` で `user.login` が `hatai`、かつ `created_at` と `updated_at` が同じコメントを確かめる。
- 積み上げ PR: 親 PR のマージの後、main を merge で取り込み、push の前に GitHub 上の base（`scripts/agent-gh dev pr view <PR 番号> --json baseRefName --jq .baseRefName`）が main になっていることを確かめ、なっていなければ `scripts/agent-gh dev pr edit <PR 番号> --base main` で替えてから push していること。base が main でないあいだは必須チェックが走らず、下の `required-checks` は 2（待ち）のままになる。決まりの正本は skill `command-team` の「分割を認めるとき」。

## 必須チェックを確かめる

PR の必須チェック（`mise run verify` と `pr-size`）が通ったら、レビューを委託する。対象 head で verify が fail、必須チェックが未完了、または pr-size が fail のときは委託しない（レビュー担当（skill `review-pr` の手順 2）は verify の fail と pr-size の fail を must-fix に数えるため、内容を読む前に結論が決まり、委託が空振りになる）。pr-size の fail は常に fail として扱う。通過は、委託の直前に同梱の helper `.agents/skills/implement-issue/required-checks <PR 番号>` を実行し、その終了コードで確かめる（標準出力は 2 つのチェックの判定 `<名前>: <pass|fail|pending>`。同じ名前の行の集計は skill `review-pr` の手順 2 と同じ。`bucket` の `skipping` を pass、`cancel` を fail に数えることは helper だけの規則で、helper の冒頭のコメントに書いてある）。

ドラフトの PR では、verify.yml のドラフト抑止により必須チェックのジョブが起動せず `skipping` になる。helper が `skipping` を pass に数えるのはこのためで、CI の検査に合格したという意味ではなく「ドラフトの段階では CI の結果を待たずにレビューを委託してよい」という判断である。ドラフト中はローカルの `mise run verify` の成功を手順として求めるが強制はせず、強制される関門は Draft の解除（`ready_for_review`）で初めて走る CI である。ready 後の run の成功は QA（QA を省ける軽の PR では指揮役）が確かめ、ready 後に CI が落ちたときは、通常の修正の round として直して push する（修正の push は非ドラフトの `synchronize` で CI が走る）。レビュー担当は `skipping` を「未実行」として記録し、verify の fail としては扱わない（skill `review-pr` の手順 2）。

- 0（通過）: 委託記録（skill `coordinate-review` の「委託記録と実行の対応付け」）を残してから、`delegate_task` を呼ぶ
- 1（失敗）: 手順 6 に戻って直す。pr-size の超過は「止まる条件」の表のとおり止まる
- 2（待ち）: skill `pr-watch` の「待ち方」で待ってから、helper を実行し直す
- 3（判定できない。取得の失敗・引数の誤り）: 1 回だけ実行し直し、また 3 なら止まる（「止まる条件」の表）

レビュー担当もチェックが終わるまで待ってからレビューする。委託した子が `error: checks timeout` を報告したときも、同じラウンドとして数えずに完了を待って再委託する。

## 利用の上限による failed

利用の上限による failed は、上限が解けると自動で再開される。利用の上限かどうかは、子の報告に `error:` が無いか文言だけでは決められないとき、`t3_thread_read`（`view: activity`）の error で確かめる（`Usage limit reached` など）。自動再開した実行の扱いは skill `coordinate-review` の「委託・遅延実行タスクの陳腐化ガード」に従うので、手で予約しない。そのガードで止まった実行の代わりに今の head を見てもらうには、上限が解けて自動再開が終わってから新しい委託記録を残して委託し直す。上限による failed は 2 回連続の failed に数えない。

## 担当と effort を決める

ラウンドの数え方（同じ head と main の取り込みの扱いを含む）は skill `command-team` の「レビューのラウンド」のとおり。main の取り込みだけで head が変わったときのレビューの範囲は、同じ skill の「main の取り込みのあとの確認」のとおり。修正のラウンドは「変更の段階」の上限で止まる。

委託の前に、skill `command-team` の「変更の段階」で PR の段階を決める（`high-risk-triggers` は本体の checkout の main の版を使う）。担当と effort は同じ skill の「レビュー担当と effort」の表で決める（軽は codex の 1 名、標準は PR 番号の偶奇で 1 名、重は使える担当全て、標準の PR の抜き取りは PR 番号を 4 で割った余りが 0 のとき `sampling` の担当を追加。自分が Devin CLI で実装した PR には Devin CLI を付けない）。段階が重のときは Assigned 行に `security=yes` を付ける。

主担当の継続の 2 週間試行が有効な期間は、`docs/agents/command-team-details.md` の「主担当の継続の 2 週間試行」に従って主担当・副担当の指名・交代・引き継ぎ台帳・抜き取り独立性を扱う。抜き取りの決定が必要な実行と `sampling:` の行に与える影響は、skill `coordinate-review` の「委託記録と実行の対応付け」と「ラウンドサマリー」に従う。主担当の交代を先に解決してから、追加担当の確認保留を下の回し先で振り替える。

委託の直前に、main の最新の `docs/dev-environment.md` で、割り当てる担当と回し先の両方の節（「専用 home での確認」と「レビュー担当の Claude」）の `保留中:` の行の有無を確かめる。保留の間は、軽の PR では委託せずに人間に知らせる。標準と重の PR では、使えない担当の番をもう片方の担当に回し（Codex の保留なら Claude、Claude の保留なら Codex）、両方使えなければ人間に知らせる。

## 委託の形式と委託した後

`delegate_task` の呼び出しにあたり、task の最初の 2 行、Assigned 行、レビュー専用インスタンスの照合、target・model・options の表、main の承認済みの版を土台にした `effective` の読み方、呼び出し JSON、開始時の設定チェック、`Guard:` の行、主担当交代後の `review-owner handoff:` の行は、skill `coordinate-review` の「レビュー委託の形式」に従う。実装担当は、skill `command-team` の「レビュー担当と effort」で決めた担当・model・effort と `security=yes` の有無をその形式に埋める。委託記録、`run=` の発行、実行の投稿と必要な実行の定義は、skill `coordinate-review` の「委託記録と実行の対応付け」に従う。

委託したら返答を終えて完了の通知を待つ（ポーリングしない）。このときの最後の返答は、「ターンの終わりの状態の行」の `waiting-review` にする。チェックの完了を待って返答を終えるときは `waiting-checks` にする。高リスクで複数担当にしたときも含め、その head の必要な実行（skill `coordinate-review` の「委託記録と実行の対応付け」）の結果がそろうまで次に進まない。

次のラウンドのレビューを委託したら、前ラウンドのレビュースレッド（子タスク）を settle する（`t3_thread_organize` の `action: settle`。runbook 9 の「片付け」と同じ決まりで、前ラウンドが `needs-human` 中・止まっている・迷走中のときは settle しない）。

`missing` に担当（codex）が入ったら委託しない理由は、skill `command-team` の「マージ」の codex 担当の条件にある。
