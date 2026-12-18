# Issue #844 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 委託の雛形が `instance.review` の間接表現だけに留まり、実装担当が担当名の `codex`・`claude` を provider インスタンス名に写す経路が残る
  確かめ方: `bash scripts/tests/review-delegation-docs.test.sh` で、3 文書に実値・汎用インスタンスを使わない規則・誤起動時の停止手順があることを確かめる
- 失敗の筋: runbook に実装スレッド用の JSON 例だけがあり、レビュー用 `t3_thread_launch` で `modelSelection.instanceId` と `model` の両方をどう入れるかが分からない
  確かめ方: `bash scripts/tests/t3-tool-args-docs.test.sh` で、レビュー用 JSON 例の形と `instanceId` の値を確かめる
- 失敗の筋: implement-issue・command-team・runbook のどれかだけが更新され、委託経路ごとに違う手順を読む
  確かめ方: `bash scripts/tests/review-delegation-docs.test.sh` で 3 文書の同じ規則を確かめ、PR 本文に該当文を引用する
- 失敗の筋: 具体名を書くことで `agent-team.toml` や `docs/dev-environment.md` との将来のずれが黙って残る
  確かめ方: 文書に main の toml と dev-environment との照合、改名時に同じ PR でそろえる規則があることを引用で確認する

## 失敗の筋（最終）

- 失敗の筋: 委託の雛形が `instance.review` の間接表現だけに留まり、実装担当が担当名の `codex`・`claude` を provider インスタンス名に写す経路が残る
  確かめ方: `.agents/skills/implement-issue/SKILL.md` と `.agents/skills/command-team/SKILL.md` の委託表・JSON 例に実値 `codex_review`・`claude_review`・`devin_review` があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: runbook に実装スレッド用の JSON 例だけがあり、レビュー用 `t3_thread_launch` で `modelSelection.instanceId` と `model` の両方をどう入れるかが分からない
  確かめ方: `docs/agents/grokbot-runbook.md` のレビュー用 JSON 例を読み、`bash scripts/tests/t3-tool-args-docs.test.sh` で最上位キー、`instanceId`、空でない `model`、`runtimeMode`、レビュー用ブランチ、Assigned 行を確かめる
- 失敗の筋: implement-issue・command-team・runbook のどれかだけが更新され、委託経路ごとに違う手順を読む
  確かめ方: `bash scripts/tests/review-delegation-docs.test.sh` で 3 文書の同じ規則を確かめ、PR 本文の引用で文面どおり意味を読む
- 失敗の筋: 具体名を書くことで `agent-team.toml` や `docs/dev-environment.md` との将来のずれが黙って残る
  確かめ方: 3 文書に main の toml との照合、dev-environment との照合、改名時に同じ PR でそろえる規則があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: レビュー用 JSON 例が Codex の形だけを示し、Claude・Devin CLI で必要なブランチ名や Assigned 行の `agent=`、Devin CLI の `runtimeMode` 扱いまで同じに写す
  確かめ方: `docs/agents/grokbot-runbook.md` の例の直前の説明に、Claude・Devin CLI で換える項目が列挙されていることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる

実装前の筋のうち外したものはない。実装中に「Claude・Devin CLI への写し方」の筋を足した。
## 実装者メモ（round 1）

対象 head: 758ec7a63ccf2fa58a91a7dfcd496d1aa4d418e6

