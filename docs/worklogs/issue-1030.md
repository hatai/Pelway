# Issue #1030 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 集計スクリプトが LLM 判定の JSON を構文だけで信用し、対象外の行・重複・版情報の欠けを含んだまま適合率・再現率を出す。
  確かめ方: `scripts/tests/pullfrog-eval-report.test.sh` で、固定入力の欠けた行・重複・未知の判定を拒否し、正しい固定入力では期待どおりの件数と Markdown を出すことを確かめる。
- 失敗の筋: 評価ルーブリックが曖昧で、同じ指摘を期待指摘と誤検知のどちらに入れるかが実行ごとに変わる。
  確かめ方: `docs/research/pullfrog-replay-rubric.md` に判定単位・真値・対象クラス・重大な見落とし・版の記録の定義を置き、PR レビューで引用して確かめる。
- 失敗の筋: 実機確認の証拠を覚え書きで済ませ、console 起動・権限・文脈継続のどれをどの実行で確かめたか後から追えない。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` に、実行日時・対象 repo/PR/run URL・画面または出力の観察結果を項目ごとに記録する形を置く。

## 実装中の記録（round 1）

- 評価判定閾値は hatai の決定どおり適合率 0.80・再現率 0.70、LLM judge は GLM-5.4 fixed plan（z.ai Coding Plan）とし、同じモデル系列が判定に入る承認と、費用を API の入出力トークン数・呼び出し回数で記録する方針を評価記録に入れた。
- 当初の judge 実行路は GitHub 書き込み資格情報を持つ T3/opencode delegate を避け、z.ai OpenAI-compatible endpoint への直接呼び出し `.eval-workspace/issue-1030/zai_chat_json.py` にした。API キーは `ZAI_API_KEY` または `OPENAI_COMPATIBLE_API_KEY` からだけ読み、出力しない。
- 35 件分の expected-findings judge 入力を `.eval-workspace/issue-1030/expected-prompts/` に作った。入力は rubric・case metadata・diffstat・対象版 patch・構文抽出候補 163 件・対象版に向いた review 本文・known-miss evidence を含み、一次資料の review ID 欠落は 0 件だった。
- known-miss evidence の対応違いを直し、`#466` に security-review trial、`#705` に Issue #707 / PR #872、`#888` に Issue #890 の証拠を付けた。`#705`・`#888` は GitHub API の一次証拠から digest を作り、採点区分の結論は judge に残した。
- calibration は replay 固有境界用と reviewed classification input 用の 2 系統、judge 実行は expected/match/calibration runner・構造検査・合成器まで用意した。schema-invalid な出力は `<case>.invalid.json` に退避し、次回 skip しない。
- Pullfrog 出力側は run の `started_at` 以降に限定する collector・match prompt builder・runs template builder を用意した。z.ai harnessは mock HTTP server、合成ダミー 35 件では merge から report まで通し、`calls=70`・`input_tokens=70`・`output_tokens=70` の配線を確かめた（評価結果ではない）。
- 固定表から cases.json を作る `pullfrog-replay-cases` は一回の評価だけの operational artifact なので `.eval-workspace/issue-1030/` へ移し、リポジトリに入れる差分を 800 行以内に収める方針にした。
- 実環境の `ZAI_API_KEY` と `OPENAI_COMPATIBLE_API_KEY` は未設定で、T3 `request_secret` のカードは 2 回とも `The card closed with the run` で返った。key 本体は表示していない。GLM judge の calibration と production 判定は未実行のまま残った。
- `/tmp` の所有者条件で verify-run が落ちたため、owner が hatai の `/dev/shm` を TMPDIR にして full `mise run verify` を通した。最後は exit 0、`script-test: 100 tests ok`、`Finished in 484.70s`。`PELWAY_AGENT_SKIP_VERIFY_GATE=1` は copy repo の pointer 作成に限っても hatai の明示承認が無ければ使わない guard にした。
- rubric の judge 出力契約を expected/match の 2 段にし、分類表から週次 digest 用の出力契約を外し、known-miss 5 件に固定表の採点範囲を metadata へ入れた。`check-judge-inputs.py` で 35 case・review ID・scope note・分類表を通した。
- 23:35 JST の hatai 決定に合わせ、fork をいきなり作らず本体 1 件で手動起動・固定 head・投稿先を確かめる実行方法に変えた。本体で投稿なしに当てられるなら fork は不要、複製 PR が要るときだけ `hatai/pelway-pullfrog-eval` を使う。
- 最終 judgment JSON から `copy_pr` を外し、本体・copy の両方を監査できる `target_repo`・`target_pr` に変えた。`scripts/pullfrog-eval-report` は target の欠落を拒否し、`範囲外` の補助指摘を `out-of-scope` と表示するようにした。再生成後の expected prompt は合計 4,415,201 bytes、最大は pr833 の 307,132 bytes。
- Pullfrog console の GitHub sign-in、copy repo の fork、Pullfrog GitHub App と `pelway-dev` の許可は round 1 時点では人手待ちだったため、live run・copy PR 作成・Actions 有効化は行わなかった。

## 実装中の記録（round 2）

- round 1 の codex/claude レビューがそろい、両者が `Closes #1030` と受け入れ条件未達の不整合を must-fix に挙げた。`Part of` への変更は implement-issue の本文規則と衝突するため、Issue #1030 comment 7596080991 で hatai の判断を求め、Issue と PR に `needs-human` を付けた。判断が出るまで `Closes` と Draft 解除には触れない。
- 版検査は action `v0.1.166`・model `glm-5.4`・taxonomy `1` に固定し、target repo を `hatai/Pelway` / `hatai/pelway-pullfrog-eval`、run URL の repo 一致、run と target PR の一意性、本体実行では target PR = source PR まで検査するようにした。schema/rubric version は bool・float を拒否し、`match_expected` は key 欠落と明示的 `null` を分けた。
- 最終 JSON に case ごとの `judge_stages`（expected/match の成功・calls・input_tokens・output_tokens）を足し、合計が `judge` の利用量と一致しない入力を拒否するようにした。`.eval-workspace` の `merge-judgments.py` も同じ形を出すようにした。
- negative fixture には fixed set 外 case、版フィールドの欠落/不正、target/run の取り違え、judge stage の欠落/失敗/合計不一致を足し、各拒否で stderr の理由も照合するようにした。`bash scripts/tests/pullfrog-eval-report.test.sh` は exit 0。
- Muse の console 確認（sign-in 済み、hatai/Pelway Active/Admin、自動化 OFF、PR 専用入力なし、console-only 設定なし）を評価記録に反映し、観察を Issue #1030 comment 7596658758 に証拠として記録した。PR #117 / fixed head `fb292d7136c20f5c2eac28b5c833cbecd41743e1` の 1 件目プロンプトと判定基準を Issue #1030 comment 7595800696 に記録した。35 case の固定 head と現在 head の照合では一致が 4/35（いずれも known-miss 補助）だけで、base cases は現在 head とずれていた。
- T3/opencode delegate を judge に使う案を調べ、`approval-required` が read-only ではなく委託結果に input/output token が返らないため使えないと判断し、z.ai key が要る理由を Issue #1030 comment 7596532941 に記録した。key は未取得のまま。

