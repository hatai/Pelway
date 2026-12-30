# 割り当てと実装のモデル

skill `command-team` の「割り当ての可否（blocker の確認）」「実装のモデルと effort」で、Issue を割り当てる・起動する・再開するときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。「詳細文書」は `docs/agents/command-team-details.md` を指す。止まる条件の正本は `SKILL.md` の「止まる条件」である。

## 割り当ての可否（blocker の確認）

Issue を割り当てる直前に、runbook の「割り当て・停止・再開」の blocker の確認を通す。割り当てを止める条件、Issue に残すコメント、順番を変えるとき、割り当てた後に blocker が開き直したとき、見張りに確認を組み込むときの決まりも、同じ節が正本。

高リスク（変更の段階が重になる仕事）と security=yes の仕事は、さらに必須の担当の確認を通す: 割り当て・起動・再開の直前に `scripts/agent-team-config effective <login>` を実行し、JSON の `missing` に codex があれば止める。判定は JSON の `missing`（または `developers.<login>.use` の値）で行い、標準エラーの `missing-required` の警告では確かめない（警告には local のキー名がそのまま入るため、細工したキー名が不足の印を装いうる）。`effective` の実行が失敗する（toml を取得できない・検証を通らない・出力を読めない）ときは不足なしとみなさず、確かめられるまで止める。見張りの `slots.json` の `missing` は見通し用の記録で、記録が新しくても巡回のあとに local が変わりうるため、この確認の代わりにはしない。止める理由は、`agent-team.policy.toml` の `constraints.required_agents` が、この種の仕事に codex のレビューを必須としていること。止まっているあいだの扱いは conductor-owned の決定待ちとして `needs-decision` を付け、直し方（codex を `use` に戻すか、人が担当を割り当て直す）を伝える。通常の優先順位の仕事はこの確認では止めない（Issue #804 の hatai 決定）。

## 実装のモデルと effort

下の値は現在の値で、改善ループ（手順 4）で調整する。値を変えたら、この表を直す。

条件ごとの担当は `agent-team.toml` の `[developers.<login>.priority.implement]` の対応するキーの先頭から枠の空いているものを選ぶ（優先順位・枠・登録情報は `agent-team.policy.toml` と合成した結果）。選んだ担当の provider インスタンス名・モデル・effort の option と段の一覧は `scripts/agent-team-config effective <login>` の `[agents.<担当>]` から読む（起動の形は runbook の「実装を始める」）。選んだ担当とモデルは、runbook「4. 仕事の始め方」の「スレッドを立てる前の確認」に通す。起動しない結果なら、下の表の条件で選べる次の担当で確認をやり直す（「先頭の担当」とだけある条件に次の担当は無い）。

| 条件 | 担当と effort |
|---|---|
| 定型・小規模（Issue の規模の見積もりが小、変更が文書・設定・テストだけ） | `small` の先頭の担当。effort は `effort.raise` の先頭の値 |
| 通常（仕様が固まった実装） | `normal` の先頭から枠が空いている担当。同時に空いていれば先頭を優先する。effort は `effort.raise` の先頭から 2 番目の値（`default` なら option を渡さない） |
| 曖昧で長い調査・デバッグ系の Issue | `ambiguous` の先頭の担当 |
| 「Devin CLI のハーネスごと任せる」チケット（人間が Issue で明示するか、指揮役が「実装スレッドの枠組みでは進めにくい自律作業」と判断したもの。例: 環境構築を伴う検証、複数リポジトリにまたがる調査） | `harness` の先頭の担当。その担当に `assign_label` があれば Issue に付ける |
| コア部分（`crates/pelway-contract`、承認・状態遷移・権限）、`unsafe` を含む・含みうる変更 | 選んだ担当の effort を `effort.raise` の先頭から 3 番目の値にする |
| 同じ Issue の修正の指示が 2 回を超えた（3 回目以降の修正に入る）。数えるのは、「この PR で直す」に分類した指摘と CI の失敗に基づく指示だけ（再起動による自動の再開は数えない） | `t3_thread_configure` で `effort.option` の値を `effort.raise` の順で 1 段上げる。最後の値でも直らなければ、`normal` の先頭の担当に替え、その担当の `effort.raise` の最後の値にする（すでにその担当のときは替えない）。Issue に理由をコメントする |

runbook と仕様の `round`（スレッドの実行回数）は、誤判定や再起動による再開でも増える。指揮役は `round` を目安にとどめ、effort の引き上げは上の表の「修正の指示の回数」で判断する。

## 利用上限で止まったとき

実装スレッドやレビュースレッドが理由を残さずに `failed` になったら、`t3_thread_read`（`view: activity`）で error の項目を読む。「Usage limit reached」（GLM の 5 時間あたりの上限、Devin のプランの上限など）なら、Issue の中身の失敗ではないので、runbook の「2 回目の `failed` でエスカレーション」に数えない。ここからの扱いは、止まったスレッドの担当で分ける。レビュー担当の切り替えはしない。

### GLM の実装・調査スレッドが止まったとき

リセットを待たずに、Devin CLI に切り替えて続けさせる。Devin CLI の `mode` は `smart` までとする（正本は `docs/superpowers/specs/agent-team.md` の「制約」）。切り替えは次の順で行う。