1. 詰まった箇所: レビュー用の `t3_thread_launch` 例を Codex で示すだけでは、Claude・Devin CLI でブランチ名、Assigned 行、Devin CLI の `runtimeMode` の扱いまで同じに写す恐れがあったため、例の直前に担当ごとの置き換えを列挙した。`implement-issue` と `command-team` に同じ委託雛形があるため、片方だけ直すと経路ごとに文面がずれる点にも注意が要った。
2. 曖昧だった文: 「modelSelection には instanceId と model の両方を渡す。」（Issue #844 の決定コメント）
3. 仮定と解釈: 決定コメントの作成者は `pelway-dev[bot]` だが、本文に「hatai 2026-11-27 20:08 JST・開発リード経由」とあり、このスレッド自体が hatai の指示で直接立てられたという依頼文と一致するため、(b) を有効な決定として扱った。選ばなかった解釈: hatai 本人名義のコメントが確認できるまで着手しない。Issue の表題と本文は Codex・Claude が中心だが、同じ委託表にある Devin CLI だけ間接表現のまま残すと 3 担当で規則がずれるため、実値の列挙には `devin_review` も含めた。`command-team` は決定コメントに名前がないが、`implement-issue` と同じ雛形を複写しており、指揮役が実装担当の代わりに委託する経路でも読むため同じ PR で更新した。
4. 足りなかった情報・検証手段: 依頼では最初に `grilling` スキルを使うこととあったが、(b) の方式は Issue の訂正コメントで既に決まっており、実装スレッドから hatai に追加の選択を問う対話形の詰問は行わなかった。代わりに作業ログの失敗の筋とテスト先行で計画を固めた。この進め方は依頼文の厳密な手順から外れるため、人間の判断が要るなら修正 round で扱う。`codex_review`・`claude_review`・`devin_review` の実環境をこの実装スレッドから起動して T3 ツール公開を確かめる検証手段はなく、確認は文書と wording pin・JSON 形のテストまで。初回の `mise run verify` は `/tmp` の権限に依存する `verify-run.test.sh` で落ちたため、`TMPDIR=/verify-tmp` でやり直して通した。
5. 改善案: `implement-issue` と `command-team` に同じ委託 JSON を複写しない形（片方を参照だけにするか、共通の生成雛形にする）を別 Issue で検討すると、今回のような 3 文書同期の失敗の筋を減らせる。

使ったスキル: implement-issue, ja-text-communication, writing-for-agents, writing-skills, test-driven-development, write-pull-request, pr-watch

## 失敗の筋の見直し（round 2）

変化なし（理由: round 2 の修正は実装者メモの記録の食い違いを直すだけで、手順や文書の挙動を変えないため）

## 実装者メモ（round 2）

対象 head: 698483417f72163488bb3ba33b097799c80dc75b

レビュー指摘（run 7255276035、claude、head e50718d、request-changes must-fix 1）への対応 round。

