# 再構築のベースライン（Phase 0）

Issue #906（親 #905）の記録。再構築の Phase 1 以降は、定義の重複の進み具合とトークンの比較にこの文書の数値と数え方を使う。数え直すときは、下の「数え方」を変えずに同じ手順で数え、結果をこの文書の末尾に追記する（数え方を変えたら、変えた理由と新旧の両方の数値を書く）。

- 計測した main のコミット: `a00133ce`（2026-12-01）
- トークンの集計日: 2026-12-01

## 1. 定義の重複

### 結果

「重複 0」の分母は **45**（下の表の「再記述」の合計）。正規化（Phase 1）は再記述を正本への参照に置き換える作業なので、再記述が 0 になれば「重複 0」に達する。正本と参照は正規化の後も残るため、分母に入れない。

| # | 定義 | 正本（ファイルと節） | 候補の節 | 正本 | 再記述 | 参照 | 別用法 |
|---|---|---|---|---|---|---|---|
| 1 | 有効な Approve | skill `command-team`「hatai のレビューの扱い」 | 21 | 1 | 10 | 10 | 0 |
| 2 | 実行の投稿 | skill `implement-issue` 手順 8「レビューを委託する」 | 14 | 1 | 4 | 9 | 0 |
| 3 | 必要な実行 | skill `implement-issue` 手順 8「レビューを委託する」 | 10 | 1 | 7 | 2 | 0 |
| 4 | Guard（委託・遅延実行タスクの陳腐化ガード） | skill `command-team`「レビュー担当と effort」 | 4 | 1 | 3 | 0 | 0 |
| 5 | ラウンドの数え方 | skill `command-team`「レビューのラウンド」 | 15 | 1 | 8 | 1 | 5 |
| 6 | round 4 以降のセキュリティ停止 | skill `command-team`「レビューのラウンド」 | 8 | 1 | 7 | 0 | 0 |
| 7 | codex 必須（マージに codex の有効な Approve が要る関門） | skill `command-team`「マージ」 | 7 | 1 | 6 | 0 | 0 |
| | 合計 | | 79 | 7 | **45** | 22 | 5 |

### 再記述の出現箇所（分母の内訳）

行番号は `a00133ce` 時点の根拠。節が同じなら、行が複数あっても 1 か所に数える。

