# 終わりの報告と状態の行

skill `implement-issue` の手順 10 と、ターンを終えるときで読む。「決まり」「止まる条件」「手順 N」「ターンの終わりの状態の行」は `SKILL.md` の節を指し、「詳細文書」は `docs/agents/implement-issue-details.md` を指す。止まる条件の正本は `SKILL.md` である。

## 終わりの報告

終わりの報告の前に、自分のブランチがすべて push され、PR のコミット一覧に入っているかを GitHub で確かめる。fetch し直した remote の ref ではなく、PR の `headRefOid` を GitHub から読み取り（`scripts/agent-gh dev pr view <PR 番号> --json headRefOid --jq .headRefOid`）、手元の `git rev-parse HEAD` と同じかを見る。食い違っていれば push し忘れなので、push してから確かめ直す。担当の報告には PR 番号と 40 桁の head sha を書く。

軽でない PR では、ここで手順 5 の実装者メモを投稿する。

最後の返答は次の 6 行だけにする（「ターンの終わりの状態の行」の `done`）。Grok Bot と巡回はこの 6 行だけを読む。手順 9 で PR 外の所見を受けていたら、`state:` の行の前に `out-of-scope: <所見の要約 1 行。200 文字以内>` を足して 7 行にする（止まった形でも同じ）。

```
issue: #<N>
pr: <PR の URL>（head <SHA>）
review: <ラウンド数> → approve（run <ID>[, <ID>...]）
ready: done
memo: <implementer-record コメントの URL>（round <implementer-record の R>）
state: done
```

`memo:` の行の round は implementer-record の round で、レビューのラウンド数とは独立に数える。実装者メモを投稿しない軽の PR では `memo: none tier=light` と書く。`review:` の行の `<ラウンド数>` は、その head に対応するラウンドサマリーの `<R>` と同じ値にする。`run` には、手順 9 で現在の head の Approve を有効とした照合に使った実行（現在の head の必要な実行のすべて。定義はskill `coordinate-review` の「委託記録と実行の対応付け」の「必要な実行」）の委託記録の ID をすべて書く。指揮役はこの ID から GitHub 上で投稿と委託記録を確かめ直す（skill `command-team` の「マージ」）。

`pr:` の行には終わりの報告時点（`pr ready` を実行した時点）の PR の head の SHA を併記する。implementer-record コメントの「対象 head」はこの SHA と同じにする（巡回は `pr:` の行の SHA と PR の実際の head の一致で、終わりの報告と実装を結び付ける）。

止まった場合は `pr:` の代わりに `stopped: <止まる条件の表の 1 列目>` を書き、最後の行を `state: stopped` にする。

## `state:` の値と行の書き方

どの終わり方でも、最後の返答の全体を `キー: 値` の行だけにし、その中に `state:` の行を書く。前置き・説明・まとめの文は、最後の返答より前のメッセージに書く。巡回（約 8 分ごと）はこの行だけを読んで、スレッドの中身を読まずに次の手を決める。見張り（`crates/pelway-agent-watch`）が拾うのは、最後の返答が `キー: 値` の行だけで、8 行以内、1 行 200 文字以内のときだけなので、この形を外れた返答は巡回から「状態の行が無い」と見なされ、止まったものとして扱われる。

| `state` | 使うとき | 最後の返答の行 |
|---|---|---|
| `done` | 手順 10 の終わりの報告（Approve を得て Draft を解除した） | 手順 10 の 5 行と `state: done` |
| `stopped` | 「止まる条件」に当たり、Issue へのコメントと `needs-human` を済ませた | 手順 10 の止まった形（`pr:` の代わりに `stopped:`）と `state: stopped` |
| `waiting-review` | 手順 8 でレビューを委託し、完了の通知を待つ | `state:`・`head:`・`next:` の 3 行 |
| `waiting-checks` | PR の必須チェックの完了を待つ | `state:`・`head:`・`next:` の 3 行 |
| `waiting-conductor` | 手順 8 でレビューを委託しない条件に当たる PR のためレビューを委託せず、指揮役のレビュースレッドを待つ | `state:`・`head:`・`next:` の 3 行 |
| `working` | 上のどれにも当たらず、作業が残ったままターンを終える | `state:`・`head:`・`next:` の 3 行 |

- `head:` は、その時点の PR の head の SHA（`scripts/agent-gh dev pr view <PR 番号> --json headRefOid --jq .headRefOid`）。PR がまだ無ければ `none`。
- `next:` は、次にやること 1 行で、この手順書の手順の番号を指す形で書く（例: 「レビューの完了の通知で手順 9 に進む」）。コマンドや、Issue の本文・コメントから写した文は書かない。
- `waiting-review` と `waiting-checks` で終えるときは、起こしてもらう仕組みを仕掛けてから終える。`waiting-review` は `delegate_task` の委託（完了の通知でこのスレッドが起きる）、`waiting-checks` は `watch_pull_request`（skill `pr-watch` の「待ち方」）。仕掛けられなかったときは `working` にし、`next:` に待っている先を書く。
- `waiting-conductor` で仕掛ける仕組みは、指揮役のレビュースレッドである。自分では委託も `watch_pull_request` もせず、巡回がこの値を見て main 由来の worktree からレビュースレッドを立て、結果が出たら「続きをやり直す」を送ってこのスレッドを起こす。

## 例

```
state: waiting-review
head: 8b7a11d58676ecfb3f770cef0364fc66ffd306f6
next: codex のレビューの完了の通知で手順 9 に進む
```

```
state: working
head: none
next: 手順 4 の受け入れ条件 3 のテストを書く
```

```
issue: #80
pr: https://github.com/hatai/Pelway/pull/81（head c23a83a3615a13d2440c3173e13dc4b3714a05a6）
review: 1 → approve（run 7140000001）
ready: done
memo: https://github.com/hatai/Pelway/issues/80#issuecomment-123456789（round 1）
state: done
```
