# 調査報告: 旧記録の割り当て行（`thread_id`・作業ブランチなし）の調査スレッドが、報告 PR の引き渡しで保留される

調査日: 2026-12-02（JST）
調査対象: Issue #710（出典: PR #697 のレビュー ID 6051719575、head `d9c0a2ae`、2026-11-25T04:07:29Z の「別 Issue」）
調査時の版: `a4d30423e1a86f8ad5813ea84204b83ba8bd3c9c`（main。調査中に `origin/main` を取り直しても同じ）
改訂: 2026-12-15（JST）。PR #974 のレビュー（委託記録 7705681014）の must-fix 2 件と `[文書のずれ]` の nit 1 件による。1 節の「重さ」を「軽い（確定）」から「不明」に変え、6 節の案 A・案 B に作業ブランチの完全一致を明記し、版を指す「HEAD」を `a4d30423` に置き換えた。
調査者: Investigation スレッド（T3 Code、opencode、`zai-coding-plan/glm-5.4`）。手順 1〜4 と報告の下書きまではスレッド `mcp:launch:ca4de5f91132441319804ff31e14f88dccf7c1bdedd5978ca402a3fadab51ff4`（実行許可待ちで中断。下書きは画面内のみで、ファイルには保存されなかった）。証拠の再確認と報告の保存は、同じ worktree で引き継いだスレッド `mcp:466b707d-99a9-4a0e-9c9d-673f9a2759c7`。

## 1. 報告の読み取り

- 期待: PR #697 の新しい記録方式（`docs/agents/command-team-details.md` の「調査の引き渡し」）より前に立った調査スレッドが正しい Draft PR（報告 PR）を返したら、指揮役がその PR を調査スレッドに結び付けてレビューへ回す。レビュー結果の指示（Draft の解除など）もそのスレッドに届く。
- 実際: 既存の割り当て行（役割 investigate）に `thread_id` と作業ブランチが無いため、結び付けが外れて、正しい Draft PR でも引き渡しで保留される。レビューに入った旧記録の報告 PR も、送り先の照合で結び付けを求められて保留される。
- 対象: Pelway の AI 開発チームの調査スレッド（skill `investigate-bug` を担うスレッド）と、指揮役の割り当ての記録の役割 investigate の行のうち、PR #697 のマージ（`ca93179e`、2026-11-25T21:24:46+09:00）より前に書かれた行。データは指揮役の作業ログ（`docs/worklogs/`）の割り当ての記録と T3 のスレッド。
- 場所: 手順書 `docs/agents/command-team-details.md` の「調査の引き渡し」（`a4d30423` では 116 行）と、`docs/agents/grokbot-runbook.md` の「調査の報告 PR の送り先」（レビュー時点の head `d9c0a2ae` では 413 行、`a4d30423` では 432〜437 行）。この報告の行番号は、版を明記したものを除き、調査時の版 `a4d30423` の位置である。実行主体はこの手順書に従う指揮役であり、判定をするコードは無い。
- 版: 導入版は PR #697 のコミット `84f4535f`・`9046f144`・`69a60247`（マージ `ca93179e`）。報告時の版はレビュー head `d9c0a2ae`（`a4d30423` の祖先）。調査時の版は `a4d30423`。
- 時刻: レビューの投稿が 2026-11-25T04:07:29Z、Issue #710 の作成が 2026-11-25T04:07:57Z。実際に保留が起きた時刻を記した一次記録は見つからなかった（4 節）。
- 頻度: 不明（実際に保留が起きた記録が一次記録に無い。確かめた範囲は 4 節）。手順書の文言上は、`thread_id` と作業ブランチを欠く行が結び付けの対象になるたびに毎回外れる（5 節）。
- 回帰か: はい。PR #697 の前の main（`452d82413c755680af5e5e52a7506b118ee42c7b`）では調査スレッドを実装スレッドの列で扱っていた（同版 `grokbot-runbook.md` 361 行「調査スレッド（ブランチが `agent/investigate-` で始まる）も `opencode` なので、上の表の実装スレッドの列で扱う。」）。レビュー ID 6051464237 も「main では `branch` の一致で送れていた経路」と書いている。
- 最後に動いた版: `452d82413c755680af5e5e52a7506b118ee42c7b`（`ca93179e` の第 1 親。PR #697 のマージ前の main）。
- 重さ: 不明（確定できない）。該当する旧記録の行が今も残っているかを確かめられていないためである。確かめられたのは、公開されている報告 PR 2 件（#601・#650）が PR #697 の前に完了していることと、限定した記録の検索（リポジトリ内の指揮役の作業ログと T3 のスレッド検索。網羅ではない）で該当が見つからないことまでで、2026-11-22 以降の割り当ての記録と `patrol-items.json` は確認できていない（4 節・7 節）。該当が無ければ影響は無い（PR #697 以降に立てた調査スレッドは起動時に `thread_id` を書く（`grokbot-runbook.md` 355 行）ため影響を受けない）。該当があれば、その調査スレッドが報告 Draft PR を返した時点で引き渡しが止まり、人間の補記が要る。これは「一部の操作が誤るが、回避策がある」の「普通」に当たる。該当の有無が確定するまで、影響度は確定しない。

