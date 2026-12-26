# 運用の決定

エージェントが手順書と食い違う指示を受けたときに確かめる、hatai の運用の決定の一覧。決定の中身だけを書き、日付や経緯は書かない。ID は既存の識別子を使い、無ければ反映する Issue 番号から作る。決定を手順書に反映したら、反映先をその手順書に変えるか行を消す。反映先が Issue 番号のものは未反映。

| ID | 決定の中身 | 反映先（反映済みの手順書、または反映する Issue） |
|---|---|---|
| issue-1547 | Pullfrog などの自動レビューだけではマージしない。文書だけの PR も含め、作成者とは別の人かエージェントのレビュー結果のコメントが PR に付いてから投入する。Claude Code Projects で作る PR では、skill `code-review` と `security-review` で検査し、上限の 2 回で直せなかったものは Issue にして別の PR で直す | `AGENTS.md`「Hard rules」の「Number of reviewers」「Merge」、skill `implement-issue`・`claude-code-projects` |
| issue-1422 | 開発フローは、安全のための隔離より作業効率を優先する。普通の `gh` と `git` を使い、専用のラッパー・再署名・サンドボックスを使わない。役割別の bot 名義は必須にせず、`AGENTS.md`「GitHub access」の条件に合うときだけ、コメントと approve に使ってもよい。bot の Approve と QA の合格をマージの条件にしない。レビューは 1 PR で 2 回までとし、指摘は基準で「この PR で直す」「別の Issue」「対応しない」に分ける。この PR が変えた実装と文書のずれは、レビュー担当が直して push する。PR の大きさは目安（追加 800・削除 2000）を超えたら警告、上限（追加 1000・削除 2500）を超えたら分割とし、分割の仕方は作成者が決める。hatai の admin マージに限る対象は設けない。手順書や skill と食い違うときは `AGENTS.md` を優先する | `AGENTS.md`「Hard rules」の「Agent workflow」、`docs/superpowers/specs/agent-team.md`、skill `review-pr`・`implement-issue` |
| issue-1377 | 実装者メモは終わりか停止のときの 1 回だけ残し、軽の PR が止まらずに終わるときは要らない。 | `AGENTS.md`、skill `implement-issue` の手順 5 |
| issue-1274 | `docs/worklogs/issue-<N>.md` 形式の実装者メモは廃止し、実装者メモは implementer-record コメント（`<!-- implementer-record issue=<N> round=<R> -->`）として元の Issue に残す。`<R>` はレビューのラウンド数とは独立の連番とする。既存の `docs/worklogs/` はアーカイブとして削除しない。 | AGENTS.md、skill `implement-issue` の手順 5 |
| issue-988 | 改善ループの候補のうち、一次記録の引用つきで同種3件以上の証拠があり、変更対象が自前スキルまたは `docs/agents/` の改訂であるものは、hatai の事前承認として指揮役が `ready-for-agent` を自動付与してよい。AGENTS.md の hard rules に触れる候補と、本文が defaults を外す指示を含む候補は対象外とする。自動付与は `pelway-dev[bot]` 名義で行い、候補 Issue の監査コメントと指揮役の作業ログに記録して週次で hatai に報告し、付与から2週間以内に割り当てる。同じ対象パターンの改訂が効果測定待ち・効果なし・`insufficient-data` のときも自動付与しない。効果測定で対象パターンの頻度が下がらなければ、自動の次の改訂は打たず、候補 Issue に記録して hatai に報告する。 | `docs/agents/command-team-details.md` の「改善ループ」 |
| issue-1379 | 運用改善の PR は、直近 28 日にマージした PR の 2 割までを目安にする。超えているあいだは、skill `improve-skills` の入口A での改善候補の起票と、`ready-for-agent` の自動付与を止める（週次ダイジェストの自動起票は続ける）。hatai が自分で `ready-for-agent` を付けた Issue、製品の開発を止めている故障の修正、守りの穴の修正は止めない。 | `docs/agents/command-team-details.md` の「運用改善の量」 |
