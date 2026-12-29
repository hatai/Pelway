---
name: write-pull-request
description: "Use when creating a new GitHub pull request or fixing the title/body of an existing one. Keywords: PR, pull request, プルリクエスト, PR 作成, PR タイトル, PR 本文, PR 説明, gh pr create, gh pr edit, レビュー依頼, review request"
---

# Write Pull Request

Claude Code Projects のスレッド（`mcp__hearthbot__` のツールがある）では、先に skill `claude-code-projects` を読み、T3 Code 前提の手順を読み替える。

GitHub PR のタイトルと説明本文を書く・直す手順。
情報源はその時点の実際の差分。作業メモ、過去のドラフト、自分の記憶ではない。

## 使うとき

- GitHub に新しい PR を作るとき
- 既存 PR のタイトル・本文を直すとき

## 定期ルール(毎回守る)

- この手順の中では PR をマージしない。マージはこの手順のあとで、`AGENTS.md`「Agent workflow」の「Merge」に従って行う。`git push` / `git fetch` はしてよい。
- worktree の外への書き込みは、許可が出ても実行しない。
- `rm -rf` は、許可が出ても実行しない。
- 使ってよいネット / `gh` は `gh pr list` / `gh pr view` / `gh pr create` / `gh pr edit` / `gh issue view` / `gh issue comment` / `gh issue edit` / `gh search repos` / `gh search code` だけ。例外は `gh api` のうち、対象リポジトリの PR の読み取りとその PR のタイトル・本文の更新に限る（`repos/<owner>/<repo>/pulls/<番号>` への GET と PATCH だけ。手順 3 のタイトルの設定と、`gh pr edit` が使えないときの本文の更新）。これ以外のネット接続はしない。
- `gh` と `git` は、ログイン済みの普通のものを使う。
- AI 開発チームのエージェントが作る PR は Draft にする（`--draft`）。
- 日本語を含む文字列（PR タイトル・本文・コメント・Issue 本文等）は、exec のコマンド引数（`--title "..."` など）に書かず、必ずファイル経由（`--body-file`、`api --input` 等）で渡す。実行環境によっては、引数の日本語が `\uXXXX` エスケープのまま届き、エスケープ文字列がそのままタイトルや本文に載るため。
- 迷ったら質問で止まらず、記録に書いて進める。実装担当の実装者メモは implement-issue の定める implementer-record コメントに書き、それ以外の作業ログは `docs/worklogs/YYYY-MM-DD-<slug>.md` に書く。
- PR 作成・更新中は、製品コード、他ブランチ、他 worktree、無関係な既存 PR を変えない。スキル本文も、このスキルを「使う」作業の目的外では直さない。

## 手順

### 1. 事実を集める(必須・書く前に)

```
git branch --show-current
git rev-parse HEAD
git diff --stat <base>...HEAD
git diff <base>...HEAD
```

- base が不明なら `git log --oneline <候補>..HEAD` や最初の分岐点で確認する。
- 現在の HEAD sha を必ず取り直す。本文やメモに書いてあった古い sha を使わない。
- ブランチ・push 済みか・base 側の取り込み状況など、リポジトリの状態に関する記述は git の実出力で確認した事実だけを書く。推測で状態を説明しない(「main は取り込み済みのはず」等は書かない)。
- 差分は base...HEAD を今読む。「前回こう変えたはず」という記憶で書かない。

### 2. 既存 PR の有無を確認

```
gh pr list --head <ブランチ名>
```

- 既存がある → 下の「既存の本文を書き換える」の順で本文を更新し、タイトルは手順 3 の `api --method PATCH --input` で更新する。重複 PR を作らない。
- 無い → `gh pr create --draft`。元の Issue の担当者を `gh issue view <Issue 番号> --json assignees --jq '[.assignees[].login] | join(",")'` で読み、出た値を手順 4 の `--assignee` に渡す。元の Issue が無い PR では `@me` を渡す。元の Issue に担当者がいなければ `--assignee` を付けず、報告に書く。

#### 既存の本文を書き換える

書き換えは本文全体を置き換えるので、読んだ後にほかの人やエージェントが足した行を消すおそれがある。次の順に行う。

1. 今の本文と head を読み、その本文を元に新しい本文を作る。

   ```bash
   gh pr view <番号> --json body,headRefOid > <scratchpad>/pr-before.json
   ```

2. 書き換える直前に同じものを読み直して比べ、同じときだけ、同じコマンドの中で書き換える。

   ```bash
   gh pr view <番号> --json body,headRefOid > <scratchpad>/pr-now.json &&
     cmp <scratchpad>/pr-before.json <scratchpad>/pr-now.json &&
     gh pr edit <番号> --body-file <新しい本文のファイル>
   ```

3. `cmp` が違いを出したら書き換えず、1 に戻って最新の本文から作り直す。head が変わっていたら、手順 1 の「事実を集める」からやり直す。

### 3. タイトルを書く

- タイトルは必ず日本語で書く。簡潔で分かりやすいものにする。
- 変更の中身が一目で分かるように書く。
- 内部の回次(r3 など)、段階名(段階B-2 など)、チケットID だけのタイトルにしない。
  回次や ID は、どうしても必要なら題名の補助として末尾に置く。
- 悪い例: 「QA-GDPR-02 r3: 参照列と本文 canary の修正」(工程名が主体)
- 良い例: 「翻訳本文の canary 指定値を原文と一致させ、参照列の走査を symlink 対応に修正」
- タイトルに日本語を使うとき、`--title` の引数には日本語を書かない。PR 作成時は英語の仮タイトル（例: `wip`）を `--title` に渡し、作成後に日本語タイトルをファイル経由で設定する。`<scratchpad>` は、作業ツリーに含まれない一時ファイル置き場（実行環境が指定する作業用ディレクトリ。指定が無ければ `mktemp -d` で作る）に読み替える:

```
cat > <scratchpad>/pr-title.json <<'EOF'
{"title": "<日本語タイトル>"}
EOF
gh api --method PATCH /repos/hatai/Pelway/pulls/<PR 番号> --input <scratchpad>/pr-title.json
```

- 既存 PR のタイトルを直すときも同じく `api --method PATCH --input` を使う。`pr edit --title` に日本語を渡さない。

### 4. 本文を書く

本文は `.github/pull_request_template.md` の構成に従う。
`gh pr create` / `gh pr edit` はテンプレートを自動適用しないので、
テンプレートを読み、各セクションを diff の事実で埋める。
セクションの追加・削除・順序変更はしない。HTML コメントは残してよい。

構成の要点(詳細はテンプレート側が正):

1. **概要** — 何を、なぜ変えたか。最初に読む 2〜3 文。Issue に紐づく PR は末尾に `Closes #<N>` を入れる(implement-issue 手順 7 の慣行)。
2. **変更内容** — diff から読み取った変更点を箇条書き。ファイル/機能単位。
3. **確認方法/検証** — レビュアーが自分で確認する手順。Issue の受け入れ条件に「→」の確かめ方(テスト名・コマンド・確認の手順)が付いている条件は、ここでその結果と対応させる(条件の書き方は write-issue の「受け入れ条件の書き方」)。
4. **失敗の筋** — 実装前に考えた失敗の筋を出発点に、最終的な diff と検証結果に照らして書く。最終版の設計に関係する筋は、試験や確認で防げていても残し、関係しなくなった筋だけを外す。各筋は次の 2 行組で書く。

   ```markdown
   - 失敗の筋: <どの入力・操作・状態で、何がどう失敗するか>
     確かめ方: <テスト名、実行コマンド、確認するファイルと箇所、または手順が分かる手作業の確認>
   ```

   筋を考えるときは、不正な入力や状態、中断、部分書き込み、権限の失敗、再試行と冪等性、リソース枯渇、古い状態を例に確かめる。該当なしのときは `- なし（理由: <理由>）` と書く。implementer-record コメントの失敗の筋は出発点であり、転記せず、最終的な diff と検証結果に照らして書き直す。
5. **リスクとセキュリティへの影響** — 壊れたときや悪用されたときの影響と対応を書く。各影響は次の 2 行組で書く。

   ```markdown
   - 影響: <どの権限、データ、利用者、運用にどう影響するか>
     対応: <軽減策、戻し方、回復方法、または受け入れる理由>
   ```

   影響を考えるときは、認可と読める人の規則、秘密と認証情報、データの境界とプライバシー、ファイルシステムと外部通信、GitHub Actions・CI・フック、agent の指示と信頼できない入力、入力の上限とリソース枯渇、データの消失と整合性を例に確かめる。影響が大きいほど、対応と根拠を具体的に書く。状態を変える変更や簡単には戻せない変更では、戻し方か回復方法を `対応:` に書く。攻撃手順、悪用できる入力、未修正の弱点の詳細は書かない。該当なしのときは `- なし（理由: <理由>）` と書く。
6. **レビューと QA** — 事実と sha のみ記載(下のルール参照)。round の履歴は書かない。実装担当の PR では、最後に検証した sha だけを書く(implement-issue 手順 7)。最後に検証した sha は ``最後に検証した sha: `<sha>` `` の形で 1 行に書く。修正を push したら、この行と「対象」の HEAD の行の sha を今の値に書き換える。
7. **対象外** — この PR で触れていないこと、後回しにしたこと。
8. **対象** — ブランチ名と、手順 1 で取った現在の HEAD sha。HEAD の sha は ``HEAD: `<sha>` `` の形で 1 行に書く。実装担当の PR は末尾に `Implementer:` 行を置く。値は指揮役の指示の `Assigned:` 行から `role=implement` を除いて写し、指示に `Assigned:` 行が無いときは `model=unknown effort=unknown` とする(書式は implement-issue 手順 7)。

失敗の筋は「どう壊れるか」、リスクとセキュリティへの影響は「壊れたときや悪用されたときの影響」を書く。同じ事象でも、観点が違えば両方に書いてよい。

本文は heredoc で渡す（`--body-file -` はファイル経由のため、日本語本文をこの形で渡してよい）。`--title` には日本語を書かず、手順 3 のとおり英語の仮タイトルを渡す:

```
gh pr create --draft --assignee "<担当者>" --title "wip" --body-file - <<'EOF'
...本文...
EOF
```

### 5. 誠実さのルール(絶対)

- 未検証の項目を「合格」「OK」と書かない。
- テスト結果を作り話さない。書いてよいのは実際に実行したコマンドと出力のみ。
- 件数・行数などの数値は、diff や実際に実行したコマンドの出力からその場で数え直す。メモや記憶の数値を転記しない。確信が持てない数値は「約」を付けるか書かない。
- QA 記録には、その検証を実行した時点の sha を明示する。
- 「GDPR準拠」など、検証していない適合性・認証の主張を書かない。
- 不確実なことは「未検証」と明記する。
- 根拠・事例を書くときは、一次記録（diff、実際に実行したコマンドと出力、Issue・PR のコメント）からの引用を付ける。引用で裏付けられない内容は「想定」と明記する。

### 6. 作成・更新後に報告する

PR URL、タイトル、本文全体をそのまま報告する。
