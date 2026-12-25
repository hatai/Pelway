# 結び付かない投稿と無効記録

このファイルは、`pelway-review[bot]` 名義のレビューと委託記録（`run=`）を使う指揮役の手順（skill `command-team`・`docs/agents/grokbot-runbook.md`）が、`設定の不備:` による失敗と、実行に結び付かないレビュー投稿があるときに読む。skill `implement-issue` と `review-pr` の手順では使わない。
「末尾行」の定義は `.agents/skills/coordinate-review/references/runs.md` の「結果の突き合わせ」にある。

## 結び付かない投稿の取り消し

現在の head に、報告を受けた実行の投稿でない `pelway-review[bot]` の `APPROVED`・`CHANGES_REQUESTED` の投稿が、報告を待つ実行が無いのに残ると、その head の Approve は数えられず、同じ担当の再委託も `Guard:` の (b)（skill `coordinate-review` の「委託・遅延実行タスクの陳腐化ガード」）に当たる。この形になるのは、末尾行に ` run=<ID>` の無い、委託記録の ID で結ぶ決まりより前の書式の投稿（移行）と、報告を確かめられない実行の投稿（前のスレッドが受けた報告を、引き継いだスレッドが読めないときなど）である。エージェントはこの投稿を dismiss しない（取り消しの確認は人間が行う）。

- その投稿が `CHANGES_REQUESTED` なら、その指摘を must-fix として `.agents/skills/implement-issue/SKILL.md` の手順 9 の「Request changes のとき」で直す。修正の push で head が動けば、その投稿は現在の head から外れる
- それ以外は、`.agents/skills/implement-issue/SKILL.md` の「止まる条件」の表の「委託の結果を投稿に結び付けられない」の行のとおり、PR に `needs-human` を付け、Issue に投稿の id・`commit_id`・`state`・末尾行と、hatai にその投稿の dismiss を頼むことを書いて止まる
- 再開は、その投稿のすべてが hatai の手で dismiss されたこと（このファイルの「投稿後の `設定の不備:` の記録」の記録の読み出しのブロックの 2 行目で、`review_id` がその投稿の id、`actor` が `hatai`、`by_push` が `false`）を確かめてから。新しい委託記録を残して `.agents/skills/implement-issue/SKILL.md` の手順 8 で再委託する（dismiss した投稿と `Guard:` の (b) の関係は skill `coordinate-review` の「委託・遅延実行タスクの陳腐化ガード」）。差分が `.agents/skills/implement-issue/SKILL.md` の手順 8 の委託しない条件に当たるときは、`waiting-conductor` で終えて指揮役が立てる

## 投稿後の `設定の不備:` の記録（無効記録）

レビュー担当が `error:` が `設定の不備:` で始まる `verdict: failed` を報告したとき、報告を受けた側（実装担当。指揮役のレビュースレッドなら指揮役 — runbook「5. イベントごとの対応」の `failed` の行）が、この節の 1 で投稿の有無を確かめ、2 のとおり対象 PR に記録を残す。失敗の報告はスレッドの履歴にしか残らないため、別のスレッドが引き継いで再開するときと指揮役の承認判定では、この記録だけが手掛かりになる。`<担当>` は失敗を報告した委託先（委託記録 `[review-request] head: <SHA> to: <担当>` の `to:` と同じ表記）。

委託の時刻 `<T0>`: 失敗した実行の委託記録（その子の割り当ての行の `run=` の ID のコメント。指揮役のレビュースレッドでも同じ）の `created_at`。委託記録は起動の前に残すため、その実行の投稿はすべて `<T0>` 以後に付く。レビューは投稿した時点の head に付き、委託した head とは限らないため、対象のレビューは head ではなく `<T0>` で絞る。実行と委託記録の対応を確かめられないとき（割り当ての行に `run=` が無い・引き継いだスレッドで失敗した子の割り当ての行を読めない・その ID のコメントが無い・コメントが対象 PR のものでない（`issue_url` が `/issues/<M>` で終わらない）・作成者が `pelway-dev[bot]` でない・1 行目が `[review-request] ` で始まり ` to: <担当>` で終わる形でない）は、`<T0>` を同じ担当の別の委託記録や推測で補わず、この節の 2 の `review: unknown` に進む。

