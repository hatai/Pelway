# スレッドへの指示・タイトル・報告のリンク

skill `command-team` の「決まり」「スレッド名」「人間あての報告・連絡のリンク」で、スレッドを立てる・指示を送る・人間に報告するときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。「詳細文書」は `docs/agents/command-team-details.md` を指す。止まる条件の正本は `SKILL.md` の「止まる条件」である。

## スレッドに送る指示

- スレッドに送る指示は、Issue 番号か PR 番号と skill 名だけにする。hatai の決定は marker comment（split-plan は Issue のコメント）で伝え、指示の文に書き足さない。ただし、スレッドを立てる指示（と、effort やモデルを変えた後の最初の修正の指示）には、2 行目に割り当ての行を必ず入れる。PR の状態を前提にした指示には、「手当て・引き継ぎの前の確認」の「状態を前提にした指示」のとおり、`前提:` の行と、head が違えば止まる一文を入れる。

  ```
  Issue #<N> を実装する。skill implement-issue に従う。
  Assigned: role=implement agent=<opencode|devin> model=<モデル名> effort=<effort>
  ```

  実装の値は、`agent=` は担当の id、`model=` は `agent-team.toml` の `[agents.<担当>].models` のモデル、`effort=` は `[agents.<担当>].effort.raise` の段の値にする（起動時は `agent-team.policy.toml` の `effort_option` の option に effort を写す）。実装・調査の役割で読む登録情報（`models`・`effort.raise`・`instance.implement`・`instance.investigate`）と優先順位・上限は、共有ポリシーとマシン設定を合成した結果（`scripts/agent-team-config effective <login>` の出力）を正とする。

  スキル改訂の Issue（skill `improve-skills` の入口Aで起票されたもの）を割り当てるときは、1 行目を「Issue #<N> を実装する。skill implement-issue と skill improve-skills に従う。」にする。実装担当は implement-issue の手順に加えて、improve-skills の入口B以降の手順を読む（入口Bの指定は improve-skills の本文が担う）。

  ```
  PR #<M> をレビューする。skill review-pr に従う。
  Assigned: role=review agent=<codex|claude|devin> model=<モデル名> effort=<effort> runtimeMode=<auto-accept-edits|approval-required> security=yes run=<委託記録のコメント ID>
  ```

  `runtimeMode=` にはレビュースレッドに渡す runtimeMode と同じ値を書く。`run=` には、スレッドを立てる前に残した委託記録のコメント ID を書く（記録の形と ID の読み方、投稿との結び付けは skill `coordinate-review` の「委託記録と実行の対応付け」）。`security=yes` は、差分が skill `implement-issue` の手順 8 で `security=yes` を付ける条件に当たるときだけ付け、当たらなければ書かない。付いているとレビュー担当は skill `security-review` も行う（skill `review-pr` の手順 2）。指揮役自身の PR は運用文書・スキルの変更が多く、たいてい当たる。

  このレビュー指示を使うのは、指揮役が自らレビュースレッドを立てるとき（指揮役自身の PR・fleet 外の作成者の PR・外部投入）だけ。通常の実装担当の PR には使わない（実装担当が `delegate_task` で自分で委託する。skill `implement-issue` の手順 8）。調査スレッドを立てる指示の形は `docs/agents/command-team-details.md` の「調査（入口B）」。

  実装担当はこの値を PR 本文の `Implementer:` の行に、レビュー担当はレビュー本文の `Reviewer:` の行に、調査担当と棚卸し担当は報告の PR 本文の `Implementer:` の行に写す。

- スレッドへの指示は、新しい実行として送る（MCP の `t3_thread_send` で `mode: queue`）。実行中のスレッドに `steer`（既定の `auto`）で送ると、実行の途中に差し込まれ、その実行が指示を扱わずに終わることがある。終わりの報告と PR の head で、指示が扱われたかを確かめる。

## 介入しないスレッドと割り当ての記録

- 巡回で介入しないのは、人間が手で立てたスレッドと、別の指揮役のセッションが担当中のスレッド・PR だけ（割り当ての記録の表で担当を確かめる）。人間から依頼された代行・引き継ぎは例外で、手順 5 の「代行の開始と終了」に従う。止まっているチームの実装スレッドとレビュースレッドには、指揮役が次の指示を出す（runbook の「毎回の巡回でスレッドを点検する」）。
- 割り当てのたびに、指揮役の作業ログの「割り当ての記録」の表に 1 行足す（日時、Issue・PR、役割、担当、モデル、effort、理由）。役割 investigate の行には、調査スレッドの `thread_id`・作業ブランチ・報告 PR の番号も書く（`docs/agents/command-team-details.md` の「調査（入口B）」）。改善ループで、レビュー結果・実装者メモと対照する。

## fleet 外の作成者の PR

