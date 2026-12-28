# Issue #861 見張りがディスクの空き容量の低下と回復を知らせる

`scripts/conductor-watch.sh` が巡回ごとに `df` で空き容量を読み、しきい値を下回ったときと回復したときに `DISK` の行を 1 行ずつ出す。行の意味と指揮役の動き方は `docs/agents/grokbot-runbook.md` の「指揮役の定期巡回（スケジュール起床）」にある。

## 判断

- Issue は「下回った」と書き、正本の runbook「9. 片付け」は「100GB 以下」と書いている。正本に合わせ、しきい値ちょうども逼迫に入れた。
- 単位と切り上げは、正本が使う `df -h` の表示に合わせた。
- 下回った時刻は、`thread-list-failed` と同じく見張りの `state.json` に置く。見張りを再起動しても残る。
- `watch.log` の行は見張りの行と確かめられないので、指揮役は毎回の巡回で `state.json` の `disk_low` を読んで依頼を出し入れする。行は状態の保存より先に出るので、行を読んだ回だけの照合にはしない。
- しきい値の環境変数は、通常の起動入口 `scripts/conductor-watch-ensure.sh` からも見張りに渡るようにした。
- しきい値の前後で空き容量が揺れると、変わり目ごとに行が出る。Issue に幅を持たせる指定が無いので足していない。
- skill `implement-issue` の `references/memo.md` は `docs/worklogs/issue-<N>.md` を新たに作らないとしている。Issue の受け入れ条件がこのファイルを求めるため、作った。

## 残したこと

- runbook「9. 片付け」に、クラウドの Grok Bot は `No space left on device` の報告「だけ」をきっかけにする、という文が残っている。`DISK low` の行もきっかけになるので実際と合わないが、同節の手順は Issue の対象外なので直していない。
- 見張りの再起動と実機での確認は、マージ後に hatai が行う。
