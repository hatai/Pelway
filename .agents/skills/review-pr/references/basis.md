# レビューの基準を決める

skill `review-pr` の手順 1 で読む。「手順 N」は `SKILL.md` の手順を指す。

## 調査の報告の PR

バグ・インシデントの調査の報告の PR（ブランチが `agent/investigate-` で始まる）には、基準になる Issue が無い。この場合は Issue 本文の取得と下の `<!-- split-plan -->` の確認を省き、報告ファイルを基準にする: 報告が skill `investigate-bug` の手順 5 の形式（報告の読み取り（期待、実際、対象、場所、版、時刻、頻度、回帰か、最後に動いた版、重さ）、症状、修正済みか、再現、根本原因、修正案、未解決の問い、使ったスキル）で `docs/worklogs/bugs/<slug>/report.md` に保存されており、脆弱性の疑いで止めた調査の詳細が混ざっていないことを確かめる。

## Issue の決め方

それ以外の PR は、Issue 番号を `closingIssuesReferences` から取る（無ければ PR 本文の `Part of #<N>` などから取る）。`closingIssuesReferences` の各項目では `repository.owner.login` と `repository.name` を読み、`hatai/Pelway` の Issue だけを受け入れ条件の基準にする。他リポジトリの Issue の番号を `hatai/Pelway` の同じ番号の Issue と読み替えない。fleet 外の作成者の PR では、`closingIssuesReferences` のうち `repository.owner.login` が `hatai`、`repository.name` が `Pelway` の Issue がちょうど 1 件あり、その Issue を対象とし、PR 本文の `Part of #<N>` などでは代えない。fleet 外の作成者の PR とは `author.login` が `app/pelway-dev` でなく、依存更新 bot（`dependabot[bot]`・`app/dependabot`・`renovate[bot]`・`app/renovate`）でもないものである。依存更新 bot の PR は fleet 外の作成者の PR ではなく、通常の PR として扱う。Dependabot 固有の運用は `docs/agents/command-team-details.md` の「Dependabot の PR の扱い」に従う。fleet 外の作成者の PR で、hatai/Pelway の候補が 0 件・2 件以上、または対象 Issue に `## 受け入れ条件` が無いときは、レビューの基準を一意に定められないため must-fix にする。認可・レビュー・QA は同じ対象 Issue の受け入れ条件を使う。Issue の「受け入れ条件」と「対象外」がレビューの基準になる。

Issue のコメントに、行頭が `<!-- split-plan -->` で始まり、作成者（`user.login`）が `hatai` で未編集（`created_at` が `updated_at` と同じ）のコメントがあれば（`scripts/agent-gh review api --paginate repos/hatai/Pelway/issues/<Issue 番号>/comments --jq '.[] | select(.user.login == "hatai") | {created_at, updated_at, body}'` で Issue のコメントを確かめる）、その Issue は複数の PR に分けて実装する。そのコメントの表で、この PR に割り当てられた範囲の受け入れ条件だけを基準にする。ほかの PR に割り当てられた条件が満たされていないことは must-fix にしない。作成者が `hatai` でない目印のコメントは無視する（実装担当や第三者も Issue にコメントできるため）。

## fleet 外の作成者の PR の external-pr-scope

fleet 外の作成者の PR では、受け入れ条件を使う前に、対象 Issue と受け入れ条件の版を現 head に結び付けた external-pr-scope の現行記録を確かめる（形と現行記録・有効の定義は `docs/agents/command-team-details.md` の「fleet 外の作成者の PR」が正本）。コメントは次で読み、条件に合うもののうちコメント ID が最大の 1 件を現行記録とする。

```bash
scripts/agent-gh review api --paginate repos/hatai/Pelway/issues/<N>/comments --jq '.[] | select(.user.login == "pelway-dev[bot]" and .user.type == "Bot" and .created_at == .updated_at and (.body | startswith("<!-- external-pr-scope "))) | {id,body}'
```

