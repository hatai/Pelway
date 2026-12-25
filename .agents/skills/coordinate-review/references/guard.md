# 陳腐化ガード

skill `coordinate-review` の「委託・遅延実行タスクの陳腐化ガード」で、`Guard:` の行を足すとき、`Guard:` の行のある task を受け取ったときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。止まる条件の一覧は `SKILL.md` の「止まる条件」にある。

## 委託・遅延実行タスクの陳腐化ガード

- 委託・遅延実行タスクの陳腐化ガード: レビュー・QA の委託（初回・再委託）と、遅延実行タスク（`schedule_task` などで、組んだ時点より後に発火して委託や実行の指示を出すタスク）の task には、「レビュー委託の形式」のブロックの task の 2 行の後に次の 1 行を定型文として足す。組んだ時点の head と、発火・着手の時点の head や成果の有無がずれていても、古い SHA のまま動かないようにするため。

  ```
  Guard: head=<対象 head の SHA>。実行時点で (a) 対象 PR の head が指定 SHA と一致すること、(b) この委託の担当（`Assigned:` の行の `agent=`）による、その SHA に向いた `DISMISSED` でないレビュー（本文の末尾行の `Reviewer:` の `agent=` が一致するもの）、または QA の判定が未投稿であることの両方を確かめ、どちらかが外れていれば何もせず終了する。
  ```

  - 受け取った側（委託の子・発火したタスク）は、作業の前に (a) と (b) を確かめる。読み取りの `<role>` は委託先の名義で、レビューは `review`、QA は `qa` とする（`qa` は許可された読み取りと判定のコメントの投稿だけを受け付ける。使える形は `docs/agents/qa-checklist.md` の「GitHub の読み取り」）。QA 委託スレッドが `qa` で読めないときは `dev` に切り替えず、`docs/agents/qa-checklist.md` の「分担経路」に従う。「委託先の worktree に手順書が無いとき」の取得でも同じ。(a) は `scripts/agent-gh <role> pr view <M> --json headRefOid --jq .headRefOid` が指定 SHA と同じであること。(b) は、レビューなら `pr view <M> --json reviews` の `pelway-review` のレビューのうち、対象コミットが指定 SHA で、`state` が `DISMISSED` でなく、本文の末尾行（最後の空でない行。定義はこのスキルの「結果の突き合わせ」の「末尾行」の定義）の `Reviewer:` の `agent=` がこの委託の担当と一致するものが無いこと（複数の担当へ委託するとき、先に投稿された他の担当のレビューでこの委託の完了と誤判定しないため。末尾行が `Reviewer:` の行でないレビューは確かめの対象にしない。dismiss されたレビューはその担当の結果として残らないため数えず、無効記録の解消後の再レビューも取り消した投稿で止まらない）、QA なら `pelway-qa[bot]` のコメントに指定 SHA を書いた判定が無いこと（合格・不合格の両方を数える。投稿者の確認は `docs/agents/qa-checklist.md` の「合格として数えるもの」を、判定と SHA の書式は同じ文書の「コメントの形」を参照する）。ただし fleet 外の作成者の PR では、現在有効な external-pr-scope の記録（定義は `docs/agents/command-team-details.md` の「fleet 外の作成者の PR」）に結び付かないレビューと QA の判定（`Scope:` の行が無いもの、`record` が現行記録と違うもの）は、その SHA の成果としてこの確認では数えず、新しい委託を止めない。現行記録と同じ `record` を持つ成果だけを (b) の成果として数える。どちらかが外れていれば、委託・投稿・コメントのどれもせず、外れた条件（現在の head、見つけた成果の URL）を返答に書いて終える。
  - 反論だけで直すものが無い round の同じ head への再委託では、(b) の成果に数えるレビューを、最新の有効な `[rebuttal]` の `created_at` より後に投稿されたものに限る。有効な `[rebuttal]` は、1 行目が `[rebuttal] review: `、2 行目が `head: <指定 SHA>`、`created_at` と `updated_at` が同じで、投稿者が `pelway-dev[bot]` または `hatai` の PR コメントである。有効な `[rebuttal]` が無いときはこの例外を使わない。この例外は、`Assigned:` の行の `run=<ID>` が指す委託記録の `created_at` が最新の有効な `[rebuttal]` の `created_at` より後のレビュー委託だけに使う。この例外の照合では、レビュー・`[rebuttal]` のコメント・委託記録を REST API（`pulls/<M>/reviews`・`issues/<M>/comments`・`issues/comments/<ID>`）で読む。`created_at` 以前のレビューは前の round の結果としてこの確認では数えないが、末尾行に `run=` が無いレビューは時刻に関係なく (b) の成果に数える。この例外は反論だけで直すものが無い round の再委託だけに使い、ほかの再委託で前の投稿を無視する根拠にしない。
  - (b) は、末尾行に ` run=<ID>` の無い投稿（委託記録の ID で結ぶ決まりより前の書式）でも外れる。そうした投稿は、どの実行にも結び付かず Approve にも数えないため、再委託でも置き換えられない。委託する側は、再委託の前に、現在の head にどの実行にも結び付かない投稿が残っていないかを確かめ、残っていれば `.agents/skills/coordinate-review/references/review-exceptions.md` の「結び付かない投稿の取り消し」のとおり、hatai の dismiss を確かめてから新しい委託記録を残して委託する（エージェントは dismiss しない。`CHANGES_REQUESTED` の投稿は、指摘を直す push で現在の head から外れる）。
  - 遅延実行タスクが委託を出すタスクなら、出す委託の task にもこの行を写す。
