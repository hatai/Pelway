# 検査・コミット・push・Draft PR

skill `implement-issue` の手順 6・7 で読む。

## remote の先端を取り込む

レビュー担当の文書の修正や main の取り込みで、PR ブランチの remote の先端が進んでいることがある。修正を始める前と push の前に fetch して取り込む。rebase と force push はしない。

```bash
git fetch origin <ブランチ>
git merge --ff-only origin/<ブランチ>
```

手元にコミットがあって fast-forward できないときは、`git merge origin/<ブランチ>` で取り込み、`mise run verify` をやり直す。

## 検査して push する

```bash
mise run verify > <scratchpad>/verify.log 2>&1; echo "exit=$?"
git add <files>
git commit -m "<type>: <要約>"
git fetch origin main
mise run pr-size
git push -u origin HEAD:agent/<Issue番号>-<slug>
```

- `mise run verify` は差分に必要な検査だけを実行し、全体は `mise run verify:all`、対象の確認だけは `mise run verify:plan` で行う。時間がかかるので、時間制限を長くするか、バックグラウンドで実行して完了を待つ。出力は全部読まず、終了コード、`grep -nE 'FAIL|ERROR' <scratchpad>/verify.log`、最後の要約の行だけを読む。
- `mise run verify` が失敗したらコミットしない。直してからやり直す。失敗が自分の変更と無関係に見えるときは、詳細文書の「手順 6 の詳細」の「verify の失敗が自分の変更と無関係に見えるとき」を読む。
- 差分がミューテーションテスト対象の crate（`.cargo/mutants.toml` の examine_globs）のロジックに触れるときは、詳細文書の「手順 6 の詳細」の「ミューテーションテスト対象の crate に触れるとき」を読む。
- push では送り先のブランチを必ず書く。送り先を書かない `git push -u origin HEAD`・`git push origin HEAD`・`git push` は、エージェントの権限設定で拒否されることがある。拒否されたら、設定を変えずに上の形で push する。
- ローカルのブランチ名が PR ブランチと違うとき（`docs/agents/grokbot-runbook.md` の「既存の PR ブランチを引き継ぐ」で立てた作業ツリーなど）は、`git push origin HEAD:<PRブランチ>` で push する。`<PRブランチ>` は、最初の指示に書かれた照合済みの元の PR ブランチ（`agent/<Issue番号>-<slug>`、調査の報告 PR では `agent/investigate-<slug>`）で、ローカルの別名ではない。送り先にローカルの別名を書くか、送り先を省くと、別の remote ブランチができ、PR が更新されない。

## 行数の上限を超えたとき

`mise run pr-size` はコミット済みの差分だけを数えるので、コミットの後に実行する。目安を超えた警告だけなら、そのまま push する。上限を超えて失敗したら PR を分割する。

- 行数を合わせるために、テスト・受け入れ条件の確認・説明を削らない。
- 分け方は自分で決める。hatai の承認は要らない。PR ごとに受け持つ受け入れ条件を Issue のコメントに書き、各 PR の本文の「概要」にも、その PR が受け持つ条件を書く。最後の PR だけに `Closes #<N>` を入れ、それ以外は `Part of #<N>` とする。
- それぞれの PR が単独で `mise run verify` を通る順に出す。前の PR に積むときは、詳細文書の「手順 6 の詳細」の「積み上げ PR」を読む。

## Draft PR を作る

skill `write-pull-request` に従って本文を書き、Draft で作る。

```bash
gh pr create --draft --assignee "<担当者>" --title "<日本語のタイトル>" --body-file <本文のファイル>
```

- `<担当者>` は、元の Issue の担当者にする。読み方と、担当者がいないときの扱いは、`write-pull-request` の手順 2 に従う。
- 本文の「失敗の筋」は、手順 4 の下書きから、最終的な差分に関係するものを残し、実装中に見つけた筋を足して書く。
- 「概要」の最後に `Closes #<N>` を入れる。
- 差分に確かめ方を弱める変更（skill `review-pr` の `references/checks.md` の「確かめ方を弱める変更」）があるときは、「変更内容」に見出し「確かめ方を弱める変更」を立て、変更ごとにファイル・何をしたか・理由を書く。
- 「対象」の最後に `Implementer: agent=<エージェント> model=<モデル名> effort=<effort>` を入れる。値は指示の `Assigned:` の行から写す。無ければ自分の値を書き、分からないものは `unknown` とする。
- 受け入れ条件がスクリーンショットや画像の添付を求めるときは、`docs/agents/pr-image-attachments.md` の手順に従う。
- T3 のスレッドでは、作った PR をすべてスレッドに紐付ける（`link_pull_requests`）。

修正では PR を作り直さない。push したら、skill `write-pull-request` の「既存の本文を書き換える」の順で、検証した sha、「確認方法/検証」、「失敗の筋」、「リスクとセキュリティへの影響」を今の head に合わせる。前の版の結果は本文に残さない。