## 実装中の記録（round 3）

- round 2 の codex/claude レビューは、実際にレビューした base/head の独立証跡、copy PR の対応表、重複指摘ルーブリックの矛盾、output_tokens だけの negative fixture を must-fix に挙げた。
- `reviewed_base_sha`・`reviewed_head_sha` を execution 契約に入れ、固定 case の SHA と一致しない実行を、runs と judgments が同じ誤りを転記していても拒否するようにした。copy では head、main では base の wrong-reviewed fixture を使い、両方の比較を確かめた。
- copy repo では `runs.json` の `copy_prs` を必須にし、case 集合・正の PR 番号・`execution.target_pr` の一致を検査する。本体 repo では copy map を拒否し、swapped copy PR fixture を足した。
- rubric は期待指摘の重複整理と Pullfrog 出力の重複計数を分けた。output_tokens だけの不一致を negative variant に足し、`[文書のずれ]` の 2 件（API key の受け渡し文、console-only run URL の制約）を直した。
- 10:55 JST の Muse 実機確認で、console 操作は Actions run を作れたが誤って tour プロンプトを送り、BYOK 401 で agent が起動しなかったため、評価記録の実機確認表を更新した。固定 head・投稿先・自由記述送信は未確認のまま。
- 未印の nit だった Markdown 表の `<` escaping に一度手を付けたが、implement-issue の「印のない nit は直さない」に従って round 3 の差分から外した。同じ未印 nit の worklog の読点修正も戻した。

## 実装中の記録（round 4）

- 固定評価セットの入力 JSON をやめ、`scripts/pullfrog-eval-report` が正本 `docs/research/pullfrog-shadow-operations.md` の 35 件表を直接読むようにした。fixture も同じ表から 35 case を生成する。
- `execution.output_evidence_sha256` と match 段の `output_evidence_sha256` を必須にし、runs/judgment の execution 一致だけでは検出できない、別 run の出力で作った match 判定の使い回しを拒否するようにした。
- `[文書のずれ]` として指摘された rubric の 2 文を、欠けた実行や固定版と違う reviewed SHA が 1 件でもあれば評価全体を拒否する意味にそろえた。未印 nit の `<` escaping はこの round でも直していない。

## 失敗の筋（round 1 の最終）

- 失敗の筋: LLM judge の出力に fixed set に無い case、固定表と違う SHA、未知の分類・重大さ・採点区分、空の根拠、judge error が混ざると、誤った適合率・再現率が確定値に見える。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、これらの入力を拒否することと、judge error を集計に使わないことを確かめる。
- 失敗の筋: `範囲外` や補助指摘を主採点に入れると、対象版で採点できない問題が適合率・再現率を歪める。
  確かめ方: 同じテストで、`範囲外` の main 採点と対応づけ先との scoring 不一致を拒否し、`out-of-scope` の補助指摘が適合率に入らないことを確かめる。
- 失敗の筋: 同じ期待指摘への重複した Pullfrog 指摘をすべて TP にすると、再投稿の多い実行で適合率・再現率が実態より高く出る。
  確かめ方: 同じテストの `pr662` で、2 件目の重複指摘が FP になり、集計行が `TP=1 FP=1 FN=1` になることを確かめる。
- 失敗の筋: 実行ごとの版の組や対象 repo/PR が欠けると、同じ評価を再現できず、本体実行と copy repo 実行を取り違える。
  確かめ方: 同じテストで、`instructions_sha`・`action_version`・`model_id`・`taxonomy_version`・`run_url`・`started_at`・`target_repo`・`target_pr` の欠落や不正を拒否し、Markdown に版の組と `repo#PR` が出ることを確かめる。
