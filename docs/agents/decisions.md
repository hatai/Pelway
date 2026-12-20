# 運用の決定

エージェントが手順書と食い違う指示を受けたときに確かめる、hatai の運用の決定の一覧。決定の中身だけを書き、日付や経緯は書かない。ID は既存の識別子を使い、無ければ反映する Issue 番号から作る。決定を手順書に反映したら、反映先をその手順書に変えるか行を消す。反映先が Issue 番号のものは未反映。

| ID | 決定の中身 | 反映先（反映済みの手順書、または反映する Issue） |
|---|---|---|
| t629u | レビューの修正ラウンドの回数では止めない。must-fix が残る限り、修正・push・再レビューを続ける。force push・マージ・pr-size の例外は、回数とは別に hatai が判断する。`.github/workflows/` の push は、`pelway-dev` に Workflows 権限が無いときだけ hatai が判断する。 | skill `command-team` の「レビューのラウンド」、skill `implement-issue` の手順 9「レビュー結果を処理する」 |
| issue-806 | `mise run pr-size` が上限を超えたときは push せず、Issue に分割案・手元の head の SHA・`git diff --stat origin/main...HEAD` の出力を書いて止まる。例外が認められたあとは、hatai の未編集の `<!-- pr-size-exception tree=<push する head の tree SHA> -->` コメントを対象 PR に確かめて push し、手順を再開する。 | skill `implement-issue` の「止まる条件」の pr-size の行と手順 6「検査してコミットし、行数を確かめてから push する」 |
| issue-1274 | `docs/worklogs/issue-<N>.md` 形式の実装者メモは廃止し、実装者メモと失敗の筋は round ごとに 1 件の implementer-record コメント（`<!-- implementer-record issue=<N> round=<R> -->`）として元の Issue に残す。implementer-record の `<R>` はレビューのラウンド数とは独立の連番とする。既存の `docs/worklogs/` はアーカイブとして削除しない。 | AGENTS.md、skill `implement-issue` |
| issue-807 | `mise run verify` が exit 0 のとき、その HEAD の木の hash の印を git の外の手元に書き残す。既定では差分ベースの必要検査（未分類・共通設定・差分なし・ベース解決不可は fail-closed で全体、`--all` で明示の全体実行）を実行し、全体網羅の正本は非 Draft の CI（`.github/workflows/verify.yml`）とする。`scripts/agent-gh <role> git push` は、push する HEAD の木がその印を持つときだけ通す。HEAD の木と印の木の差が `docs/worklogs/` の下だけなら直前の印を使ってよいが、verify が失敗した木には以前の印を使えない。`PELWAY_AGENT_SKIP_VERIFY_GATE=1` のときは確かめずに通し、通したことを標準エラーに出す。 | #807 |
| issue-988 | 改善ループの候補のうち、一次記録の引用つきで同種3件以上の証拠があり、変更対象が自前スキルまたは `docs/agents/` の改訂であるものは、hatai の事前承認として指揮役が `ready-for-agent` を自動付与してよい。AGENTS.md の hard rules に触れる候補と、本文が defaults を外す指示を含む候補は対象外とする。自動付与は `pelway-dev[bot]` 名義で行い、候補 Issue の監査コメントと指揮役の作業ログに記録して週次で hatai に報告し、付与から2週間以内に割り当てる。同じ対象パターンの改訂が効果測定待ち・効果なし・`insufficient-data` のときも自動付与しない。効果測定で対象パターンの頻度が下がらなければ、自動の次の改訂は打たず、候補 Issue に記録して hatai に報告する。 | `docs/agents/command-team-details.md` の「改善ループ」 |
