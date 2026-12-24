# 検査・コミット・push・Draft PR

skill `implement-issue` の手順 6・7で読む。「決まり」「止まる条件」「手順 N」「ターンの終わりの状態の行」は `SKILL.md` の節を指し、「詳細文書」は `docs/agents/implement-issue-details.md` を指す。止まる条件の正本は `SKILL.md` である。

## remote の先端を取り込む

main の取り込みなど、手元以外からの push で PR ブランチの remote の先端が進んでいることがある。修正の round（remote に PR ブランチがある 2 round 目以降）では、修正を始める前、作業ツリーに未コミットの変更が無いうちに、PR ブランチの remote の先端を fetch し、進んでいれば fast-forward で取り込む。手元の先端は前の round の push の後に `scripts/agent-gh-resign` が remote と同じコミットに付け替えているため、fast-forward できる。初回（remote にブランチがまだ無い）はこの段を飛ばす。

```bash
scripts/agent-gh dev git fetch origin <ブランチ>
scripts/agent-gh dev git merge --ff-only origin/<ブランチ>
```

## 検査して push する

修正を終えたら、この round の実装コミットを push する:

```bash
mise run verify > <scratchpad>/verify.log 2>&1; echo "exit=$?"
scripts/agent-gh dev git add <files>
scripts/agent-gh dev git commit -m "<type>: <英語の要約>"
scripts/agent-gh dev git fetch origin main
scripts/agent-gh dev git fetch origin <ブランチ>   # 2 round 目以降だけ
mise run pr-size
scripts/agent-gh dev git push origin HEAD
```