- 失敗の筋: 実機確認や judge 実行を未実施のまま結果表を埋めると、未検証の数字が CI 移行判断に残る。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` の状態表が未確認項目を未確認のまま示し、結果・推奨が未実行と書かれていることを PR レビューで読む。

## 失敗の筋（round 2 の最終）

round 1 の最終で挙げた筋に加え、修正後の差分では次を確かめる。

- 失敗の筋: 最終 judgment JSON の `execution` だけを転記で検査すると、別 PR・別 run・別の版で得た結果を固定版の評価として集計できる。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、runs に無い case、runs と違う execution、run・対象 PR の再利用、対象 repo と違う run URL、本体実行の target 不一致を拒否することを確かめる。
- 失敗の筋: expected/match の一方が欠けたり失敗したりしたまま合成すると、判定不能の case が空の指摘リストとして集計される。
  確かめ方: 同じテストで、case ごとの `judge_stages` の欠落・失敗・利用量合計の不一致を拒否することを確かめる。
- 失敗の筋: JSON の bool/float が版 `1` として通り、`match_expected` の key 欠落が明示的な対応なしと区別できないと、壊れた判定が正しい版の入力に見える。
  確かめ方: 同じテストで、bool/float の版と `match_expected` key の欠落を拒否することを確かめる。

## 失敗の筋（round 3 の最終）

round 2 の最終で挙げた筋に加え、修正後の差分では次を確かめる。実装前の実機記録の筋は、評価記録の台紙を子 PR へ移したため round 3 以降の先行 PR #1131 の最終版から外した。

- 失敗の筋: 実行記録に実際にレビューした base/head が無いと、runs.json と judgment が同じ誤った実行を転記していても固定版の評価として通る。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、copy 実行の wrong reviewed head と本体実行の wrong reviewed base を、runs と judgment が一致していても拒否することを確かめる。
- 失敗の筋: copy PR の対応表が無い・ずれていると、固定 SHA は正しくても別の複製 PR にレビューを当てた結果を集計できる。
  確かめ方: 同じテストで、copy mode の map 欠落・本体 mode の map・swapped copy PR assignment を拒否することを確かめる。
- 失敗の筋: 期待指摘側と Pullfrog 出力側の重複ルールが矛盾すると、同じ再投稿を 1 件にするか別件にするかが実行ごとに変わる。
  確かめ方: rubric が期待指摘の整理と出力の計数を分けていることをレビューで読み、同じテストの重複指摘が 2 件目だけ FP になることを確かめる。
- 失敗の筋: output tokens の照合に negative fixture が無いと、利用量検査の片方だけが壊れたときに退行を見逃す。
  確かめ方: 同じテストで、output tokens だけを変えた negative variant を拒否することを確かめる。

## 失敗の筋（round 4 の最終）

round 3 の最終で挙げた筋に加え、修正後の差分では次を確かめる。

- 失敗の筋: run の実行記録だけを差し替えると、古い出力で作った match 判定を新しい実行の結果として再利用できる。
  確かめ方: 同じテストで、execution と match 段の `output_evidence_sha256` が違う入力を拒否することを確かめる。
- 失敗の筋: 比較基準を正本ではない写しにすると、runs・judgment・写しが同じ間違った SHA を持ち、固定表と違う版の実行を正しい評価として集計できる。
  確かめ方: 同じテストで、正本の固定表と違う SHA を runs と judgment の両方にそろえた入力を拒否することを確かめる。

## 実装者メモ（round 1）

対象 head: fab892e66cc0042187c20e7adaaec52b55450a69

1. 詰まった箇所: 手順 6: sandbox の `/tmp` 所有者では verify-run の証拠検査が落ちたため、owner が hatai で短い `/dev/shm` を TMPDIR にした。最後の full `mise run verify` は exit 0、`script-test: 100 tests ok`、`Finished in 484.70s`（log: `.eval-workspace/issue-1030/verify-final-r1-devshm-root.log`）。z.ai Coding Plan の key と Pullfrog console の実機確認は人手待ちで、judge の実実行と live replay は未実施。実装コミットの push は成功したが、`scripts/pullfrog-eval-report` が新規 executable file のため `agent-gh-resign` の `createCommitOnBranch` に載らず、署名なしのまま残った。
2. 曖昧だった文: 「既存 PR に投稿なしで当てられるなら fork は不要で本体で進める。」（Issue #1030 の 2026-12-10 23:35 JST の hatai 決定コメント）
3. 仮定と解釈: 「投稿なし」は review・comment・status を元 PR に残さず console だけで結果を読める状態と解釈した。本体実行と copy repo 実行の両方を監査できるよう、版の組とは別に `target_repo`・`target_pr` を記録する解釈を選び、`copy_pr` だけを必須にする解釈は選ばなかった。文脈継続の確認に使う 2 回目の run は集計に入れない。
4. 足りなかった情報・検証手段: z.ai Coding Plan の API key、console で固定 head を指定できるか、結果を console 内に留められるか、copy repo への ref push で verify ゲートを外す hatai 承認。
5. 改善案: `docs/dev-environment.md` の「verify ゲート」に「`PELWAY_AGENT_SKIP_VERIFY_GATE=1` の一回の使用を認める決定者と記録場所」を足す。

使ったスキル: implement-issue

## 実装者メモ（round 2）

対象 head: 74de49e0828503ba3d27a16fae9666ee8492bc21

1. 詰まった箇所: scripts/pullfrog-eval-report: judgment の `execution` だけを検査すると転記を再確認するだけで独立した証跡にならなかったため、runs.json を必須入力にし、固定版・対象・run の一意性と転記一致を検査する形にした。negative fixture は shallow copy が valid 本体を壊して別理由で落ちたため deep copy に直した。console の観察は Issue #1030 comment 7596658758 に証拠として記録した。round 2 の full `mise run verify` は exit 0（`script-test: 100 tests ok`、`Finished in 360.92s`）、最終 `mise run pr-size` は `+793 / -0`。
2. 曖昧だった文: 「本文の「概要」の最後に `Closes #<N>` を入れる」（.agents/skills/implement-issue/SKILL.md の PR 作成手順）は、基盤だけの PR で Issue の受け入れ条件が未達のときに `Closes` と `Part of` のどちらを取るかを決めていなかった。
3. 仮定と解釈: `Closes #1030` は手順とレビュー指摘が衝突するため、Issue #1030 comment 7596080991 で hatai の判断待ちとし、本文を変えない解釈を取った。runs.json は実行時に記録する正本入力で、集計器は URL の実在を問い合わせず、対象 repo/PR/run の一意性・固定版・転記一致までを fail-closed に検査すると解釈した。
4. 足りなかった情報・検証手段: `Closes` / `Part of` の hatai 判断、z.ai API key、PR #117 console run の結果。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の PR 作成手順に「受け入れ条件を分割する基盤 PR では `Part of` を使い、どちらか迷うときは止まる」を足す。

使ったスキル: implement-issue

## 実装者メモ（round 3）

対象 head: 026509ee8e035a4bac2bad02c1db49199c1e4ad9

1. 詰まった箇所: scripts/pullfrog-eval-report: 実行証跡の independent evidence は、fixed case の再掲ではなく run の出力・log から転記する値にする必要があった。copy PR の対応表も judgment とは別に `runs.json` へ入れ、swapped assignment を拒否する形にした。round 3 の full `TMPDIR=/dev/shm mise run verify` は exit 0（`script-test: 100 tests ok`、`Finished in 487.74s`、log: `.eval-workspace/issue-1030/verify-r3-026509.log`）。`mise run pr-size` はメモ込みで +905 / -0 の見込みで上限を超えるため、push せず例外または分割の判断に回す。
2. 曖昧だった文: 「実際にレビューした base/head」が、固定評価セットの SHA の再掲なのか、run が実際に使った値なのか。
3. 仮定と解釈: run の出力・log に残る実測値と解釈し、console の出力名 `actual_base_sha`・`actual_head_sha` は `reviewed_base_sha`・`reviewed_head_sha` に転記することにした。`copy_prs` は copy PR を作った記録から `runs.json` の top-level へ転記し、集計器は GitHub を問い合わせず、固定 SHA・対応表・runs/judgment の一致までを fail-closed に検査する。期待指摘の重複は 1 件にまとめ、Pullfrog 出力の重複は別件として数える。
4. 足りなかった情報・検証手段: BYOK 再設定後の正しい自由記述 console run、z.ai API key、copy PR を実際に作ったときの対応表の実データ。
5. 改善案: `docs/agents/implement-issue-details.md` の pr-size 例外の節に、メモを承認前に含めるときの「対象 head」と tree の決め方の例を足す。

使ったスキル: implement-issue

## 実装中の記録（round 3 の分割）

