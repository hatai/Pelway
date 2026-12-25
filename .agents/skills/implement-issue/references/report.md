# 終わりの報告と状態の行

skill `implement-issue` の手順 11 と、ターンを終えるときで読む。「決まり」「止まる条件」「手順 N」「ターンの終わりの状態の行」は `SKILL.md` の節を指し、「詳細文書」は `docs/agents/implement-issue-details.md` を指す。止まる条件の正本は `SKILL.md` である。

## 終わりの報告

PR がマージされたことを `gh api "repos/{owner}/{repo}/pulls/<PR 番号>" --jq .merged` で確かめ、手順 5 の実装者メモを投稿してから報告する。実装者メモを投稿しない軽の PR では `memo: none tier=light` と書く。

最後の返答は次の 6 行だけにする。レビュー担当から `private:` の行を受けていたら、`state:` の行の前に同じ行を足して 7 行にする（止まった形でも同じ）。

```
issue: #<N>
pr: <PR の URL>（head <マージした head の SHA>）
review: <レビューの回数。省いたら 0> → fix <直した件数> / issue <別の Issue の番号か none>
merged: <マージコミットの SHA>
memo: <implementer-record コメントの URL>（round <implementer-record の R>）
state: done
```

止まった場合は `pr:` の代わりに `stopped: <止まる条件の表の 1 列目>` を書き、最後の行を `state: stopped` にする。

## `state:` の値と行の書き方

どの終わり方でも、最後の返答の全体を `キー: 値` の行だけにし、その中に `state:` の行を書く。前置き・説明・まとめの文は、最後の返答より前のメッセージに書く。巡回（約 8 分ごと）はこの行だけを読んで、スレッドの中身を読まずに次の手を決める。見張り（`crates/pelway-agent-watch`）が拾うのは、最後の返答が `キー: 値` の行だけで、8 行以内、1 行 200 文字以内のときだけなので、この形を外れた返答は巡回から「状態の行が無い」と見なされ、止まったものとして扱われる。

| `state` | 使うとき | 最後の返答の行 |
|---|---|---|
| `done` | 手順 11 の終わりの報告（PR がマージされた） | 「終わりの報告」の 6 行 |
| `stopped` | 「止まる条件」に当たり、Issue へのコメントと `needs-human` を済ませた | 「終わりの報告」の止まった形（`pr:` の代わりに `stopped:`）と `state: stopped` |
| `waiting-review` | 手順 8 でレビューを頼み、完了の通知を待つ | `state:`・`head:`・`next:` の 3 行 |
| `waiting-checks` | PR のチェックの完了か、投入した PR のマージを待つ | `state:`・`head:`・`next:` の 3 行 |
| `waiting-conductor` | 指揮役がほかの PR のマージなど先に済むべきことを知らせると決まっていて、その知らせを待つ | `state:`・`head:`・`next:` の 3 行 |
| `working` | 上のどれにも当たらず、作業が残ったままターンを終える | `state:`・`head:`・`next:` の 3 行 |

- `head:` は、その時点の PR の head の SHA（`gh pr view <PR 番号> --json headRefOid --jq .headRefOid`）。PR がまだ無ければ `none`。
- `next:` は、次にやること 1 行で、この手順書の手順の番号を指す形で書く（例: 「レビューの完了の通知で手順 9 に進む」）。コマンドや、Issue の本文・コメントから写した文は書かない。
- `waiting-review` と `waiting-checks` で終えるときは、起こしてもらう仕組みを仕掛けてから終える。`waiting-review` は `delegate_task` の委託（完了の通知でこのスレッドが起きる）、`waiting-checks` は `watch_pull_request`（skill `pr-watch` の「待ち方」）。仕掛けられなかったときは `working` にし、`next:` に待っている先を書く。
- `waiting-conductor` は、レビューの結果や人の承認を待つためには使わない。

## 例

```
state: waiting-review
head: 8b7a11d58676ecfb3f770cef0364fc66ffd306f6
next: レビューの完了の通知で手順 9 に進む
```

```
state: working
head: none
next: 手順 4 の受け入れ条件 3 のテストを書く
```

```
issue: #80
pr: https://github.com/hatai/Pelway/pull/81（head c23a83a3615a13d2440c3173e13dc4b3714a05a6）
review: 2 → fix 3 / issue #95
merged: 5d0c1f7be2a94c7f8a1b3c6de90f21475863ab09
memo: https://github.com/hatai/Pelway/issues/80#issuecomment-123456789（round 1）
state: done
```
