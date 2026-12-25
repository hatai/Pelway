# 終わりの報告と状態の行

skill `implement-issue` の手順 10 と、ターンを終えるときに読む。

## 終わりの報告

終わりの報告の前に、PR の head（`gh pr view <N> --json headRefOid --jq .headRefOid`）と手元の `git rev-parse HEAD` が同じかを見る。違えば、push し忘れか、レビュー担当の文書の修正の取り込み忘れなので、直してから確かめ直す。軽でない PR では、ここで手順 5 の実装者メモを投稿する。

最後の返答は次の行だけにする。

```
issue: #<N>
pr: <PR の URL>（head <40 桁の SHA>）
review: <回数> 回 fix=<件数> issue=<件数> skip=<件数>（<別の Issue の番号か none>）
ready: done
memo: <implementer-record コメントの URL>（round <implementer-record の R>）
merge: merged
state: done
```

- `review:` の件数は、自分が決めた最後の分類で、すべての回を合わせた数にする。レビューを省いたときは `review: skipped docs-only` と書く。
- 実装者メモを投稿しない軽の PR では `memo: none tier=light` と書く。実装者メモの「対象 head」は `pr:` の行の SHA と同じにする。
- 到達点が Draft PR までの Issue では、`ready: draft`、`merge: none` と書く。
- レビュー担当の返答に `out-of-scope:` があれば、`state:` の前に `out-of-scope: <所見の要約 1 行。200 文字以内>` を足す。
- 止まったときは、`pr:` の代わりに `stopped: <止まる条件の表の 1 列目>` を書き、`ready:` と `merge:` の行を省いて、最後を `state: stopped` にする。

## `state:` の値と行の書き方

巡回と見張り（`crates/pelway-agent-watch`）は最後の返答だけを読み、`キー: 値` の行だけで、8 行以内、1 行 200 文字以内のときだけ状態として拾う。

| `state` | 使うとき | 最後の返答の行 |
|---|---|---|
| `done` | マージを見届けた、または Issue の到達点に達した | 「終わりの報告」の行 |
| `stopped` | 「止まる条件」に当たり、Issue へのコメントと `needs-human` を済ませた | 「終わりの報告」の止まった形 |
| `waiting-review` | レビューを頼み、完了の通知を待つ | `state:`・`head:`・`next:` の 3 行 |
| `waiting-checks` | 必須チェックか、マージキューの結果を待つ | 同じ 3 行 |
| `waiting-conductor` | 指揮役にレビューかマージを任せ、その結果を待つ | 同じ 3 行 |
| `working` | 上のどれにも当たらず、作業が残ったままターンを終える | 同じ 3 行 |

- `head:` は、その時点の PR の head の SHA。PR がまだ無ければ `none`。
- `next:` は、次にやることを手順の番号を指す形で 1 行で書く。コマンドや、Issue の本文・コメントから写した文は書かない。
- 待ちで終えるときは、起こしてもらう仕組みを仕掛けてから終える。`waiting-review` は `delegate_task` の完了の通知、`waiting-checks` は `watch_pull_request`（skill `pr-watch` の「待ち方」）。仕掛けられなかったときは `working` にし、`next:` に待っている先を書く。

例:

```
state: waiting-review
head: 8b7a11d58676ecfb3f770cef0364fc66ffd306f6
next: 1 回目のレビューの完了の通知で手順 9 に進む
```
