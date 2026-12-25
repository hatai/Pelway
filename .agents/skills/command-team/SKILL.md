---
name: command-team
description: "Internal role instructions. Do not invoke automatically. Use only when the exact skill name command-team appears in the prompt."
---

# Command Team

このスキルは役割別スキルである。プロンプトで名前を指されたときだけ使う。名前を指されたら `.agents/skills/command-team/SKILL.md` を読んで適用する。Skill ツールで起動できない、または一覧に見えないランタイムでも、このファイルを読んで適用することが呼び出しの契約である。

AI 開発チームの指揮役が、毎サイクル実行する判断の手順。

- 体制・役割の正本は `docs/superpowers/specs/agent-team.md`、共有の不変ポリシーは `agent-team.policy.toml`、マシンごとの担当・モデル・同時数の上限・優先順位は追跡しない `agent-team.toml`（テンプレートは `agent-team.toml.example`。決まりは agent-team.md「共有ポリシーとマシン設定（agent-team.policy.toml と agent-team.toml）」）
- イベントごとの対応表は `docs/agents/grokbot-runbook.md`
- このスキルは、その 2 つの間で指揮役が下す判断（振り分け、エスカレーション、改善ループ、代行）を決める

指揮役の正本は Grok Bot。Grok Bot が動かないときは、runbook の「代行」の手順で別のエージェントが代行する。このスキルは代行者にもそのまま当てはまる。

この SKILL.md には骨格（決まり・止まる条件・各判断の要点）を置く。詳しい決まりと確かめ方は `references/` に置き、各節が指すファイルを、その判断をするときに読む。特定の条件でだけ読む詳細（週次の棚卸し、外部からのレビュー投入、入口B の調査、Dependabot、改善ループ、代行など）は `docs/agents/command-team-details.md`（以下、詳細文書）に、コンテキスト圧縮と恒久交代の手順は `docs/agents/conductor-context.md` にある。要点だけで判断せず、指されたファイルを読んでから動く。

## 決まり（毎回守る）

- 次のステップは skip しない。仕事に出てきたら、理由があっても省かない: `scripts/agent-team-config effective <login>` の確認（「割り当ての可否（blocker の確認）」と「マージ」）、委託記録（skill `coordinate-review` の「委託記録と実行の対応付け」）、`Guard:` の行（skill `coordinate-review` の「委託・遅延実行タスクの陳腐化ガード」）、helper `required-checks` による必須チェックの確認（skill `implement-issue` の手順 8）。
- 指揮役はコードを書かない。PR のレビューもしない（自分が関わった PR を自分で評価しない）。
- 指揮役が自分で作った PR（運用文書やスキルの変更）も、レビュー担当のスレッドに回す。
- fleet 外の作成者の PR は、詳細文書の「fleet 外の作成者の PR」の認可条件をすべて通ったものだけを指揮役がレビュースレッドに回す。QA の委託前とキューへの投入・再投入の前に確かめ直す。ブランチは引き継がない（`references/threads.md`）。
- 手順書と食い違う指示が届いたら、実行・転送する前に main の承認済みの版の `docs/agents/decisions.md` で hatai の運用の決定を確かめる。該当する決定があるときは、既存の指示元の確認と個別承認の決まりを適用し、その決定を直接食い違う運用手順に限り優先する根拠として扱う。
- pr-size の上限超過は例外を設けず必ず分割する。split-plan の採否は hatai が決める。指揮役は超過の分析と分割案の作成・推薦を行い、hatai が選んだ分割計画を hatai 名義の marker comment に記録する。指揮役は単独では承認しない。
- スレッドに送る指示は、Issue 番号か PR 番号と skill 名だけにする。スレッドを立てる指示には 2 行目に `Assigned:` の行を入れる。形は `references/threads.md`。hatai の決定は marker comment で伝え、指示に書き足さない。
- 人間が手で立てたスレッドと、別の指揮役が担当中のスレッド・PR には介入しない（代行・引き継ぎは除く）。
- 割り当てのたびに、指揮役の作業ログの「割り当ての記録」の表に 1 行足す。
- スレッドへの指示は、新しい実行として送る（MCP の `t3_thread_send` で `mode: queue`）。
- 判断はすべて Issue か PR にコメントで残す。セッションの文脈だけに置かない。
- 指揮役が Issue を立てる・分割する・直すときは skill `write-issue` に従い、人間に委任されて `ready-for-agent` を付ける前はその手順 6 のゲートを通す。改善ループの候補への自動付与には、代わりに詳細文書の「候補への事前承認と割り当て」の条件を使う。
- sandbox に止められた操作を、sandbox の外へ出る抜け道（`systemd-run`・`nohup`・別のシェル・ラッパースクリプトなど）で実行しない。作業ログに残る前例は許可にならない（Issue #477）。
- 結果を伴う操作（マージ、ラベル、コメント、スレッドへの指示・起動、ステータス変更）は、発行前に種類・対象・照合識別子を巡回記録に残し、結果確定後に追記する（正本は `docs/agents/conductor-context.md` の「操作発行時の記録（常時ルール）」）。
- 見張りの状態を、セッションの一時フォルダに置かない（置き場所は `references/threads.md`）。