## 2. 症状

PR #697 が調査の報告 PR の結び付けを「起動時に行に書いた `thread_id`」だけを根拠に決めたが、同 PR のマージ前に書かれた役割 investigate の行（`thread_id`・作業ブランチを欠く）を新しい形式に補う手順がどこにも無いため、旧記録の調査スレッドが正しい Draft PR を返しても、引き渡し（`command-team-details.md` の 116 行）と送り先の照合（`grokbot-runbook.md` の「調査の報告 PR の送り先」）の両方で保留される。

## 3. 修正済みか

該当なし（修正は見つからない）。

- `a4d30423` の `docs/agents/command-team-details.md` 102・116 行と `docs/agents/grokbot-runbook.md` 355・432〜437 行は、PR #697 が入れた要件のままで、`thread_id` を欠く行を補う（または引退させる）文言は両文書に無い（`grep` で「旧記録」「移行」などを見た。当たったのは `patrol-items.json` の移行など、別の件だけ）。
- Issue #710 は OPEN（ラベル `ready-for-agent`）。本文に `#710` を挙げる PR は #236（Dependabot）だけで、無関係（`scripts/agent-gh dev pr list --state all --search "#710 in:body"`）。open な PR・Issue を「旧割り当て」「旧記録」「移行手順」で探して、この件を扱うものは無かった。
- `ca93179e` 以降に `command-team-details.md` と `grokbot-runbook.md` を触ったコミットの題名に、この件を扱うものは無い（`git log -- <path>`。本文は読んでいない）。`a4d30423` 以降の main に両文書を触ったコミットは無い（`git fetch origin main` のあと `git log a4d30423..origin/main -- <path>` が空）。
- 過去の調査（`docs/worklogs/bugs/`）に同じ症状は無い（`agent-watch-not-running`、`orphaned-impl-threads`、`verify-flaky-script-tests`）。

## 4. 再現

実行による再現はしていない。判定をするのは手順書を読む指揮役で、手元で走らせられるコードの経路が無い。指揮役を T3 上で動かすと共有環境への送信を伴うため、しなかった。

机上の追跡（`a4d30423` の文言と、旧版の行の形式による）:

前提: 旧記録の行は `452d8241` の `command-team-details.md` 102 行「割り当ての記録の表には、役割 investigate で書く」の形式で、表の列だけを持つ。同版の `command-team-details.md` に `thread_id` の語は無い（`grep -c` が 0）。この調査スレッドが報告 Draft PR を返したとき、

1. 引き渡し: `command-team-details.md` 116 行「(1) 報告を返したスレッドの ID が、割り当ての記録の役割 investigate の行に起動時に書いた `thread_id` と同じこと」。行に `thread_id` が無いので比較が成立しない →「どちらかが外れたら書かず、レビューにも回さず、runbook の 7 のエスカレーションにする」。
2. レビュー後の指示（Draft の解除など）: `grokbot-runbook.md` 434 行「巡回記録の「割り当ての記録」から、対象 PR の番号が書かれた役割 investigate の行（…）を選び、その行の `thread_id` を候補とする。」「その行が無い（引き渡しの結び付けが済んでいない）ときは、`branch` の一致で候補を探さず、送らずに保留し、引き渡し…」。旧記録では 1 で止まるため報告 PR の番号が行に書かれない → 行が無い → 保留。

試したこと:

