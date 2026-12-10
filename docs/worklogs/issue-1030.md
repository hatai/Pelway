# Issue #1030 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 集計スクリプトが LLM 判定の JSON を構文だけで信用し、対象外の行・重複・版情報の欠けを含んだまま適合率・再現率を出す。
  確かめ方: `scripts/tests/pullfrog-eval-report.test.sh` で、固定入力の欠けた行・重複・未知の判定を拒否し、正しい固定入力では期待どおりの件数と Markdown を出すことを確かめる。
- 失敗の筋: 評価ルーブリックが曖昧で、同じ指摘を期待指摘と誤検知のどちらに入れるかが実行ごとに変わる。
  確かめ方: `docs/research/pullfrog-replay-rubric.md` に判定単位・真値・対象クラス・重大な見落とし・版の記録の定義を置き、PR レビューで引用して確かめる。
- 失敗の筋: 実機確認の証拠を覚え書きで済ませ、console 起動・権限・文脈継続のどれをどの実行で確かめたか後から追えない。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` に、実行日時・対象 repo/PR/run URL・画面または出力の観察結果を項目ごとに記録する形を置く。

## 実装中の記録（round 1）

- 評価判定閾値は hatai の決定どおり、適合率 0.80・再現率 0.70 として `docs/research/pullfrog-replay-evaluation.md` に記録した。LLM judge は同じく hatai の決定どおり GLM-5.4 fixed plan（z.ai Coding Plan）とし、評価対象と同じモデル系列が判定に入ることは承認済みと記録した。初めに入れた `模型系列` は日本語として不自然だったため `モデル系列` に直し、費用の記録は従量課金の金額ではなく API が返す入出力トークン数と呼び出し回数にそろえた。
- judge の実行路は T3/opencode の delegate にしない。週次 review digest の同経路は、子スレッドが GitHub 書き込み資格情報を持つことが `docs/agents/weekly-review-digest.md` に記録され、分離できるまで calibration と production 分類を止める運用になっているためである。代わりに、GitHub 資格情報を使わない z.ai OpenAI-compatible endpoint への直接呼び出しを `.eval-workspace/issue-1030/zai_chat_json.py` として用意した。API キーは `ZAI_API_KEY` または `OPENAI_COMPATIBLE_API_KEY` からだけ読み、出力しない。
- 35 件分の expected-findings judge 入力を `.eval-workspace/issue-1030/expected-prompts/` に作った。各入力は rubric、case metadata、diffstat、対象版 patch、構文抽出候補、対象版に向いた review 本文、known-miss evidence を含む。構文抽出候補は 68 件の must-fix と 95 件の nit、計 163 件。プロンプトは 35 件で一意、合計 4,214,876 bytes、最大は pr833 の 301,450 bytes。
- 入力の監査で known-miss evidence の対応違いを見つけて直した。当初 `#705` に `docs/worklogs/2026-11-12-security-review-trial.md` を付け、`#466`・`#888` に証拠が無かった。固定表と一次資料を見直し、`#466` に security-review trial、`#705` に Issue #707 / PR #872、`#888` に Issue #890 の証拠を付けた。`#705`・`#888` の外部証拠は GitHub API で取得し、`.eval-workspace/issue-1030/known-miss-generated/` の読みやすい evidence digest にした。digest には採点区分の結論を書かず、judge が rubric から判定する形にした。
- 一次資料に挙がる review ID が expected judge 入力に欠けていないことを機械的に確かめた。`primary_source` 内の `pullrequestreview-<id>` をすべて抽出し、各 case の `target_reviews` と照合した結果、欠落は 0 件だった。base set で review 入力の無い case も 0 件だった。
- calibration は 2 系統用意した。replay 固有の境界（重複、状態メモ、CI-only、明示的対象外、根本原因の一致、同ファイル不一致、正しい一般論）を判定する `.eval-workspace/issue-1030/calibration/prompt.md` と、既存の reviewed classification input `docs/agents/review-finding-calibration.json` を使う `classification-prompt.md` である。出力は `check-calibration.py` が canonical JSON で比較し、一致しなければ judge を production に使わない。
- judge 実行の部品は、expected 用 `run-expected-judge.py`、match 用 `run-match-judge.py`、calibration 用 `run-calibration.py`、構造検査 `validate-judge-output.py`、合成 `merge-judgments.py` まで用意した。runner は schema-invalid な出力を `<case>.invalid.json` に退避し、次回の通常実行で skip しないようにした。
- Pullfrog の出力側は、copy PR の reviews・review comments・issue comments を run の `started_at` 以降に限定して集める `collect-pullfrog-output.py` と、expected findings・対象版 patch・Pullfrog evidence から match prompt を作る `build-match-prompts.py` を用意した。copy PR 作成後は `build-runs-template.py` が version tuple 記入用の `runs.template.json` を作る。
- z.ai 呼び出し harness はローカルの mock HTTP server で検査し、valid JSON の解析、usage の記録、固定プランの費用文言、exit 0 を確かめた。合成ダミー 35 件で merge から `scripts/pullfrog-eval-report` まで通し、`calls=70`・`input_tokens=70`・`output_tokens=70` の metadata と schema validation を通ることを確かめた。この数値は配線検査の fixture であり、評価結果ではない。ダミー artifact は検査後に消した。
- 固定表から cases.json を作る `pullfrog-replay-cases` とそのテストは、一回の replay 評価にだけ使う operational artifact であり、Issue の受け入れ条件が求める「評価レポートと集計スクリプト」ではないため `.eval-workspace/issue-1030/` へ移した。移動後も `bash .eval-workspace/issue-1030/pullfrog-replay-cases.test.sh` は exit 0。これでリポジトリに入れる実装は 629 行になり、今後の結果記録を足しても 800 行の PR size 上限に収まる見通しを作った。
- `bash scripts/tests/pullfrog-eval-report.test.sh` と、当時 `scripts/tests/` に置いていた replay-cases のテストはどちらも exit 0。実環境の `ZAI_API_KEY` と `OPENAI_COMPATIBLE_API_KEY` はどちらも未設定だったため、GLM judge の calibration と production 判定はまだ実行できない。
- 以前の full `mise run verify` は `.agents/skills/verify-pelway/verify-run.test.sh` だけで失敗した。切り分けでは `/tmp` が `nobody:nogroup` 所有の mode 1777 で、`dir_chain_safe` がユーザまたは root 所有を要求するため、`make_run_dir`・`locks_dir_ready` が環境起因で落ちる見込み。Issue #1030 の差分とは無関係と見ているが、push 前に user-owned `TMPDIR` を使った再検査か、別の正当な解決が要る。
- Pullfrog console の GitHub sign-in、copy repo の fork、Pullfrog GitHub App と `pelway-dev` の許可は hatai の作業待ち。実機確認表は未確認のままにし、確認前に live run・copy PR 作成・Actions 有効化は行わない。
- `/home/hatai` は sandbox で read-only、`/tmp` の所有者条件は verify の証拠検査に合わなかったため、owner が hatai で短い `/dev/shm/v1030` を TMPDIR にして `mise run verify` を実行した。exit 0、`script-test: 100 tests ok`、`Finished in 506.31s`。この通過の後に rubric と評価手順の文書を直したため、コミット前に同じ条件で verify をやり直す。
- コピー repo の ref 作成では既存コミットへ pointer を置くだけだが、その木は現在の verify の印と一致しない。`PELWAY_AGENT_SKIP_VERIFY_GATE=1` は decision-maker が明文化されていない例外なので、実行前に hatai の明示承認を求める。承認が無ければ push しない。
- judge 入力をさらに監査し、rubric の出力契約を 2 段（expected judge・match judge）として version-controlled document に明記した。分類表は週次 digest 用の出力契約を混ぜないよう分類定義と境界だけを prompt に入れ、known-miss 5 件には固定表の採点範囲を `known_miss_scope_note` として metadata に入れた。再生成後の expected prompt は合計 4,412,541 bytes、最大は pr833 の 307,056 bytes。`check-judge-inputs.py` で 35 case・一次資料 review ID・scope note・分類表の有無を通した。
- `scripts/pullfrog-eval-report` の出力は rubric に合わせ、`範囲外` の補助指摘を `out-of-scope` と表示するようにした。`bash scripts/tests/pullfrog-eval-report.test.sh` は変更後も exit 0。
- Issue の最新コメントを読み直し、23:35 JST の hatai 決定で copy repo の方針が変わったことを確認した。fork はいきなり作らず、まず hatai/Pelway 本体の 1 件で (a) 手動起動、(b) 固定 head 指定、(c) 結果が PR へ出るか console に留まるかを確かめる。本体で投稿なしに当てられるなら fork は不要、複製 PR が要るときだけ `hatai/pelway-pullfrog-eval` に逃がす。実行方法をこの決定に合わせて書き換えた。
- 最終 judgment JSON から `copy_pr` を外し、実行ごとの `target_repo`・`target_pr` を記録する形に変えた。本体の元 PR と copy repo の複製 PR のどちらでも同じ schema で監査できる。`scripts/pullfrog-eval-report` は target の欠落を拒否し、表示も `repo#PR` にした。再生成後の expected prompt は合計 4,415,201 bytes、最大は pr833 の 307,132 bytes。
- copy repo materialize の operational scriptには、`PELWAY_AGENT_SKIP_VERIFY_GATE=1` への hatai 承認を記録しない限り push しない guard を足した。承認を確認した実行だけ `PELWAY_EVAL_HATAI_APPROVED_VERIFY_SKIP=1` を付ける。