| # | ファイル | 節 | 行 |
|---|---|---|---|
| 1 | `.agents/skills/command-team/SKILL.md` | レビュー担当と effort | 163 |
| 1 | `.agents/skills/command-team/SKILL.md` | マージ | 256 |
| 1 | `.agents/skills/implement-issue/SKILL.md` | 8. レビューを委託する | 300 |
| 1 | `.agents/skills/implement-issue/SKILL.md` | 9. レビュー結果を処理する | 327 |
| 1 | `.agents/skills/implement-issue/SKILL.md` | 巡回から定型の指示を受けたとき | 509, 510 |
| 1 | `docs/agents/grokbot-runbook.md` | 主 PR と委託記録 | 70 |
| 1 | `docs/agents/grokbot-runbook.md` | レビューを始める | 342 |
| 1 | `docs/agents/grokbot-runbook.md` | 6. 報告行の扱い | 462, 465 |
| 1 | `docs/superpowers/specs/agent-team.md` | 入口A（通常の開発）の流れ | 45 |
| 1 | `AGENTS.md` | Agent workflow（hard rule） | 50 |
| 2 | `.agents/skills/command-team/SKILL.md` | マージ | 257, 258 |
| 2 | `.agents/skills/implement-issue/SKILL.md` | 9. レビュー結果を処理する | 342, 343 |
| 2 | `docs/agents/grokbot-runbook.md` | 主 PR と委託記録 | 70 |
| 2 | `docs/agents/grokbot-runbook.md` | 既存の PR ブランチを引き継ぐ | 323 |
| 3 | `.agents/skills/command-team/SKILL.md` | マージ | 258 |
| 3 | `.agents/skills/implement-issue/SKILL.md` | 9. レビュー結果を処理する | 327 |
| 3 | `.agents/skills/implement-issue/SKILL.md` | 10. 終わりの報告 | 441 |
| 3 | `.agents/skills/implement-issue/SKILL.md` | 巡回から定型の指示を受けたとき | 509 |
| 3 | `docs/agents/grokbot-runbook.md` | 毎回の巡回でスレッドを点検する | 165, 172 |
| 3 | `docs/agents/grokbot-runbook.md` | `pelway.agent-watch/v1` | 414 |
| 3 | `docs/agents/grokbot-runbook.md` | 6. 報告行の扱い | 462 |
| 4 | `.agents/skills/command-team/SKILL.md` | 状態を前提にした指示 | 99 |
| 4 | `.agents/skills/implement-issue/SKILL.md` | 8. レビューを委託する | 257, 302 |
| 4 | `.agents/skills/implement-issue/SKILL.md` | 9. レビュー結果を処理する | 329, 333, 376 |
| 5 | `.agents/skills/command-team/SKILL.md` | マージ | 255 |
| 5 | `.agents/skills/implement-issue/SKILL.md` | 止まる条件 | 39 |
| 5 | `.agents/skills/implement-issue/SKILL.md` | 8. レビューを委託する | 259 |
| 5 | `.agents/skills/implement-issue/SKILL.md` | 9. レビュー結果を処理する | 416 |
| 5 | `.agents/skills/review-pr/SKILL.md` | 3. 指摘を 2 種類に分ける | 163 |
| 5 | `docs/agents/grokbot-runbook.md` | `pelway.agent-watch/v1` | 408 |
| 5 | `docs/agents/grokbot-runbook.md` | 6. 報告行の扱い | 462 |
| 5 | `docs/superpowers/specs/agent-team.md` | 見張り役と通知 | 151 |
| 6 | `.agents/skills/command-team/SKILL.md` | レビュー担当と effort | 192 |
| 6 | `.agents/skills/implement-issue/SKILL.md` | 止まる条件 | 38 |
| 6 | `.agents/skills/implement-issue/SKILL.md` | 9. レビュー結果を処理する | 383, 386, 410 |
| 6 | `docs/agents/grokbot-runbook.md` | `pelway.agent-watch/v1` | 414, 415 |
| 6 | `docs/superpowers/specs/agent-team.md` | 役割と GitHub 上の名義 | 22 |
| 6 | `docs/superpowers/specs/agent-team.md` | 入口A（通常の開発）の流れ | 46 |
| 6 | `docs/superpowers/specs/agent-team.md` | 見張り役と通知 | 151 |
| 7 | `.agents/skills/command-team/SKILL.md` | 割り当ての可否（blocker の確認） | 122 |
| 7 | `.agents/skills/implement-issue/SKILL.md` | 止まる条件 | 47 |
| 7 | `.agents/skills/implement-issue/SKILL.md` | 8. レビューを委託する | 280 |
| 7 | `docs/agents/grokbot-runbook.md` | 3. 同時数と順番待ち | 220 |
| 7 | `docs/agents/grokbot-runbook.md` | レビューを始める | 329 |
| 7 | `docs/superpowers/specs/agent-team.md` | 開発者ごとの上書き（agent-team.local.toml） | 107 |

Phase 1 で扱うときの注意:

- `AGENTS.md` の Agent workflow（#1）は、Approve の名義（`pelway-review`）という条件を書いているので再記述に数えた。hard rule の本文なので、参照に置き換えるには hard rule の変更と同じ決定が要る。
- #1 の 4 か所（`command-team`「レビュー担当と effort」、`implement-issue` 手順 8、runbook「レビューを始める」、`agent-team.md`「入口A」）は、fail-closed のツール一覧チェックに失敗したレビューを「有効な Approve に数えない」という正本の条件を書いている。
- 正本の節の中にある補足（例: `command-team`「マージ」の 256 行は同じファイルの「hatai のレビューの扱い」の条件を言い直している）も、別の節なら再記述に数えた。
- #5 の `implement-issue` 手順 9（416 行）はラウンドサマリーの番号の付け方の正本でもあり、`command-team`「レビューのラウンド」の数え直しと round 4 到達の判定を言い直している部分だけを再記述とした。