- 旧版と新版の文言の差を `git show 452d8241:docs/agents/command-team-details.md`、`git show 452d8241:docs/agents/grokbot-runbook.md`、`git show 9046f144 -- docs/agents/command-team-details.md` で読んだ（5 節の引用）。
- PR #697 のレビュー記録を読み、出典（レビュー ID 6051719575）を確認した。Issue #710 の本文はこの「別 Issue」の項目と同じ内容。
- 影響を受ける母集団を GitHub で数えた: head が `agent/investigate-` の PR は #601（2026-11-21T09:47:33Z 作成、2026-11-21T10:40:05Z マージ）と #650（2026-11-22T02:32:25Z 作成、2026-11-24T22:18:16Z マージ）の 2 件だけで、どちらも `ca93179e` のマージより前に完了している（`scripts/agent-gh dev pr list --state all --search "head:agent-investigate-"`）。
- リポジトリ内の指揮役の作業ログ（`docs/worklogs/*conductor*.md`）は最後が `2026-11-22-conductor-substitute-11.md` で、調査の割り当ての行は見つからなかった。
- T3 のスレッドを「[調査]」で検索した（網羅ではない）。PR #697 より前の調査スレッドは `[調査] #330 Claude レビュー環境 読むだけ`（2026-11-16、ブランチ `main`、PR なし）と `[調査] GLM利用可否の確認`（2026-11-18、ブランチ `main`、PR なし）だけで、どちらも完了済みで、報告 PR の引き渡しを待つものは無かった。

作れなかったもの: 赤になる 1 コマンド（`diagnosing-bugs` の Phase 1）。文言の presence check（`scripts/tests/takeover-worktree-docs.test.sh` の 133〜147 行など）は文言があることだけを確かめ、手順の欠落は検出できない。

候補とした原因と判定:

1. 旧記録の行を補う手順が無い → 原因の本体（5 節）。
2. 手順はあるが指揮役が読んでいない → 排除。`a4d30423` に該当する節が無い（3 節）。
3. 新規の起動でも `thread_id` が行に書かれない → 排除。`grokbot-runbook.md` 355 行に起動時の記載がある。ただし 2026-11-22 以降の指揮役の作業ログがリポジトリに無いため、実運用で守られているかは未確認。

## 5. 根本原因

トリガー: 旧記録の行で立った調査スレッドが、`ca93179e` 以降に報告 Draft PR を返す（またはその報告 PR にレビュー結果が届く）。

原因: PR #697 が、調査の報告 PR と調査スレッドの結び付けの根拠を「行に記録された `thread_id`」だけに変えた（`branch` の一致では探さない。コミット `69a60247`「bind no-pair rows to threads only by recorded ids」）。これは、フォークの PR や名前の一致で誤ったスレッドに指示を送らないための意図的な厳格化で、`command-team-details.md` 116 行と `grokbot-runbook.md` 432〜437 行に書かれている。一方で、新しい行の書き方（`command-team-details.md` 102 行、`grokbot-runbook.md` 355 行）は起動時に `thread_id` と作業ブランチを書く形だけを定めていて、`ca93179e` より前に書かれた行をどうするかを定めていない。旧版（`452d8241`）の行は表の列だけで（同版 `command-team-details.md` 102 行）、調査スレッドは実装スレッドの列で扱われていた（同版 `grokbot-runbook.md` 361 行）ため、`thread_id` を持たない。その結果、旧記録の行は 116 行の (1) が必ず外れ、434 行で行が見つからない。

経緯: レビュー ID 6051719575 はこの点を「別 Issue」（移行時の可用性）に分け、Issue #710 が立った。以後、両文書への変更は入っていない（3 節）。

根拠（一次記録からの引用）:

