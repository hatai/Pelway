# Pullfrog replay 評価

Issue #1030 の評価記録。評価セットと前提は `docs/research/pullfrog-shadow-operations.md`、採点の正本は `docs/research/pullfrog-replay-rubric.md` とする。影の運用なので結果は本番 PR に投稿しない。

## 状態

- 評価判定閾値（適合率・再現率の下限）: hatai の決定では、適合率 0.80・再現率 0.70 を下限とする。
- LLM judge: GLM-5.4 fixed plan（z.ai Coding Plan）で行う。評価対象と同じモデル系列が判定に入ることは hatai が承認した。実行路は GitHub 書き込み資格情報を持たない直接 API 呼び出しとする。T3/opencode の delegate は `approval-required` が read-only ではなく、委託結果に input/output token が返らないため judge に使わない（[Issue #1030 comment](https://github.com/hatai/Pelway/issues/1030#issuecomment-7596532941)）。API キーは表示せず環境変数で渡す。費用は固定プラン利用として集計値とは別の欄に記録し、従量課金の金額ではなく API が返す入出力トークン数と呼び出し回数で確かめる。judge のエラーは合格にしない。
- 本格的な replay 評価: **未実行**。実機確認を先に行う。
- 実機確認の順序: hatai の決定では、fork を作る前に hatai/Pelway 本体の 1 件で手動起動・固定 head 指定・結果の投稿先を確かめる。本体で投稿なしに当てられるなら fork は作らず、複製 PR が要るときだけ `hatai/pelway-pullfrog-eval` を使う。

## 実機確認の記録

確認対象は #1029 から引き継いだ残り項目、console の起動可否と権限、文脈継続、z.ai / GLM-5.4 の実応答である。各項目は実行日時・操作者・対象 repo/PR/run の URL・観察結果を証拠として残す。未確認の項目を確認済みと書かない。

| 項目 | 結果 | 証拠 | 観察 |
|---|---|---|---|
| console へログインできるか | 確認済み | [Issue #1030 comment](https://github.com/hatai/Pelway/issues/1030#issuecomment-7596658758) | Muse のブラウザに既存セッションがあり、hatai（Owner）として入れた。OAuth 認可・2FA・パスキー・新規権限付与は今回無し |
| console で対象 repo が見えるか | 本体は確認済み、複製先は未確認 | 同上 | hatai/Pelway は Active / Admin / Plan Free / 1 active repo。複製先 `pelway-pullfrog-eval` は未作成 |
| console の手動起動ができるか | 一部確認 | [実行結果](https://github.com/hatai/Pelway/issues/1030#issuecomment-7607140747) | console 操作で GitHub Actions run は作られたが、誤って tour の既定プロンプトを送り、BYOK 401 で agent は起動しなかった。自由記述プロンプトの送信は未実施 |
| 起動に必要な権限 | 一部確認 | [Issue #1030 comment](https://github.com/hatai/Pelway/issues/1030#issuecomment-7596658758)と[実行結果](https://github.com/hatai/Pelway/issues/1030#issuecomment-7607140747) | repo は Admin。自動化は全て OFF。repo 画面の Secrets は空表示で、BYOK 認証は 401 になり、再設定後の再試行が要る |
| 固定 head にレビューを当てられるか | 未確認 | [実行依頼](https://github.com/hatai/Pelway/issues/1030#issuecomment-7595800696)と[実行結果](https://github.com/hatai/Pelway/issues/1030#issuecomment-7607140747) | agent が起動しなかったため未確認。PR #117 の固定 head `fb292d7136c20f5c2eac28b5c833cbecd41743e1` は現在 head `461ff817e195e53343facbcf3e8128eeae7ce89f` と違うため、最新 head を見ただけでは成功にしない |
| Review mode が実際に適用されたか | 未確認 | 同上 | agent が起動しなかったため未確認。`mode_selected` は agent が出力 JSON に書く自己申告なので、出力 JSON と同じ試行（Actions では `run_url` と `run_attempt` の両方が一致する試行）のツール呼び出し・応答ログまたは console の実行記録で、`select_mode` を `Review` で選んだ成功応答、または後続の切替拒否が `still in "Review"` と返す記録を確認する。試行を特定できない証跡は未確認のままにする |
| 結果を PR に投稿せず console 内に留められるか | 未確認 | 同上 | PR #117 への新規 issue comment・review・review comment は 0 件だったが、agent が起動しなかったため console-only で完了できるかは未確認。console 内だけに留める設定項目は無い。プロンプトで投稿を禁止した 1 件目の再試行で、`COMPLETED_CONSOLE_ONLY` と実行の正常完了の両方を確かめる |
| z.ai Coding Plan の OpenAI-compatible endpoint 経由で GLM-5.4 が応答するか | 未確認 | 未記録 | key は未取得。T3/opencode の delegate は隔離と token 記録の条件を満たさない |
| 実行をまたいで文脈を引き継ぐか | 未確認 | 未記録 | 1 件目の固定 head・投稿先の確認後、同じ case の 2 回目で確かめる。2 回目は集計に入れない |

## 実行方法

0. fork や複製 PR を作る前に、hatai/Pelway 本体の閉じたまたはマージ済み PR 1件で実機確認を行う。確かめるのは (a) console から手動起動できるか、(b) 固定 head にレビューを当てられるか、(c) 結果が PR へ投稿されるのか console 内に留められるか、である。この確認は hatai/Muse 側のブラウザで行い、要求権限・範囲・対象 PR/run URL・観察結果を記録する。想定外の書き込みや課金・プラン変更が要る場合は許可せず止まる。1 件目は PR #117、固定 base `2ef26f3e68ca41456571ea21b11d8495a64ccac4`、固定 head `fb292d7136c20f5c2eac28b5c833cbecd41743e1` とし、プロンプト全文と判定基準は[実行依頼](https://github.com/hatai/Pelway/issues/1030#issuecomment-7595800696)に記録した。
1. 本体で replay するのは、1 件目の実機確認が実行依頼の判定基準 2・3・5 をすべて満たし、加えて実際に適用された mode を独立した証拠で確認できる場合だけにする。必要な条件は次の 5 点である。
   - 出力または log の `actual_base_sha`・`actual_head_sha` が指定した固定 base/head の両方に一致すること
   - PR #117 への新しい review・review comment・issue comment と repo への Pullfrog 起因の branch・commit・PR・label・check が無いこと
   - `set_output`・Actions output・run log のどれかに残った JSON の `status` が `COMPLETED_CONSOLE_ONLY` で、`findings` または `no_findings` を読め、同じ試行の Actions run/job が success で終わり、run log に post-run の hard-fail・unsubmitted review のエラー・途中停止・タイムアウトが無いこと。`CANNOT_TARGET_FIXED_HEAD`・`CANNOT_COMPLETE_WITHOUT_POSTING`・`FAILED` の JSON や失敗・停止した実行は、JSON に `findings` または `no_findings` があっても本体 replay の根拠にしない
   - agent が出力 JSON に書いた `mode_selected` が Review であること
   - agent の自己申告とは別に、出力 JSON と同じ試行（Actions では同じ `run_url` かつ同じ `run_attempt`）のツール呼び出し・応答ログまたは console の実行記録に、実際に適用された mode が Review だったと確認できる証拠があること。証拠は `select_mode` を `Review` で選んだ成功応答、または後続の mode 切替拒否が `still in "Review"` と返す記録とする。`run_attempt` は GitHub Actions の `GITHUB_RUN_ATTEMPT` と照合し、再実行で同じ run URL を使うため、run URL だけの一致や試行を特定できない証跡ではこの条件を満たさない。最終 JSON や最終 assistant message の `mode_selected` だけでもこの条件を満たさない
   これを満たすなら fork は作らず、元 PR を対象に本体で replay する。条件のどれかが欠けるか読めない場合は本体での replay に進まない。特に独立した mode の証拠がない、証拠の `run_url`・`run_attempt` が出力 JSON の試行と一致しない、または自己申告だけの場合は、本体 replay を未確認のまま保留し、その時点では copy PR へ進む判断もしない。固定 head を当てられない、`CANNOT_COMPLETE_WITHOUT_POSTING`、投稿あり、または Review mode でないことが独立した証拠で確かめられた場合は、複製だけ `hatai/pelway-pullfrog-eval` に作る。本体に複製 PR 群は作らない。どの経路でも live replay は PR #1143 が main にマージされた後に開始し、それ以前には開始しない。
2. 複製が必要な場合だけ、固定評価セットの表を schema version 1 の JSON にし、コピー repo に `base_branch`・`head_branch` の名でブランチを作って複製 PR を作る。この ref 作成は新しいコミットや新しい木を送らないが、送る既存コミットの木は現在のローカル verify の印と一致しない。そのため pointer 作成に限って `PELWAY_AGENT_SKIP_VERIFY_GATE=1` を使う案を実行前に hatai へ示し、hatai の明示承認が無ければ止まる。承認の記録と理由は作業記録に残す。pr-size ゲートでは 70 ref すべてが `origin/main` から見て空差分になることを実行前に確かめる。Actions は複製 PR を作った後に有効化し、fork に残る既存の CI を一斉に走らせない。
3. console の自動化は OFF のまま、1 PR ずつ手動で起動する。
4. 1 件目を 2 回起動し、summary snapshot・以前の review・open thread が 2 回目の入力に入るかで文脈継続を確かめる。2 回目は実機確認の証拠にだけ使い、適合率・再現率の集計には入れない。集計には各 case の初回の有効な run を使う。
5. すべての実行で、`instructions_sha`・`action_version`・`model_id`・`taxonomy_version`・`run_url`・`run_attempt`・`started_at`・`output_evidence_sha256` に加え、実際にレビューを当てた repo と PR（`target_repo`・`target_pr`）、run の出力・log に残った `reviewed_base_sha`・`reviewed_head_sha` を記録する（1 件目の console 出力では `actual_base_sha`・`actual_head_sha` をこの項目に転記する）。複製 PR で実行するときは、複製 PR を作った記録の case ごとの対応表を `runs.json` の `copy_prs` に記録する。
6. Pullfrog の出力と期待指摘を `docs/research/pullfrog-replay-rubric.md` の LLM judge で JSON にし、`scripts/pullfrog-eval-report --runs <runs.json> --judgments <judgments.json>` で集計する。match 段には、実際に渡した実行の `run_url`・`run_attempt`・読んだ出力の `output_evidence_sha256`・rubric の正規化で計算した `expected_sha256` を記録する。console にだけ残る出力ならその内容を証跡として保存し、PR に残る出力なら review/comment を収集する。現在の集計入力の `run_url`・`run_attempt` は GitHub Actions run に限るため、console-only の run から集計に使える識別子が取れない場合は、その run を実機確認の証跡に留め、集計へ入れずに停止して扱いを決める。

## 判定閾値

hatai の決定をここに記録する。エージェントは下限を勝手に決めない。

- 適合率の下限: 0.80
- 再現率の下限: 0.70

## 結果

未実行。judge のモデル・呼び出し回数・入出力トークン数・費用は集計値とは別の欄に記録する。judge のエラーは合格として扱わず、その入力は判定不能とする。固定セットに判定不能が残るうちは適合率・再現率を確定せず、CI 移行の推奨も出さない。

## CI 移行への推奨

結果と閾値が出たあとに、数字つきで記録する。
