# 変更の段階とレビューの委託

skill `command-team` の「変更の段階」「レビュー担当と effort」「レビュースレッドの settle」「レビュー待ちの滞留」で、段階を決める・レビューを頼む・後片付けをするときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。「詳細文書」は `docs/agents/command-team-details.md` を指す。止まる条件の正本は `SKILL.md` の「止まる条件」である。

レビューの回数、担当の数、省ける PR、指摘の分類は `AGENTS.md`「Hard rules」の「Agent workflow」が正本で、手順は skill `review-pr` にある。ここには書かない。

## 変更の段階

PR ごとに変更の段階を 1 つ決める。この節が段階の正本である。段階は、実装者メモを省けるか（軽だけ。AGENTS.md「Agent workflow」）と、下の effort とモデルを決めるために使う。レビューの担当の数やマージの条件は、段階では変わらない。

| 段階 | 当てはまる変更 |
|---|---|
| 軽 | 文書・スキルの文言・作業記録・文言の試験（`*-docs.test.sh`）だけ。レビュー・マージの手順を定める文書（一覧は判定スクリプト）と、ほかの試験は除く |
| 標準 | 軽にも重にも当たらない変更 |
| 重 | 認証・認可・権限・承認、秘密情報、外部通信、テナント分離、DB、監査、`unsafe`、`.github/`、`AGENTS.md`、`agent-team.policy.toml` の変更。文書でも、権限・承認・レビューの要否・マージの条件・止まる条件・秘密の扱いの意味を変えるもの |

main の版の `.agents/skills/review-pr/high-risk-triggers --tier` に変更ファイルの全件（rename 前のパスを含む。`gh api --paginate repos/hatai/Pelway/pulls/<M>/files` で読む）を渡し、出た段階を下限とする。差分の内容が重の行に当たれば重に上げる。迷うものは上の段階にする。

## レビューの委託

レビューは PR の作成者が頼む（skill `implement-issue` の `references/review.md`）。指揮役が頼むのは、指揮役が自分で作った PR、調査の報告の PR、依存更新の bot（Dependabot・Renovate）の PR、認可条件を通った fleet 外の作成者の PR だけで、runbook の「レビューを始める」で立てる。頼み方と、結果が返らないときの扱いも、作成者の手順と同じである。

### 担当

- 担当の数は AGENTS.md の「Number of reviewers」で決める。
- 使える担当と並びは、`scripts/agent-team-config effective <login>` の `[developers.<login>.priority.review]` から読む。1 人の PR は `normal` の先頭から PR 番号の偶奇で交互（偶数は先頭、奇数は次）、2 人の PR は `high_risk` の先頭から 2 人にする。
- 使えない担当の番では、同じ並びの次の担当に回す。
- 実装した担当と同じ担当のレビューを付けない（Devin CLI が実装した PR に Devin CLI、Claude が実装した PR に Claude を付けない）。
- 使える担当が 1 人もいなければ、文書だけの PR を除いて、投入せずに人間に知らせる。

### effort

追加行が 200 以下で、変更の段階が重でも仕様（`docs/superpowers/specs/`・`docs/adr/`）の変更でもない PR は既定、それ以外は `high` にする。2 回目のレビューも、1 回目と同じ担当と effort で頼む。

### Codex のモデル

選び方の正本。ほかの文書はここを参照する。上から見て、最初に当たった行を使う。

| 条件 | モデル |
|---|---|
| 追加行が 200 を超える、変更の段階が重、または skill `review-pr` の手順 2 で `security-review` を行う条件に当たる | `gpt-6.2-sol` |
| 文書だけの PR（`gh pr diff <M> --name-only` の全行が `.md` で終わる） | `gpt-6-luna` |
| それ以外 | `gpt-6.1-terra` |

`gpt-6.2-astra` は使わない。コストが `gpt-6.2-sol` の 4 倍で、セキュリティの評価は `gpt-6.2-sol` の方が高い（出典は Issue #563）。

### Claude のモデル

選び方の正本。ほかの文書はここを参照する。`effective` の `[agents.claude].models` の先頭を使う。条件ごとの使い分けはしない。

## レビュースレッドの settle

レビューが終わったスレッドを未 settle のまま残さない（runbook 9 の「片付け」と同じ決まり。settle しないと worktree も残る）。settle は `t3_thread_organize`（`action: settle`）で行う。

- 指揮役が自分で立てたレビュースレッドは、結果を読み、2 回目を頼まないと決まったら settle する
- 実装スレッドが `delegate_task` で立てた子タスクは、実装スレッドの内側で settle される。指揮役は settle しない
- `needs-human` 中のスレッドと、止まっている・迷走中のスレッドは settle しない

## レビュー待ちの滞留

PR ごとに skill `pr-watch` の `pr-digest` を出し、`review-wait` 行（レビュー待ちの経過時間と起点の時刻）で見る。起点は PR が最初にレビュー可能になった時刻で、担当を替えても戻らない（形式は skill `pr-watch`）。

目安の 24 時間を超えた PR は、その時点の指揮役（正本の Grok Bot、代行中は代行者）が、その場で次のどちらかを行う。

- 実装担当の PR: 実装スレッドが実行中か、レビューの子を待っているか、止まっているかを `t3 thread list` と `t3 thread show` で確かめる。止まっていれば再開を指示するか、runbook 7 のエスカレーションに進む。実装スレッドが動けないときは、詳細文書の「外部からのレビュースレッド投入」に従う
- 指揮役が頼む PR: レビュー担当を割り当てる