- hatai の改訂 split-plan（Issue #1030 comment 7608347025）に従い、先行 PR #1131 は採点ルーブリック・集計スクリプト・そのテスト・この PR 分のメモに絞り、評価記録の台紙と時系列の完全な worklog を子 PR `agent/1030-replay-eval-record` に分けた。受け入れ条件の帰属は変えていない。
- round 3 の未 push コミットは hatai 名義だったため push gate に止められた。公開済みの head を書き換えず、remote head `0dfc76f5700f60b85cde25e60caa60093a2f45ea` から同じ tree を持つ実装コミット `13715d2684212c5cd2c2dafbe12cf72c57d6c504` を pelway-dev[bot] 名義で作り、fast-forward で push した。
- PR #1131 の split 後の full verify は 1 回目が無関係な `conductor-watch-patrol-state.test.sh` の case 10 で落ち、同じテストの単独再実行は pass、2 回目の full `TMPDIR=/dev/shm mise run verify` は exit 0（`script-test: 100 tests ok`、`Finished in 387.51s`）だった。最終 `mise run pr-size` は `+774 / -0`。
- PR #1131 の本文を更新し、round 2 の codex/claude への round summary を残し、head `5ce4588c6dbc08d138f128979db7e4ecd426bdc5` の round 3 レビューを codex（run=7609695092）と claude（run=7609695642）に委託した。子 PR は base が main になるまでレビュー委託もキュー投入もしない。

## 実装者メモ（round 3、分割後）

対象 head: 13715d2684212c5cd2c2dafbe12cf72c57d6c504

1. 詰まった箇所: round 3 の未 push コミットが hatai 名義で push gate に止められたため、remote head から同じ tree を持つ実装コミットを pelway-dev[bot] 名義で作り直した。分割後の full verify は 1 回目が無関係な conductor-watch-patrol-state の case 10 で落ち、単独再実行は pass、2 回目の `TMPDIR=/dev/shm mise run verify` は exit 0（`script-test: 100 tests ok`、`Finished in 387.51s`）。
2. 曖昧だった文: 「worklog の残り（`docs/worklogs/issue-1030.md` の経緯・実装者メモの完全版）」
3. 仮定と解釈: PR #1131 には最終的な採点基盤を説明する短い記録とこのメモを置き、round 1〜3 の時系列と詳細な経緯は子 PR の完全版に残すと解釈した。受け入れ条件の帰属は変えていない。
4. 足りなかった情報・検証手段: 親 PR のマージ後に子 PR の base を main に確認する手順、BYOK 再設定後の console run、z.ai API key。
5. 改善案: split-plan に worklog を親子へ分けるときの配置例を足す。

使ったスキル: implement-issue, diagnosing-bugs

## 実装者メモ（round 4）

対象 head: 6e921130ace1f2778e1933a41590f5ae244f2499

1. 詰まった箇所: cases JSON と正本の固定表を別入力にすると同じ写し間違いをそろえて通せたため、正本の Markdown を直接読む形に変えた。fixture が 2 case では固定表全体を確かめられないため、正本から 35 case を生成する形にした。実装コミットの full `TMPDIR=/dev/shm mise run verify` は exit 0（`script-test: 100 tests ok`、`Finished in 354.34s`、log: `.eval-workspace/issue-1030/verify-r4-implementation.log`）。push 後に実装コミットは `agent-gh-resign` で署名付き `6e921130ace1f2778e1933a41590f5ae244f2499` に付け替わり、tree は検証時と同じ `809e4c51852ca30c6d2f900e51ed95394b6c02d4` だった。
2. 曖昧だった文: 「実行の出力を識別する値」と「正本または正本から確定した版」
3. 仮定と解釈: 出力証拠は collector が保存したファイルの SHA-256 と解釈し、正本は生成 JSON ではなくリポジトリ内の Markdown 固定表そのものと解釈した。round 1・2 の最終版は行数制限内に収まったため親 PR に戻し、時系列の詳細は従来どおり子 PR の完全版に残す。
4. 足りなかった情報・検証手段: 実際の Pullfrog 出力証拠ファイルを collector がどう保存するかの live データ、BYOK 再設定後の console run、z.ai API key。
5. 改善案: implement-issue に「分割 PR で round ごとの失敗の筋を 800 行以内に残す圧縮例」を足す。

使ったスキル: implement-issue

## 実装中の記録（子 PR round 2）

- hatai の改訂2 split-plan（Issue #1030 comment 7616757019）に従い、親 PR #1131 の進んだ head `73b2c7cbbdd11245f01b65bfc5702b5e56f7392c` を merge で取り込んだ。`docs/worklogs/issue-1030.md` の競合は、子 PR の完全な時系列と親 PR の round 4 の記録の両方を残して解消した。
- 親 PR round 4 から移管された must-fix に従い、match 段へ実行識別子 `run_url` と期待指摘の正規化ハッシュ `expected_sha256` を必須化し、集計器・否定 fixture・rubric・評価記録の台紙をそろえた。

## 失敗の筋（子 PR round 2 の最終）

- 失敗の筋: 未実行の console 確認・live replay・GLM judge・CI 移行推奨を済んだ形で書くと、後続 PR の判断が捏造された数字や証拠に依存する。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` の状態表・結果・推奨が未実行の項目を未実行のまま示し、数字の入る欄が空または未記録であることを PR レビューで読む。
- 失敗の筋: console 1 件目の失敗を成功や未観察と書き分けずに残すと、固定 head・投稿先・console-only の判断を誤る。
  確かめ方: 同じファイルの実機確認表が、誤って tour プロンプトを送ったこと、BYOK 401、PR #117 への投稿 0 件、未確認の残り項目を Issue #1030 comment 7607140747 へのリンクつきで示すことを読む。
- 失敗の筋: 評価記録の台紙が PR #1131 の契約と違う項目名や版の組を求めると、live replay で集計器に入らない記録を作る。
  確かめ方: 台紙の記録項目（固定版・対象 repo/PR・実際にレビューした base/head・copy PR 対応表・judge 両段の利用量）が `docs/research/pullfrog-replay-rubric.md` と `scripts/pullfrog-eval-report` の入力名に対応することを PR レビューで読む。
- 失敗の筋: 同じ Pullfrog 出力を残す別 run に古い match 判定を付け替える、または expected 段をやり直した別の期待指摘に同じ ID で古い match を再利用すると、検出していない指摘を TP にして再現率を水増しできる。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、match 段の `run_url` が実行記録と違う入力、`expected_sha256` が正規化した期待指摘と違う入力、同じ ID を持つ別の期待指摘への付け替えを拒否することを確かめる。
- 失敗の筋: 子 PR の行数や差分を main 基準で見ると、親 PR の採点基盤まで子 PR の差分に数えて scope を誤る。
  確かめ方: `bash scripts/pr-size.sh --base origin/agent/1030-replay-eval` で親ブランチ基準の行数を確かめ、PR 本文とレビューでは base が `agent/1030-replay-eval` であることを確認する。

## 実装者メモ（子 PR round 1）

対象 head: 3a2c3b800c314844fc3bb46000b96c32f7550b59

1. 詰まった箇所: 子 PR の full `TMPDIR=/dev/shm mise run verify` は exit 0（`script-test: 100 tests ok`、`Finished in 413.27s`）。積み上げ差分の `bash scripts/pr-size.sh --base origin/agent/1030-replay-eval` は `+179 / -18`。新規ブランチには `gh-merge-base` が無く、最初の push は main 基準 `+935 / -0` で止まったため、git config を書き換えず、push するコマンドにだけ `GIT_CONFIG_PARAMETERS` で `branch.agent/1030-replay-eval-record.gh-merge-base=agent/1030-replay-eval` を渡した。
2. 曖昧だった文: 「子 PR（PR #1131 のブランチに積み上げ、`Part of #1030`）」
3. 仮定と解釈: 完全な worklog は round 1〜3 の時系列に加えて、PR #1131 側の分割後メモと子 PR の失敗の筋も残す形と解釈した。評価記録の項目は集計器の入力名 `target_repo`・`target_pr`・`reviewed_base_sha`・`reviewed_head_sha`・`copy_prs` にそろえる。
4. 足りなかった情報・検証手段: 親 PR #1131 のマージ後に GitHub の base が main へ変わるか、BYOK 再設定後の console run、z.ai API key。
5. 改善案: implement-issue の積み上げ PR の節に、新規ブランチの最初の push で `gh-merge-base` が無いときの進め方を書く。