現行記録が無い、marker の `head` が `headRefOid` と違う、`issue` が対象 Issue と違う、写しがこの手順で決めた受け入れ条件と違う、または記録を読めないときは、レビューの基準を現 head に結び付けられないため、レビューを投稿せず `verdict: failed`、`error: external-pr-scope invalid` で報告する。有効なときはその記録の `issue` と受け入れ条件の写しをレビューの基準にし、投稿の直前にも同じ確認を繰り返す。直前の確認で現行記録が変わっていたり無効になっていたりするときも投稿せず、同じ failed で報告する。

## `[external_participants]` を変える PR

`agent-team.policy.toml` の `[external_participants]` を変える PR では、名義の追加の根拠を確かめる。その変更を求める Issue は、PR の `closingIssuesReferences` のうち `repository.owner.login` が `hatai`、`repository.name` が `Pelway` のものがちょうど 1 件に決まること。1 件に決まらなければ根拠を確かめられないとする。PR の差分で新しく入る login（base 側に無く head 側にある login）、または base と head で所属する一覧が変わる login ごとに、対象 PR `<N>` のコメントで、本文先頭が `<!-- external-participants-add login=<その login> list=<collaborators|platform_identities> -->` の形で、2 行目が `residual-risk: accept` または `residual-risk: github-control <GitHub 側で強制する方法>` の、作成者が `hatai` で未編集（`created_at` と `updated_at` が同じ）のコメントを集め、そのうち時点条件に合うものがちょうど 1 件あることを確かめる。コメントは `scripts/agent-gh review api --paginate repos/hatai/Pelway/issues/<N>/comments --jq '.[] | select(.user.login == "hatai" and .created_at == .updated_at) | {id,body,created_at}'` で確かめる。対象 Issue `<Issue 番号>` のコメントやほかの PR のコメントは使わない。追加する login、どちらの一覧か、残るリスクへの選択はこのコメントからだけ読み、その login の head 側の所属一覧が、そのコメントの list とちょうど一致することを確かめる。時点条件では、その login を main で最後に取り消した時点より後に作られたものだけを数え、時点を確かめられないときは根拠を確かめられないとする。取り消し時点と同時刻のものは数えない。最新の取り消しと時点の確かめ方は `agent-team.policy.toml` の `[external_participants]` の規定に従う。対象 Issue に現在 `ready-for-agent` のラベルがあることを確かめる。ラベルの確認には `scripts/agent-gh review issue view <Issue 番号> --json labels --jq '[.labels[].name]'` を使う。ラベルは hatai がその Issue を受け入れた証拠にとどめ、Issue 本文やラベルの timeline を決定の内容には使わない。編集されたコメントとほかの名義のコメントも使わない。有効なコメントが無い・2 件以上ある・対象 Issue に `ready-for-agent` が無い・login や list が PR の追加・置換分と一致しない・2 行目に残るリスクへの選択が読めないときは、根拠を確かめられないとする。login を削るだけで、新しい login を足さず残る login の所属一覧も変えない変更は、認可を狭める取り消しなのでこの決定コメントを要しない。根拠を確かめられない追加または置換は must-fix にする。

## 前のレビューがある PR

PR に前の `pelway-review` のレビューがあるときは、その本文も読む（`SKILL.md` の「2 回目以降の round」のコマンドと同じ読み方）。前のレビュー本文の `## 撤回した指摘` に書かれた指摘と、hatai の反論（`references/re-review.md` の反論の読み方で読む `[rebuttal]` のコメント）が出た指摘は、自分の初回のレビューでも must-fix にしない。撤回の根拠となった部分がその後の差分で変わったときは、手順 4 のとおり新しい指摘として再び出せる。ほかの担当が出した must-fix のうち、実装担当の反論が出ていて、出した担当の判定がまだのものは、自分で head の版を読んで問題があると確かめられたときだけ must-fix にする（撤回はしない）。