- z.ai Coding Plan の key は環境変数に無く、T3 の `request_secret` で Personal/Team Coding Plan 用 key を 2 回求めたが、どちらも `The card closed with the run` で返った。key 本体は表示していない。この経路で人から受け取れないままなので、GLM judge の calibration は未実行のままである。
- `/dev/shm/v1030` を TMPDIR にした verify は 1 回目に `pelway-agent-watch::once retryable_failure_is_kept` で `git rev-parse: exit 126` を出して失敗した。切り分け中に `/dev/shm/v1030` 自体が消え、2 回目は mise が一時パスを作れず失敗したため、TMPDIR は owner が hatai で消えない `/dev/shm` に変えてやり直す。この失敗は Issue #1030 の差分とは無関係に見えるが、成功した verify を取るまではコミットしない。


## 失敗の筋（最終）

- 失敗の筋: LLM judge の出力に fixed set に無い case、固定表と違う SHA、未知の分類・重大さ・採点区分、空の根拠、judge error が混ざると、誤った適合率・再現率が確定値に見える。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、これらの入力を拒否することと、judge error を集計に使わないことを確かめる。
- 失敗の筋: `範囲外` や補助指摘を主採点に入れると、対象版で採点できない問題が適合率・再現率を歪める。
  確かめ方: 同じテストで、`範囲外` の main 採点と対応づけ先との scoring 不一致を拒否し、`out-of-scope` の補助指摘が適合率に入らないことを確かめる。
