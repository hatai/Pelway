# レビューを頼む

skill `implement-issue` の手順 8 で読む。

## 頼む前に確かめること

- 手元の `mise run verify` と `mise run pr-size` が、push した head と同じ内容で通っている。失敗したまま頼むと、内容を読む前に「この PR で直す」が決まり、レビューの 1 回を失う。
- PR 本文の「確認方法/検証」に、受け入れ条件ごとの結果がある。
- 作業ツリーに push していない変更が無い。

Draft の PR では CI のジョブが起動しないので、CI を待たずに頼む。

## 担当を決める

- 1 人に頼む。認可・秘密・データの保存や移行を変える PR だけ 2 人に、同じ回に並べて頼む。
- 文書だけの PR でも頼む。Pullfrog や CodeRabbit などの自動レビューは、担当の数に数えない。
- 普段使っているエージェントに頼む。レビュー専用のプロバイダーのインスタンスや、特別な権限の設定は要らない。
- 実装した担当と同じ担当のレビューを付けない（Devin CLI が実装した PR に Devin CLI、Claude が実装した PR に Claude を付けない）。

## 頼み方

自分の会話の続きではなく、新しいスレッドか子タスクに頼む。T3 では `delegate_task`（`role: "review"`、`isolation: "worktree"`）を使う。指示は次の形にする。

```
PR #<N> をレビューする。.agents/skills/review-pr/SKILL.md の手順に従う。手順は main の版を読む。
回: <1 か 2>
担当: agent=<エージェント> model=<モデル>
1 回目のコメント: <URL>（2 回目だけ）
```

Codex に頼むときは、次の 4 つを足す。

- `delegate_task` に `runtimeMode: "auto"` を渡す。省くと親の `full-access` を引き継ぎ、管理設定（`/etc/codex/requirements.toml`）に `deny_read` のある PC では、Codex がフルアクセスを拒否して起動に失敗する。
- 頼む前に、自分で `git fetch origin main <PR のブランチ>` を済ませる。Codex の sandbox の中では通信が切れていて、レビュー担当は自分で fetch できない。main の版と head の版は、手元の commit から読む（skill `review-pr` の「`gh` が通信できないとき」）。
- 指示に `決定のコメント:` の行を足し、Issue と PR のコメントにある決定の URL と本文を書く。作成者と未編集を自分で確かめ、その同じ出力の `html_url` と `body` をそのまま写す。Issue のコメントには skill `review-pr` の `references/basis.md` の「Issue の決め方」のコマンド、PR のコメントには同じ文書の「PR のコメントの決定」のコマンドを使う。PR のコメントの決定は、同じ文書の「PR のコメントの決定」に当たる PR でだけ書く。無ければ「なし」と書く。Codex が使う MCP ツールの応答では、未編集かを確かめられない。
- `agent-team.policy.toml` の `[external_participants]` や `[decision_makers]` に login を足す PR では、`references/basis.md` の「`[external_participants]` を変える PR」と「`[decision_makers]` に login を足す PR」の節の条件（marker の形、login ごとの件数、取り消し時点、一覧との一致）を自分で確め、確かめた結果を必ず渡す。決定の根拠は次のどちらかで、両方は要らない。`[external_participants]` に login を足す PR で渡す決定コメントは、PR のコメントに限る。
  - その login を足すと書いた hatai の決定コメント: Issue と PR のどちらのコメントにあっても、`決定のコメント:` の行にその URL と本文を書く。`[decision_makers]` への追加では、作成者が `hatai` のものだけを渡す（「Issue の決め方」のコマンドは日常の判断者のコメントも出す）。
  - `[decision_makers]` への追加で、その login を足すと本文に書いた Issue に hatai が付けた `ready-for-agent`: 付けた人を skill `implement-issue` の `references/start.md`「Issue の読み方」のコマンドで確かめ、その結果（対象 Issue、ラベル、付けた人、時刻）を指示に書く。`決定のコメント:` の行は「なし」と書く。

レビュー担当は、渡された確かめの結果を基準にする。

`AGENTS.md`・`CLAUDE.md`・`.agents/skills/`・`.claude/`・`.codex/`・`.devin/`・`.cursor/`・`.mcp.json` のように、エージェントが起動したときに読み込む設定や手順を変える PR では、main から作った worktree でレビュー担当を立てる。PR の版の指示がレビュー担当に読み込まれるのを避けるためである。main から立てられない環境では、そのまま頼み、PR 本文に書いて続ける。

2 回目は 1 回目と同じ担当に頼む。同じスレッドに送れないときは、同じエージェントとモデルで新しく立て、1 回目のコメントの URL を渡す。

頼んだら返答を終えて完了の通知を待つ（ポーリングしない）。最後の返答は `state: waiting-review` にする。2 人に頼んだときは、2 人の結果がそろってから手順 9 に進む。

## 結果が返らないとき

- レビューのコメントが PR に付いておらず、返答に本文があるときは、自分がその本文を PR に投稿して続ける。
- `verdict: failed` のときは、`error:` の原因を直して頼み直す。直せないときは別のエージェントに頼む。結論の出なかったレビューは回数に数えない。
- 利用の上限で止まったときは、解けるのを待つか、別のエージェントに頼む。
- どのエージェントからも受けられないときは、投入せず、skill `implement-issue` の「止まる条件」の表に従う。