使ったスキル: implement-issue

## 実装者メモ（子 PR round 2）

対象 head: ef86339477077f80f5ea53bd75b912f898d196ab

1. 詰まった箇所: 親 head `73b2c7cbbdd11245f01b65bfc5702b5e56f7392c` を merge で取り込むと `docs/worklogs/issue-1030.md` が競合したため、子 PR の時系列と親 PR round 4 の記録を両方残して解消した。期待指摘ハッシュは fixture 生成と集計器が同じ手順でも配列順の誤りを検出できないため、順序を変える正例を足した。full `TMPDIR=/dev/shm mise run verify` は exit 0（`script-test: 100 tests ok`、`Finished in 354.38s`、log: `.eval-workspace/issue-1030/verify-child-r2.log`）、`bash scripts/tests/pullfrog-eval-report.test.sh` は exit 0、`bash scripts/pr-size.sh --base origin/agent/1030-replay-eval` は `+208 / -12`。push には merge commit が含まれ、`agent-gh-resign` は署名付け替えを行わず、head は `ef86339477077f80f5ea53bd75b912f898d196ab` のままだった。
2. 曖昧だった文: 「match 段への実行識別子と期待指摘の正規化ハッシュ（`expected_sha256` 等）の必須化・照合」（Issue #1030 comment 7616757019 の PR #1143 の範囲）
3. 仮定と解釈: 実行識別子は `runs.json` に既にある一意の `run_url` と解釈し、GitHub Actions の rerun attempt を表す新しい識別子は足さなかった。期待指摘ハッシュは schema の 5 項目（`id`・`class`・`severity`・`scoring`・`basis`）に限定し、`id` 昇順・キー名昇順・空白なし・非 ASCII を UTF-8 のままの JSON の SHA-256 と解釈した。
4. 足りなかった情報・検証手段: collector が match judge に渡す単一の evidence file の live データ、GitHub Actions rerun attempt を実行識別子に入れるべきかを確かめる live 例、BYOK 再設定後の console run、z.ai API key。
5. 改善案: `docs/agents/implement-issue-details.md` の「積み上げ PR」に、git config を書かず `GIT_CONFIG_PARAMETERS` で `gh-merge-base` を渡すときの quoting 例を足す。

使ったスキル: implement-issue

## 実装者メモ（子 PR round 4）

対象 head: e872e169b5b5f9781a2c811e14fca81d4acf71f9

