# 委託記録・実行・結果の対応付け

skill `coordinate-review` の「委託記録と実行の対応付け」「結果の突き合わせ」で、委託記録を残すとき、レビューの報告を実行の結果に数えるときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。止まる条件の一覧は `SKILL.md` の「止まる条件」にある。

## 委託記録と実行の対応付け

委託記録: 委託・再委託のたびに、`delegate_task` を呼ぶ前に、対象 PR に委託記録コメントを残す（巡回がレビューの証跡として使う。指揮役がレビュースレッドを立てるときも、立てる前に同じ形で残す）。コメントの行頭がこの形であること（引用やコードブロック内の出現は証跡にならない）。`<SHA>` は委託時点の PR の head、`to:` はレビュー担当。コマンドが出力するコメントの URL の末尾 `#issuecomment-<ID>` の `<ID>` を、その委託の割り当ての行の `run=` に書く。記録を残せなかったとき・ID を読めなかったときは委託しない。

```bash
scripts/agent-gh dev pr comment <M> --body "[review-request] head: <SHA> to: <担当>"
```

実行の投稿: 委託記録 `<ID>` の実行の投稿とは、`pelway-review[bot]` 名義の `APPROVED`・`CHANGES_REQUESTED` のレビューのうち、末尾行（「結果の突き合わせ」の定義）が `Reviewer: agent=<その記録の to: の担当> ` で始まって ` run=<ID>` で終わり、`submitted_at` がその記録の `created_at` 以後のもの。委託元の役割スキルで投稿を委託の実行に結び付けるところは、すべてこの定義による。委託記録として数えるのは、対象 PR のコメント（REST の `issue_url` が `/issues/<M>` で終わる）で、`user.login` が `pelway-dev[bot]`、1 行目が `[review-request] ` で始まるものだけ。

必要な実行: ある head のレビューに要る実行の集合は、委託の時点で決まる。必要な担当は、skill `command-team` の「レビュー担当と effort」の表でその PR に割り当てる担当すべてと、その head に向けた委託記録（1 行目が `[review-request] head: <その head> to: <担当>`）のある担当とを合わせたもの。主担当の継続の試行が有効な期間の抜き取り対象の通常 PR では、主担当の交代と確認保留の振り替えを適用した後に `sampling` の実効担当が抜き取り以外の必要な担当と重なり、委託しないことにした抜き取りは、その対象 SHA の必要な担当に含めない（独立性の判断自体の正本は `docs/agents/command-team-details.md` の「主担当の継続の 2 週間試行」）。その省略はその round のラウンドサマリーに `sampling: skipped` で記録し、投稿の欠落として扱わない。再委託時の重なりで抜き取りをやめた対象 SHA では、投稿の無い抜き取りの委託記録だけでは抜き取りを必要な担当にしない。投稿済みの抜き取りレビューがある head では、後から重なっても必要な実行から外さない。同じ round の別の head では、投稿済みの抜き取りを集計用の証跡として残すが、そのことを理由に抜き取りを必要な担当にしない。担当ごとの必要な実行は、その head に向けた委託記録の実行のうち、その head を向いた `DISMISSED` でない実行の投稿（上の段落の定義）をちょうど 1 件持つ、最新の記録の実行とする。投稿の無い記録は飛ばす（`failed` の後に再委託した実行も、`Guard:` の (b) で投稿せずに終えた再委託の実行も、投稿が無ければ数えない）。そうした実行が無い担当（まだ投稿の無い担当、投稿が dismiss された担当）が 1 つでもあれば、その head の結果はそろっていない。その head の結果がそろうのは、必要な担当のすべてに必要な実行があり、そのすべてについて実行の報告（下の段落）を受け、そのすべての実行の投稿がその head を向いてちょうど 1 件ずつあるときだけ。委託元の役割スキルで結果の確定を確かめるところは、すべてこの定義による。