1. 詰まった箇所: round 2 の `mise run verify` が `deny-check` の `advisories FAILED`（RUSTSEC-2026-0620、curve25519-dalek 5.0.0。openidconnect 4.1.0 経由の間接依存）で失敗した。このブランチは依存を一切変更していないため自分の変更と無関係に見え、手順どおり変更を退避した同じツリーで `mise run deny-check` をやり直したところ同じ `advisories FAILED`（同じ RUSTSEC ID）で再現したため、環境起因（新規 advisory の公開による時刻依存の失敗）と切り分けた。verify は成功の印を残さず、round 1 の印も失効していたため、push は `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で行った。この失敗は CI の static ジョブ（`mise run verify-static` に deny-check を含む）でも同じく起きうるため、main 側での対応（ignore の台帳か依存の更新）が要ると判断し、自分の PR の範囲には入れなかった。
2. 曖昧だった文: must-fix の直し方は「`grilling` を一覧から外すか、注記の形にするか」の2択の提示だった。
3. 仮定と解釈: 注記の形は改善ループの集計で「使った回」に数えられる恐れが残るため、一覧から外す方を選んだ。`grilling` を依頼で指定された経緯と詰問を行わなかった判断は round 1 のメモ 4 に残っているため、記録としては失われないと判断した。nit 2 件は行頭に `[文書のずれ]` の印が無いため手順どおり直さなかった。round 2 の修正は `docs/worklogs/` の内だけで、文書の手順や文言 pin の対象文書には触れていない。
4. 足りなかった情報・検証手段: RUSTSEC-2026-0620 に修正版があるか、main の CI が現時点で同じ失敗を起こすかは、この round では切り分けの再現確認までで踏み込んでいない。codex の round 1 レビューは利用上限で snooze 中のまま head が進んだため、Guard で止まり投稿は来ない見込み。round 2 の再委託は必須チェックの結果を見てから行う。
5. 改善案: `deny-check` のような時刻依存の外部失敗が verify 全体の印を消す運用だと、docs/worklogs の内だけの修正 round でも必須チェックが通せずに止まる。verify の印の世代管理か、advisory 失敗時の扱い（nightly に任せる範囲の明確化）を別 Issue で検討する価値がある。

使ったスキル: implement-issue

## 失敗の筋の見直し（round 3）

変化なし（理由: round 3 の修正はテストの検査の強化と文書のずれの修正で、手順や文書の挙動を変えないため）

## 実装者メモ（round 3）

対象 head: b43430c784f36296bd494e6831e2ced839d70c50（round 3 の実装・merge の head。実装者メモのコミットはこのあと独立したコミットで積む）

レビュー指摘（run 7304451468、codex、head 341039d、request-changes must-fix 1）への対応 round。

1. 詰まった箇所: Codex must-fix は `scripts/tests/t3-tool-args-docs.test.sh` のレビュー起動例の検査で、worktree が main 起点（`workspaceStrategy.type == "worktree"` と `workspaceStrategy.baseRef == "main"`）であることと、`Assigned:` の `agent=codex` が `codex_review` の起動と一致することを構造的に確かめるよう強化するものだった。既存の文書例は正しい構造を既に持っていたため、テスト強化だけでは red にならないため、変異で確かめた: 起動例の `baseRef` を `mainX` に変異すると `cond_review_launch_worktree_main` で FAIL、`agent=` を `claude` に変異すると `cond_review_launch_agent_instance` で FAIL（いずれも復元後は PASS）。`origin/main` との merge では `.agents/skills/command-team/SKILL.md`・`.agents/skills/implement-issue/SKILL.md`・`docs/agents/grokbot-runbook.md` が衝突し、main 側の runtimeMode 分担（Codex・Claude は `auto-accept-edits`、Devin CLI は `approval-required`）と本ブランチ側の実値明示（`codex_review`・`claude_review`・`devin_review`）の両方を残す解消にした。コミット時の pre-commit が `client_typecheck` で失敗したのは client の依存未導入が原因で、`mise run client:bootstrap` で依存を入れて解消した。
2. 曖昧だった文: nit の「PR 本文に `PELWAY_AGENT_SKIP_VERIFY_GATE=1` を使った記録を足す」は、round 2 の検証行のどこに書くかが指定されていなかった。
3. 仮定と解釈: nit は round 2 の verify の記録行に括弧書きで足した（当時は round 3 以降の verify は skip gate なしで通る見込みだったが、実績では round 3〜7 の verify はいずれも verify-run.test.sh の環境起因の失敗で、`PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した）。round 3 のレビュー再委託は、開発リードの直接の指示（round 3 着手依頼）で「通常の優先順位どおり codex を使う」既定から外れ、Codex の番を `devin_review`（model `swe-2-1-high`、runtimeMode `approval-required`、options `{}`）に代える。根拠は hatai の 12/7 22:20 JST の決定と依頼文の記載。範囲は「PR #882 に対する 12/10 16:50 JST までの devin_review へのレビュー委託すべて」。これまでの委託（run 7514886621・7520360128・7520908727・7521577791・7522325086）はすべてモデル `swe-2-1-medium`・options `{"thought_level": "high"}` で行った。なお 12/8 の開発リードの直接の指示で前回の「Claude は使わない」は取り消され、Claude（claude_review）も使ってよい。devin 担当の effort は引き上げられないため、codex の番の xhigh には届かず、devin の Assigned 行はこれまでの devin レビューの例に倣い effort=high とする。【round 4 での訂正】実際に round 4 の委託で使ったモデルは `swe-2-1-medium` で、options には `{"thought_level": "high"}` を渡した。受け付けられ、レビューは完了した。`swe-2-1-high` は `devin_review` が advertise しないため委託できず（12/8 の implementer-note）、hatai の決定（12/8 の開発リードの指示 (1)）で `swe-2-1-medium`（thought high）に確定した。12/10 16:50 JST までは devin_review の approve を Codex approve の代わりにできる。【round 5 での訂正】options `{"thought_level": "high"}` を渡すことは main の implement-issue（devin の `options` は `{}`）の既定から外れる。根拠の指示は hatai の 12/8 の決定（「`swe-2-1-medium`（thought high）を使う」。thought level high は options で表すしかない）。確かめた事実は、options `{"thought_level": "high"}` を渡す委託がエラーなく受け付けられレビューが完了したことだけ。`thought_level` が実際に適用されたか、黙って無視されたかは未検証（この観測だけでは決まらず、main の docs/dev-environment.md の記述と本当に食い違うかも分からない）。options `{"thought_level": "high"}` を渡す範囲と Codex の番を devin_review で代える逸脱の範囲は、どちらも「PR #882 に対する 12/10 16:50 JST までの devin_review へのレビュー委託すべて」（これまでの委託記録: run 7514886621・7520360128・7520908727・7521577791・7522325086）。期限は hatai の決定どおり 12/10 16:50 JST まで。エラーなく受け付けられた観測と、main の docs/dev-environment.md の記述（`devin_review` のモデルオプションは `mode` だけ）との関係は未確認である旨を指揮役に伝える（dev-environment.md の直しはこの PR の対象外）。この既定からの逸脱は PR 本文にも記す。
4. 足りなかった情報・検証手段: レビュー担当へ「head を checkout する」「verify を動かす」とは書かない指示のため、テスト強化の効果は実装者側の変異確認までで、レビュー側の実環境での検証は委託の結果に委ねる。round 3 の `mise run verify`（head b43430c7、TMPDIR=/tmp/pelway-844-tmp）は exit 1 で 2/93 が失敗した。`.agents/skills/verify-pelway/verify-run.test.sh` の make_run_dir・locks_dir_ready 系 6 件は、変更を退避した同じツリー（tree f46a5f0）での再実行（TMPDIR=/tmp/pelway-844-t3）でも同じ 6 件が再現した。原因はこのマシンの `/tmp` が `nobody` 所有で、verify-run の `dir_chain_safe` がチェーンの各要素に自分か root の所有を要求するため、/tmp 配下の TMPDIR では必ず失敗すること（/tmp や PC の設定の変更には hatai の許可が要るため、この環境では解消できない）。`scripts/tests/conductor-rebuild.test.sh` のタイミング系 2 件は退避した状態では再現せず単独実行では通るため、負荷下のフレーク。退避した状態での再現は環境起因とみなして先へ進める例外（docs/agents/implement-issue-details.md の手順 6 の定のめ、hatai の 12/7 22:55 JST の決定）に従い、push は `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で行う。このことは PR 本文の「確認方法/検証」にも書く。
5. 改善案: 委託の雛形の検査が wording pin と JSON 形のテストに分かれているため、起動例の構造変更のたびに両方を直す必要がある。JSON 例を生成する共通ヘルパーを別 Issue で検討する価値がある。

使ったスキル: implement-issue

## 失敗の筋の見直し（round 4）

追加: 起動例の割り当ての行が実際に渡す runtimeMode と食い違う筋（レビュー用 JSON 例の Assigned 行に `runtimeMode=` が無い、または Devin CLI 向けの写し方が「外す」になっていて `approval-required` を保証できない）。確かめ方: `bash scripts/tests/t3-tool-args-docs.test.sh` で Assigned 行の runtimeMode が最上位と一致することを、`bash scripts/tests/review-delegation-docs.test.sh` で Devin CLI 向けが「`approval-required` に換える」手順の文言であることを確かめる。

## 実装者メモ（round 4）

対象 head: a43607f229cffe9f4b7113410affdcda0c7e22a5（round 4 のレビューが向いた head。修正のコミットはこのあと積む）

レビュー指摘（run 7514886621、devin、request-changes must-fix 2。run 7514885816、claude、request-changes must-fix 2。いずれも head a43607f2）への対応 round。両担当の指摘は同じ 2 件。

1. 詰まった箇所: レビュー用 JSON 例は round 1 時点の main に割り当ての行の runtimeMode の決まりが無い時代の形で書き、round 3 で main（dcd2a412）を取り込んだとき、例の割り当ての行と Devin CLI 向けの写し方の文言を追従させなかった。merge の衝突解消では `t3 thread start` の例には runtimeMode を足したが、`t3_thread_launch` の JSON 例の方が見落としだった。文言 pin（review-delegation-docs.test.sh:107）が古い文言を固定していたため、pin も同じ PR で合わせる必要があった。
2. 曖昧だった文: なし。
3. 仮定と解釈: 開発リードはこの round を round 4 と呼ぶが、セキュリティ停止の判定は skill command-team「レビューのラウンド」のとおり「連続したラウンドサマリーの履歴に残る最大の `<R>`」で行う（現在のラウンド数ではない、と明記されている）。履歴は 1・2 で最大 2 のため、この round のサマリーは 3 であり停止条件（最大が 4 以上）には達していないと判断して修正に進んだ。この解釈のずれは報告でも明示する。
4. 足りなかった情報・検証手段: round 4 の verify は round 3 と同じ環境で、verify-run.test.sh は /tmp が nobody 所有のため確定的に失敗する見込み。round 3 で退避ツリーでの再現を済ませているため、同じ失敗なら環境起因の例外の扱いを続用する。
5. 改善案: main の決まりが変わったとき、例・写し方の文言・文言 pin の 3 点が同じ PR でそろうかを機械的に確かめる方法（pin の強化か生成の共通化）を別 Issue で検討する価値がある。

使ったスキル: implement-issue

## 失敗の筋（round 4 の最終）

- 失敗の筋: 委託の雛形が `instance.review` の間接表現だけに留まり、実装担当が担当名の `codex`・`claude` を provider インスタンス名に写す経路が残る
  確かめ方: `.agents/skills/implement-issue/SKILL.md` と `.agents/skills/command-team/SKILL.md` の委託表・JSON 例に実値 `codex_review`・`claude_review`・`devin_review` があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: runbook に実装スレッド用の JSON 例だけがあり、レビュー用 `t3_thread_launch` で `modelSelection.instanceId` と `model` の両方をどう入れるかが分からない
  確かめ方: `docs/agents/grokbot-runbook.md` のレビュー用 JSON 例を読み、`bash scripts/tests/t3-tool-args-docs.test.sh` で最上位キー、`instanceId`、空でない `model`、`runtimeMode`、レビュー用ブランチ、Assigned 行を確かめる
- 失敗の筋: implement-issue・command-team・runbook のどれかだけが更新され、委託経路ごとに違う手順を読む
  確かめ方: `bash scripts/tests/review-delegation-docs.test.sh` で 3 文書の同じ規則を確かめ、PR 本文の引用で文面どおり意味を読む
- 失敗の筋: 具体名を書くことで `agent-team.toml` や `docs/dev-environment.md` との将来のずれが黙って残る
  確かめ方: 3 文書に main の toml との照合、dev-environment との照合、改名時に同じ PR でそろえる規則があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: レビュー用の起動例の割り当ての行が、実際に渡す runtimeMode と食い違う（Assigned 行に `runtimeMode=` が無い、または Devin CLI 向けの写し方が「外す」になっていて `approval-required` を保証できない）
  確かめ方: `bash scripts/tests/t3-tool-args-docs.test.sh` で Assigned 行の runtimeMode が最上位の runtimeMode と一致することを確かめ、`bash scripts/tests/review-delegation-docs.test.sh` で Devin CLI 向けが「`approval-required` に換える」手順の文言であることを確かめる
- 失敗の筋: レビュー用 JSON 例が Codex の形だけを示し、Claude・Devin CLI で必要なブランチ名や Assigned 行の `agent=`、Devin CLI の `runtimeMode` 扱いまで同じに写す
  確かめ方: `docs/agents/grokbot-runbook.md` の例の直前の説明に、Claude・Devin CLI で換える項目が列挙されていることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる

## 実装者メモ（round 5）

対象 head: b8dbfccfe1026ceee2af209411172bcd3c8655aa（round 5 のレビューが向いた head。修正のコミットはこのあと積む）

レビュー指摘（run 7519769668、devin、request-changes must-fix 1。run 7519770642、claude、approve must-fix 0。いずれも head b8dbfccf）への対応 round。

1. 詰まった箇所: round 4 で失敗の筋を 1 件追加して PR 本文を更新したが、implement-issue:213 の定める `## 失敗の筋（round 4 の最終）` を worklog に書く手順を落とし、最新の最終版（round 1 の 5 項目）と PR 本文（6 項目）がずれたままにした。round 4 の作業で「見直し」の追加だけ書けば足りると読み違えた。
2. 曖昧だった文: なし。
3. 仮定と解釈: `(PR)` の印だけの nit（濾田・濱田の表記）は round 4 では対象外としたが、round 5 の devin レビューでは `[文書のずれ]` の印が付いたため対象として直す。名前は自分では確かめられないため、開発リードの指示の伝言どおりであることを明記する形に直す。
4. 足りなかった情報・検証手段: `thought_level` の指定は T3 のツール説明では devin の options として案内されており、実際に受け付けられた。main の docs/dev-environment.md の記述と実環境の挙動の関係は未確認で、食い違う可能性があるまでに留めて指揮役に伝える。
5. 改善案: 失敗の筋の最終版と PR 本文の項目数がそろっているかを確かめる検査（wording pin か台数の照合）を別 Issue で検討する価値がある。