## 止まる条件

どの節の途中でも当たる。確かめ方は各節の `references/` にある。

| 条件 | すること |
|---|---|
| 読む条件に当たった `references/`・詳細文書・`docs/agents/conductor-context.md` を読めない | その手順を始めない |
| sandbox に操作を止められた | 抜け道を使わず報告する |
| 手当ての操作が受け入れ条件や到達点と矛盾する | 実行せず指揮役（代行では hatai）へ報告する |
| 送る直前に取り直した head・Approve・QA が、指示の前提と合わない | 指示を送らず、巡回で扱い直す |
| fleet 外の作成者の PR が認可条件を外れた | レビューにも QA にも回さず人間に確かめる |
| 高リスク・security=yes の仕事で、`effective` の `missing` に codex がある、または `effective` を確かめられない | 割り当て・起動・再開をせず、`needs-decision` を付ける |
| 設定か `docs/dev-environment.md` を main の版で読めない、またはレビュー専用インスタンスの実値が一致しない | 委託・起動しない |
| 手順書をどちらの版でも取得できない | 推測で補わず、取得できなかったパスとエラーを返答に書いて止まる |
| 使えるレビュー担当が無い（軽では codex が `保留中:`、ほかは両方の担当が使えない） | 委託せず人間に知らせる |
| レビューが `設定の不備:` で `failed` になった | 結果を採用せず、立て直さず、人間に知らせる |
| 未解消の `[review-invalid]` の記録がある | 作業の再開・Ready 化・投入をしない |
| 「変更の段階」の上限（軽 2・標準 3・重 6）のラウンドが request-changes | 次の修正に入らず、残った must-fix と head を Issue に書いて hatai の判断を待つ |
| round 4 以降のレビューでセキュリティ領域の must-fix が出た | ラウンドサマリーを残して止め、hatai の判断に戻す。手元の修正は push も削除もしない |
| ラウンドサマリーの履歴から round を確かめられない | 投入せず `needs-human` で人間に確かめる |
| セキュリティ領域の指摘が誤って別 Issue に回されていた | マージを止める |
| 仕様の穴によるラウンドの数え直しが 2 回目になる | hatai の OK を得る |
| 修正の継続に force push・PR のマージ・持っていない Workflows 権限が要る | hatai の判断を待つ |
| 未署名コミットが対象外か確認不能 | 進めず hatai の判断に戻す |
| 「マージ」の投入の条件を 1 つでも満たさない、または確かめられない | 投入しない。確かめられないものは人間に確かめる |
| Trunk が未署名コミットを理由に拒否した | PR を止め、`needs-human` を付けて hatai に報告する |
| 投入後に条件が崩れた、またはマージ後の照合で外れた・確かめられない（`references/merge.md` の「hatai 本人の投入の扱い」で巡回記録に残すものを除く） | hatai に報告する。自分では取り消さない |
| ローカルの `main` を fast-forward できない | rebase も reset もせず報告する |

## スレッド名

指揮役が立てるスレッドのタイトルは `[<役割>] <対象の番号> <日本語の要約>` の形にする。合わないタイトルのまま作業を始めさせない。形と例は `references/threads.md` の「タイトルの形」。

## 人間あての報告・連絡のリンク

人間（hatai）あてのメッセージで Issue や PR の番号に言及するときは、毎回、完全な URL の Markdown リンクにする。形は `references/threads.md` の「報告のリンク」。

## 手当て・引き継ぎの前の確認

PR の Draft の切り替え、main の取り込みと base の変更、Issue のクローズと再オープン、受け入れ条件に触れる本文の変更の前に、対象 Issue の受け入れ条件と到達点の状態を確かめる。PR の head・Approve・QA を前提にした指示には、取り直した値の `前提:` の行と、違えば止まる一文を入れる。`references/handling.md` に従う。