切り替えで使う値は、通常の選定の `[agents.devin].models` ではなく、次で決める（hatai の決定による指定。Issue #472）。provider インスタンスは `acpRegistry_devin`、モデルは `swe-2-high`、`mode` は `smart`。`[agents.devin]` の `models` や `effort` がこれと違っていても、切り替えではこの値を指定する。`mode` の option の名前は `scripts/agent-team-config effective <login>` の `[agents.devin]` から読む。`acpRegistry_devin` が `swe-2-high` を受け付けず設定も起動もできないときは、ほかのモデルに替えず、7 のエスカレーションで hatai に知らせる。

1. まず `t3_thread_configure` で、止まったスレッドのモデルを替える（`modelSelection` は `instanceId: acpRegistry_devin`、`model: swe-2-high`、`options` に `mode: smart`）。同じ worktree とブランチのまま、そのスレッドに「続きをやり直す」を送る
2. 1 ができないとき（同じスレッドのモデルを替えられない、替えても続かない）は、同じブランチで Devin CLI の実装スレッドを「4. 仕事の始め方」の「既存の PR ブランチを引き継ぐ」の形で立て直す（実装スレッドは、立てる前に同じ章の「スレッドを立てる前の確認」を行う）。最初の指示の `Assigned:` は `Assigned: role=implement agent=devin model=swe-2-high ...` とする（`effort` は `[agents.devin]` の `effort.raise` の先頭の値）。調査スレッド（入口B）のときは、最初の指示を「調査を始める」の形（`role=investigate agent=devin model=swe-2-high`）にして同じ引き継ぎの形で立て直し、割り当ての記録の役割 investigate の行を新しいスレッドで書き直す。「既存の PR ブランチを引き継ぐ」は PR の head の照合が要るため、立てる前に止まったスレッドの作業ツリーとブランチを確かめ、次のどれかに進める
   - PR があり、head が本体リポジトリのそのブランチのとき: そのまま「既存の PR ブランチを引き継ぐ」に進む
   - コミットされていない変更が作業ツリーに残っているとき: 新しいスレッドは別の作業ツリーで動くため、その変更は引き継げない。1 が使える限り 1 で続け、1 が使えなければ 2 を行わずに 7 のエスカレーションで hatai に知らせる
   - 成果があるとき（main より先のコミット、または push 済みの origin のブランチがある）: 指揮役が止まったスレッドの作業ツリーで、push 済みでないコミットを `git push origin HEAD:agent/<Issue番号>-<slug>`（調査は `git push origin HEAD:agent/investigate-<slug>`）で push する。送り先は、下の「ブランチ名は」の項目で特定し照合した名前にする。PR があれば「既存の PR ブランチを引き継ぐ」に進む。PR が無ければ、runbook の「割り当て・停止・再開」の手順 5 の「PR がまだ無いときも、引き継ぐ成果が残っていれば同じ節の形でその作業ブランチを引き継ぐ」に進む（PR の head の照合は対象が無いので行わず、ブランチ名の照合だけを行い、新しいスレッドが Draft PR を作る）
   - ブランチ名は、実装は `items` の `implement_thread` の組（PR 番号 `none`）の push 先か、Issue の取得コメントの `branch=` で特定する。調査は割り当ての記録の役割 investigate の行の作業ブランチで特定する（「調査を始める」で起動時に書く）。どちらも、runbook の「既存の PR ブランチを引き継ぐ」のブランチ名の照合（`agent/<Issue 番号>-` か `agent/investigate-` で始まること）を通ってからコマンドに入れる。名前を記録から特定できないときは、`t3 thread list` の `branch` で推測せず、7 のエスカレーションにする
   - 成果が無いとき（作業ツリーに変更が無く、main より先のコミットも無い）: 引き継ぐものが無いので、「実装を始める」（調査は「調査を始める」）の形で、同じブランチ名を `workspaceStrategy.branch` に指定して Devin CLI のスレッドを新しく立てる。最初の指示の `Assigned:` は上と同じ形にする。止まったスレッドの作業ツリーがそのブランチをチェックアウトしたままで立てられないときは、「既存の PR ブランチを引き継ぐ」と同じ別名 `<ブランチ>-r<N>` で立て、push 先を同じブランチに向ける
3. 切り替えた Issue に `agent:devin` を付け、`agent:working` は外さない。枠は runbook の「3. 同時数と順番待ち」の表の Devin CLI の実装の枠で数え、GLM（opencode）の枠からは外す。Issue の枠で数えていない調査スレッド（runbook の「枠の数え方」）は、対象の Issue にラベルを付けず、巡回記録の割り当て表で担当を devin に替えて数える
4. Devin CLI の枠に空きが無ければ、空くまで待つ。待っている間は 1〜3 を行わず、その Issue を順番待ちとして巡回記録に残す
5. 切り替えた事実（日時、スレッド、切り替え前後のモデル、理由）を巡回記録と割り当ての記録に残す

### Devin CLI 自体がプランの上限で止まったとき

リセット時刻まで新しいスレッドを立てるのを止め、リセット後に小さな試験のスレッドで Devin CLI が使えることを確かめてから、止まったスレッドに「続きをやり直す」を送る。GLM へ戻すのは、GLM のリセット後に小さな試験のスレッドで GLM が使えることを確かめてからにする。確かめるまでは GLM で立て直さない。

### 指揮役スレッドが止まったとき

runbook の「11. 代行」の「利用上限で止まった指揮役の立て直し」に従う。
