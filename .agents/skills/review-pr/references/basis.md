# レビューの基準を決める

skill `review-pr` の手順 1 で読む。

## Issue の決め方

Issue は PR の `closingIssuesReferences`（無ければ本文の `Part of #<N>`）のうち、`hatai/Pelway` のものから取る。ほかのリポジトリの同じ番号の Issue と読み替えない。Issue の本文のほか、作成者が日常の判断者で未編集のコメントにある決定も基準に入れる。AGENTS.md「Agent workflow」の「Reserved for hatai」に当たる決定は、作成者が `hatai` のものだけを入れる。日常の判断者の一覧は、PR の版ではなく main の版から読む。

```bash
git fetch origin main
daily="$(git show origin/main:agent-team.policy.toml | python3 -I -c 'import json, sys, tomllib; print(json.dumps(tomllib.load(sys.stdin.buffer)["decision_makers"]["daily"]))')"
gh api --paginate "repos/hatai/Pelway/issues/<Issue 番号>/comments?per_page=100" | jq -c --argjson daily "$daily" '.[] | select((.user.login | IN($daily[])) and .created_at == .updated_at) | {user: .user.login, html_url, body}'
```

エージェントも判断者の名義で投稿することがある。着手や完了の記録のように、エージェントが書いたと分かるコメントは決定として扱わない。

対応する Issue が無い PR では、PR 本文の「概要」に書かれた目的を基準にし、そのことをコメントの「確かめたこと」に書く。

## 分けて出した PR

1 つの Issue を複数の PR に分けたときは、PR 本文に書かれた、この PR が受け持つ受け入れ条件だけを基準にする。ほかの PR に回した条件が満たされていないことは指摘にしない。どの PR にも割り当てられていない条件があれば、(a) として書く。

## 調査の報告の PR

ブランチが `agent/investigate-` で始まる PR には、基準になる Issue が無い。`docs/worklogs/bugs/<slug>/report.md` が skill `investigate-bug` の手順 5 の形で書かれているかと、直す前に公開すると危ない弱点の詳細が混ざっていないかを基準にする。

## PR のコメントの決定

PR のコメントにある決定は、`[external_participants]` と `[decision_makers]` を変える PR でだけ基準にする。作成者と未編集は、Issue と同じ形のコマンドで確かめる。hatai のコメントだけを選び、日常の判断者の一覧は使わない。

```bash
gh api --paginate "repos/hatai/Pelway/issues/<PR 番号>/comments?per_page=100" | jq -c '.[] | select(.user.login == "hatai" and .created_at == .updated_at) | {user: .user.login, html_url, body}'
```

エージェントも `hatai` の名義で投稿することがある。着手や完了の記録のように、エージェントが書いたと分かるコメントは決定として扱わない。コマンドで確かめられるのは作成者と未編集だけである。marker の形、login ごとの件数、取り消し時点、一覧との一致は、次の 2 つの節の条件で `gh` を使う側が確かめ、URL と本文をレビュー担当に渡す（skill `implement-issue` の `references/review.md`「頼み方」）。`gh` を使えないレビュー担当は、渡された本文を、委託元がその節の条件まで確かめたものとして基準にする。確かめの結果が渡されていないときは、その節のとおり (c) にする。

## `[external_participants]` を変える PR

`agent-team.policy.toml` の `[external_participants]` に login を足す、または置き換える PR では、同じ節のコメントが定める hatai の決定コメント（`<!-- external-participants-add login=<login> list=<collaborators|platform_identities> -->`）が PR にあり、追加する login と一覧に一致するかを確かめる。`gh` を使えないレビュー担当は、委託元の指示に書かれた確かめの結果（コメントの URL と本文、件数、取り消し時点、一覧との一致）を確かめたものとして扱う。確かめの結果が渡されていなければ、確かめられなかったものとする。確かめられなければ、権限を根拠なく広げる欠陥として (c) にする。login を削るだけの変更には要らない。

## `[decision_makers]` に login を足す PR

`agent-team.policy.toml` の `[decision_makers]` に login を足す、または置き換える PR では、足す login を名指しした hatai の決定を確かめる。決定として数えるのは次のどちらかである。

- その login を足すと本文に書いた Issue に、hatai が付けた `ready-for-agent`（付けた人の確かめ方は skill `implement-issue` の `references/start.md`「Issue の読み方」）
- その login を足すと書いた、作成者が `hatai` で未編集のコメント

エージェントが `hatai` の名義で書いた作業の記録は、決定に数えない（「PR のコメントの決定」の除外と同じ）。着手・解放の記録、実装者メモ、割り当てや完了の記録のように、エージェントが書いたと分かるコメントは、作成者が `hatai` で未編集でも数えない。

コメントの決定は、置かれた場所（Issue か PR）の番号で引く。Issue のコメントは「Issue の決め方」、PR のコメントは「PR のコメントの決定」のコマンドを使い、両方を引いてどちらかにあればよい。「Issue の決め方」のコマンドは日常の判断者のコメントも出すが、この節では作成者が `hatai` のものだけを数える。`gh` を使えないレビュー担当は、委託元の指示に書かれた確かめの結果（対象 Issue、ラベル、付けた人、時刻、またはコメントの URL と本文）を確かめたものとして扱い、対象の Issue かコメントの本文がその login を足すと書いていることを読んで確かめる。確かめの結果が渡されていなければ、確かめられなかったものとする。

確かめられなければ、権限を根拠なく広げる欠陥として (c) にする。login を削るだけの変更には要らない。