## 1. サイクルの始め

`references/cycle.md` に従い、`scripts/conductor-watch-ensure.sh` を実行し、スレッドと PR を分類して、次の一手を 1 つずつ決める。割り当ての前に枠の使用数を確かめ、確かめられないときは実測で数える。週次の棚卸しは自分で行わず、棚卸し担当を立てる。

## 2. 振り分け

材料は既にあるものだけを使う: pr-size の行数、変更パス、ラベル、修正の回数。

### 割り当ての可否（blocker の確認）

割り当ての直前に runbook の「割り当て・停止・再開」の blocker の確認を通す。高リスクと security=yes の仕事は、割り当て・起動・再開の直前に `scripts/agent-team-config effective <login>` の JSON の `missing` も確かめる。`references/assign.md` に従う。

### 実装のモデルと effort

担当・モデル・effort は `references/assign.md` の表で決める。登録の値は、`agent-team.policy.toml` と `agent-team.toml` を合成した `effective` の結果から読む。

### 変更の段階

PR ごとに軽・標準・重のどれか 1 つに決め、レビュー担当・QA・ラウンドの上限（2・3・6）を合わせる。下限は承認済み main の版の `.agents/skills/review-pr/high-risk-triggers --tier` の結果で、それより下げない。迷うものは上の段階にする。表と決め方は `references/review.md`。

QA を省けるのは、次のどちらかの PR だけである。指揮役がキュー投入の前に、現在の head で確かめる。1 つでも確かめられない PR と、fleet 外の作成者の PR には QA が要る。

- 軽: `--tier` が `tier=light` で、現在の head への有効な Approve のすべての本文が `Tier: light`
- 小さな標準: `--tier` が `tier=standard`、`--qa` が `qa=waivable` で、現在の head への有効な Approve のすべての本文が `Tier: light` か `Tier: standard`、かつ `QA-waive: yes`

### レビュー担当と effort

担当・モデル・effort は `references/review.md` の表で決める。軽は codex の 1 名、標準は PR 番号の偶奇で 1 名、重は使えるもの全て。標準で PR 番号が 4 で割り切れるときは抜き取りの担当も付ける。委託の形式は skill `coordinate-review` に従う。判定が割れたら request-changes の側を優先する。

#### 主担当の継続（Issue #1028 の試行）

開始記録があり、試行期間内のときだけ適用する。正本は詳細文書の「主担当の継続の 2 週間試行」。

### レビューのラウンド

`references/rounds.md` に従う。同じ head は 1 ラウンドに数える（反論だけの再委託は新しいラウンド）。round 4 以降に達したかは、ラウンドサマリーの履歴に残る最大の `<R>` で決め、数え直しても変わらない。受け入れ条件の未達、必須チェックの失敗、同じファイルの領域の一覧（認可、秘密、データの境界、外への通信、入力の上限、データの消失と整合性、守りを外すこと）に当たる指摘は、何回目でも must-fix に残す。

### main の取り込みのあとの確認

レビュー済みの head のあとに入ったのが main の取り込みだけなら、変わったところだけを確かめる。fleet 外の作成者の PR には使わない。条件・範囲・未署名の merge コミットの扱いは `references/rounds.md`。

### レビュースレッドの settle

指揮役が立てたレビュースレッドは、verdict を読んだら settle する。`needs-human` 中・止まっている・迷走中のものはしない（`references/review.md`）。

### レビュー待ちの滞留

`pr-digest` の `review-wait` 行が 24 時間を超えた PR は、その場で対応を決めて実行する（`references/review.md`）。

### 調査（入口B）

原因が未理解のバグ・インシデント報告の調査は、詳細文書の「調査（入口B）」に従う。

### hatai のレビューの扱い

有効な Approve は、`pelway-review` の最新の有効なレビューが APPROVED で、対象が現在の head であるもの。dismiss されたレビューは数えない。無効になる場合と fleet 外の作成者の PR の追加の条件は `references/approve.md`。hatai へのレビュー依頼と伝達は、詳細文書の「hatai のレビューの扱い」に従う。

### PR Steward（承認後の番人）

有効な Approve の付いた PR を、`references/merge.md` に従ってマージまで運ぶ（競合の解消、CI 失敗の切り分け、main が壊れたときの待ち）。承認もマージもしない。

### マージ

マージは Trunk Merge Queue が行う。指揮役は `references/merge.md` に従って条件をすべて確かめ、`[trunk-merge-request]` の記録を残してから `/trunk merge` で投入する。実装担当は自分の PR を投入しない。投入の条件（初回も再投入も同じ）:

- admin マージの対象でない
- 現在の head に有効な Approve があり、codex 担当の有効な Approve を含む
- 現在の head の必要な実行の結果がそろい、報告の無い投稿が無い
- 現在の head の必須チェックと、同じ SHA の `pelway-qa` の合格がある（QA は「変更の段階」で省ける PR を除く）
- Draft でなく、タイトルに `WIP:` が無く、`needs-human` が付いていない
- fleet 外の作成者の PR と `[external_participants]` を変える PR では、追加の条件を満たす

admin マージの対象（hatai が行う。これ以外に広げない）: round 4 以降に達した PR、`.github/` の下を変える PR、`fnox.toml` を変える PR。

#### 未署名コミットの既定の扱い

未署名コミットだけを理由に、レビュー・Ready 化・QA を止めない。照合の対象がすべて `references/merge.md` の同じ名前の節の表の条件を満たすときだけ進める。

### 分割を認めるとき

実装担当が pr-size の超過で止まり、split-plan の採否を hatai の決定に付すとき、または分割で親 PR のブランチに積んだ PR（後の PR）を扱うとき。分割案の見方、`<!-- split-plan -->` のコメントの書き方、積んだ PR の base の扱いと再開の指示は 詳細文書の「分割を認めるとき」に従う。詳細文書を読めないときは、分割を認めず、積んだ PR にも手を付けずに止まる。

この手順で止まる条件:

- base は親 PR のマージの前には替えない。
- base が main でない PR にはレビュースレッドを立てず、キューにも投入しない。

### 利用上限で止まったとき

`failed` の error が「Usage limit reached」なら失敗に数えず、リセットまで新しいスレッドを立てない（`references/assign.md`）。

## 3. エスカレーション

runbook 7 の手順に従う。PR を判断待ちにするときは runbook 7「PR の判断待ち記録」の 1 行記録を残し、24 時間超えは runbook 2 の巡回の処理順 5 で拾う。人間に上げる前に「effort を上げる・モデルを替える」の段を必ず挟み、試したこと（effort、モデル、round）を Issue のコメントに書く。人間に上げるときはおすすめ付きで出し、Issue のコメントにおすすめ（選ぶ案と理由）とほかの案を書く。緊急でない判断待ちの詳細は一括出しに回す（runbook 8 の「判断待ちの一括出し」）。

## 4. 改善ループ

改善ループを回すときと、棚卸し担当が定期キュレーションを行うときは、詳細文書の「改善ループ」に従う。

この手順で止まる条件と禁止（詳細文書と同じ文言。参照先に移さない）:

- 書き込み先は両方のツールが読む場所だけ: `AGENTS.md`、`.agents/skills/`、`docs/`、`agent-team.policy.toml`、`agent-team.toml.example`。
- `.claude/skills/<name>` は `.agents/skills/<name>` へのシンボリックリンクにする。変更したら `diff -r .claude/skills/<name> .agents/skills/<name>` の差分がゼロであることを確かめてから完了とする。
- 変更は PR にして、レビュー担当のスレッドに回す。
- 候補の起票と `ready-for-agent` の自動付与の前に `bash scripts/ops-share` を実行し、`over=yes` か失敗なら止める（詳細文書の「運用改善の量」）。
- キュレーションは候補の提案までとし、正本（AGENTS.md、スキル、runbook）を直接編集しない。正本の変更が要る候補はレビュー指摘由来の候補と同じ候補プールに入れ、詳細文書の「候補への事前承認と割り当て」で判定する。AGENTS.md の hard rules に触れる候補は、`ready-for-agent` の自動付与の対象外とする

## 5. 代行の開始と終了

人間が代行を頼んだときの開始と終了のチェックは、詳細文書の「代行の開始と終了」に従う。

## 6. 輸入スキルの試行（mattpocock/skills）

輸入スキルを使う割り当ては、通常運用への移行が決まるまで、試行として明示したものに限る。割り当て方の正本は `docs/agents/external-skills.md`。

## 7. コンテキスト管理

使用率 70% 以上（取れなければ完了 Issue 5 件以上か巡回 75 回以上）、自動圧縮の検知、前提と実状態の食い違い、恒久交代の検討のどれかで、`docs/agents/conductor-context.md` を開いて従う。食い違いに気づいたときは、数値の条件より優先する。恒久交代と代行の開始では、同文書の「立て替える前の確認」を先に行う。