実行の報告: 実行の `approve` か `request-changes` の報告は、受け手の役割スキルが定める経路で、その実行を一意に特定できるものだけを数える。特定の根拠は、報告に書かれた `run` の委託記録 ID、または報告元のスレッド・委託の子を起動時の割り当てと照合して得た委託記録 ID である。どの経路でも、その実行の投稿が対象の head を向いてちょうど 1 件あり、投稿の状態（`APPROVED` か `CHANGES_REQUESTED`）が報告の判定と一致するときだけ、その報告を実行の結果として扱う。1 つの報告に複数の実行の ID があるときは、ID ごとに分けて照合する。実行を特定できないとき、実行の投稿が 0 件または 2 件以上のとき、投稿の状態が報告の判定と一致しないときは、その報告を実行の結果に数えない。実装担当が委託の子から受ける報告は skill `implement-issue` の手順 9、指揮役が直接立てたレビュースレッドから受ける報告は `docs/agents/grokbot-runbook.md` の「報告行の扱い」、実装スレッドの `state: done` の `review:` の行と直接の `verdict:` の報告を結果の確定に使う照合は skill `command-team` の「マージ」、指揮役から実装スレッドへ渡す `run <ID>:` の行は `docs/agents/implement-issue-details.md` の「巡回から定型の指示を受けたとき」に従う。

## 結果の突き合わせ

```bash
scripts/agent-gh dev pr view <PR 番号> --json headRefOid,reviewDecision --jq '{headRefOid, reviewDecision}'
scripts/agent-gh dev api --paginate repos/hatai/Pelway/pulls/<PR 番号>/reviews --jq '.[] | select(.user.login == "pelway-review[bot]") | ([.body | splits("\r?\n") | select(test("\\S"))] | last // "") as $last | {id, state, commit_id, submitted_at, last: $last}'
```

その実行の投稿がちょうど 1 件で、状態が報告の判定と一致するときだけ、その報告を実行の結果として扱う。0 件・2 件以上・状態の不一致は、もう一度読んで確かめ、変わらなければ委託元の役割スキルが定める停止条件に従って止まる（ほかの投稿や「最新のレビュー」で代えない。同じ App の名義で複数の担当が投稿するため）。approve は、その投稿が skill `command-team` の「hatai のレビューの扱い」の有効な Approve に当たり（読むのは投稿の `commit_id`、PR の `headRefOid` と `reviewDecision`、`[review-invalid]` の記録）、さらに現在の head の結果がそろい（「委託記録と実行の対応付け」の「必要な実行」）、現在の head を向いた `pelway-review[bot]` の `APPROVED`・`CHANGES_REQUESTED` の投稿のすべてが、`approve` か `request-changes` の報告を受けた実行の投稿である（skill `command-team` の「マージ」の結果の確定）ときだけ有効とする。まだ報告の無い実行の投稿や、どの実行にも結び付かない投稿（末尾行に `run=` が無いものを含む）が現在の head にあれば、その Approve で `pr ready` にも終わりの報告にも進まない。現在の head の結果がまだそろっていなければ（「委託記録と実行の対応付け」の「必要な実行」）、委託元の役割スキルの待ち方に従って待つ。報告を待つ実行が無いのに結び付かない投稿が残るときは、`.agents/skills/coordinate-review/references/review-exceptions.md` の「結び付かない投稿の取り消し」に進む。投稿の後に `設定の不備:` の失敗が報告されたレビューと、`[review-invalid]` の記録（同じ報告を別のスレッドや指揮役に残す記録）がある PR のレビューの数え方も同じ定義に従う（記録の形・作成者の条件・解消の照合・再レビューは `.agents/skills/coordinate-review/references/review-exceptions.md` の「投稿後の `設定の不備:` の記録（無効記録）」）。修正や衝突解消の push で head が動いたあとは、その approve で `pr ready` にも終わりの報告にも進まず、skill `implement-issue` の手順 8 で新しい head のレビューを再委託する。

末尾行: `pelway-review[bot]` は全担当に共通の名義なので、レビューの担当は本文の最後の空でない行（末尾行。skill `review-pr` の手順 4 で最後に書く `Reviewer:` の行）だけで見分ける。末尾行が `Reviewer: agent=<codex|claude|devin> ` で始まればその担当のレビュー、そうでなければ（末尾行の欠損・不正な形）担当を見分けられないレビューとする。本文の途中にある `Reviewer:` の行（引用など）は使わない。このスキルと委託元の役割スキルでレビューの担当を見分けるところは、すべてこの定義による。
