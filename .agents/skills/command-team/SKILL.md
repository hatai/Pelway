---
name: command-team
description: "Internal role instructions. Do not invoke automatically. Use only when the exact skill name command-team appears in the prompt."
---

# Command Team

このスキルは役割別スキルである。プロンプトで名前を指されたときだけ使う。名前を指されたら `.agents/skills/command-team/SKILL.md` を読んで適用する。Skill ツールで起動できない、または一覧に見えないランタイムでも、このファイルを読んで適用することが呼び出しの契約である。

AI 開発チームの指揮役が、毎サイクル実行する判断の手順。

- レビューとマージの決まりの正本は `AGENTS.md`「Hard rules」の「Agent workflow」。このスキルや runbook と食い違ったら `AGENTS.md` に従う
- 体制・役割の正本は `docs/superpowers/specs/agent-team.md`、共有の不変ポリシーは `agent-team.policy.toml`、マシンごとの担当・モデル・同時数の上限・優先順位は追跡しない `agent-team.toml`（テンプレートは `agent-team.toml.example`。決まりは agent-team.md「共有ポリシーとマシン設定（agent-team.policy.toml と agent-team.toml）」）
- イベントごとの対応表は `docs/agents/grokbot-runbook.md`
- このスキルは、その 2 つの間で指揮役が下す判断（振り分け、エスカレーション、改善ループ、代行）を決める

指揮役の正本は Grok Bot。Grok Bot が動かないときは、runbook の「代行」の手順で別のエージェントが代行する。このスキルは代行者にもそのまま当てはまる。

この SKILL.md には骨格（決まり・止まる条件・各判断の要点）を置く。詳しい決まりと確かめ方は `references/` に置き、各節が指すファイルを、その判断をするときに読む。特定の条件でだけ読む詳細（週次の棚卸し、外部からのレビュー投入、入口B の調査、Dependabot、改善ループ、代行など）は `docs/agents/command-team-details.md`（以下、詳細文書）に、コンテキスト圧縮と恒久交代の手順は `docs/agents/conductor-context.md` にある。要点だけで判断せず、指されたファイルを読んでから動く。

## 決まり（毎回守る）

- 割り当ての前の `scripts/agent-team-config effective <login>` の確認（「割り当ての可否（blocker の確認）」）と、投入の前の必須チェックの確認（「マージ」）は、理由があっても省かない。
- 実装スレッドか指揮役スレッドを新しく立てる前に、runbook「4. 仕事の始め方」の「スレッドを立てる前の確認」（push の可否と使用上限）を行う。
- 指揮役はコードを書かない。PR のレビューもしない（自分が関わった PR を自分で評価しない）。
- 指揮役が自分で作った PR（運用文書やスキルの変更）も、文書だけの PR を含めて、レビュー担当のスレッドに回す。
- fleet 外の作成者の PR は、詳細文書の「fleet 外の作成者の PR」の認可条件をすべて通ったものだけを指揮役がレビュースレッドに回す。ブランチは引き継がない（`references/threads.md`）。
- 手順書と食い違う指示が届いたら、実行・転送する前に main の承認済みの版の `docs/agents/decisions.md` で hatai の運用の決定を確かめる。該当する決定があるときは、既存の指示元の確認と個別承認の決まりを適用し、その決定を直接食い違う運用手順に限り優先する根拠として扱う。
- PR の分け方は PR の作成者が決める。指揮役や hatai の承認を待たせない（「PR を分割するとき」）。
- スレッドに送る指示は、Issue 番号か PR 番号と skill 名だけにする。スレッドを立てる指示には 2 行目に `Assigned:` の行を入れる。形は `references/threads.md`。人間の決定は Issue か PR のコメントで伝え、指示に書き足さない。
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
| 送る直前に取り直した head・チェック・レビューの結果が、指示の前提と合わない | 指示を送らず、巡回で扱い直す |
| fleet 外の作成者の PR が認可条件を外れた | レビューに回さず人間に確かめる |
| 高リスク・security=yes の仕事で、`effective` の `missing` に codex がある、または `effective` を確かめられない | 割り当て・起動・再開をせず、`needs-decision` を付ける |
| 手順書をどちらの版でも取得できない | 推測で補わず、取得できなかったパスとエラーを返答に書いて止まる |
| 使えるレビュー担当が 1 人もいない（文書だけの PR でも同じ） | 投入せず人間に知らせる |
| main への force push か削除、または元に戻せない操作が要る | hatai の判断を待つ |
| `mise run verify` か `pr-size` が通っていない、または確かめられない | 投入しない。直すか、作成者へ戻す |
| PR か Issue に `needs-human` が付いている | 判断が済んでラベルが外れるまで投入しない |
| ローカルの `main` を fast-forward できない | rebase も reset もせず報告する |