- `docs/agents/command-team-details.md:116`（`9046f144` で追加）: 「確かめるのは 2 つ: (1) 報告を返したスレッドの ID が、割り当ての記録の役割 investigate の行に起動時に書いた `thread_id` と同じこと。」「両方を通ったら、その行に報告 PR の番号を書く（調査 Issue なら `items` の `report_pr` にも書く）。どちらかが外れたら書かず、レビューにも回さず、runbook の 7 のエスカレーションにする。」
- `docs/agents/grokbot-runbook.md:434`: 「そのうえで、巡回記録の「割り当ての記録」から、対象 PR の番号が書かれた役割 investigate の行（`docs/agents/command-team-details.md` の「調査の引き渡し」で、照合した報告 PR の番号を、起動時に書いた調査スレッドの `thread_id` と作業ブランチに結び付けた行）を選び、その行の `thread_id` を候補とする。」「その行が無い（引き渡しの結び付けが済んでいない）ときは、`branch` の一致で候補を探さず、送らずに保留し、引き渡し…」
- `docs/agents/grokbot-runbook.md:437`: 「2 と 3 を通った候補がちょうど 1 本のときだけ送る。0 本か 2 本以上、または返答が読めず確かめられないときは、上の送り先の照合の 4 と同じく送らずに保留し、巡回記録に残す」
- `docs/agents/grokbot-runbook.md:355`: 「起動したら、割り当ての記録に役割 investigate の行を足し、起動が返した調査スレッドの `thread_id` と作業ブランチ（`--branch` の `agent/investigate-<slug>`）を書く。」「`thread_id` が書かれるまでは、引き渡しの結び付けも調査スレッドへの指示も保留にする。」
- `git show 452d8241:docs/agents/command-team-details.md` 102 行: 「割り当ての記録の表には、役割 investigate で書く」。`git show 9046f144 -- docs/agents/command-team-details.md` は、この 1 行を新しい 102 行と 116 行に置き換えている。
- `git show d9c0a2ae:docs/agents/grokbot-runbook.md` 413 行: 「1. 候補を選ぶ: 巡回記録の「割り当ての記録」から、対象 PR の番号が書かれた役割 investigate の行」（Issue #710 の「runbook 413 行」はこの行。`a4d30423` の 413 行は verdict 表の罫線で、該当する文言は同じ版の 434 行に移動している）。
- PR #697 レビュー ID 6051719575 の「別 Issue」: 「docs/agents/command-team-details.md:116 新しい記録方式より前に立った調査スレッドは、既存の割り当て行に `thread_id` と作業ブランチが無く、正しい Draft PR を返しても引き渡しで保留されます。すでにレビューに入った旧記録の報告 PR も、runbook 413 行で結び付けを求められます。起動履歴と GitHub の照合で旧記録を補う移行手順を用意してください。」

脆弱性の疑い: 原因は可用性（照合に失敗すると送らない、という安全側の動き）で、「権限の無い人が他人のデータを読める・変えられる」「認証・認可を迂回できる」「秘密が漏れる」のいずれにも触れない。疑いとして扱わない。

同じ欠陥が他の場所にあるか:

- 実装の経路（役割 implement の行）にも同種の移行の指摘があった（PR #697 のレビュー ID 6053894065「組を導入する前の記録で、旧スレッドの割り当て行が…どちらの行にも ID やリンクがない場合を考えます」）。こちらは同じ PR の中で決まりが閉じている: `a4d30423` の `grokbot-runbook.md` 171 行「行とスレッドは、記録でじかに結び付くときだけ結び付ける: 行に書かれた `thread_id`、行に書かれたスレッドへのリンク、その行の割り当ての起動で残した割り当て ID（…）をスレッド履歴と照合して見つかったスレッド、のどれかがそのスレッドを指すこと。スレッドの立った時刻と行の日時の近さでは結び付けない」。レビュー ID 6054155158 がこれを「直っている」と判定した。
- 調査の経路だけ、`thread_id` を欠く行の扱い（保留したあと人間が示したスレッドを行に補いてよいのか、補い方はどうか）が書かれていない。

## 6. 修正案

原因を取り除く最小の修正は、`thread_id` と作業ブランチを欠く役割 investigate の行の扱いを、`docs/agents/command-team-details.md` の「調査の引き渡し」に 1 項目書くこと（`grokbot-runbook.md` の「調査の報告 PR の送り先」の 1 から参照する。両方に書かない）。内容は次の 2 案のどちらかで、選択は hatai に委ねる。

- 案 A（Issue #710 の提案どおり）: 行を補う移行手順を書く。
  1. 対象は `thread_id` と作業ブランチを欠く役割 investigate の行。
  2. 補い方は 2 段で行う。第 1 段で、割り当て ID と T3 のスレッド履歴の照合、最初の指示（`Assigned: role=investigate` の行と報告の対象）で候補のスレッドを 1 本に決め、そのスレッドの作業ブランチを起動履歴などの独立した記録（起動時の `--branch`、スレッドの `branch`）から確かめて、行に `thread_id` と作業ブランチを書く。作業ブランチの根拠が得られなければ、そのスレッドは候補にしない。第 2 段で、そのスレッドの返答の `pr:` の番号の PR について、116 行の (2) の GitHub の照合（`isCrossRepository` が `false`、作成者 `app/pelway-dev`、Draft、`headRefName` が行に書いた作業ブランチと同じこと）を通ってから、行に報告 PR の番号を書く。`headRefName` はブランチ名の形式（`agent/investigate-<slug>`）だけで比べない。形式だけだと、返答が別の調査の Draft PR を指していたときに、その PR のブランチを旧行の作業ブランチとして記録できるためである。
  3. 候補が 1 本に決まらないとき（0 本・2 本以上・履歴が読めない・作業ブランチの根拠が無い）、または第 2 段の照合が外れたときは、現行どおり書かず、送らず、レビューにも回さず、runbook の 7 のエスカレーションにする。人間がスレッドを `thread_id` かリンクで示したときも、同じ 2 段（作業ブランチの完全一致を含む）を通ってから行に報告 PR の番号を書く。