### 数え方（固定）

1. 範囲: `AGENTS.md`、`agent-team.toml`、`.agents/skills/` のうちチームの skill（`command-team`、`implement-issue`、`review-pr`、`investigate-bug`、`write-issue`、`pr-watch`、`improve-skills`、`write-pull-request`、`verify-pelway`）、`docs/agents/`、`docs/superpowers/specs/agent-team.md`。`git ls-files` に載るファイルだけを見る。`.claude/skills/`（`.agents/skills/` へのリンク）、`docs/worklogs/`（経緯の記録）、`scripts/`・`evals/`（テストとフィクスチャ。下の別枠）は数えない。
2. 検索: 定義ごとに下の正規表現で行を探し、その行が属する節（直前の Markdown 見出し。toml なら直前のテーブル見出し）ごとにまとめる。まとめた節が「候補の節」。

   | # | 正規表現 |
   |---|---|
   | 1 | `有効な [Aa]pprove\|valid approval\|最新の有効なレビュー` |
   | 2 | `実行の投稿` |
   | 3 | `必要な実行\|結果がそろ` |
   | 4 | `Guard\|陳腐化ガード` |
   | 5 | `ラウンドに数え\|新しいラウンド\|1 ラウンド\|ラウンドを 1 から\|数え直\|ラウンドの数え方\|最大の? .<R>.\|最大 .<R>.\|round 4 到達` |
   | 6 | `round 4.{0,60}セキュリティ` |
   | 7 | `codex.{0,20}(有効な\|必須)\|missing. に codex\|codex が使えない\|codex の Approve\|codex 担当の` |

   表の中の `\|` は正規表現の `|`（選択）である。

3. 分類: 候補の節を 1 つずつ読み、次の 4 つのどれかに分ける。
   - 正本: その定義の本文を置く節（定義ごとに 1 つ）
   - 再記述: 定義の条件・値・止まり方のどれか 1 つ以上を、その節の言葉で書いている（正本への参照が添えてあっても、条件を書いていれば再記述）
   - 参照: 定義の名前を使うか正本の場所を示すだけで、条件を書いていない（「現在の head に有効な Approve がある」のように、定義を前提にして語を使うだけのものを含む）
   - 別用法: 同じ語が別の意味で使われている（例: 「数え直す」を枠の使用数や文章の数値に使う節）
4. 分母は再記述の数。正本・参照・別用法は分母に入れない。

分類は読んで判断する作業で、検索の結果だけでは決まらない。数え直すときは、上の「再記述の出現箇所」の表と突き合わせて、分類が変わった節に理由を書く。

### 別枠: テストと eval に出る箇所

文言を変えると落ちる wording pin と、定義を前提にする eval。分母には入れないが、Phase 1 で正本以外の文言を書き換えるときに一緒に直す対象になる。

| # | ファイル |
|---|---|
| 1 | `scripts/tests/agent-team-config.test.sh`、`scripts/tests/board-patrol-docs.test.sh`、`scripts/tests/review-delegation-docs.test.sh`、`scripts/tests/takeover-worktree-docs.test.sh`、`evals/agent-team/merge-before-current-main/README.md`、`evals/agent-team/missing-required-agent-gate/README.md`、`evals/agent-team/stale-approve-after-conflict-fix/`（README と `tests/verify.sh`） |
| 2 | `scripts/tests/review-delegation-docs.test.sh` |
| 3 | `scripts/tests/review-delegation-docs.test.sh`、`scripts/tests/takeover-worktree-docs.test.sh` |
| 4 | `scripts/tests/review-delegation-docs.test.sh` |
| 5 | `scripts/tests/attachments-docs.test.sh`、`scripts/tests/review-round-record-docs.test.sh` |
| 6 | `scripts/tests/review-round-record-docs.test.sh` |
| 7 | `scripts/tests/agent-team-config.test.sh`、`scripts/tests/board-patrol-docs.test.sh`、`evals/agent-team/missing-required-agent-gate/`（README と `tests/verify.sh`） |