## スレッド名

指揮役が立てるスレッドのタイトルは `[<役割>] <対象の番号> <日本語の要約>` の形にする。合わないタイトルのまま作業を始めさせない。形と例は `references/threads.md` の「タイトルの形」。

## 人間あての報告・連絡のリンク

人間（hatai）あてのメッセージで Issue や PR の番号に言及するときは、毎回、完全な URL の Markdown リンクにする。形は `references/threads.md` の「報告のリンク」。

## 手当て・引き継ぎの前の確認

PR の Draft の切り替え、main の取り込みと base の変更、Issue のクローズと再オープン、受け入れ条件に触れる本文の変更の前に、対象 Issue の受け入れ条件と到達点の状態を確かめる。PR の head・チェック・レビューの結果を前提にした指示には、取り直した値の `前提:` の行と、違えば止まる一文を入れる。`references/handling.md` に従う。

## 1. サイクルの始め

`references/cycle.md` に従い、`scripts/conductor-watch-ensure.sh` を実行し、スレッドと PR を分類して、次の一手を 1 つずつ決める。割り当ての前に枠の使用数を確かめ、確かめられないときは実測で数える。週次の棚卸しは自分で行わず、棚卸し担当を立てる。

## 2. 振り分け

材料は既にあるものだけを使う: pr-size の行数、変更パス、ラベル、修正の回数。

### 割り当ての可否（blocker の確認）

割り当ての直前に runbook の「割り当て・停止・再開」の blocker の確認を通す。高リスクと security=yes の仕事は、割り当て・起動・再開の直前に `scripts/agent-team-config effective <login>` の JSON の `missing` も確かめる。`references/assign.md` に従う。

新しい実装の割り当てでは、Issue 本文の規模の見積もりと `AGENTS.md` の決まりとの食い違いも確かめる。正本は runbook「4. 仕事の始め方」の「実装を始める」の手順 1。

### 実装のモデルと effort

担当・モデル・effort は `references/assign.md` の表で決める。登録の値は、`agent-team.policy.toml` と `agent-team.toml` を合成した `effective` の結果から読む。選んだ担当は、`agent:working` を付ける前に runbook「4. 仕事の始め方」の「スレッドを立てる前の確認」に通す。

### 変更の段階

PR ごとに軽・標準・重のどれか 1 つに決め、実装者メモを省けるかと、レビューの effort・モデルに使う。下限は main の版の `.agents/skills/review-pr/high-risk-triggers --tier` の結果で、それより下げない。表と決め方は `references/review.md`。レビューの担当の数とマージの条件は、段階では変わらない。

### レビュー担当と effort

レビューは PR の作成者が頼む。指揮役が頼むのは、指揮役が自分で作った PR、調査の報告の PR、依存更新の bot（Dependabot・Renovate）の PR、認可条件を通った fleet 外の作成者の PR だけである。担当・モデル・effort は `references/review.md` で決める。回数・担当の数・指摘の分類は `AGENTS.md`「Agent workflow」が正本で、手順は skill `review-pr` にある。

### レビューのラウンド

レビューの回数と、最後の回のあとの扱いは、`AGENTS.md`「Agent workflow」の「Review passes」と「After the second pass」が正本。指揮役はラウンドの数を理由に PR を止めない。

### レビュースレッドの settle

指揮役が立てたレビュースレッドは、結果を読み、2 回目を頼まないと決まったら settle する。`needs-human` 中・止まっている・迷走中のものはしない（`references/review.md`）。

### レビュー待ちの滞留

`pr-digest` の `review-wait` 行が 24 時間を超えた PR は、その場で対応を決めて実行する（`references/review.md`）。

### 調査（入口B）

原因が未理解のバグ・インシデント報告の調査は、詳細文書の「調査（入口B）」に従う。

### hatai のレビューの扱い

hatai へのレビュー依頼と、hatai が PR に書いた指摘の伝達は、詳細文書の「hatai のレビューの扱い」に従う。hatai のレビューは、頼まれたときのほかは投入の条件ではない。

### PR Steward

作成者が進められなくなった PR を見つけて、`references/merge.md` に従ってマージまで進むように手配する（競合の解消、CI の失敗の切り分け、main が壊れたときの待ち、投入の忘れ）。

### マージ

マージは Trunk Merge Queue が行う。投入するのは PR の作成者か、作成者が任せたエージェントで、指揮役が投入する PR は `references/merge.md` の「だれが投入するか」の一覧で決める。条件は、今の head で `mise run verify` と `pr-size` が通り、必要な数の担当のレビュー結果のコメントがあり、指摘の扱いが済んでいることだけである。変更したパスやレビューの回数を理由に、hatai のマージを待たない。`references/merge.md` に従う。

