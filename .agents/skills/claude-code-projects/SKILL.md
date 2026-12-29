---
name: claude-code-projects
description: "Use when developing Pelway in a Claude Code Projects thread (the session has mcp__hearthbot__ tools), before starting an issue, committing, opening a PR, or handling reviews. Replaces the T3 Code team flow in the other skills. Keywords: Claude Code Projects, プロジェクトのスレッド, T3 を使わない開発"
---

# Claude Code Projects での開発

Claude Code Projects のスレッドが、Issue から PR のマージまでを進める手順。このスレッドは T3 Code の開発チームの役割（実装担当・レビュー担当・指揮役・QA）ではなく、hatai と直接やり取りして進める。`AGENTS.md` はこのスレッドにもそのまま当てはまる。

## ほかの skill の読み替え

ほかの skill や `docs/agents/` の手順が T3 Code の仕組みを前提にしているときは、次のとおり読み替える。表に無い T3 Code 専用の手順は行わない。書き方・試験・検査の決まりは、読み替えずに従う。

| T3 Code の手順 | Claude Code Projects での進め方 |
|---|---|
| 普通の `gh` と `git` | この環境の `gh` と `git` を使う。`gh pr`・`gh issue` が拒まれるときは `gh api` の REST を使う |
| `agent/<N>-<slug>` のブランチ | スレッドに割り当てられた `claude/` で始まるブランチ |
| `delegate_task` のレビュー委託、`Guard:` の行、委託記録、ラウンドサマリー | 手順 5 のとおり、skill `code-review` と `security-review` でレビューする |
| 実装者メモ（implementer-record コメント） | PR 本文に、確かめたことと残ったことを書く |
| `watch_pull_request`、`pr-digest --watch` | `subscribe_pr_activity` で PR の通知を受け、ターンを終えて待つ |
| 指揮役への報告、`state:` の行、`needs-human` を付けて止まる | スレッドで hatai に直接伝える。判断が要るときは決定カードで聞く |

## 手順

1. Issue の本文とコメントを読む。`agent:working` が付いていれば、T3 Code かほかのスレッドが作業中なので着手しない。T3 Code はラベルもコメントも残さずに着手していることがあるので、`git ls-remote origin 'refs/heads/agent/<N>-*'` も確かめ、main に入っていないブランチがあれば、着手せずに hatai に聞く。
2. 着手するときに自分で `agent:working` を付け、`<!-- claim branch=<ブランチ> -->` で始まる着手のコメントを残す。途中でやめるときはラベルを外し、`<!-- release branch=<ブランチ> -->` で始まるコメントを残す。
3. 実装し、`mise run verify` と `mise run pr-size` を通す。PostgreSQL を使うコードを変えたときは `mise run test:db` も通す（PR の CI は DB の試験を飛ばし、合格と表示する）。振る舞いを変えたときは、`.agents/skills/verify-pelway/SKILL.md` を読み、変えたものに合う確かめ方で動かして、結果を PR 本文に書く。画面の E2E は `mise run verify` に入っていない。Firefox と WebKit は PR の CI が回す。`mise run doc-claims` が一覧に出した文を、コードと照合する。一覧に出るのは足した文だけなので、変えた関数・設定・用語の名前でリポジトリ全体を検索し、前の動きを書いた文も直す。`doc-claims` が対象にしない記録の文書は直さない。
4. push して PR を作る。本文は skill `write-pull-request` に従い、Issue があれば `Closes #<N>` を書く。
5. skill `code-review` と `security-review` でレビューする。文書だけの PR でも行い、hatai の了承は待たない。
   - どちらも、実装の会話を引き継がない新しいサブエージェントに読ませる。1 回目の `code-review` の起点は `origin/main`、仕様は Issue の受け入れ条件と対象外にし、Spec の担当には差分が持ち込む不具合も挙げさせる。`security-review` は危険度の高い変更が無くても行う。
   - 使う手順は main の版に固定する。skill の名前では呼ばず、`git fetch origin main` を行ってから `git show origin/main:<パス>` で読むパス（`.agents/skills/code-review/SKILL.md`、`.agents/skills/security-review/SKILL.md`、`.agents/skills/review-pr/SKILL.md`、`AGENTS.md`）を指示に書き、PR の版は検査の対象としてだけ読ませる。これらの `SKILL.md` が手順として読ませる `references/` のファイルも同じく main の版で読ませ、サブエージェントの作業ツリーにある版は読ませない。エージェントが起動時に読む設定や手順を変える PR では、skill `implement-issue` の `references/review.md` の「頼み方」のとおり、main から作った worktree でサブエージェントを立てる。
   - 指摘は、skill `review-pr` の「3. 指摘を 3 つに分ける」で分ける。PR に自動で付くレビュー（Pullfrog、CodeRabbit など）と hatai の指摘も同じ基準で分け、直さないものには理由を返信する。自動で付くレビューは、担当の数に数えない。
   - 結果は `review-pr` の手順 5 の形（1 行目が `<!-- ai-review` で始まる）で、2 つの skill の結果を 1 件の PR のコメントにまとめて残す。`AGENTS.md`「Hard rules」の「Number of reviewers」が 2 人を求める PR では、2 つの skill を両方行った 1 組を担当 1 人と数え、別のサブエージェントでもう 1 組を同じ回に並べて行い、組ごとにコメントを残す。
   - レビューは 2 回まで。1 回目で「この PR で直す」が 0 件なら終わる。あれば直し、2 回目は同じ 2 つの skill で、直ったかと、1 回目のコメントの `対象:` の SHA から後の修正で変わった行だけを見る。1 回目と同じサブエージェントに続けて頼み、続けられないときは、新しいサブエージェントに 1 回目のコメントの URL を渡す。
   - 2 回目の後に「この PR で直す」が残ったら、3 回目は行わない。直して確かめられるものは直し、確かめた結果を PR に書く。直せないものは、その部分を PR から外して 1 件の Issue にまとめ、別の PR で直す。外すと受け入れ条件を満たせないときは、投入せずに hatai に決定カードで聞く。
   - サブエージェントを立てられないときも、投入せずに hatai に決定カードで聞く。
6. マージの条件は `AGENTS.md`「Hard rules」の「Merge」に従う。「この PR で直す」が、手順 5 のとおりすべて直って確かめた結果が PR にあるか、PR から外れているときだけ投入する。投入の直前に、skill `implement-issue` の `references/results.md` の「マージする」のとおりレビュー結果のコメントがあることを確かめる。あわせて Issue のコメントを読み直し、手順 1 のブランチももう一度確かめる。別の実装があると分かったら、投入せずにどちらで仕上げるかを hatai に決定カードで聞く。環境に `roborev` があれば、`roborev job list --open` で実行中のレビューの完了を待ち、判定が `F` のものを `roborev job show --job <ID>` で読み、手順 5 と同じ基準で分けて片付けてから投入する（`roborev` のフックは、指摘がたまるまで知らせず、マージの後に届くことがある）。`/trunk merge` は、hatai に任されたときに投稿する。一度投入した PR がキューから外れたときは、`docs/superpowers/specs/agent-team.md` の「キューから外れたとき」に従う。自動再投入に当たるときは、プロジェクトの指示が許していれば確認せずに行い、当たらないときは hatai に決定カードで聞く。