- 案 B（より小さい）: 移行のための照合は書かず、「`thread_id` を欠く行には結び付けない。保留して、人間がスレッドを示したら `thread_id` と作業ブランチを行に書いて、通常の引き渡しの照合（作業ブランチの完全一致を含む）を通してから結び付ける」とだけ明記する（実装の経路の 171 行の決まりとそろえる）。

どちらの案でも守ること: `branch` の一致だけでの結び付けには戻さない（`69a60247` が除いた経路）。新しい文言には `scripts/tests/takeover-worktree-docs.test.sh` に pin（presence check）を足す。既存の pin（133〜147 行、253・257 行）は弱めない。

影響を受ける対象が今も残っているかは未確認のため（4 節・7 節）、案 B で足りるかは確定できない。確かめられた範囲（公開されている報告 PR 2 件の完了、限定した記録とスレッドの検索）では該当が見つからず、その範囲では案 B で足りる。未確認の期間に `thread_id` を欠く行が残っていて、その調査スレッドが報告 PR を返す見込みがあるなら、案 A が要る。

## 7. 未解決の問い

1. 実際に保留された旧記録の調査スレッドはあったか。リポジトリ内の一次記録（指揮役の作業ログ、GitHub の PR）と T3 のスレッドの検索（網羅ではない）には見つからなかった。指揮役が sandbox から読む補助記録（`patrol-items.json`）は、この調査では読んでいない。2026-11-22 以降の指揮役の作業ログがリポジトリに無いため、その間の割り当ての記録は確認できていない。
2. 修正は案 A か案 B か。
3. 案 A を選ぶ場合、割り当て ID の起動履歴をどこまで遡れるか（T3 のスレッド履歴の保持期間は未確認）。

## 8. 使ったスキル

`investigate-bug`、`.agents/skills/diagnosing-bugs`（試行の割り当て。9 節）、`write-pull-request`（報告 PR 作成時）、`docs/agents/start-procedure-format.md`（開始手順の様式。試行の割り当て）。`implement-issue` は 207〜215 行（`Implementer:` 行の書式）だけを読んだ。

## 9. 試行の記録（開始手順の様式・`diagnosing-bugs`）

- 起動時のリポジトリの版: `a4d30423e1a86f8ad5813ea84204b83ba8bd3c9c`（`git rev-parse HEAD`。T3 の worktree ブランチ `t3/investigate-issue-710`。報告の保存に使うブランチは `agent/investigate-legacy-assignment-rows`）。
- 読んだ skill のパス: `.agents/skills/investigate-bug/SKILL.md`、`.agents/skills/diagnosing-bugs/SKILL.md`、`.agents/skills/write-pull-request/SKILL.md`、`.agents/skills/implement-issue/SKILL.md`（207〜215 行のみ）。
- 補助文書の可読性: `docs/agents/investigate-bug-details.md`（64 行）、`docs/agents/start-procedure-format.md`（59 行）、`docs/agents/principles.md`（33 行）はいずれも読めた。`AGENTS.md` は harness の指示として読んだ。
- 様式の 3（todo に逐語コピー）: この harness に todo を置く道具が無く、worktree の外（`/tmp/opencode`）への書き込みは 1 つ目のスレッドでは `pelway-sandbox` に止められたため（`write: worktree 外への書き込みは禁止`）、返答内のチェックリストで代えた。抜け道は使っていない。手順 1〜5 に skip したステップは無い。skip できない 4 ステップ（`effective` の確認、委託記録、`Guard:`、`required-checks`）は、調査の手順 1〜5 では出てこなかった。
- `diagnosing-bugs` の Phase 1（赤になる 1 コマンド）は作れなかった（4 節）。Phase 5 は含めていない。計装は足していない（Phase 6 の後片付けの対象は無い）。
- 測定への注意: この調査は 2 つのスレッドにまたがる。1 つ目のスレッド（`mcp:launch:ca4de5f9…`、runtimeMode `auto`）は手順 5 の報告ファイルの書き込みで実行許可待ちになり、run 1 のまま中断された（2026-12-02T06:46:52Z）。2 つ目のスレッド（`mcp:466b707d…`、runtimeMode `full-access`）が 1 つ目のスレッドの記録を読んで証拠を再確認し、報告を保存した。トークン消費の測定は両方の合計で行う必要がある。