- 再署名は `scripts/agent-gh` の push 後に自動で行われる。push 自体が成功して再署名に失敗したとき、`scripts/agent-gh-resign` をエージェントが直接再実行しても App のトークンは渡らないため、その実行は同じ branch と head に対する retry に数えない。人間の `gh` ログインが見える環境で直接再実行することも禁止する。この禁止は、個人トークンへの黙ったフォールバックを防ぐためのもので、人間の共同開発者が自分の名義で行う操作を制限しない。現在は App の認証を保ったまま手で retry する経路がないため、自動の再署名が失敗したら retry せず、「止まる条件」の表の再署名失敗の行に従って `needs-human` で止まる。初回と retry の 2 回連続で失敗したとき、または再署名が技術的に不可能と分かっているときだけ、`PELWAY_AGENT_SKIP_RESIGN=1` を付けて push してよい。使ったときは、失敗の evidence（`scripts/agent-gh` の終了コードと再署名失敗の stderr の該当行など）と理由を実装者メモまたは PR 本文に書く。GitHub API で表現できない commit が署名なしのまま残る場合は manual skip ではなく technical limitation として扱う。
- ローカルのブランチ名が PR ブランチと違うとき（別名の作業ツリーで引き継いだとき）は、push の前に詳細文書の「手順 6 の詳細」の「ローカルのブランチ名が PR ブランチと違うとき」を読む（実装コミットの push 先を `HEAD:<PRブランチ>` に置き換える）。
- 修正の round では、push の前の段で PR ブランチの remote の先端をもう一度 fetch し、修正の間にまた進んでいれば（`scripts/agent-gh dev git merge-base --is-ancestor origin/<ブランチ> HEAD` が非 0）、詳細文書の「手順 6 の詳細」の「push の前に PR ブランチの remote の先端が進んでいたとき」のとおり merge で取り込む。rebase や force push はしない。
- `mise run verify` は既定で差分ベース（`scripts/verify-plan.ts`）の必要な検査だけを実行し、未分類のパスや共通設定の変更時などは fail-closed で 3 グループ全体を実行する。全体実行は `mise run verify -- --all`（別名 `mise run verify:all`）、対象確認だけは `mise run verify -- --dry-run`（別名 `mise run verify:plan`）。全体実行では出力が 1 万行を超え、手元で約 2〜3 分かかる（ビルドのキャッシュが冷えているときや他のビルドと競合するときは 20 分を超える）。コマンドの時間制限を 10 分（600 秒）にするか、バックグラウンドで実行して完了の通知を待つ。出力はファイルに書き出し、全部は読まない。読むのは終了コード、`grep -nE 'FAIL|ERROR' <scratchpad>/verify.log` の行、最後の要約の行（`tail -n 3 <scratchpad>/verify.log`。通れば `Finished in <秒>s`）だけにする。
- `mise run verify` が失敗したらコミットしない。直してからやり直す。失敗が自分の変更と無関係に見えるときは、詳細文書の「手順 6 の詳細」の「verify の失敗が自分の変更と無関係に見えるとき」を読む。
- 差分がミューテーションテスト対象の crate（`.cargo/mutants.toml` の examine_globs）のロジックに触れるときは、詳細文書の「手順 6 の詳細」の「ミューテーションテスト対象の crate に触れるとき」を読む（`mise run mutants:diff`）。
- `mise run pr-size` はコミット済みの差分だけを数える。必ずコミットの後、push の前に実行する。追加 800 行または削除 2000 行の上限を超えたときは push しない。`scripts/agent-gh-pr-size-gate` は上限超過の push を常に止めるため、Draft PR を作るための push もしない。
- 上限を超えたら、「止まる条件」の表の pr-size の行のとおり止まる。Issue のコメントには、分割案（PR ごとの範囲と見込み行数）、手元の head の SHA（`git rev-parse HEAD`）と tree SHA（`git rev-parse HEAD^{tree}`）、`git diff --stat origin/main...HEAD` の出力を書く。
- 分けるとき（hatai が分割を選んで PR を複数に分けて出すとき）は、Issue に hatai が書いた未編集の `<!-- split-plan -->` のコメントが入るまでレビューを委託しない（手順 8）。「止まる条件」の表の pr-size の行の決まりである。レビュー担当は hatai が書いた未編集の `<!-- split-plan -->` だけを分割の根拠に数え、実装担当が止まりのコメントに書いた分割案は数えないため（skill `review-pr` の手順 1）。
- 積み上げ PR（分割計画で親 PR のブランチに積む PR。GitHub 上の base が main ではない PR）では、詳細文書の「手順 6 の詳細」の「積み上げ PR」の測り方で測る（`mise run pr-size` のままでは親 PR の差分まで数える）。

## push 後の head を確かめる

次に、実装コミットを push した後の PR の head の SHA を確かめる（push 後は `scripts/agent-gh-resign` による署名付け替えで SHA が変わることがあるため、必ず push 後の値を取る。PR がすでにある round では `scripts/agent-gh dev pr view <PR 番号> --json headRefOid --jq .headRefOid`。初回は PR 番号がまだ無いので `scripts/agent-gh dev git rev-parse HEAD`。再署名で付け替わったときもローカルの ref は同じコミットに移る）。この値を PR 本文の sha（手順 7）と委託（手順 8）に使う。

- 反論だけで直すものが無い round（手順 9「Request changes のとき」の「反論するとき」。実装担当の反論も hatai の反論も同じ）では、実装の変更が無いため verify・コミット・push・pr-size を新たに行わない。`[rebuttal]` のコメントを投稿し、head を動かさずに同じ head のレビューを再委託する。この再委託のレビューは新しいラウンドに数える（数え方の正本は skill `command-team` の「レビューのラウンド」）。

## Draft PR を作る

PR 本文の「失敗の筋」は、手順 4 の下書きから、最終的な差分に関係するものを残し、実装中に見つけた筋を足して書く。修正の round では、レビューの再委託の前に今の差分に合わせて直す。

