# ラウンドサマリー

skill `coordinate-review` の「ラウンドサマリー」で、ラウンドサマリーを書くときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。止まる条件の一覧は `SKILL.md` の「止まる条件」にある。

## ラウンドサマリー

ラウンドサマリーは `scripts/agent-gh dev pr comment <PR 番号> --body-file -` で投稿する。`<R>` は、最初のラウンドでは 1 とする。2 回目以降のラウンドサマリーの `<R>` は、PR の未編集のラウンドサマリー履歴に残る最大 `<R>` から続ける。履歴に数えるのは、`scripts/agent-gh dev api --paginate repos/hatai/Pelway/issues/<PR 番号>/comments` で読んだコメントのうち、REST の `user.login` が `pelway-dev[bot]` で `user.type` が `Bot`、`created_at` と `updated_at` が同じ（未編集の）もので、1 行目が `### review round <R>` のものだけに限る。これらに一致しない第三者の投稿は履歴に数えない。新しいラウンドでは最大 `<R>` + 1 を使い、同じラウンドのままやり直すときは同じ `<R>` を使う（新しいラウンドかどうかは skill `command-team` の「レビューのラウンド」の数え方で決める）。反論だけで直すものが無い round では、その round のラウンドサマリーには処理したレビューのラウンドの `<R>` を使い、同じ head への再委託の結果を処理するときは次のラウンドとして最大 `<R>` + 1 を使う。引き継いだスレッドも自分の委託回数で 1 から数え直さない。仕様見直しでラウンドを数え直したとき（skill `command-team` の「レビューのラウンド」）も、サマリーの `<R>` は履歴から続ける。履歴から round の記録を確かめられないとき（条件と履歴の連続の定義は skill `command-team` の「レビューのラウンド」）は、`<R>` を推測せず、委託元の役割スキルが定める停止条件に従って止まる。最初のラウンドかどうかを確かめられないときも同じ停止条件に従って止まる。ラウンドサマリーの形は次のとおり:

```
### review round <R>
Reviewer: agent=<担当> model=<モデル名> effort=<effort>
reviewer-version: instructions=<sha> action=<ver> model=<id> taxonomy=<ver>
review: run=<処理したレビューの委託記録コメント ID> head=<レビュー対象の SHA>
verdict: approve | request-changes（must-fix <件数>）
must-fix: <対応した内容。直さずに反論した指摘は「反論した」と書く（hatai の反論によるものは「hatai が反論した」と書く）。Approve のときは「なし」>
別 Issue: <別 Issue に回した指摘と理由 1 行。Approve のときに残した `[文書のずれ]` の nit も書く。無ければ「なし」>
```

レビューを処理した round では、`reviewer-version:` の行は、処理したレビューの reviewer-version 行から写す。値は `instructions`・`action`・`model`・`taxonomy` の 4 つを順番どおりに書き、版の組を自由文にしない。レビューが版の記録の導入前のもので reviewer-version 行を持たないときだけ、欠けた値を `unknown` とする。

`review:` の行は、すべてのラウンドサマリーに必ず入れる。レビューを処理した round では、そのサマリーが処理したレビューの委託記録コメント ID とレビュー対象の head SHA を書く。失敗して投稿が無かった実行の ID ではなく、実際に投稿があったレビューの `run=` と同じ ID を使う。委託記録 ID または対象 SHA を確かめられないときは、推測で埋めず、委託元の役割スキルが定める停止条件に従って止まる。レビュー結果を介さない修正指示だけを処理した round（CONFLICTING の解消だけ、人間のレビューによる修正だけなど）のラウンドサマリーでは、`Reviewer: none`、`reviewer-version: none`、`review: none`、`verdict: none` と書く。この形を使えるのは、その round で処理したレビューが 1 件も無いときだけで、`must-fix:` の行には修正依頼への対応を書く。レビューの処理と修正依頼の解消を同じ round で行ったときは通常の形を使い、直前のレビューの `run=` と head を `review: none` の round に写さない。`review: none` を書く round では、委託記録 ID が無いことを理由に「委託の結果を投稿に結び付けられない」停止条件に入らない。

主担当の継続の 2 週間試行の対象の PR では、ラウンドサマリーに次の 2 行も必ず入れる。`<model>` はその round の委託で使った主担当のモデル、`<secondary>` は現在有効な副担当の agent とする。レビュー結果を介さない修正指示だけを処理した round では、その round の委託が無いため `model=none` とする。交代が無い round では `owner-change: no reason=none` と書く。交代があった round では `owner-change: yes from=<前の主担当> to=<新しい主担当> reason=<quota|environment|hatai> handoff=<引き継ぎ台帳のコメント URL>` と書く。交代の有無と理由を省略したり、自由文に置き換えたりしない。

```text
owner: primary=<agent> model=<model> secondary=<secondary>
owner-change: no reason=none
```

主担当の継続の試行の対象で、skill `command-team` の「レビュー担当と effort」の判定で抜き取り対象とされた通常 PR では、さらに `sampling:` の行を必ず入れる。抜き取り対象かどうかの判定は同じ節に従い、ここにはその判定を受けた記録の様式だけを置く。レビュー結果を介さない修正指示だけを処理した round では `sampling: none` と書く。それ以外の round で、抜き取りを委託しなかったときは `sampling: skipped reason=<owner-overlap|no-independent-reviewer> head=<対象 SHA>`、独立した抜き取りを委託したときは `sampling: done agent=<agent> run=<委託記録のコメント ID> head=<レビュー対象の SHA>` と書く。同じ round で実施と省略の両方があったときは、SHA・委託 ID ごとに複数行を書き、どちらか一方だけで丸めない。`<委託記録のコメント ID>` は、その round の抜き取りレビューの末尾行の `run=` と同じ値で、その実行を委託した `[review-request]` コメントの ID である。失敗して投稿が無かった実行の ID ではなく、実際に投稿があった再委託の ID を使う。どちらでもない自由文にしない。抜き取り対象でない PR と高リスクの PR ではこの行を書かない。