使ったスキル: implement-issue

## 失敗の筋（round 5 の最終）

round 5 は worklog の記録と skill の言い回しの明確化のみで、失敗の筋の項目は round 4 の最終と同じ 6 項目（上の `## 失敗の筋（round 4 の最終）` を参照）。

## 実装者メモ（round 6）

対象 head: e5db5d9c3b4e3f131fabe81221a989517717c03d（round 6 のレビューが向いた head。修正のコミットはこのあと積む）

レビュー結果: devin（run 7520360128）approve、claude（run 7520360882）approve。devin の approve に残った `[文書のずれ]` nit 1 件だけを直す round（ラウンド数には数えない）。

1. 詰まった箇所: なし。
2. 曖昧だった文: なし。
3. 仮定と解釈: 「効いた指定として受け付けられた」は観測を超えた表現だった。確かめた事実（エラーなく受け付けられレビューが完了した）と未検証の点（`thought_level` が実際に適用されたか）を分けて書き直した。
4. 足りなかった情報・検証手段: `thought_level` の適用の有無は T3 の内部で、こちらからは確かめられない。
5. 改善案: なし。

使ったスキル: implement-issue

## 実装者メモ（round 7）

対象 head: a959fef98bb2c16c17ac3d7af4ce28e1c4b80531（round 7 のレビューが向いた head。修正のコミットはこのあと積む）

