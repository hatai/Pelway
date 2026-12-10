# Pullfrog replay 評価

Issue #1030 の評価記録。評価セットと前提は `docs/research/pullfrog-shadow-operations.md`、採点の正本は `docs/research/pullfrog-replay-rubric.md` とする。影の運用なので結果は本番 PR に投稿しない。

## 状態

- 評価判定閾値（適合率・再現率の下限）: hatai の決定では、適合率 0.80・再現率 0.70 を下限とする。
- LLM judge: GLM-5.4 fixed plan（z.ai Coding Plan）で行う。評価対象と同じモデル系列が判定に入ることは hatai が承認した。実行は GitHub 書き込み資格情報を持たない直接 API 呼び出しとし、API キーは表示せず環境変数で渡す。費用は固定プラン利用として集計値とは別の欄に記録し、従量課金の金額ではなく API が返す入出力トークン数と呼び出し回数で確かめる。judge のエラーは合格にしない。
- 本格的な replay 評価: **未実行**。実機確認を先に行う。
- 実機確認の順序: hatai の決定では、fork を作る前に hatai/Pelway 本体の 1 件で手動起動・固定 head 指定・結果の投稿先を確かめる。本体で投稿なしに当てられるなら fork は作らず、複製 PR が要るときだけ `hatai/pelway-pullfrog-eval` を使う。

## 実機確認の記録

確認対象は #1029 から引き継いだ残り項目、console の起動可否と権限、文脈継続、z.ai / GLM-5.4 の実応答である。各項目は実行日時・操作者・対象 repo/PR/run の URL・観察結果を証拠として残す。未確認の項目を確認済みと書かない。

| 項目 | 結果 | 証拠 | 観察 |
|---|---|---|---|
| console へログインできるか | 未確認 | 未記録 | 未実施 |
| console で対象コピー repo が見えるか | 未確認 | 未記録 | 未実施 |
| console の手動起動ができるか | 未確認 | 未記録 | 未実施 |
| 起動に必要な権限 | 未確認 | 未記録 | 未実施 |
| z.ai Coding Plan の OpenAI-compatible endpoint 経由で GLM-5.4 が応答するか | 未確認 | 未記録 | 未実施 |
| 実行をまたいで文脈を引き継ぐか | 未確認 | 未記録 | 未実施 |

## 実行方法

0. fork や複製 PR を作る前に、hatai/Pelway 本体の閉じたまたはマージ済み PR 1件で実機確認を行う。確かめるのは (a) console から手動起動できるか、(b) 固定 head にレビューを当てられるか、(c) 結果が PR へ投稿されるのか console 内に留められるか、である。この確認は hatai/Muse 側のブラウザで行い、要求権限・範囲・対象 PR/run URL・観察結果を記録する。想定外の書き込みや課金・プラン変更が要る場合は許可せず止まる。
1. 本体で投稿なしに固定 head へ当てられるなら fork は作らず、元 PR を対象に本体で replay する。投稿を避けられない、または固定 head を指定できず複製 PR が要るなら、複製だけ `hatai/pelway-pullfrog-eval` に作る。本体に複製 PR 群は作らない。
2. 複製が必要な場合だけ、固定評価セットの表を schema version 1 の JSON にし、コピー repo に `base_branch`・`head_branch` の名でブランチを作って複製 PR を作る。この ref 作成は新しいコミットや新しい木を送らないが、送る既存コミットの木は現在のローカル verify の印と一致しない。そのため pointer 作成に限って `PELWAY_AGENT_SKIP_VERIFY_GATE=1` を使う案を実行前に hatai へ示し、hatai の明示承認が無ければ止まる。承認の記録と理由は作業記録に残す。pr-size ゲートでは 70 ref すべてが `origin/main` から見て空差分になることを実行前に確かめる。Actions は複製 PR を作った後に有効化し、fork に残る既存の CI を一斉に走らせない。
3. console の自動化は OFF のまま、1 PR ずつ手動で起動する。
4. 1 件目を 2 回起動し、summary snapshot・以前の review・open thread が 2 回目の入力に入るかで文脈継続を確かめる。2 回目は実機確認の証拠にだけ使い、適合率・再現率の集計には入れない。集計には各 case の初回の有効な run を使う。
5. すべての実行で、`instructions_sha`・`action_version`・`model_id`・`taxonomy_version`・`run_url`・`started_at` に加え、実際にレビューを当てた repo と PR を記録する。
6. Pullfrog の出力と期待指摘を `docs/research/pullfrog-replay-rubric.md` の LLM judge で JSON にし、`scripts/pullfrog-eval-report --cases <cases.json> --judgments <judgments.json>` で集計する。console にだけ残る出力ならその内容を証跡として保存し、PR に残る出力なら review/comment を収集する。

## 判定閾値

hatai の決定をここに記録する。エージェントは下限を勝手に決めない。

- 適合率の下限: 0.80
- 再現率の下限: 0.70

## 結果

未実行。judge のモデル・呼び出し回数・入出力トークン数・費用は集計値とは別の欄に記録する。judge のエラーは合格として扱わず、その入力は判定不能とする。固定セットに判定不能が残るうちは適合率・再現率を確定せず、CI 移行の推奨も出さない。

## CI 移行への推奨

結果と閾値が出たあとに、数字つきで記録する。