1. 詰まった箇所: 子 PR round 2 のメモでは live rerun の実例がないため run ID の変化を未確定として省略していたが、round 1 レビューで GitHub Actions の rerun には run URL と同じ識別子を使えないことが指摘された。GitHub Docs で `GITHUB_RUN_ATTEMPT` が最初の実行を 1 として再実行ごとに増えることを確認し、実行証跡と match 段の両方で必須にした。`bash scripts/tests/pullfrog-eval-report.test.sh`（終了コード 0）、`TMPDIR=/dev/shm mise run verify`（終了コード 0、`script-test: 101 tests ok`、398.06 秒、log: `.eval-workspace/issue-1030/verify-child-r4.log`）、`mise run pr-size`（終了コード 0、+276 / -19）。ブランチに merge commit が含まれるため、`agent-gh-resign` は createCommitOnBranch で表現できず、この push は署名なしのまま。
2. 曖昧だった文: 「`set_output`・Actions output・run log のどれかに JSON が残り、findings または no_findings を読めれば「console-only 完了」です。」（[実行依頼](https://github.com/hatai/Pelway/issues/1030#issuecomment-7595800696)）。出力を読めない場合に copy PR へ進んでよいかは書かれていない。round 4 のメモの初版は存在しない `docs/research/pullfrog-replay-execution-request.md` を引用元に書いていたため、子 PR round 5 の実装で公開された実行依頼へ修正した。
3. 仮定と解釈: `run_attempt` は正の整数の JSON number とし、実行証跡と match 段の両方に必須で、値の一致まで要求すると解釈した。ルーブリックの `taxonomy_version` は live replay に使う前の契約確定段階なので 1 のままとした。console output を読めない場合は copy PR へ進まず、本体 repo での replay を止める。copy PR は本体 repo での条件が揃わないときだけの代替とした。
4. 足りなかった情報・検証手段: 実際の live rerun で保存される console output、pullfrog の分類、投稿内容、copy PR の対応、`.agent-run/pullfrog/config.zai.json`、z.ai API key。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` のレビュー修正手順に、GitHub Actions の証跡を扱う変更では rerun で不変な run URL だけでなく `GITHUB_RUN_ATTEMPT` も確認対象に含める一文を足す。

使ったスキル: implement-issue, receiving-code-review, write-pull-request

## 実装者メモ（子 PR round 3）

対象 head: 7674687bab42d12facfe67e67b9a7d28914b8696

1. 詰まった箇所: 親 PR #1131 の merge commit `9a9500214a95dd8592b6e80d5fc51e09ac964a42` を含む `origin/main` を merge で取り込んだ。競合はなく、両側の変更を削らずに済んだ。取り込み後の main 基準の差分は 5 ファイル +220/-12 で、改訂2 split-plan の子分（評価記録の台紙、完全な worklog、round 4 の 1 件）だけだった。full `TMPDIR=/dev/shm mise run verify` は exit 0（`script-test: 101 tests ok`、`Finished in 406.12s`、log: `.eval-workspace/issue-1030/verify-child-main-merge.log`）、`mise run pr-size` は +220/-12。push には merge commit が含まれ、`agent-gh-resign` は署名付け替えを行わず、head は `7674687bab42d12facfe67e67b9a7d28914b8696` のままだった。
2. 曖昧だった文: 「SKIPPED を通過扱いにしないでください」（2026-12-12 の Muse 見張りジョブの継続指示）
3. 仮定と解釈: Draft 中の GitHub チェックの `skipping` は CI の合格ではなく未実行と解釈した。レビュー委託の可否は正本の helper の判断に従うが、Ready 後の実実行が済むまで GitHub 上の必須チェックが合格したとは書かない。main の取り込みは merge commit で行い、rebase しないと解釈した。
4. 足りなかった情報・検証手段: Draft のまま `pr-size` ジョブを GitHub 上で実実行する正規の方法、Ready 化の前に GitHub 上の必須チェックをそろえる方法。
5. 改善案: implement-issue の積み上げ PR の手順に、親マージ後の main 取り込みで Draft 中の `skipping` を「CI 合格」ではなく「レビュー委託可否の判断」として記録する書き方を足す。

使ったスキル: implement-issue

## 実装中の記録（子 PR round 6）

- codex round 3 のレビュー（run=7647725600）は、current head `839eadcde88fd1147046b4c25bc03828f07b29dd` に対する request-changes だった。must-fix は、停止・失敗 JSON を本体 replay の根拠から外すことと、Review mode の独立証跡を出力 JSON と同じ試行へ結び付けることの 2 件。
- console-only 完了は `findings` または `no_findings` を読めるだけにせず、JSON の `status` が `COMPLETED_CONSOLE_ONLY` で、同じ試行の Actions run/job が success で終わり、post-run hard-fail・unsubmitted review・途中停止・タイムアウトが無いことにした。`CANNOT_TARGET_FIXED_HEAD`・`CANNOT_COMPLETE_WITHOUT_POSTING`・`FAILED` の JSON は本体 replay の根拠にしない。
- Review mode の独立証跡は、GitHub Actions の再実行で同じ run URL が使われるため、出力 JSON と同じ `run_url` かつ同じ `run_attempt` の証跡に限定した。試行を特定できない証跡では本体 replay を保留する。

## 失敗の筋（子 PR round 6 の最終）

- 失敗の筋: 未実行の console 確認・live replay・GLM judge・CI 移行推奨を済んだ形で書くと、後続 PR の判断が捏造された数字や証拠に依存する。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` の状態表・結果・推奨が未実行の項目を未実行のまま示し、数字の入る欄が空または未記録であることを PR レビューで読む。
- 失敗の筋: console 1件目の失敗を成功や未観察と書き分けずに残すと、固定 head・投稿先・console-only の判断を誤る。
  確かめ方: 同じファイルの実機確認表が、誤って tour プロンプトを送ったこと、BYOK 401、PR #117 への新規投稿 0 件、agent 未起動のため console-only の可否は未確認であることを Issue #1030 comment 7607140747 へのリンクつきで示すことを読む。
- 失敗の筋: 評価記録の台紙が PR #1131 の契約と違う項目名や版の組を求めると、live replay で集計器に入らない記録を作る。
  確かめ方: 台紙の記録項目（固定版・対象 repo/PR・実際にレビューした base/head・`run_url`・`run_attempt`・copy PR 対応表・judge 両段の利用量）が `docs/research/pullfrog-replay-rubric.md` と `scripts/pullfrog-eval-report` の入力名に対応することを PR レビューで読む。
- 失敗の筋: 同じ Pullfrog 出力を残す別 run に古い match 判定を付け替える、または expected 段をやり直した別の期待指摘に同じ ID で古い match を再利用すると、検出していない指摘を TP にして再現率を水増しできる。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、match 段の `run_url` または `run_attempt` が実行記録と違う入力、`expected_sha256` が正規化した期待指摘と違う入力、同じ ID を持つ別の期待指摘への付け替えを拒否することを確かめる。
- 失敗の筋: judgments 内の execution と match が同じ attempt でも、独立した `runs.json` の実行記録が別 attempt を指すと、run 記録と最終 JSON の合成時の取り違えを見逃す。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、`valid.json` と `runs-same-output-new-attempt.json` の組合せが `execution does not match the recorded run` で拒否されることを確かめる。
- 失敗の筋: match judge が `output_evidence_sha256` を計算した証拠ファイルと別の出力を読むと、ハッシュが一致していても実際に判定した Pullfrog 出力が証跡とずれる。
  確かめ方: `docs/research/pullfrog-replay-rubric.md` の match judge の入力が、review/comment または console 出力のどちらでも `output_evidence_sha256` を計算した同じ証拠ファイルを指すことを PR レビューで読む。
- 失敗の筋: `findings` または `no_findings` を読めるだけの JSON を console-only 完了と扱うと、`CANNOT_COMPLETE_WITHOUT_POSTING` や失敗で止まった実行を正常終了と取り違え、投稿を必要とする workflow で本体 replay を始める。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` の手順 1 が、JSON の `status` が `COMPLETED_CONSOLE_ONLY` で、同じ試行の Actions run/job が success で、post-run hard-fail・unsubmitted review・途中停止・タイムアウトが無いことを要求し、停止・失敗 JSON を本体 replay の根拠から外していることを読む。
- 失敗の筋: agent が出力 JSON に書く `mode_selected` と、同じ run URL だけで結び付けた mode 証拠を使うと、GitHub Actions の再実行で初回の Review 証跡と別モードの再実行結果を合成し、Review mode の適合率・再現率に別モードの結果が混ざる。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` の手順 1 が、出力 JSON と同じ `run_url` かつ同じ `run_attempt` の `select_mode` 成功応答または切替拒否の `still in "Review"` 記録を要求し、試行を特定できない証跡や自己申告だけの場合は本体 replay を保留することを読む。
- 失敗の筋: 子 PR の行数や差分を親ブランチ基準のまま見ると、親 PR #1131 のマージ後も親側の採点基盤まで子 PR の差分に数えて scope を誤る。
  確かめ方: `mise run pr-size` で main 基準の行数を確かめ、PR 本文とレビューでは GitHub の base が `main` であることを確認する。

## 実装中の記録（子 PR round 5）

- codex round 2 のレビュー（run=7647201952）は、current head `964045ce065cb63be9c3caf4ae2dc626ba908640` に対する request-changes だった。must-fix は runs.json の独立した attempt 照合を固定する否定 fixture と、mode の独立証拠の 2 件で、match judge の入力文と存在しない引用元の nit 2 件も同時に直す。
- `valid.json` と `runs-same-output-new-attempt.json` を組み合わせ、judgments 内の execution と match が同じ attempt でも独立した run 記録が別 attempt を指す入力を `execution does not match the recorded run` で拒否する fixture を足した。直接テストは exit 0。一時写しで `EXECUTION_KEYS` から `run_attempt` を除く mutation では、既存の match 対 execution の fixture は通り、新しい fixture だけが失敗することを確かめた。
- `mode_selected` は agent が出力 JSON に書く自己申告と区別し、同じ run の `select_mode` 成功応答または切替拒否の `still in "Review"` 記録を本体 replay の必要条件にした。自己申告だけの場合は本体 replay を保留し、その時点では copy PR へ進まないことにした。
- match judge が読む入力を、出力ハッシュを計算した同じ証拠ファイル（review/comment または console 出力）にそろえた。round 4 メモの存在しない引用元は、公開された実行依頼コメントへのリンクに修正した。

## 失敗の筋（子 PR round 5 の最終）

- 失敗の筋: 未実行の console 確認・live replay・GLM judge・CI 移行推奨を済んだ形で書くと、後続 PR の判断が捏造された数字や証拠に依存する。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` の状態表・結果・推奨が未実行の項目を未実行のまま示し、数字の入る欄が空または未記録であることを PR レビューで読む。
- 失敗の筋: console 1件目の失敗を成功や未観察と書き分けずに残すと、固定 head・投稿先・console-only の判断を誤る。
  確かめ方: 同じファイルの実機確認表が、誤って tour プロンプトを送ったこと、BYOK 401、PR #117 への新規投稿 0 件、agent 未起動のため console-only の可否は未確認であることを Issue #1030 comment 7607140747 へのリンクつきで示すことを読む。
- 失敗の筋: 評価記録の台紙が PR #1131 の契約と違う項目名や版の組を求めると、live replay で集計器に入らない記録を作る。
  確かめ方: 台紙の記録項目（固定版・対象 repo/PR・実際にレビューした base/head・`run_url`・`run_attempt`・copy PR 対応表・judge 両段の利用量）が `docs/research/pullfrog-replay-rubric.md` と `scripts/pullfrog-eval-report` の入力名に対応することを PR レビューで読む。
- 失敗の筋: 同じ Pullfrog 出力を残す別 run に古い match 判定を付け替える、または expected 段をやり直した別の期待指摘に同じ ID で古い match を再利用すると、検出していない指摘を TP にして再現率を水増しできる。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、match 段の `run_url` または `run_attempt` が実行記録と違う入力、`expected_sha256` が正規化した期待指摘と違う入力、同じ ID を持つ別の期待指摘への付け替えを拒否することを確かめる。
- 失敗の筋: judgments 内の execution と match が同じ attempt でも、独立した `runs.json` の実行記録が別 attempt を指すと、run 記録と最終 JSON の合成時の取り違えを見逃す。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、`valid.json` と `runs-same-output-new-attempt.json` の組合せが `execution does not match the recorded run` で拒否されることを確かめる。
- 失敗の筋: match judge が `output_evidence_sha256` を計算した証拠ファイルと別の出力を読むと、ハッシュが一致していても実際に判定した Pullfrog 出力が証跡とずれる。
  確かめ方: `docs/research/pullfrog-replay-rubric.md` の match judge の入力が、review/comment または console 出力のどちらでも `output_evidence_sha256` を計算した同じ証拠ファイルを指すことを PR レビューで読む。
- 失敗の筋: agent が出力 JSON に書く `mode_selected` だけを証拠にすると、standalone 実行が Review と自己申告しただけで本体 replay に進め、Review mode の適合率・再現率に別モードの結果が混ざる。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` の手順 1 が、同じ run の `select_mode` 成功応答または切替拒否の `still in "Review"` 記録を要求し、自己申告だけの場合は本体 replay を保留することを読む。
- 失敗の筋: 子 PR の行数や差分を親ブランチ基準のまま見ると、親 PR #1131 のマージ後も親側の採点基盤まで子 PR の差分に数えて scope を誤る。
  確かめ方: `mise run pr-size` で main 基準の行数を確かめ、PR 本文とレビューでは GitHub の base が `main` であることを確認する。

## 実装中の記録（子 PR round 4）

- codex round 1 のレビュー（run=7646798401）は、review request `7646798401` に対応し、current head `434a30c50654ef96ee09b6df7b419ddc3f03d872` に対する request-changes だった。must-fix は GitHub Actions rerun の attempt、本体 replay に進む条件、main 基準へそろえる最終版の失敗の筋の 3 件で、console-only の観察値を足す nit も同時に直す。
- match 段と実行証跡の両方に正の整数 `run_attempt` を必須化し、`run_url`・`run_attempt`・`output_evidence_sha256`・`expected_sha256` を照合する形へそろえた。同じ URL・同じ出力・別 attempt の否定 fixture を追加し、実装前の直接テストでは意図どおり失敗することを確かめた。
- 本体で replay する条件を実行依頼の判定基準 2・3・5 にそろえ、固定 base/head の両方、読める console 出力、外部投稿なし、`mode_selected` が Review であることを必要条件にした。live replay は PR #1143 の main マージ後に開始する条件も台紙に記した。
- PR #117 への新規投稿 0 件は観察値として残しつつ、agent 未起動のため console-only 完了の証拠にはしない形へ実機確認表を直した。

## 失敗の筋（子 PR round 4 の最終）

- 失敗の筋: 未実行の console 確認・live replay・GLM judge・CI 移行推奨を済んだ形で書くと、後続 PR の判断が捏造された数字や証拠に依存する。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` の状態表・結果・推奨が未実行の項目を未実行のまま示し、数字の入る欄が空または未記録であることを PR レビューで読む。
- 失敗の筋: console 1 件目の失敗を成功や未観察と書き分けずに残すと、固定 head・投稿先・console-only の判断を誤る。
  確かめ方: 同じファイルの実機確認表が、誤って tour プロンプトを送ったこと、BYOK 401、PR #117 への新規投稿 0 件、agent 未起動のため console-only の可否は未確認であることを Issue #1030 comment 7607140747 へのリンクつきで示すことを読む。
- 失敗の筋: 評価記録の台紙が PR #1131 の契約と違う項目名や版の組を求めると、live replay で集計器に入らない記録を作る。
  確かめ方: 台紙の記録項目（固定版・対象 repo/PR・実際にレビューした base/head・`run_url`・`run_attempt`・copy PR 対応表・judge 両段の利用量）が `docs/research/pullfrog-replay-rubric.md` と `scripts/pullfrog-eval-report` の入力名に対応することを PR レビューで読む。
- 失敗の筋: 同じ Pullfrog 出力を残す別 run に古い match 判定を付け替える、または expected 段をやり直した別の期待指摘に同じ ID で古い match を再利用すると、検出していない指摘を TP にして再現率を水増しできる。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、match 段の `run_url` が実行記録と違う入力、`expected_sha256` が正規化した期待指摘と違う入力、同じ ID を持つ別の期待指摘への付け替えを拒否することを確かめる。
- 失敗の筋: GitHub Actions の再実行では run URL と run ID が変わらず `run_attempt` だけが進むため、同じ出力を残す再実行に前回 attempt の match 判定を付け替えると、実際に判定していない実行を集計できる。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、同じ URL・同じ出力・別 attempt の入力が `judge_stages.match.run_attempt must match execution.run_attempt` で拒否されることを確かめる。
- 失敗の筋: standalone mode の console-only 実行を Review mode の実機確認と混同すると、本体 replay の可否を誤り、Review mode の適合率・再現率に別モードの結果が混ざる。
  確かめ方: `docs/research/pullfrog-replay-evaluation.md` の手順 1 が、固定 base/head の両方、読める console 出力、外部投稿なし、`mode_selected` が Review であることを本体 replay の必要条件にし、live replay を PR #1143 の main マージ後に限定していることを読む。
- 失敗の筋: 子 PR の行数や差分を親ブランチ基準のまま見ると、親 PR #1131 のマージ後も親側の採点基盤まで子 PR の差分に数えて scope を誤る。
  確かめ方: `mise run pr-size` で main 基準の行数を確かめ、PR 本文とレビューでは GitHub の base が `main` であることを確認する。

## 実装者メモ（子 PR round 5）

対象 head: d3ecbebb2d0c69a947bae3353f52e1f866dc44c2

1. 詰まった箇所: `scripts/tests/pullfrog-eval-report.test.sh` の既存 fixture は judgments と runs.json の両方を attempt 2 にし match だけを 1 に残していたため、`EXECUTION_KEYS` から `run_attempt` を除いても拒否自体は起き、テストは通ってしまった。一時写しで `run_attempt` を除く変更を試してこの穴を再現し、新しい fixture だけが失敗することを確かめた。`bash scripts/tests/pullfrog-eval-report.test.sh`（終了コード 0）、`TMPDIR=/dev/shm mise run verify`（終了コード 0、`script-test: 101 tests ok`、345.30 秒、log: `.eval-workspace/issue-1030/verify-child-r5.log`）、`mise run pr-size`（終了コード 0、+322 / -19）。round 2 の委託記録コメント `7647201952` は `[review-request] head: <SHA> to: <担当>` の形ではなく、監査上の委託記録としては不正だったため、そのレビューは未結合の request-changes として処理し、round 3 では正しい形の記録を残す。ブランチに merge commit が含まれるため、この push も署名なしのまま。
2. 曖昧だった文: 「mode_selected: the Pullfrog mode you selected, or null」（[実行依頼](https://github.com/hatai/Pelway/issues/1030#issuecomment-7595800696)）。agent が選んだモードの自己申告なのか、実行側が適用を確認したモードなのかは書かれていない。
3. 仮定と解釈: `mode_selected` は自己申告と解釈し、独立証拠には同じ run の `select_mode` 成功応答か切替拒否の `still in "Review"` 記録を使うと決めた。自己申告だけなら copy PR に進まず本体 replay を保留し、Review mode でないことが独立証拠で確かめられたときだけ copy PR に進むと解釈した。
4. 足りなかった情報・検証手段: Pullfrog console が同じ run の `select_mode` ツール応答をどこまで保存するか、切替拒否を発生させずに適用中の mode を外部から確認する方法、BYOK 再設定後の実 run。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「委託記録」に、コメント ID を `run=` に使う前に 1 行目が `[review-request] head: <SHA> to: <担当>` であることを読み返す一文を足す。

使ったスキル: implement-issue, receiving-code-review, write-pull-request

## 実装者メモ（子 PR round 6）

対象 head: 0348b8fd653792c3b87bee9700ea6f789258ff6b
1. 詰まった箇所: `docs/research/pullfrog-replay-evaluation.md`: `findings` / `no_findings` を読めるだけでは停止 JSON と正常終了を区別できず、GitHub Actions の再実行では run URL だけでは試行を区別できなかった。`bash scripts/tests/pullfrog-eval-report.test.sh`（終了コード 0）、`TMPDIR=/dev/shm mise run verify`（終了コード 0、`script-test: 101 tests ok`、446.30 秒、log: `.eval-workspace/issue-1030/verify-child-r6.log`）、`mise run pr-size`（終了コード 0、+361 / -19）。初回の実装コミットを素の `git commit` で作ってしまったため、push 前に `scripts/agent-gh dev git commit --amend --no-edit` で同じ tree のコミットを作り直した。push 後の実装 head は `0348b8fd653792c3b87bee9700ea6f789258ff6b` で、merge commit を含むため署名なしのまま。
2. 曖昧だった文: 「`set_output`・Actions output・run log のどれかに JSON が残り、findings または no_findings を読めれば「console-only 完了」です。」（Issue #1030 の実行依頼「成功/失敗の判定基準」）
3. 仮定と解釈: `COMPLETED_CONSOLE_ONLY` も agent の出力ではあるが、完了の主張として必要な最低条件と解釈し、同じ試行の Actions run/job の success と、post-run hard-fail・unsubmitted review・途中停止・タイムアウトが無いことを独立した正常終了の裏付けにした。mode の独立証跡は同じ `run_url` かつ同じ `run_attempt` に限定し、試行を特定できないときは copy PR に進まず本体 replay を保留すると解釈した。
4. 足りなかった情報・検証手段: Pullfrog console が `select_mode` 応答・completion status・post-run error を構造化して残す実 run、同じ run の attempt 別ログを実機で見る方法、BYOK 再設定後の console run。
5. 改善案: `docs/agents/implement-issue-details.md` のレビュー修正の節に「run の証拠を結び付けるときは URL だけでなく `run_attempt` まで照合し、完了は終了ステータスと異常終了の無しで確認する」例を足す。

使ったスキル: implement-issue, receiving-code-review, write-pull-request
