# 運用の決定

エージェントが手順書と食い違う指示を受けたときに確かめる、hatai の運用の決定の一覧。決定の中身だけを書き、日付や経緯は書かない。ID は既存の識別子を使い、無ければ反映する Issue 番号から作る。決定を手順書に反映したら、反映先をその手順書に変えるか行を消す。反映先が Issue 番号のものは未反映。

| ID | 決定の中身 | 反映先（反映済みの手順書、または反映する Issue） |
|---|---|---|
| t629u | レビューの修正ラウンドの回数では止めない。must-fix が残る限り、修正・push・再レビューを続ける。force push・マージは、回数とは別に hatai が判断する。`.github/workflows/` の push は、`pelway-dev` に Workflows 権限が無いときだけ hatai が判断する。 | skill `command-team` の「レビューのラウンド」、skill `implement-issue` の手順 9「レビュー結果を処理する」 |
| issue-806 | `mise run pr-size` が上限を超えたときは push せず、Issue に分割案・手元の head の SHA・`git diff --stat origin/main...HEAD` の出力を書いて止まる。pr-size の上限超過は例外を設けず必ず分割する。 | skill `implement-issue` の「止まる条件」の pr-size の行と手順 6「検査してコミットし、行数を確かめてから push する」 |
| issue-1274 | `docs/worklogs/issue-<N>.md` 形式の実装者メモは廃止し、実装者メモと失敗の筋は round ごとに 1 件の implementer-record コメント（`<!-- implementer-record issue=<N> round=<R> -->`）として元の Issue に残す。implementer-record の `<R>` はレビューのラウンド数とは独立の連番とする。既存の `docs/worklogs/` はアーカイブとして削除しない。 | AGENTS.md、skill `implement-issue` |
| issue-988 | 改善ループの候補のうち、一次記録の引用つきで同種3件以上の証拠があり、変更対象が自前スキルまたは `docs/agents/` の改訂であるものは、hatai の事前承認として指揮役が `ready-for-agent` を自動付与してよい。AGENTS.md の hard rules に触れる候補と、本文が defaults を外す指示を含む候補は対象外とする。自動付与は `pelway-dev[bot]` 名義で行い、候補 Issue の監査コメントと指揮役の作業ログに記録して週次で hatai に報告し、付与から2週間以内に割り当てる。同じ対象パターンの改訂が効果測定待ち・効果なし・`insufficient-data` のときも自動付与しない。効果測定で対象パターンの頻度が下がらなければ、自動の次の改訂は打たず、候補 Issue に記録して hatai に報告する。 | `docs/agents/command-team-details.md` の「改善ループ」 |
| issue-1338-unsigned-commits | 未署名コミットは、再署名の失敗の記録があるものだけを既定で許容し、再署名の失敗の記録が無い実装コミットや名義の食い違うコミットは hatai の判断に戻す。main の取り込みで入った merge コミットでは、複数親を `createCommitOnBranch` が表現できず再署名できなかったことがコミットごとの理由として記録されたものを再署名の失敗の記録に含める。GitHub API で表現できないという記録だけがある実装コミットは既定で許容しない。`agent-gh-resign` が警告で見送っただけでは再署名の失敗の記録にせず、署名済みと署名なしの混在や範囲のつながりだけの警告も既定で進める記録にしない。作者・committer の名義の食い違いを理由とする警告は、表現不能理由を特定していても、既定で進められる記録に含めない | `.agents/skills/command-team/SKILL.md`「マージ」 |
| issue-1338-doc-drift-nit | `[文書のずれ]` の nit は、成果物の動作に関わらない文書に関するものだけを別 Issue に切り出して残し、それ以外は直してから進める。印の無い nit は指示があるときだけ直し、残っていても Ready 化と QA に進める | `.agents/skills/command-team/SKILL.md`「マージ」 |
| issue-1338-merge-admin-boundary | 未署名コミットを理由に admin マージの対象（3 つ）は広げない。既定で許容する未署名コミットがある PR もキュー経路を変えず、Trunk が拒否したときだけ止めて hatai に判断を戻す | `.agents/skills/command-team/SKILL.md`「マージ」 |