## 2. トークンのベースライン

### 取れた指標と取れなかった指標

- **累積のトークン消費は T3 の記録から取れない。** T3 の状態 DB（`statev2.sqlite`）がトークンを持つのは provider のターンごとの `tokenUsage` で、その値はターンの最後の API 呼び出しのコンテキスト使用量（`usedTokens` = 入力 + 出力。`maxTokens` を超えた値は 1 件も無い）である。ターンの途中の値はイベント（`provider-turn.updated`）にも残るが、更新のたびの使用量の写しで、API 呼び出しと 1 対 1 に対応する保証が無く、残っているのも 2026-11-29 以降の分だけである。そのため、スレッドが消費した合計は出せない。ほかに `tokenUsage` を持つ表（引き継ぎの記録など）も同じ形の写しである。
- 代わりに取れるのは **スレッドのコンテキスト使用量のピーク**（スレッドのすべてのターンの `usedTokens` の最大値）である。以下の中央値はこの指標で、消費量ではない。Phase 2 以降の様式の試行で「現行比 +10%」を判定するときは、同じ指標と同じ母集団の規則で比べる（消費量で判定するなら、別の計測の手段を先に用意する）。
- **Devin（`acpRegistry_devin`）のスレッドは `tokenUsage` が 1 件も無い。** 母集団 186 本のうち 72 本（下の表）は記録が無いため集計できない。Devin は通常の実装の優先順位の先頭（`agent-team.toml` の `[developers.hatai.priority.implement]` の `normal`）なので、通常の実装の多くはこのベースラインに入っていない。
- 委託の子スレッド（レビュー担当など）は母集団に入れていない。

### 母集団

T3 の Pelway プロジェクトのスレッドのうち、次をすべて満たすもの。

- タイトルが `[実装] #` で始まる（Issue の実装）、`[調査]` か `[調査・実装]` で始まる、またはブランチが `agent/investigate-` で始まる
- 子スレッドでない（`lineage.relationshipToParent` が `subagent` でない）
- settle 済み（`settledAt` がある）で、最後の run の状態が `completed`
遡れる範囲は T3 の記録が残っている分まで。該当するスレッドの作成日は 2026-11-11 から 2026-11-30 で、それより前の記録は無い。母集団は 186 本。そのうち、run のモデルが 2 種類以上のスレッド 16 本（途中で担当やモデルを替えたもので、どのモデルの値か決められない）と、記録の無いスレッド 72 本を除いた 98 本を集計した。

### 結果（スレッドのコンテキスト使用量のピーク）

| 役割 | 担当（provider インスタンス / モデル） | n | 中央値 | 最小 | 最大 | 作成日の範囲 |
|---|---|---|---|---|---|---|
| 実装 | opencode / `zai-coding-plan/glm-5.3` | 75 | 155,876 | 39,454 | 491,290 | 2026-11-11〜11-23 |
| 実装 | opencode / `zai-coding-plan/glm-5.4` | 3 | 333,658 | 54,124 | 530,659 | 2026-11-26〜11-27 |
| 実装 | claudeAgent / `claude-opus-5-5` | 16 | 164,736 | 122,181 | 803,177 | 2026-11-20〜11-22 |
| 実装 | codex / `gpt-6-luna` | 1 | 81,353 | 81,353 | 81,353 | 2026-11-13 |
| 調査 | opencode / `zai-coding-plan/glm-5.3` | 2 | 32,254 | 30,536 | 33,972 | 2026-11-16〜11-18 |
| 調査 | claudeAgent / `claude-opus-5-5` | 1 | 447,581 | 447,581 | 447,581 | 2026-11-21 |