1. 投稿の有無を確かめる。1 行目のコマンドで失敗した実行の委託記録（`<ID>`）の作成者・対象 PR・時刻・1 行目を読み、2 行目のコマンドで、`<T0>` 以後に `pelway-review[bot]` 名義で投稿された `APPROVED`・`CHANGES_REQUESTED`・`DISMISSED` のレビュー（`COMMENTED` は Approve にも Request changes にも数えず、dismiss もできないため除く。報告の前に push で取り消された投稿も、失敗した実行の投稿として記録に残すため `DISMISSED` を含める）の id・対象のコミット・末尾行の `run=` の値を読み、次の 3 つに分ける。担当と時刻だけでは分けない（同じ担当の別の実行が、失敗の報告を処理する前に投稿していることがあるため）:
   - 失敗した実行の投稿: `<ID>` の実行の投稿（`.agents/skills/coordinate-review/references/runs.md` の「委託記録と実行の対応付け」の「実行の投稿」）。この分類に限り、末尾行の担当が委託記録の `to:` と一致しない投稿と、状態が `DISMISSED` の投稿も含める
   - 別の実行の投稿と確かめたもの: 末尾行の `run=` の値 `<X>`（`<ID>` と違う）の委託記録を 1 行目のコマンドで読み、その投稿が `<X>` の実行の投稿（`.agents/skills/coordinate-review/references/runs.md` の「委託記録と実行の対応付け」の「実行の投稿」。担当は `codex`・`claude`・`devin` のどれか。`submitted_at` は 2 行目の出力）と確かめられ、`<X>` の実行の投稿がその 1 件だけのもの。この帰属の確認に限り、`<X>` の実行の投稿は状態が `DISMISSED` の投稿も同じ条件で照合して数える（取得の時点で取り消されていた投稿も、別の実行の投稿と確かめられるように。承認の採用（`.agents/skills/implement-issue/SKILL.md` の手順 9・10 と skill `command-team`）では `DISMISSED` を数えない）。`<X>` の委託記録の `created_at` が `<T0>` より前なら、2 行目のコマンドの `<T0>` をその `created_at` に替えて読み直してから数える。対象から外す
   - 対応を判別できないもの: 上の 2 つのどちらでもない（末尾行に `run=` が無い・担当を見分けられない・`<X>` を確かめられないなど）

   ```bash
   scripts/agent-gh dev api repos/hatai/Pelway/issues/comments/<ID> --jq '{user: .user.login, issue_url, created_at, first: (.body | split("\n")[0])}'
   scripts/agent-gh dev api --paginate repos/hatai/Pelway/pulls/<M>/reviews --jq '.[] | select(.user.login == "pelway-review[bot]" and (.state == "APPROVED" or .state == "CHANGES_REQUESTED" or .state == "DISMISSED") and .submitted_at >= "<T0>") | ([.body | splits("\r?\n") | select(test("\\S"))] | last // "") as $last | {id, state, commit_id, submitted_at, run: ($last | capture(" run=(?<id>[0-9]+)$").id // null), last: $last}'
   ```

2. 結果ごとに記録を残す。記録を残したら、続けて PR に `needs-human` を付ける（この節のコマンドのブロックの 2 行目）。指揮役は PR に `needs-human` があるあいだキューに投入しない（skill `command-team` の「マージ」の投入の条件。Issue のラベルは見ない）。`needs-human` は投入済みの PR のマージを自動では止めない前提で扱い、投入済みなら指揮役が投入の条件が崩れたものとして hatai に報告する（`/trunk cancel` の効果は未確認）
   - 失敗した実行の投稿があった: 投稿ごとに 1 つ、`[review-invalid] head: <その投稿の commit_id> review: https://github.com/hatai/Pelway/pull/<M>#pullrequestreview-<id> to: <担当>` の記録を残す
   - 実行と委託記録の対応を確かめたうえで、2 つのコマンドが成功し、2 行目が何も返さなかったか、返ったものがすべて別の実行の投稿と確かめたものだった: 投稿の前の失敗と確かめられたので記録は残さない。止まるときのコメントに「投稿前と確認」と書く
   - 対応を判別できない投稿が 1 件でも残った、実行と委託記録の対応を確かめられなかった、またはどちらかのコマンドが 1 回送り直しても失敗した: 失敗した実行の投稿か特定できないので（失敗した実行の投稿の記録を残すときも、それに加えて）、`head:` に委託した head（分からなければ現在の head）、`review: unknown` の記録を 1 つ残す。止まるときのコメントに「投稿を特定できず」と書き、読めた範囲で、`pelway-review[bot]` の投稿（`DISMISSED` を含む）の id・`commit_id`・`state`・末尾行を挙げる（人間が解消を判断する材料）

   ```bash
   scripts/agent-gh dev pr comment <M> --body "[review-invalid] head: <SHA> review: <URL か unknown> to: <担当>"
   scripts/agent-gh dev pr edit <M> --add-label needs-human
   ```

記録として数えるのは、本文がこの形の行で始まり、REST の `user.login` が `pelway-dev[bot]` のコメントだけ（実装担当も指揮役も `scripts/agent-gh dev` で残すため同じ名義。リポジトリは public で、だれでも PR にコメントできるため、ほかの作成者のコメントは形が同じでも記録として扱わない）。記録の読み出し（1 行目）と、解消の照合に使う dismiss の読み出し（2 行目）と解消コメントの読み出し（3 行目）:

```bash
scripts/agent-gh dev api --paginate repos/hatai/Pelway/issues/<M>/comments --jq '.[] | select(.user.login == "pelway-dev[bot]" and (.body | startswith("[review-invalid] "))) | {html_url, created_at, body}'
scripts/agent-gh dev api --paginate repos/hatai/Pelway/issues/<M>/timeline --jq '.[] | select(.event == "review_dismissed") | {review_id: .dismissed_review.review_id, actor: .actor.login, by_push: (.dismissed_review.dismissal_commit_id != null), created_at}'
scripts/agent-gh dev api --paginate repos/hatai/Pelway/issues/<M>/comments --jq '.[] | select(.user.login == "hatai" and (.body | startswith("[review-invalid-resolved] "))) | {created_at, updated_at, first: (.body | split("\n")[0])}'
```

解消は、記録ごとに次のどちらかで確かめる。`state` が `DISMISSED` であることだけでは解消にしない（環境の修復の確認は人間が行うため）。1 行目の記録の読み出しと同じく、`[review-invalid-resolved]` のコメントも REST の `user.login` で作成者を確かめる。

- hatai の dismiss: `review: <URL>` の記録で、URL の id のレビュー（`pulls/<M>/reviews` で、その id の `user` が `pelway-review[bot]`、`commit_id` が記録の `head:` と一致することも確かめる）が、記録より後に hatai の手で dismiss されていれば（2 行目で `actor` が `hatai`、`by_push` が `false`）解消とする。解消の時刻はその dismiss の `created_at`
- hatai の解消コメント: `review: unknown` の記録と、`review: <URL>` の記録のうち対象のレビューが見つからない・一致しない・push で自動に取り消された（`by_push` が `true`）・記録より前に取り消されていたものは、dismiss では解消しない（対象の投稿を確定できない、または取り消しが人の確認を経ていないため）。hatai が書いた、1 行目が `[review-invalid-resolved] <記録のコメントの URL>` のコメントがあるときだけ解消とする。数えるのは、3 行目のコマンドで読める対象 PR のコメントで、REST の `user.login` が `hatai`、`created_at` と `updated_at` が同じ（投稿の後に編集されていない。PR のコメントの書き込み権限を持つ名義は、作成者を変えずにほかの名義のコメントを編集できるため。`docs/agents/qa-checklist.md` の「合格として数えるもの」と同じ確かめ方）、`created_at` が対象の記録の `created_at` より後で、`<記録のコメントの URL>` が 1 行目のコマンドで読める記録の `html_url` と一致するものだけ。解消の時刻はそのコメントの `created_at`。エージェントはこの形のコメントを書かない。解消コメントで解消しても、失敗した担当の投稿が `DISMISSED` でないまま現在の head に残っていると、その投稿はどの完了した実行にも結び付かず Approve を数えられないので、その投稿の dismiss も要る。止まるときのコメントに、解消にこのコメントが要ることと、残っている投稿の dismiss も要ることを書く

未解消の記録が PR に 1 件でもあるあいだは、その PR のどのレビューも（記録のレビューに限らず、別の担当の Approve も）有効なレビューに数えず、再開も再委託もしない（環境の修復とレビューの dismiss は人間が扱うため、dismiss の確認まで停止を維持する。記録の head が現在の head と違っても同じ）。すべての記録が解消した後、記録の対象の head のどれかが現在の head なら、その head の Approve は、その記録の `to:` の担当の再レビューがそろうまで数えない（同じ head の別の担当の結果はそのまま使う）。記録の対象の head は、dismiss で解消した記録では記録の `head:`（対象のレビューの `commit_id`）、解消コメントで解消した記録では、記録の `head:` によらず現在の head とする（対象の投稿の head を確定できないため）。再レビューとして数えるのは、すべての記録の解消の時刻より後に残した委託記録 `[review-request] head: <現在の head> to: <担当>`（`pelway-dev[bot]` 作）の実行の投稿（`.agents/skills/coordinate-review/references/runs.md` の「委託記録と実行の対応付け」）で、現在の head を向いた `DISMISSED` でないものだけ。再レビューは次のどちらかで始める。どちらも委託記録を先に残してから始める:

- 差分が `.agents/skills/implement-issue/SKILL.md` の手順 8 の委託しない条件（`.agents/skills/review-pr/` の変更など）に当たらない: `.agents/skills/implement-issue/SKILL.md` の手順 8 で `to:` の担当に再委託する（`Guard:` の行は skill `coordinate-review` の「委託・遅延実行タスクの陳腐化ガード」のとおり付ける。取り消した投稿と `Guard:` の (b) の関係も同じ節に従う）
- 当たる: 自分では委託せず `waiting-conductor` で終える。指揮役が委託記録を残してから、main 由来の worktree で `to:` の担当のレビュースレッドを立てる（runbook「毎回の巡回でスレッドを点検する」の `state: waiting-conductor` の行）。指揮役のレビュースレッドで失敗した記録も、記録を残した指揮役が同じように立て直す
