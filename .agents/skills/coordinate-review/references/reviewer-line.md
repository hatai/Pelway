# レビュー本文の末尾の行

skill `coordinate-review` の「Reviewer 行と reviewer-version」で、レビュー本文の末尾を書くとき、投稿を確かめるときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。止まる条件の一覧は `SKILL.md` の「止まる条件」にある。

## Reviewer 行と reviewer-version

レビュー本文の末尾は次の 2 行で終わる。

```
<!-- reviewer-version: instructions=<sha> action=<ver> model=<id> taxonomy=<ver> -->
Reviewer: agent=<codex|claude|devin> model=<モデル名> effort=<effort> runtimeMode=<auto-accept-edits|approval-required> security=yes run=<委託記録のコメント ID>
```

`Reviewer:` の直前に reviewer-version の 1 行を必ず書く。値にはそのレビューで実際に使ったものを書き、前のレビューから写さない。instructions には、実際に従った手順を解決したコミット SHA を書く。worktree の手順に従うときは `git log -1 --format=%H` で読んだ worktree の HEAD の SHA、GitHub API で main の版の手順書を読んだときは `<instructions sha>` を書く。instructions を決める SHA を読めないときは版を確定できないため、レビューを投稿せず `verdict: failed` で報告する。action にはレビュー実行に使った GitHub Action の版を書く。GitHub Action として実行していない現在の委託・指揮役スレッドでは action=none とする。model には `Assigned:` の行の model と同じ値を書き、`Assigned:` の行が無いときは `unknown` とする。taxonomy には、実際に従った指示の版にある docs/agents/review-finding-classes.md にある「分類表の版」の値を書く。

最後の `Reviewer:` の行は必ず書く。値は、指示の 2 行目 `Assigned: role=review agent=... model=... effort=... runtimeMode=...` から写す（`role=review` を除いた残りを、順番も表記も変えずに書く）。指示は、指揮役のスレッド指示（指揮役自身の PR・fleet 外の作成者の PR・外部投入）か、実装担当のレビュー委託（`delegate_task`）の指示のどちらかである。割り当ての行の末尾の `run=<ID>`（委託記録のコメント ID）も、そのまま写す。委託者はこの値で投稿を委託の実行に結び付ける（このスキルの「委託記録と実行の対応付け」の「実行の投稿」）。指示に `Assigned:` の行が無いときは、`Reviewer: agent=<codex|claude|devin> model=unknown effort=unknown runtimeMode=unknown` と書く。改善ループが集計するので、自由文にしない。

投稿したら、PR に自分のレビューが付いたことを確かめる。同じ App の名義で複数の担当が投稿するため、最新のレビューではなく、末尾行が自分の `Reviewer:` の行と一致するレビューを読む（`<Reviewer 行>` は本文の最後に書いた行そのまま）。

```bash
scripts/agent-gh review api --paginate repos/hatai/Pelway/pulls/<N>/reviews --jq '.[] | select(.user.login == "pelway-review[bot]") | select([.body | splits("\r?\n") | select(test("\\S"))] | last == "<Reviewer 行>") | {id, state}'
```

`run=` のある割り当てで、返ったレビューがちょうど 1 件で、その `state` が `APPROVED` か `CHANGES_REQUESTED` で投稿した判定と一致していれば成功（`run=` の無い割り当てでは、返った最後のレビューで確かめる）。そうでなければ `verdict: failed` で報告する。