`write-pull-request` skill に従って本文を書き、Draft で作る。日本語を含むタイトル・本文・コメントは exec のコマンド引数に書かずファイル経由で渡す決まり（write-pull-request の「定期ルール」）に従うこと。特にタイトルは `--title` に日本語を書かず、英語の仮タイトルで作成したあと `scripts/agent-gh dev api --method PATCH ... --input <JSON ファイル>` で日本語タイトルを設定する。本文の「概要」の最後に `Closes #<N>` を入れる。差分に確かめ方を弱める変更（skill `review-pr` の手順 2「確かめ方を弱める変更」の一覧）があるときは、「変更内容」に見出し「確かめ方を弱める変更」を立て、変更ごとにファイルと行・何をしたか・その理由を書く。理由が書かれていない変更は QA で不合格になる（レビューでの扱いは skill `review-pr` の手順 2 の同じ箇所）。修正 round で増えたときも書き足す。本文の「対象」の最後に、次の 1 行を必ず入れる。値は、指揮役の指示の 2 行目 `Assigned: role=implement agent=... model=... effort=...` から写す（`role=implement` を除いた残りを、順番も表記も変えずに書く）。指示に `Assigned:` の行が無いときは `model=unknown effort=unknown` と書く。

```
Implementer: agent=<opencode|devin> model=<モデル名> effort=<effort>
```

修正依頼で effort が変わったときは、「対象」の行を新しい値に書き換える。

受け入れ条件がスクリーンショットや画像の添付を求めるときは、PR 本文に画像の証拠を書く前に `docs/agents/pr-image-attachments.md` の手順に従う。

```bash
scripts/agent-gh dev pr create --draft --title "wip" --body-file - <<'EOF'
...
EOF
```

（作成後、PR のタイトルを `api --method PATCH --input` で日本語に設定する。手順の詳細は write-pull-request skill の手順 3 を参照）

ローカルのブランチ名が push 先と違うとき（手順 6 で `HEAD:<PRブランチ>` に push したとき）は、詳細文書の「手順 7 の詳細」の「ローカルのブランチ名が push 先と違うとき」のとおり `pr create` に `--head <PRブランチ>` を付ける。作成後に `scripts/agent-gh dev pr view <PR 番号> --json headRefName --jq .headRefName` が、最初の指示に書かれた push 先の `<PRブランチ>` と同じことを確かめ、違えば止まる条件と同じ扱いにする。

修正依頼の場合は PR を作り直さない。push したあと、詳細文書の「手順 7 の詳細」の「修正依頼の round」のとおり `python3 -I scripts/pr-body-update <PR 番号> --verified <sha>` で本文の sha を書き換え、「確認方法/検証」の表・「失敗の筋」・「リスクとセキュリティへの影響」をその round の結果に合わせる。

PR 本文の「レビューと QA」には round の履歴を書かず、最後に検証した sha だけを書く。round の履歴の正本はラウンドサマリーのコメント（手順 9）とする。

PR を作ったら、実在することを確かめる。

```bash
scripts/agent-gh dev pr view <PR 番号> --json number,isDraft,author --jq '{number, isDraft, author: .author.login}'
```

`author` が `app/pelway-dev` でなければ、止まる条件と同じ扱いにする。

主担当の継続の 2 週間試行が有効な期間は、`docs/agents/command-team-details.md` の「主担当の継続の 2 週間試行」（「指名と選択手順・交代規則」）に従って主担当と副担当を選び、`[review-owner]` の指名コメントを残す。有効な指名コメントがすでにあるときは書き直さず、その記録を使う。試行が有効でないときは指名コメントを残さない。

PR を作るたびに、T3 のスレッドにそのスレッドの PR を全部紐付ける（`link_pull_requests`。最後の 1 つだけでなく、そのスレッドが作った PR 全部を紐付ける。マージでスレッドが自動的に settle される）。

## マージしない

main に push しない。PR をマージしない（マージは Trunk Merge Queue が行い、キューへの投入は指揮役か hatai が行う。自分の PR に `/trunk merge` を投稿しない。skill `command-team` の「マージ」）。