- 失敗の筋: 同じ期待指摘への重複した Pullfrog 指摘をすべて TP にすると、再投稿の多い実行で適合率・再現率が実態より高く出る。
  確かめ方: 同じテストの `pr662-round1` で、2 件目の重複指摘が FP になり、集計行が `TP=1 FP=1 FN=1` になることを確かめる。
- 失敗の筋: 実行ごとの版の組や対象 repo/PR が欠けると、同じ評価を再現できず、本体実行と copy repo 実行を取り違える。
  確かめ方: 同じテストで、`instructions_sha`・`action_version`・`model_id`・`taxonomy_version`・`run_url`・`started_at`・`target_repo`・`target_pr` の欠落や不正を拒否し、Markdown に版の組と `repo#PR` が出ることを確かめる。
- 失敗の筋: 実機確認や judge 実行を未実施のまま結果表を埋めると、未検証の数字が CI 移行判断に残る。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` の状態表が未確認項目を未確認のまま示し、結果・推奨が未実行と書かれていることを PR レビューで読む。

## 実装者メモ（round 1）

対象 head: fab892e66cc0042187c20e7adaaec52b55450a69

1. 詰まった箇所: 手順 6: sandbox の `/tmp` 所有者では verify-run の証拠検査が落ちたため、owner が hatai で短い `/dev/shm` を TMPDIR にした。最後の full `mise run verify` は exit 0、`script-test: 100 tests ok`、`Finished in 484.70s`（log: `.eval-workspace/issue-1030/verify-final-r1-devshm-root.log`）。z.ai Coding Plan の key と Pullfrog console の実機確認は人手待ちで、judge の実実行と live replay は未実施。実装コミットの push は成功したが、`scripts/pullfrog-eval-report` が新規 executable file のため `agent-gh-resign` の `createCommitOnBranch` に載らず、署名なしのまま残った。
2. 曖昧だった文: 「既存 PR に投稿なしで当てられるなら fork は不要で本体で進める。」（Issue #1030 の 2026-12-10 23:35 JST の hatai 決定コメント）
3. 仮定と解釈: 「投稿なし」は review・comment・status を元 PR に残さず console だけで結果を読める状態と解釈した。本体実行と copy repo 実行の両方を監査できるよう、版の組とは別に `target_repo`・`target_pr` を記録する解釈を選び、`copy_pr` だけを必須にする解釈は選ばなかった。文脈継続の確認に使う 2 回目の run は集計に入れない。
4. 足りなかった情報・検証手段: z.ai Coding Plan の API key、console で固定 head を指定できるか、結果を console 内に留められるか、copy repo への ref push で verify ゲートを外す hatai 承認。
5. 改善案: `docs/dev-environment.md` の「verify ゲート」に「`PELWAY_AGENT_SKIP_VERIFY_GATE=1` の一回の使用を認める決定者と記録場所」を足す。

使ったスキル: implement-issue
