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

## 失敗の筋（round 1 の最終）

- 失敗の筋: LLM judge の出力に fixed set に無い case、固定表と違う SHA、未知の分類・重大さ・採点区分、空の根拠、judge error が混ざると、誤った適合率・再現率が確定値に見える。
  確かめ方: `bash scripts/tests/pullfrog-eval-report.test.sh` で、これらの入力を拒否することと、judge error を集計に使わないことを確かめる。
- 失敗の筋: `範囲外` や補助指摘を主採点に入れると、対象版で採点できない問題が適合率・再現率を歪める。
  確かめ方: 同じテストで、`範囲外` の main 採点と対応づけ先との scoring 不一致を拒否し、`out-of-scope` の補助指摘が適合率に入らないことを確かめる。
- 失敗の筋: 同じ期待指摘への重複した Pullfrog 指摘をすべて TP にすると、再投稿の多い実行で適合率・再現率が実態より高く出る。
  確かめ方: 同じテストの `pr662-round1` で、2 件目の重複指摘が FP になり、集計行が `TP=1 FP=1 FN=1` になることを確かめる。
- 失敗の筋: 実行ごとの版の組や対象 repo/PR が欠けると、同じ評価を再現できず、本体実行と copy repo 実行を取り違える。
  確かめ方: 同じテストで、`instructions_sha`・`action_version`・`model_id`・`taxonomy_version`・`run_url`・`started_at`・`target_repo`・`target_pr` の欠落や不正、を拒否し、Markdown に版の組と `repo#PR` が出ることを確かめる。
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
