# 検査・コミット・push・Draft PR

skill `implement-issue` の手順 6・7 で読む。「止まる条件」「手順 N」は `SKILL.md` の節を指し、「詳細文書」は `docs/agents/implement-issue-details.md` を指す。

## 検査して push する

remote に PR ブランチがあるときは、修正を始める前に `git fetch origin <ブランチ>` と `git merge --ff-only origin/<ブランチ>` で先端を取り込む（レビュー担当が文書を直していることがある）。

```bash
mise run verify > <scratchpad>/verify.log 2>&1; echo "exit=$?"
git add <files>
git commit -m "<type>: <要約>"
git fetch origin main
mise run pr-size
git push origin HEAD
```

- `mise run verify` は既定で差分に関係する検査だけを実行し、未分類のパスや共通設定の変更では全体を実行する。全体の実行は `mise run verify -- --all`、対象の確認だけは `mise run verify -- --dry-run`。全体の実行は約 2〜3 分、ビルドのキャッシュが冷えていると 20 分を超えることがある。時間制限を 10 分にするか、バックグラウンドで実行する。
- 出力はファイルに書き出し、終了コード、`grep -nE 'FAIL|ERROR' <scratchpad>/verify.log` の行、最後の要約の行だけを読む。
- verify が失敗したらコミットしない。直してからやり直す。失敗が自分の変更と無関係に見えるときは、詳細文書の「verify の失敗が自分の変更と無関係に見えるとき」を読む。
- 差分がミューテーションテスト対象の crate（`.cargo/mutants.toml` の examine_globs）のロジックに触れるときは、詳細文書の「ミューテーションテスト対象の crate に触れるとき」を読む。
- push の前に `mise run doc-claims` を実行し、一覧に出た文を消す・参照に替える・コードと照合する（`AGENTS.md` の「Docs hold what code cannot」）。
- ローカルのブランチ名が PR ブランチと違うときは、`git push origin HEAD:<PRブランチ>` にする。
- push が、remote の先端が進んでいて断られたら、`git fetch` と `git merge origin/<ブランチ>` で取り込み、verify をやり直してから push する。rebase や force push はしない。

## 行数

`mise run pr-size` はコミット済みの差分だけを数える。コミットの後、push の前に実行する。

- 目安の追加 800 行・削除 2000 行を超えても、追加 1000 行・削除 2500 行までは警告だけなので、そのまま進める。
- それを超えると失敗する。自分で分け方を決めて PR を分割する。hatai の承認は要らない。行数を合わせるために、テスト・受け入れ条件の確認・説明を削らない。
- 分けたら、PR ごとの範囲を Issue にコメントし、各 PR の本文に、その PR が受け持つ受け入れ条件を書く。Issue を閉じるのは最後の PR だけとし（`Closes #<N>`）、ほかは `Part of #<N>` と書く。
- 別の PR のブランチに積む PR は、詳細文書の「積み上げ PR」のとおり測る。

## Draft PR を作る

skill `write-pull-request` に従って本文を書き、`gh pr create --draft --title "<タイトル>" --body-file <ファイル>` で作る。

- 本文の「概要」の最後に `Closes #<N>` を入れる。
- 「失敗の筋」は、手順 4 の下書きから最終的な差分に関係するものを残し、実装中に見つけた筋を足す。
- 差分に確かめ方を弱める変更（skill `review-pr` の `references/checks.md` の一覧）があるときは、「変更内容」に見出し「確かめ方を弱める変更」を立て、ファイルと行・何をしたか・理由を書く。
- 「対象」の最後に `Implementer: agent=<名前> model=<モデル名> effort=<effort>` の行を入れる。分からない値は `unknown` と書く。
- 受け入れ条件が画像を求めるときは、`docs/agents/pr-image-attachments.md` に従う。
- 作った PR は、T3 ではすべてスレッドにリンクする。

既存の PR を直したときは PR を作り直さず、本文の「確認方法/検証」「失敗の筋」「リスクとセキュリティへの影響」と最後に検証した sha を、今の差分に合わせて書き換える（`gh pr edit <N> --body-file <ファイル>`）。