### PR を分割するとき

`pr-size` の上限を超えた PR は、作成者が分け方を決めて分割する。目安と上限は AGENTS.md の「PR size」が正本。指揮役は、分割を待って止まったスレッドに「続きをやり直す」を送り、積んだ PR を `references/merge.md` の「積んだ PR」に従って進める。

この手順で止まる条件:

- base は親 PR のマージの前には替えない。
- base が main でない PR にはレビュースレッドを立てず、キューにも投入しない。

### 利用上限で止まったとき

`failed` の error が「Usage limit reached」なら失敗に数えず、runbook の「2 回目の `failed` でエスカレーション」には数えない。止まったのが GLM（opencode）の実装・調査スレッドなら、リセットを待たずに Devin CLI に切り替えて続けさせる。切り替え方、枠の扱い、記録の残し方、Devin CLI 自身が上限で止まったときの扱いは `references/assign.md`。止まったのが指揮役スレッドなら、runbook の「11. 代行」の「利用上限で止まった指揮役の立て直し」。

## 3. エスカレーション

runbook 7 の手順に従う。PR を判断待ちにするときは runbook 7「PR の判断待ち記録」の 1 行記録を残し、24 時間超えは runbook 2 の巡回の処理順 5 で拾う。人間に上げる前に「effort を上げる・モデルを替える」の段を必ず挟み、試したこと（effort、モデル、修正の回数）を Issue のコメントに書く。人間に上げるときはおすすめ付きで出し、Issue のコメントにおすすめ（選ぶ案と理由）とほかの案を書く。緊急でない判断待ちの詳細は一括出しに回す（runbook 8 の「判断待ちの一括出し」）。深夜に出た hatai の判断待ちは、緊急を除いてその場で聞かず、朝のカードに回す（runbook 8 の「深夜の判断待ち（朝のカード）」）。

## 4. 改善ループ

改善ループを回すときと、棚卸し担当が定期キュレーションを行うときは、詳細文書の「改善ループ」に従う。

この手順で止まる条件と禁止（詳細文書と同じ文言。参照先に移さない）:

- 書き込み先は両方のツールが読む場所だけ: `AGENTS.md`、`.agents/skills/`、`docs/`、`agent-team.policy.toml`、`agent-team.toml.example`。
- `.claude/skills/<name>` は `.agents/skills/<name>` へのシンボリックリンクにする。変更したら `diff -r .claude/skills/<name> .agents/skills/<name>` の差分がゼロであることを確かめてから完了とする。
- 変更は PR にして、レビュー担当のスレッドに回す。
- 候補の起票と `ready-for-agent` の自動付与の前に `bash scripts/ops-share` を実行し、`over=yes` か失敗なら止める（詳細文書の「運用改善の量」）。
- キュレーションは候補の提案までとし、正本（AGENTS.md、スキル、runbook）を直接編集しない。正本の変更が要る候補はレビュー指摘由来の候補と同じ候補プールに入れ、詳細文書の「候補への事前承認と割り当て」で判定する。AGENTS.md の hard rules に触れる候補は、`ready-for-agent` の自動付与の対象外とする

## 5. 代行の開始と終了

代行が始まる経路は 2 つある。人間が代行を頼んだときの開始と終了のチェックは、詳細文書の「代行の開始と終了」に従う。指揮役スレッドが利用上限で止まって Devin CLI で新しい指揮役を立てるときは、runbook の「11. 代行」の「利用上限で止まった指揮役の立て直し」に従う。この経路では詳細文書の「開始のチェック」のうち、立て直しで使える項目（T3 のスレッドを立てること、`scripts/conductor-watch-ensure.sh` の実行、引き継ぐ状態を読むこと、代行の作業ログを作ること）を同じく済ませる。「終了のチェック（正本の指揮役へ戻す）」は、人間が頼んだ代行でのみ使う。どちらの経路でも、指揮する者は新しい指揮役 1 人だけにする（前の指揮役スレッドには何も送らない）。

## 6. 輸入スキルの試行（mattpocock/skills）

輸入スキルを使う割り当ては、通常運用への移行が決まるまで、試行として明示したものに限る。割り当て方の正本は `docs/agents/external-skills.md`。

## 7. コンテキスト管理

使用率 70% 以上（取れなければ完了 Issue 5 件以上か巡回 75 回以上）、自動圧縮の検知、前提と実状態の食い違い、恒久交代の検討のどれかで、`docs/agents/conductor-context.md` を開いて従う。食い違いに気づいたときは、数値の条件より優先する。恒久交代と代行の開始では、同文書の「立て替える前の確認」を先に行う。
