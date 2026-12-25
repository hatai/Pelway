# 運用の決定

エージェントが手順書と食い違う指示を受けたときに確かめる、hatai の運用の決定の一覧。決定の中身だけを書き、日付や経緯は書かない。ID は既存の識別子を使い、無ければ反映する Issue 番号から作る。決定を手順書に反映したら、反映先をその手順書に変えるか行を消す。反映先が Issue 番号のものは未反映。

| ID | 決定の中身 | 反映先（反映済みの手順書、または反映する Issue） |
|---|---|---|
| issue-1338-unsigned-commits | 未署名コミットを既定で許容するのは一部だけに限る。main の取り込みの merge コミットは issue-1377 の決定に従う。それ以外は再署名の失敗の記録があるものだけを許容し、記録の無い実装コミットや名義の食い違うコミットは hatai の判断に戻す。条件と照合の仕方は反映先だけに書く | `.agents/skills/command-team/SKILL.md`「マージ」の「未署名コミットの既定の扱い」 |
| issue-1338-merge-admin-boundary | 未署名コミットを理由に admin マージの対象（3 つ）は広げない。既定で許容する未署名コミットがある PR もキュー経路を変えず、Trunk が拒否したときだけ止めて hatai に判断を戻す | `.agents/skills/command-team/SKILL.md`「マージ」 |
| issue-1375 | レビューと QA の重さは変更の段階（軽・標準・重）で決め、軽の PR では QA を省ける。レビューのラウンドは軽 2・標準 3・重 6 を上限とし、上限で must-fix が残れば止まって hatai が判断する。force push・マージは、回数とは別に hatai が判断する。`.github/workflows/` の push は、`pelway-dev` に Workflows 権限が無いときだけ hatai が判断する。 | `AGENTS.md`、skill `command-team` の「変更の段階」「レビューのラウンド」「マージ」、skill `implement-issue` の手順 8・9、skill `review-pr` の手順 2・3 |
| issue-1413 | 標準の PR でも、`crates/`・`client/` の外の文書と `*.test.sh` だけを変え、追加と削除の合計が 50 行以内で、有効な Approve がすべて `QA-waive: yes` なら QA を省ける。QA が見る受け入れ条件と確かめ方を弱める変更は、レビュー担当が確かめる。fleet 外の作成者の PR には使わない。 | `AGENTS.md`、skill `command-team` の「変更の段階」「マージ」、skill `review-pr` の手順 4 |
| issue-1377 | main の取り込みだけで head が変わったときは、レビューと QA を変わったところに限って取り直し、ラウンドに数えない。main の取り込みの未署名の merge コミットは、記録も hatai への確認も無しで進める。実装者メモは終わりか停止のときの 1 回だけ残し、軽の PR が止まらずに終わるときは要らない。 | `AGENTS.md`、skill `command-team` の「main の取り込みのあとの確認」、skill `implement-issue` の手順 5・9、`docs/agents/qa-checklist.md` |
| issue-806 | `mise run pr-size` が上限を超えたときは push せず、Issue に分割案・手元の head の SHA・`git diff --stat origin/main...HEAD` の出力を書いて止まる。pr-size の上限超過は例外を設けず必ず分割する。 | skill `implement-issue` の「止まる条件」の pr-size の行と手順 6「検査してコミットし、行数を確かめてから push する」 |
| issue-1274 | `docs/worklogs/issue-<N>.md` 形式の実装者メモは廃止し、実装者メモは implementer-record コメント（`<!-- implementer-record issue=<N> round=<R> -->`）として元の Issue に残す。`<R>` はレビューのラウンド数とは独立の連番とする。既存の `docs/worklogs/` はアーカイブとして削除しない。 | AGENTS.md、skill `implement-issue` の手順 5 |
| issue-988 | 改善ループの候補のうち、一次記録の引用つきで同種3件以上の証拠があり、変更対象が自前スキルまたは `docs/agents/` の改訂であるものは、hatai の事前承認として指揮役が `ready-for-agent` を自動付与してよい。AGENTS.md の hard rules に触れる候補と、本文が defaults を外す指示を含む候補は対象外とする。自動付与は `pelway-dev[bot]` 名義で行い、候補 Issue の監査コメントと指揮役の作業ログに記録して週次で hatai に報告し、付与から2週間以内に割り当てる。同じ対象パターンの改訂が効果測定待ち・効果なし・`insufficient-data` のときも自動付与しない。効果測定で対象パターンの頻度が下がらなければ、自動の次の改訂は打たず、候補 Issue に記録して hatai に報告する。 | `docs/agents/command-team-details.md` の「改善ループ」 |
| issue-1379 | 運用改善の PR は、直近 28 日にマージした PR の 2 割までを目安にする。超えているあいだは、skill `improve-skills` の入口A での改善候補の起票と、`ready-for-agent` の自動付与を止める（週次ダイジェストの自動起票は続ける）。hatai が自分で `ready-for-agent` を付けた Issue、製品の開発を止めている故障の修正、守りの穴の修正は止めない。 | `docs/agents/command-team-details.md` の「運用改善の量」 |
| issue-902 | 軽の PR のレビュー担当は codex の 1 名とし、PR 番号の偶奇の交互を使わない。codex を使えないときはほかの担当に回さず止まる。軽の PR では初回のレビューから、must-fix にする欠陥をその PR の差分が入れたものに限る。 | skill `command-team` の「レビュー担当と effort」、skill `review-pr` の手順 3 |