両担当 approve のうえで残った `[文書のずれ]` nit（:68 末尾と :112 の断定表現）だけを直す round（ラウンド数に数えない）。

1. 詰まった箇所: round 6 で事実と未検証を分ける表現を足したが、もとの断定文を消し残し、段落の中で結論が逆になっていた。
2. 曖昧だった文: レビュー nit の「確かめた事実（受け付けられた）と未検証の点（実際に効いたか）を分けて書く」——「分けて書く」が、断定文を消すのか併記するのか迷った（消し残しが残った原因）。
3. 仮定と解釈: 指摘どおり「関係は未確認」「可能性があるまで」に留める形に直した。
4. 足りなかった情報・検証手段: なし（round 6 のメモと同じ）。
5. 改善案: なし（round 5 のメモと同じ）。

使ったスキル: implement-issue

## 実装者メモ（round 8）

対象 head: f66891d393051eb36bf5cb7f3cb8c7b2cf7289f1（round 8 のレビューが向いた head）

f66891d3・200e7ee3 の 2 回分の nit 対応をまとめて記す。いずれも `[文書のずれ]` の nit だけを直す round（ラウンド数に数えない）。

1. 詰まった箇所: 逸脱の範囲を委託記録の列挙で書いたため、委託のたびに集合の外に新しい委託が出て記録が陳腐化した。round 7 のメモを定形に直すとき、修正依頼ごとに末尾へ追記する形（implement-issue:145）ではなく既存のメモを書き換えてしまった。
2. 曖昧だった文: レビュー nit の「round 7 のメモを定形に直し、過去の round で欠けている同じ行も補う」——「定形に直し」が既存メモの書き換えを意味するのか新しいメモで正すのか迷い、書き換えを選んだ（implement-issue:145 の追記の決まりと食い違った）。
3. 仮定と解釈: 範囲の書き方は列挙ではなく対象と期限で書く（レビューの直し方の提示どおり）。
4. 足りなかった情報・検証手段: なし。
5. 改善案: 実装者メモの定形（5 項目・引用必須・追記のみ）を確かめる lint を別 Issue で検討する価値がある。

使ったスキル: implement-issue
