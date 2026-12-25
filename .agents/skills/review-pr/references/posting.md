# 投稿と報告の書き方

skill `review-pr` の手順 4・5 で読む。「手順 N」は `SKILL.md` の手順を指す。

## 本文の形

本文は次の形にする。

```
Verdict: approve | request-changes
Reviewed: <headRefOid>
Tier: light | standard | heavy
QA-waive: yes | no
Scope: external-pr issue=<対象 Issue 番号> record=<external-pr-scope のコメント ID>

## must-fix
- <file>:<line> <何がどう問題か。直し方>
- [残る] <file>:<line> <前回の指摘の要約>。<反論があれば、根拠を確かめられたか、どの部分を確かめられなかったか。読まなかった反論があればその旨>（2 回目以降の round だけ）

## 直った指摘
- <file>:<line> <指摘の要約>（2 回目以降の round だけ）

## 撤回した指摘
- <file>:<line> <指摘の要約>（反論による | 再判定による | hatai の決定のいずれかと、撤回した round <R>）。<確かめた根拠 1 行。hatai の決定のときは hatai の反論のコメントの URL>

## 別 Issue
- <file>:<line> <指摘と別 Issue に回す理由 1 行。分類を始めるラウンド以降のレビューで、領域の外側の指摘を別 Issue に回すと分類したときだけ書く。実装側がラウンドサマリーで別 Issue を作り、PR と元の Issue の閉じる条件にリンクする>

## nit
- <file>:<line> <提案>
- [文書のずれ] <file>:<line> <何と何が食い違うか。直し方>

（security-review を行ったときだけ、ここに skill security-review の「投稿に書く」の手順の `## security-review` 節をその形のまま入れる）

## 検査（PR のチェック）
- mise run verify: pass | fail | 未実行（ドラフト）
- pr-size: pass | fail | 未実行（ドラフト）
- 確かめ方を弱める変更: なし | あり（理由あり <件数> / 理由なし <件数>）
- 失敗の筋の確かめ方: 問題なし | 指摘あり
- 観点ファイル: db-contracts-and-migrations, tests, client-ui のうち適用したもの | なし

<!-- reviewer-version: instructions=<sha> action=<ver> model=<id> taxonomy=<ver> -->
Reviewer: agent=<codex|claude|devin> model=<モデル名> effort=<effort> runtimeMode=<auto-accept-edits|approval-required> security=yes run=<委託記録のコメント ID>
```

`Tier:` の行は必ず書き、手順 2 で決めた段階を 1 つだけ書く。`QA-waive:` の行は、手順 2 で決めた段階が標準の PR を Approve するときに必ず書き、ほかのときは省く。`yes` と書けるのは、受け入れ条件（必須チェックの合格と、PR のマージそのものを到達点とする条件を除く。どちらも指揮役が確かめる）をすべて現在の head で確かめ、確かめ方を弱める変更が理由の有無によらず 1 件も無いときだけで、それ以外は `no` と書く。変更の大きさとパスは指揮役がスクリプトで確かめるので、この行では判断しない。行が無い Approve では QA を省けない。`Scope:` の行は fleet 外の作成者の PR だけに書き、それ以外の PR では省く。must-fix がなければ「なし」と書く。2 回目以降の round では `## 直った指摘` と `## 撤回した指摘` も必ず書き、該当が無ければ「なし」と書く。自分の初回のレビューでは `## 直った指摘` は書かず、`## 撤回した指摘` には前のレビューの台帳と、hatai の反論によって自分が「hatai の決定」として載せる指摘を書く（どちらも無ければこの節も書かない）。`[残る]` の行は新しい指摘の行と同じく must-fix に数え、その件数を手順 5 の `must-fix:` の行に書く。

`## 撤回した指摘` の台帳の記録・写し方・再掲の扱いは skill `coordinate-review` の「撤回の台帳」に従う。

## 指摘の行の書き方

must-fix と nit の各行は `<file>:<line>` で始める（`[文書のずれ]` の印の nit と `[残る]` の印の must-fix だけは、印の後に `<file>:<line>` を書く）。`<line>` は `headRefOid` の版の行番号で、差分の表示上の位置ではない。委託者は複数のレビュー担当の指摘をこの位置で突き合わせるため、同じ問題は同じ位置を指す。同じ問題が複数の行にあるときは 1 行にまとめ、最初の位置を先頭に書き、ほかの位置は本文に挙げる。特定の行を持たない指摘（verify・pr-size の失敗、PR の作成者の食い違い、受け入れ条件に対応する変更がどこにも無いもの）は、行番号を作らず、`<file>:<line>` の代わりに `(PR)` か、対象のファイルだけ（`<file>`）を書く（印を付ける行では、印の後に `(PR)` か `<file>` を書く）。消したこと自体が問題の指摘（検査・制限・手順を消した）は、head の版で消えた箇所のすぐ前後に残っている行を `<file>:<line>` に書き、本文で何が消えたかを差分の `-` 行から引く。ファイルごと消えたときは `<file>` だけを書く。

nit のうち、文書（`docs/`・スキル・コードのコメント・PR 本文）と、コード・仕様・ほかの文書との食い違いを指すものは、行頭（`<file>:<line>` の前）に `[文書のずれ]` を付ける（例: `- [文書のずれ] docs/dev-environment.md:668 判定の順がコードと違う。…`）。実装担当は、この印の nit を次の修正 round があれば一緒に直し、Approve のときは後続の PR に回す（skill `implement-issue` の手順 9）。書き方や好みの違いには付けない。

## `failed` の `error:` の行

`failed` のときは 4 行目に `error:` の行を必ず 1 行足す。失敗したコマンドがあるときは `error: <コマンド> → <エラーの要点 1 行>` の形で、そのコマンドとエラーを必ず書く（コマンドを送ったのに終了コードも出力も読めないときも、送ったコマンドと届いた出力をそのまま書く）。コマンドが失敗していないのに手順を完了できないときは `error: 手順 <番号> <節の名前>: <満たせなかった完了の基準>（失敗したコマンドなし）` の形で、どの手順のどの完了の基準を満たせなかったかを書く。この 2 形式を書くのは、既に決まっている定型の `error:` 行（`error: 設定の不備: <ツール名>`、`error: wrong runtime`、`error: checks timeout`、`error: external-pr-scope invalid`）を書く場面以外の failed に限る。これらの定型に当たるときは既存の定型を優先し、この 2 形式を当てはめない（受け取り側（skill `implement-issue`・skill `command-team`）が `error:` 行の先頭の文字列で分岐するため）。どちらの形でも、`error:` の行を空欄や一般論（例: 「セキュリティレビューを完了できず」だけ）にはしない。手順書を読めずに `verdict: failed` で終えるときは、`error:` に読めなかったパスと失敗したコマンドを書く。ここでの失敗したコマンドは、本文を得られなかった読み取りコマンドを指す。読み取りコマンドがエラーで終わったときは `<コマンド>` にそのコマンドを写し、コマンドは終了したが本文を得られなかったときも同じコマンドを `error:` の行に書き、満たせなかった完了の基準にパスを書く。

失敗したコマンドがあるときの例:

```
pr: #<N>
verdict: failed
must-fix: 0
error: scripts/agent-gh review pr diff <N> -- <パス> → 終了コード 7、review 名義で実行できるのは許可された引数形だけ
```

コマンドが失敗していないときの例:

```
pr: #<N>
verdict: failed
must-fix: 0
error: 手順 <番号> <節の名前>: <満たせなかった完了の基準>（失敗したコマンドなし）
```