- 認可条件を通った fleet 外の作成者（人間の共同開発者・外部 sandbox のエージェント）の PR は、指揮役がレビュースレッドに回す。認可条件は `docs/agents/command-team-details.md` の「fleet 外の作成者の PR」が正本で、fork でないこと、main の承認済みの版の `agent-team.policy.toml` の `[external_participants]` に作成者が載ること、`agent/` 以外のブランチであること、hatai/Pelway の受け入れ条件のある関連 Issue がちょうど 1 つあることを含む。条件を外れた fleet 外の PR はレビューにも QA にも回さず人間に確かめる。指揮役と実装担当はそのブランチを引き継がず、修正は PR の作成者が行う。レビューと QA は fleet の bot 名義（`pelway-review`・`pelway-qa`）が担う。指揮役はレビュー委託記録とラウンドサマリーを fleet の運用記録として `pelway-dev` 名義で残し、認可条件を満たす PR の作成者が `pelway-dev` でないことだけを理由に自動化の対象から外さない。QA の委託前とキューへの投入・再投入の前には認可条件を最新の承認済み main で確かめ直す。fleet 外の作成者が自分の明示した名義で行う push・PR 操作は agent-gh の適用範囲外だが、エージェントが人間の個人トークンへ黙ったフォールバックで操作することは許されない。

## 見張りと巡回の状態の置き場所

- 見張りの状態は `scripts/conductor-watch.sh` が `~/.local/state/pelway/` に置く。セッションの一時フォルダに置かない。巡回状態の補助記録 `patrol-state.json` と、指揮役が持つ項目の記録 `patrol-items.json`（`items`。作業状態の印・`implement_thread` の組・`rollback` の割り当て ID）は、sandbox 内の指揮役からも読み書きできるよう、リポジトリの共有 git dir（`git rev-parse --git-common-dir`）内の `pelway/` に置く（git の管理対象外。Issue #477）。`patrol-items.json` は巡回スクリプトが一度も書き換えない―再開判定の根拠を巡回の書き戻しで巻き戻さないため。

## タイトルの形

指揮役が T3 で立てるスレッド（実装、レビュー、調査、修正、試験のすべて）のタイトルは、役割・対象の番号・日本語の要約の 3 つを含む次の形にする。要約は全角 30 字程度までで、一覧を見て何の作業か分かる内容にする。自動生成のタイトル、スレッド ID、ブランチ名だけのタイトルにしない。

| 役割 | 形式 | 例 |
|---|---|---|
| 実装 | `[実装] #<Issue 番号> <要約>` | `[実装] #101 pgBackRestで14日上限と復元を確かめる` |
| レビュー | `[レビュー] PR #<PR 番号> <要約>` | `[レビュー] PR #132 本体LLMの提供元とBYOK（ADR 0008）` |
| その他 | `[<役割>] <対象があれば番号> <要約>` | `[調査] GLMの利用上限の解除を確かめる`、`[修正] #95 ツールチェーンの更新` |

- MCP の `t3_thread_launch` では `title` に、CLI の `t3 thread start` では `--title` に渡す。`t3 thread start` の `--title` を省略すると最初の指示の 1 行目がタイトルになるので、省略しない（`t3_thread_launch` の `title` は必須項目で、省略は `-32602` になる）。`t3_thread_launch`・`t3_thread_send` の引数の JSON 例は `docs/agents/grokbot-runbook.md` の「4. 仕事の始め方」の「MCP の `t3_thread_launch` と `t3_thread_send` の引数」に従う。
- 立てた後で形式に合わないと分かったら、そのスレッドへの次の操作の前に `t3_thread_update`（`action: rename`）で直す。形式に合わない古いスレッドも、次に操作するときに直す。
- `scripts/conductor-watch.sh` は、指揮役が立てたスレッドのうち、動いているものと新しく現れたもので形式に合わないタイトルを `THREAD bad-title` として知らせる。

## 報告のリンク

指揮役が人間（hatai）あてに送るメッセージで Issue や PR の番号に言及するときは、必ず Markdown リンクとして表示させる。素の `#<番号>` 表記は GitHub 上では自動リンクになるが、表示先が GitHub とは限らない（T3 のスレッド画面など）ため、GitHub の自動リンクに頼らない。

- 対象は、指揮役が人間あてに出すすべてのメッセージ（マージ報告、巡回・ダイジェスト報告、エスカレーション（needs-human の連絡）、引き継ぎ報告、人間に判断を求める質問の列挙など）
- 形式は Markdown リンクで完全な URL を書く:
  - Issue: `[#<番号>](https://github.com/hatai/Pelway/issues/<番号>)`
  - PR: `[PR #<番号>](https://github.com/hatai/Pelway/pull/<番号>)`
- 同じ番号が 1 つのメッセージに複数回出る場合も、その都度リンクにする（「初出だけリンク」のような例外は作らない）
- 番号のリンクは URL を付ける決まり（部屋で人間に知らせる、まとめの例文）にも同じ形で適用する。報告の例文は runbook 8 の「まとめ」