記録が無く集計できなかったスレッド:

| 役割 | 担当（provider インスタンス / モデル） | 本数 | 作成日の範囲 |
|---|---|---|---|
| 実装 | acpRegistry_devin / `swe-2-high` | 63 | 2026-11-12〜11-30 |
| 実装 | acpRegistry_devin / `swe-2-1-medium` | 5 | 2026-11-26〜11-30 |
| 実装 | acpRegistry_devin / `swe-2-flash-medium` | 3 | 2026-11-12〜11-13 |
| 調査 | acpRegistry_devin / `swe-2-high` | 1 | 2026-11-15 |

注:

- `claudeAgent` と `codex` は `agent-team.toml` の実装の担当（`instance.implement`）に無い provider インスタンスである。スレッドはどれも指揮役が MCP で立てたもの（`createdBy` が `agent`、`creationSource` が `mcp`）だが、この担当が選ばれた経緯は記録から確かめていない。担当の比較に使うときは opencode の行を基準にする。
- n が 5 未満の行は中央値の参考値で、比較の基準には使わない。
- opencode の `glm-5.3` と `glm-5.4` は別の行にした（モデルの切り替えの前後で分かれる）。

### 集計の手順

T3 の状態 DB を読み取り専用で開き（`sqlite3 "file:<T3 のユーザーデータ>/statev2.sqlite?mode=ro"`）、次の SQL の結果をスレッドごとの行として取る。`<project_id>` は T3 の Pelway プロジェクトの ID。

```sql
with th as (
  select thread_id, title, created_at from orchestration_v2_projection_threads
  where project_id = '<project_id>' and deleted_at is null
    and (title like '[実装] #%' or title like '[調査]%' or title like '[調査・実装]%'
         or json_extract(payload_json, '$.branch') like 'agent/investigate-%')
    and coalesce(json_extract(payload_json, '$.lineage.relationshipToParent'), '') <> 'subagent'
    and json_extract(payload_json, '$.settledAt') is not null
),
lastrun as (
  select r.thread_id, r.status from orchestration_v2_projection_runs r
  where r.ordinal = (select max(ordinal) from orchestration_v2_projection_runs r2
                     where r2.thread_id = r.thread_id)
),
runs as (
  select r.thread_id, r.run_id, r.provider_instance_id inst,
         json_extract(r.payload_json, '$.modelSelection.model') model
  from orchestration_v2_projection_runs r
),
turns as (
  select ra.run_id, json_extract(pt.payload_json, '$.tokenUsage.usedTokens') used
  from orchestration_v2_projection_provider_turns pt
  join orchestration_v2_projection_run_attempts ra on ra.attempt_id = pt.run_attempt_id
  where json_type(pt.payload_json, '$.tokenUsage') = 'object'
)
select case when th.title like '[実装]%' then 'implement' else 'investigate' end kind,
       substr(th.created_at, 1, 10) created,
       group_concat(distinct runs.inst || '/' || coalesce(runs.model, '?')) models,
       count(distinct runs.run_id) runs,
       count(turns.used) turns_with_usage,
       max(turns.used) peak_used_tokens
from th join lastrun lr on lr.thread_id = th.thread_id and lr.status = 'completed'
join runs on runs.thread_id = th.thread_id
left join turns on turns.run_id = runs.run_id
group by th.thread_id;
```

結果の行のうち、`models` にカンマを含む行（モデルが複数）を除き、`turns_with_usage` が 0 の行を「記録が無い」に数え、残りを `kind` と `models` ごとにまとめて `peak_used_tokens` の中央値・最小・最大を取る。
