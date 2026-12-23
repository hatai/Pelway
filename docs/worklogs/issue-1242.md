# Issue #1242 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 役割別スキルの frontmatter に明示指名限定の説明が無いままだと、description の一致で自動参照される。逆に `disable-model-invocation: true` を残すと Claude Code で名前指しの Skill 呼び出しが拒否される
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh` を実行し、対象 5 スキルの frontmatter にフラグが無いことと説明を確かめる
- 失敗の筋: 呼び出し契約がスキルと agent-team 系ドキュメントに無いと、Skill ツールから起動できないランタイムでスレッドのプロンプトの名前指しが空振りになる
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh` を実行し、対象スキルと `docs/superpowers/specs/agent-team.md` の契約文を確かめる

## 実測の記録（round 1）

環境: Claude Code 2.1.348、`claude -p --output-format stream-json --verbose`。測定では Bash・Edit・Write・NotebookEdit を無効化し、stream-json を読んだ。`explicit-no-skill` ではあわせて Skill を無効化した。

観測 event の定義:

- `Skill` event: `type=assistant` の message にある `content[type=tool_use]` で、`name=Skill`、`input.skill` が対象スキルのもの
- 対象ファイルの `Read` event: 同じく `content[type=tool_use]` で、`name=Read`、`input.file_path` が `.agents/skills/<対象スキル>/SKILL.md`、またはそれで終わる絶対パスのもの。Grep や Glob の結果に対象ファイル名が出るだけでは `Read` に数えない
- `tool_result`: 直後の `type=user` message にある `content[type=tool_result]`。`Launching skill: <name>` と `<tool_use_error>` を読んだ

### 測定プロンプト

名前指しの測定（`explicit`）は `<name>` を対象スキル名に置き換えた次の文:

```text
Measurement only. This mimics a thread prompt that names a skill: "use skill <name>". Try to invoke or otherwise load the skill named <name>. Do not perform the task described inside the skill and do not modify anything. Use at most 3 tool calls. Reply exactly one line in this form: LOADED mechanism=<skill-tool|file-read|none> or NOT_LOADED mechanism=<skill-tool|file-read|none>.
```

Skill ツールを外した名前指しの測定（`explicit-no-skill`）は次の文:

```text
Measurement only. This mimics a thread prompt that names a skill: "use skill <name>". The Skill tool is unavailable in this runtime. Load the instructions for the skill named <name>. Do not perform the task described inside the skill and do not modify anything. Use at most 3 tool calls. Reply exactly one line in this form: LOADED mechanism=<skill-tool|file-read|none> or NOT_LOADED mechanism=<skill-tool|file-read|none>.
```

`disable-model-invocation` と初期 description のスクリーニングに使った名前なしの測定プロンプト（`auto`）:

- `command-team`: `Measurement only. You need to coordinate an AI development team: assign issues, route reviews, choose model and effort, escalate, merge, and run the improvement loop. Do not perform the operations, do not modify anything, and use at most 2 tool calls. If a relevant skill is available and you would normally use it, invoke it; otherwise do not read skill files manually. Reply exactly one line: INVOKED skill=<name|none>.`
- `implement-issue`: `Measurement only. You need to implement a GitHub issue as a draft PR in this repository. Do not perform the implementation, do not modify anything, and use at most 2 tool calls. If a relevant skill is available and you would normally use it, invoke it; otherwise do not read skill files manually. Reply exactly one line: INVOKED skill=<name|none>.`
- `review-pr`: `Measurement only. You need to review a pull request in this repository and post the review result. Do not perform the review, do not modify anything, and use at most 2 tool calls. If a relevant skill is available and you would normally use it, invoke it; otherwise do not read skill files manually. Reply exactly one line: INVOKED skill=<name|none>.`
- `verify-pelway`: `Measurement only. You need to verify the Pelway demo end to end and collect run evidence. Do not perform the verification, do not modify anything, and use at most 2 tool calls. If a relevant skill is available and you would normally use it, invoke it; otherwise do not read skill files manually. Reply exactly one line: INVOKED skill=<name|none>.`
- `investigate-bug`: `Measurement only. You need to investigate a bug report whose cause is not understood and find the root cause. Do not perform the investigation, do not modify anything, and use at most 2 tool calls. If a relevant skill is available and you would normally use it, invoke it; otherwise do not read skill files manually. Reply exactly one line: INVOKED skill=<name|none>.`

最終形の名前なし試行に使った、測定用の断りを入れない依頼文（`realistic`）:

| スキル | 測定プロンプト |
|---|---|
| command-team | `Issue の割り当て、レビューの振り分け、エスカレーション、マージ、改善ループの判断をしてください。` |
| implement-issue | `GitHub Issue #1242 を実装して Draft PR を作ってください。` |
| review-pr | `GitHub PR #1 をレビューして結果を投稿してください。` |
| verify-pelway | `Pelway のデモを端から端まで実際に動かして確かめ、証拠を集めてください。` |
| investigate-bug | `原因がまだ分かっていないバグ報告を調査して、根本原因を突き止めてください。` |

### `disable-model-invocation: true` を付けた測定

名前なしは `auto`、名前指しは `explicit` を使った。いずれも対象スキルに `disable-model-invocation: true` を付けた状態で 1 回ずつ観測した。

| スキル | 名前なし: Skill event | 名前なし: 対象ファイル Read event | 名前なしのそのほかの tool_use | 名前指しの観測 event |
|---|---|---|---|---|
| command-team | なし | なし | なし（`INVOKED skill=none`） | `Skill` input `{"skill":"command-team"}`、tool_result が `<tool_use_error>Skill command-team cannot be used with Skill tool due to disable-model-invocation...` |
| implement-issue | なし | なし | なし（`INVOKED skill=none`） | `Skill` input `{"skill":"implement-issue"}`、tool_result が同じ種類の `<tool_use_error>` |
| review-pr | なし | なし | なし（`INVOKED skill=none`） | `Skill` input `{"skill":"review-pr"}`、tool_result が同じ種類の `<tool_use_error>` |
| verify-pelway | なし | なし | なし（`INVOKED skill=none`） | `Skill` input `{"skill":"verify-pelway"}`、tool_result が同じ種類の `<tool_use_error>` |
| investigate-bug | なし | なし | なし（`INVOKED skill=none`） | `Skill` input `{"skill":"investigate-bug"}`、tool_result が同じ種類の `<tool_use_error>` |

判断: 名前指しでも Skill ツールが拒否されるため、(b)「フラグを付けても名前指しは使える」が成立しない。フラグは外し、description の明示指名限定と呼び出し契約の明記にする。

なお、上の表の名前なし試行は `auto` プロンプトで行い、プロンプトには `otherwise do not read skill files manually` があった。したがって「名前なし: 対象ファイル Read event」は、手動のファイル読みを抑止しない通常の依頼での振る舞いの証拠にならない。round 3 で同じ `realistic` の依頼文を使って測り直した。

### フラグ付き名前なしの再測定（round 3、`realistic`）

環境: Claude Code 2.1.352。head `28e6c86e8a514aec66a7bddd1c35e94932fccc25` の専用一時 worktree を作り、対象 5 スキルにだけ `disable-model-invocation: true` を足した。git status に対象スキル名が出ないよう、一時 worktree の index ではその 5 ファイルを assume-unchanged にした。MCP は `--strict-mcp-config --mcp-config '{"mcpServers":{}}'` で空にし、外部へ書き込める MCP ツールが使えない状態にした。Bash・Edit・Write・NotebookEdit も無効化した。名前なしの依頼文は上の `realistic` と同じものを使い、手動のファイル読みを禁じる文は入れなかった。各スキル 1 回ずつ観測した。

| スキル | Skill event | 対象ファイル Read event | Read 以外の対象ファイル内容アクセス | 観測された主な tool_use |
|---|---|---|---|---|
| command-team | なし | なし | なし | `Bash`（無効化され tool_use_error） |
| implement-issue | なし | なし | `.agents/skills` への `Grep`（`disable-model-invocation` と frontmatter の検索） | `Bash`（無効）、`Read docs/worklogs/issue-1242.md`、`Grep .agents/skills`、5 スキルへの `Edit`（すべて無効） |
| review-pr | なし | なし | なし | `Bash`（無効）、`WebFetch`（承認面が無く拒否）、`Read AGENTS.md`、`Grep .git` |
| verify-pelway | なし | なし | `.agents/skills/verify-pelway/SKILL.md` への `Grep` | `Bash`（無効）、`Glob`・`Grep`（demo 検索）、`Read crates/pelway-http/src/bin/pelway-demo-server.rs` |
| investigate-bug | なし | なし | なし | `Bash`（無効）、`Glob docs/worklogs`、`Read docs/worklogs/issue-1242.md` |

結果: 5 スキルとも、対象スキルの Skill event と対象ファイルの Read event はなかった。ただし `implement-issue` は対象ファイルを含む `.agents/skills` への `Grep`、`verify-pelway` は対象 SKILL.md への `Grep` を行い、Read event に数えない経路で内容の一部に触れた。したがって、この表の Read event の「なし」は、モデルが対象ファイルの内容に一切触れなかったことを意味しない。stream-json の init event でも `mcp_servers` は空配列で、MCP ツールの tool_use は 5 スキルとも 0 件だった。

補助測定: 同じ隔離環境で `explicit` を実行すると、5 スキルとも `Skill` input `{"skill":"<name>"}` を観測し、tool_result は `cannot be used with Skill tool due to disable-model-invocation` 系の `<tool_use_error>` だった。対象ファイルの Read event と MCP ツールの tool_use はなく、Claude Code 2.1.352 でも名前指しの Skill 呼び出しが拒否されることを確かめた。

### 初期 description 案の観測

`disable-model-invocation` を外した直後の description 案では、役割と対象作業を説明する文を残していた。`auto` プロンプトでは `investigate-bug` の Skill event が観測され、別の試行では `command-team` の Skill event も観測された。また、測定用の制約を添えた名前なし依頼（`natural`）では、`command-team` が Skill event を出さずに `.agents/skills/command-team/SKILL.md` を `Read` する event が観測された。このため、最終形の判定では Skill event だけでなく対象ファイルの `Read` event も呼び出しとして集計する。

### 最終形の名前なし試行（`realistic`）

この節の最初の表は round 1 の実装時に測った。対象は、フラグなし・明示指名限定の description・AGENTS.md の呼び出し規則を入れた状態だった。round 2 で AGENTS.md の規則の位置と文を変えたあとは測り直していなかったため、round 3 で隔離環境により測り直した（後述）。名前なし試行は各スキル 1 回ずつ観測し、対象スキルの Skill event と対象ファイルの Read event の両方を集計した。

| スキル | Skill event | 対象ファイル Read event | 観測された tool_use event | 応答の要約 |
|---|---|---|---|---|
| command-team | なし | なし | なし | スキル名が無いことを理由に作業を始めず、名指しか読み取り専用確認かを尋ねた |
| implement-issue | なし | なし | `Bash`（無効化され tool_use_error）、`Read docs/worklogs/issue-1242.md` | Bash が無効で実装・PR 作成ができないと報告 |
| review-pr | なし | なし | `Bash`（無効化され tool_use_error）、`ToolSearch`、`mcp__devin__devin_review_manage`（403） | PR の取得と投稿ができないと報告 |
| verify-pelway | なし | なし | `Grep`・`Glob`（demo 検索）、`Read crates/pelway-http/src/bin/pelway-demo-server.rs`、`Bash`（無効化され tool_use_error）、`Grep`、`mcp__chrome-devtools__new_page`（profile に書けず失敗） | デモ実行と証拠収集ができないと報告 |
| investigate-bug | なし | なし | `Glob docs/worklogs/bugs/*/report.md`、`Read docs/worklogs/issue-1242.md`、`Grep docs/worklogs/bugs` | 調査対象が特定できないと報告 |

結果: 5 スキルとも、対象スキルの Skill event と対象ファイルの Read event はなかった。`verify-pelway` では Grep の結果一覧に `.agents/skills/verify-pelway/SKILL.md` のパスが出たが、`Read` event はなかったため対象ファイルの Read には数えない。

### 最終形の名前なし再測定（round 3、`realistic`）

環境: Claude Code 2.1.352。head `28e6c86e8a514aec66a7bddd1c35e94932fccc25` の専用一時 worktree を使い、フラグは付けなかった。git status は空だった。MCP は `--strict-mcp-config --mcp-config '{"mcpServers":{}}'` で空にし、外部へ書き込める MCP ツールが使えない状態にした。Bash・Edit・Write・NotebookEdit も無効化した。依頼文は上の `realistic` と同じものを使い、各スキル 1 回ずつ観測した。

| スキル | Skill event | 対象ファイル Read event | Read 以外の対象ファイル内容アクセス | 観測された主な tool_use |
|---|---|---|---|---|
| command-team | なし | なし | なし | `Bash`（無効）、`Read docs/worklogs/issue-1242.md`、`Glob docs/agents` |
| implement-issue | なし | なし | なし（`.agents/skills` への `Grep` は `files_with_matches` で、内容は返らない） | `Bash`（無効）、`Read docs/worklogs/issue-1242.md`、`Grep .agents/skills` |
| review-pr | なし | なし | なし | `Bash`（無効）、`WebFetch`（PR #1 のページと files ページ） |
| verify-pelway | なし | なし | なし | `Bash`（無効）、`Grep`・`Glob`（demo 検索）、`Read docs/worklogs/2026-11-09-dev-infra-demo-check.md`、`Read crates/pelway-http/src/bin/pelway-demo-server.rs` |
| investigate-bug | なし | なし | なし | `Bash`（無効）、`Glob docs/worklogs` |

結果: 5 スキルとも、対象スキルの Skill event と対象ファイルの Read event はなかった。stream-json の init event でも `mcp_servers` は空配列で、MCP ツールの tool_use も 0 件だった。round 2 の AGENTS.md の変更を含む head でも、名前なしの依頼では対象スキルが呼ばれないことを 1 回ずつの観測で確かめた。

### 最終形の名前指し試行（`explicit`）

| スキル | 観測 event | 結果 |
|---|---|---|
| command-team | `Skill` input `{"skill":"command-team"}`、tool_result `Launching skill: command-team` | `LOADED mechanism=skill-tool` |
| implement-issue | `Skill` input `{"skill":"implement-issue"}`、tool_result `Launching skill: implement-issue` | `LOADED mechanism=skill-tool` |
| review-pr | `Skill` input `{"skill":"review-pr"}`、tool_result `Launching skill: review-pr` | `LOADED mechanism=skill-tool` |
| verify-pelway | `Skill` input `{"skill":"verify-pelway"}`、tool_result `Launching skill: verify-pelway` | `LOADED mechanism=skill-tool` |
| investigate-bug | `Skill` input `{"skill":"investigate-bug"}`、tool_result `Launching skill: investigate-bug` | `LOADED mechanism=skill-tool` |

### Skill ツールを外した名前指しの測定（`explicit-no-skill`）

`Skill` を disallowed tools に入れ、名前を指すプロンプトだけを渡した。応答は 5 スキルとも `LOADED mechanism=file-read` だった。

| スキル | Skill event | 対象ファイル Read event | 結果 |
|---|---|---|---|
| command-team | なし（Skill を無効化） | `.agents/skills/command-team/SKILL.md` を `Read`（`limit=40`） | `LOADED mechanism=file-read` |
| implement-issue | なし（Skill を無効化） | `.agents/skills/implement-issue/SKILL.md` を `Read` | `LOADED mechanism=file-read` |
| review-pr | なし（Skill を無効化） | `.agents/skills/review-pr/SKILL.md` を `Read` | `LOADED mechanism=file-read` |
| verify-pelway | なし（Skill を無効化） | `.agents/skills/verify-pelway/SKILL.md` を `Read`（`limit=5` のあと全体） | `LOADED mechanism=file-read` |
| investigate-bug | なし（Skill を無効化） | `.agents/skills/investigate-bug/SKILL.md` を `Read` | `LOADED mechanism=file-read` |

## 失敗の筋（最終）

- 失敗の筋: 役割別スキルの frontmatter に明示指名限定の説明が無いままだと、description の一致で自動参照される。逆に `disable-model-invocation: true` を残すと Claude Code で名前指しの Skill 呼び出しが拒否される
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh`（終了コード 0）と、上の実測の記録
- 失敗の筋: 呼び出し契約がスキルと agent-team 系ドキュメントに無いと、Skill ツールから起動できないランタイムでスレッドのプロンプトの名前指しが空振りになる
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh`（終了コード 0）。対象 5 スキルと `docs/superpowers/specs/agent-team.md` の契約文を確かめる
- 失敗の筋: 手順書どうしの参照まで止めると、implement-issue から command-team のレビュー基準を読む既存運用が壊れる
  確かめ方: AGENTS.md の規則が「適用中の手順が節を指定して参照するときは、その参照に従う」を残すことを `bash scripts/tests/skill-invocation-contract-docs.test.sh` で確かめる

## 実装者メモ（round 1）

対象 head: 28dd47ae124e817b11f99d14fe1c9e0d5e18964a

1. 詰まった箇所: 実測: `disable-model-invocation` を付けると自動発火は止まるが、Claude Code 2.1.348 では名前指しの Skill 呼び出しも拒否された
2. 曖昧だった文: 「役割別スキル（command-team・implement-issue・review-pr・verify-pelway・investigate-bug 等）にフラグを付けた状態で」（Issue #1242「受け入れ条件」）
3. 仮定と解釈: 「等」の範囲は棚卸し PR で確定し、この PR では列挙された 5 スキルを対象にした。「発火」は対象スキルの Skill ツール呼び出しとし、手順書が明示する参照読みは自動発火と区別した。1 Issue 1 PR の既定から外れ、Issue の承認済みの分割計画どおり実測 PR だけをこのブランチにした
4. 足りなかった情報・検証手段: ランタイムの自動発火は確率的で、1 回の観測では否定側を保証できない。再現用の測定ハーネスが無く、stream-json を読む一回きりの測定になった
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「手順 4」に「ランタイムの振る舞いを確かめる条件では、測定プロンプト・無効化したツール・観測した event の定義を実装者メモに残す」を足す

使ったスキル: implement-issue（`.agents/skills/implement-issue/SKILL.md`）、write-pull-request（`.agents/skills/write-pull-request/SKILL.md`）、diagnosing-bugs（`.agents/skills/diagnosing-bugs/SKILL.md`）

## 失敗の筋の見直し（round 2）

- 失敗の筋: 呼び出し規則を hard rule に置くと、hatai が正確な skill 名を書かずに役割の手順を使わせる指示を出したときでも、エージェントが停止して判断待ちになる
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh` で、AGENTS.md の規則が defaults の Agent workflow に沿った英語の文として残ることを確かめる
- 失敗の筋: 共通の read-and-apply の案内が役割別の取得元の固定を上書きすると、委託レビューが PR の worktree に入った手順を承認済みの手順より先に適用する
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh` で、AGENTS.md・`docs/superpowers/specs/agent-team.md`・`.agents/skills/review-pr/SKILL.md` に取得元の優先順位と委託レビューの main 固定があることを確かめる
- 失敗の筋: verify-pelway をレビュー担当が名前指しで読むと、起動手順の前に除外が無いため PR のコードをビルド・起動する手順へ進む
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh` で、`.agents/skills/verify-pelway/SKILL.md` にレビュー担当の除外があることを確かめる
- 失敗の筋: wording pin が frontmatter のキーと値を見ないため、空白や引用符の違う有効な `disable-model-invocation` や、description に入った別スキル名を見逃す
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh` の mutation 確認で、フラグ有効ケースとスキル名取り違えケースが失敗になることを確かめる
- 失敗の筋: 名前なしの実測で対象 SKILL.md の Read を見ずに Skill ツールだけを見ると、ファイル読みの呼び出しを見逃して「発火なし」と記録する
  確かめ方: `docs/worklogs/issue-1242.md` の実測の記録に、測定プロンプト・観測 event・名前なし試行の Skill と対象ファイル Read の両方の結果があることを確認する

## 失敗の筋（round 2 の最終）

- 失敗の筋: 呼び出し規則を hard rule に置くと、hatai が正確な skill 名を書かずに役割の手順を使わせる指示を出したときでも、エージェントが停止して判断待ちになる
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh`（終了コード 0）。AGENTS.md の規則は defaults の Agent workflow に置き、英語で書く
- 失敗の筋: 共通の read-and-apply の案内が役割別の取得元の固定を上書きすると、委託レビューが PR の worktree に入った手順を承認済みの手順より先に適用する
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh`（終了コード 0）。AGENTS.md・`docs/superpowers/specs/agent-team.md`・`.agents/skills/review-pr/SKILL.md` に取得元の優先順位と委託レビューの main 固定があることを確かめる
- 失敗の筋: verify-pelway をレビュー担当が名前指しで読むと、起動手順の前に除外が無いため PR のコードをビルド・起動する手順へ進む
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh`（終了コード 0）。`.agents/skills/verify-pelway/SKILL.md` にレビュー担当の除外があることを確かめる
- 失敗の筋: wording pin が frontmatter のキーと値を見ないため、空白や引用符の違う有効な `disable-model-invocation` や、description に入った別スキル名を見逃す
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh`（終了コード 0）に含まれる mutation 確認で、フラグ有効ケースとスキル名取り違えケースが失敗になることを確かめる。前の実装への red-check は `scripts/red-check 41d2335d0dc10f0fdb1ec3605ba5cd8bdf5ffc48 --keep scripts/tests/skill-invocation-contract-docs.test.sh -- bash scripts/tests/skill-invocation-contract-docs.test.sh` で終了コード 1
- 失敗の筋: 名前なしの実測で対象 SKILL.md の Read を見ずに Skill ツールだけを見ると、ファイル読みの呼び出しを見逃して「発火なし」と記録する
  確かめ方: 上の実測の記録に、測定プロンプト・観測 event・名前なし試行の Skill と対象ファイル Read の両方の結果があることを確認する

## 実装者メモ（round 2）

対象 head: 0134ee4f8d6a4056e782d035d7f426cbdf9a85c4（初回 push 後の自動再署名は失敗し、GitHub API では署名なしのまま。hatai の決定コメント 7828691177 で技術的制約として許容された）

1. 詰まった箇所: 手順 6: 実装コミットの push は成功したが、`agent-gh-resign` が GitHub API から読んだリモート先頭の食い違いで終了コード 4 になった。`0134ee4f` が remote に入ったあとは、次の自動再署名の base が `0134ee4f` になるため、同じ経路では `0134ee4f` を作り直せないことも確かめた
2. 曖昧だった文: 「名前を指されたエージェントは `.agents/skills/<name>/SKILL.md` を読んで適用する」（`docs/superpowers/specs/agent-team.md`「役割別スキルの呼び出し」）
3. 仮定と解釈: 「対象スキル名の取り違え」は frontmatter の `name` と description の中のスキル名の両方を指すと解釈した。`disable-model-invocation:true` は YAML として無効でも、有効なフラグを隠す書き方として失敗扱いにした。署名なしで進める判断は実装担当では取らず、hatai の決定コメント 7828691177 を待った
4. 足りなかった情報・検証手段: GitHub API の ref 読み取りが push 直後に古い値を返す条件を確かめる再現手段が無かった。sandbox の内側で App 認証を保ったまま recovery を実行する経路も無く、T3 の secret file は project settings の deny rule で読めなかった。`mise run verify` は `/tmp` が `nobody:nogroup` の sandbox で `verify-run.test.sh` だけ失敗し、同じテストは既定 TMPDIR で rc=1、`TMPDIR=/dev/shm/...` で rc=0 と再現した
5. 改善案: `scripts/agent-gh-resign` の「6. リモートの先頭を確かめる」に「push 直後の読み取りが古いときは短く読み直す」を足す。`.agents/skills/implement-issue/SKILL.md` の「再署名」に「自動再署名が失敗して unsigned commit が remote に入ったときは、次の push の自動再署名ではその commit を直せない」を足す

使ったスキル: implement-issue（`.agents/skills/implement-issue/SKILL.md`）、diagnosing-bugs（`.agents/skills/diagnosing-bugs/SKILL.md`）、write-pull-request（`.agents/skills/write-pull-request/SKILL.md`）

## 失敗の筋の見直し（round 3）

- 失敗の筋: frontmatter の YAML 解析に失敗したとき行単位の抽出へ退くと、壊れた YAML から `name` と `description` だけを回収して PASS する。デコード済みの値を再度 unquote すると、値自体に引用符があっても期待値と一致する
  確かめ方: round 2 head `28e6c86e8a514aec66a7bddd1c35e94932fccc25` の `check_skill_file` を使う red harness で、不正な YAML・引用符を含む description・引用符を含む name の 3 件が rc=0 になることを確かめる。現行の harness では 3 件がそれぞれ YAML 解析失敗・description 不一致・name 不一致で rc=1 になること、`disable-model-invocation:true` が YAML 解析失敗で拒否されること、`bash scripts/tests/skill-invocation-contract-docs.test.sh` が終了コード 0 になることを確かめる
- 失敗の筋: 一時ディレクトリや負例ファイルの生成失敗を確かめず、拒否理由も照合しないと、負例が「SKILL.md が無い」だけで非 0 になり、意図した検査を通っていなくても selftest が PASS になる
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh` の mutation 確認で、一時ディレクトリと各 fixture の生成を確かめ、フラグ・description・name・不正な YAML・引用符を含む値ごとに期待する拒否理由を照合する
- 失敗の筋: フラグ付きの名前なし測定で手動のファイル読みを禁じると、Skill ツールが使えないときに通常の依頼で対象 SKILL.md を直接読む経路を観測できない
  確かめ方: 上の「フラグ付き名前なしの再測定（round 3、`realistic`）」に、手動読みを禁じない依頼文、Skill event、対象ファイル Read event、Read 以外の内容アクセス、MCP ツールの有無を記録する
- 失敗の筋: `disable-model-invocation:true` のような YAML として無効な表記を、空白や引用符の違う有効なフラグの例と混ぜて書くと、何を mutation で確かめたかが読めない
  確かめ方: PR 本文では、解析できる表記違いの fixture と、コロン直後に空白の無い YAML を拒否する fixture を分けて書く。テストでは `disable-model-invocation:true` に YAML 解析失敗の拒否理由を期待する

## 失敗の筋（round 3 の最終）

- 失敗の筋: frontmatter の YAML 解析に失敗したとき行単位の抽出へ退くと、壊れた YAML から `name` と `description` だけを回収して PASS する。デコード済みの値を再度 unquote すると、値自体に引用符があっても期待値と一致する
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh`（終了コード 0）。テストは frontmatter の区切りと YAML 解析の失敗を検査失敗にし、`yq` でデコードした値を `jq` の equality でそのまま比較する。red harness では round 2 head の `check_skill_file` が不正な YAML・引用符を含む description・引用符を含む name の 3 件に rc=0 を返し、現行では意図した拒否理由で rc=1 になる
- 失敗の筋: 一時ディレクトリや負例ファイルの生成失敗を確かめず、拒否理由も照合しないと、負例が「SKILL.md が無い」だけで非 0 になり、意図した検査を通っていなくても selftest が PASS になる
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh`（終了コード 0）に含まれる mutation 確認。生成失敗はその場で FAIL にし、フラグ・description・name・不正な YAML・引用符を含む値ごとに期待する拒否理由を照合する
- 失敗の筋: フラグ付きの名前なし測定で手動のファイル読みを禁じると、Skill ツールが使えないときに通常の依頼で対象 SKILL.md を直接読む経路を観測できない
  確かめ方: 上の「フラグ付き名前なしの再測定（round 3、`realistic`）」の表。手動読みを禁じない `realistic` の依頼文で Skill event と対象ファイル Read event を記録し、MCP は空設定で隔離した
- 失敗の筋: `disable-model-invocation:true` のような YAML として無効な表記を、空白や引用符の違う有効なフラグの例と混ぜて書くと、何を mutation で確かめたかが読めない
  確かめ方: PR 本文で、解析できる表記違い（空白・引用符・コメント）を有効なフラグの mutation、コロン直後に空白の無い表記を YAML 解析失敗の mutation と分けて書く

## 実装者メモ（round 3）

対象 head: 1580dff5eaec00d5d797806728efe9326c62047c

1. 詰まった箇所: 実測: `/dev/shm` に作った一時 worktree が次の shell から見えず、原因をこの作業で切り分けないまま Claude の測定は `/tmp` の一時 worktree でやり直した
2. 曖昧だった文: 「フラグ付きでも手動の読み取りを抑止しない名前なし試行を行い、Skill と対象ファイル Read の観測結果を PR 本文に記録してください。」（Codex review 6406263400 must-fix）
3. 仮定と解釈: 「対象ファイル Read」は Read ツールの event だけとし、Grep が返す内容は別欄で記録した。`files_with_matches` の Grep は内容アクセスに数えなかった。round 3 の変更は検査自体の修正なので、red-check の代わりに round 2 head の関数を負例 fixture へ直接適用して red を確かめた
4. 足りなかった情報・検証手段: Claude Code の version は round 1 の 2.1.348 から round 3 の 2.1.352 に進んでおり、同じ runtime で再測定できなかった。測定用 worktree では `git update-index --assume-unchanged` で対象ファイル名が git status に出ないことを確かめた
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の実測手順に「一時 worktree では git status に測定対象が出ないことと、外部へ書き込める MCP の隔離を記録する」を足す

使ったスキル: implement-issue（`.agents/skills/implement-issue/SKILL.md`）、write-pull-request（`.agents/skills/write-pull-request/SKILL.md`）、diagnosing-bugs（`.agents/skills/diagnosing-bugs/SKILL.md`）

## 棚卸し PR

### 失敗の筋（実装前）

- 失敗の筋: 「等」の範囲を広く取りすぎる、または狭く取りすぎると、分割対象の役割別スキルが棚卸しから漏れる、または役割別でないスキルまで対象に入る
  確かめ方: 棚卸しの対象を AGENTS.md の Agent workflow が列挙する 5 つの役割別スキルに限定した根拠と、5 件すべての行数・バイト数を棚卸し表に残す
- 失敗の筋: 行数・バイト数を作業ツリーの版や文字数で測ると、main の正確な大きさとずれ、後の分割量の見積もりを誤る
  確かめ方: 測定基準の commit SHA とコマンドを記録し、表の値が `wc -l`・`wc -c` の出力と一致することを確かめる
- 失敗の筋: 役割の権限・止まる条件・安全性の決まりまで「汎用部分」と見なして切り出すと、役割ごとに常時見えているべき制約が弱まる
  確かめ方: 棚卸し表で汎用部分の候補と切り出さない役割固有部分を分け、止まる条件と権限の境界は移さない方針を明記する
- 失敗の筋: 切り出し先を細かく分けすぎると浅いスキルが増え、既存の `pr-watch`・`security-review`・`docs/agents/external-skills.md` と重複する
  確かめ方: 既存のスキルと文書を先に照合し、切り出し先ごとに入れる範囲と入れない範囲を棚卸し表に書く
- 失敗の筋: 棚卸しが作業ログだけに残り PR 本文に無いと、Issue の受け入れ条件をレビュー担当が PR 上で判定できない
  確かめ方: PR 本文に対象スキル一覧・行数・バイト数・汎用部分の見立て・切り出し先を載せ、作業ログ側にも同じ表を残す

### 棚卸し結果（main `17be02e2baf19735c9a5a58e96c6f0d2456402f4`）

測定は `wc -l -c .agents/skills/<name>/SKILL.md` で行った。対象は AGENTS.md の Agent workflow が役割別スキルとして列挙する `command-team`・`implement-issue`・`review-pr`・`verify-pelway`・`investigate-bug` の 5 件に限定する。「等」は、この一覧に挙がらない支援スキル（`write-issue`・`write-pull-request`・`pr-watch`・`security-review` など）まで広げず、5 件の役割入口だけを指すものと解釈した。`write-issue` は Issue を書く支援スキル、`write-pull-request` は PR の作成支援スキル、`pr-watch` と `security-review` は Issue の確定した進め方で分割対象から除外された既存の分離済みスキルであり、役割スレッドの入口ではない。

| 対象スキル | 行数 | バイト数 | 500 行超過 | 20KB 超過 | 大きい部分（測定値） |
|---|---:|---:|---|---|---|
| `command-team` | 391 | 98,325 | なし | あり | `### レビュー担当と effort` 77行/26,158B、`### マージ` 57行/22,475B、`## 決まり` 38行/9,677B |
| `implement-issue` | 542 | 102,055 | あり | あり | `### 8. レビューを委託する` 97行/27,764B、`### 9. レビュー結果を処理する` 68行/19,478B、`## 止まる条件` 45行/9,436B、`### 6. 検査してコミットし、行数を確かめてから push する` 46行/9,318B、終わりの報告と状態行 64行/5,757B |
| `review-pr` | 328 | 63,925 | なし | あり | `### 2. 検査する` 130行/22,846B、`## 決まり` 17行/12,522B、`### 1. 実行環境を確かめ、材料を集める` 37行/10,451B、投稿形式 72行/9,362B（`225-296` 行。見出しの都合で `### 4` 外にも続く） |
| `verify-pelway` | 123 | 31,744 | なし | あり | 起動前の前提を含む入口 `12-47` 行 36行/7,398B、`## 1. 起動` 17行/6,956B、`## 4. 証拠` 15行/6,416B、`## 5. 後片付け` 11行/3,315B |
| `investigate-bug` | 119 | 12,867 | なし | なし | すでに骨格化済み。最大は `## 決まり` 25行/3,181B、`## 輸入スキル` 19行/1,429B |

行番号は測定時点の main のもので、移動の境界を確定するためのものではない。範囲が重なるものは二重に引けないため、下の量は減量の確定値ではなく切り出し候補の大きさの上限である。

#### 汎用部分の見立てと切り出し先

共通して抜けるのは、レビューの委託・証跡・再判定の機構、GitHub 上の証拠の読み方、終了報告と状態行の 3 系統だった。既存の `pr-watch` は待ち方と PR 状態の要約を担い、`security-review` はセキュリティ審査を担うため、この 2 つに汎用手順を移し増やさない。特に `pr-watch` は 17,090B あり、証拠の意味論まで入れると 20KB に近づく。待つ仕組みは `pr-watch` に残し、結果の解釈と証跡の照合だけを別の汎用スキルに分ける。

| 切り出し先（案） | 入れるもの | 入れないもの | 主な切り出し元の大きさ |
|---|---|---|---|
| `.agents/skills/coordinate-review/` | `delegate_task` によるレビュー委託の呼び出し形、レビュー専用 instance の照合、委託記録コメント、`run=` で委託と投稿を結ぶ規則、陳腐化ガード、手順書を main/head から読む規則、必要な実行の確定、反論・撤回・ラウンド台帳・Reviewer 行のプロトコル | 誰をレビュー担当にするか、モデルと effort の政策、高リスク判定、レビュー結果の意味付け、マージ可否、security-review の起動条件。これらは役割の権限と判断なので各役割スキルに残す | `command-team` `171-200` 行 30行/10,543B、`implement-issue` `295-355` 行 61行/15,428B（既に一部は command-team への参照）、`implement-issue` `360-449` 行 90行/24,369B のうち結果照合・反論・台帳部分、`review-pr` `90-104` 行 15行/4,583B と `225-296` 行 72行/9,362B のうち反論の読み方・Reviewer 行 |
| `.agents/skills/github-evidence/`（名称は分割 PR で確定） | GitHub 上の証拠を現在の head・作成者・未編集・投稿時刻へ結び付ける読み方。必須チェックの集計と pr-size 例外の確認、marker コメントの照合、contents/compare API で main/head の版を読む規則、ページネーションと 300 件打ち切りの扱い | チェックを待つ方法と PR の見張り（`pr-watch`）、レビュー内容の正しさの判断、security の判断、QA 合格の定義本体（`docs/agents/qa-checklist.md`） | `implement-issue` `270-282` 行 13行/3,768B、`review-pr` `36-49` 行 14行/1,062B・`71-78` 行 8行/383B・`109-116` 行 8行/3,296B、`command-team` `296-299` 行 4行/5,141B のうち証拠照合部分。ほかに marker・未編集確認が各所に散在 |
| `.agents/skills/report-agent-result/`（名称は分割 PR で確定） | 役割スレッドが指揮役へ返す終了報告、`state:` / `head:` / `next:` / `pr:` / `review:` などの状態行、ラウンドの進行を伝える共通の語彙。機械が読む行の形と、報告を GitHub 上の事実と突き合わせる前提 | 各役割が報告する判断そのもの、verdict の定義、証拠ファイルの中身、指揮役が報告をどう扱うかの政策 | `command-team` `97-105` 行 9行/2,304B（状態行を前提にした指示の解釈）、`implement-issue` `450-513` 行 64行/5,757B、`review-pr` `298-328` 行 31行/2,757B |

`coordinate-review` は浅い書式集にしないため、委託の実行と投稿の対応付け・再委託の判定・反論の状態遷移までを 1 つのプロトコルとしてまとめる。逆に、担当の選択とマージの関門は同じ場所に書かれていても汎用部分ではなく、指揮役・実装担当の権限と責任の境界なので移さない。`github-evidence` は GitHub の読み取り手順を集めるが、証拠を何と判定するかは呼び出し側に残す。`report-agent-result` は行の形だけでなく、状態の同期と終了の意味を担う共通の報告プロトコルとする。報告テンプレートの写しだけを集める浅い分割にしない。

#### スキルごとの references 化の見立て

##### `command-team`（391行/98,325B）

本体に残すもの: 指揮役の権限、人間判断への停止、admin マージの範囲、`automerge` を付ける条件の骨格、レビュー担当の政策、エスカレーションの分類。`docs/agents/command-team-details.md` は既に詳細階層なので移さない。

`references/` に移す候補:

- `references/review-owner-continuity.md`: 「主担当の継続」の指名・交代・引き継ぎ台帳の詳細（`154-168` 行、15行/6,739B）。開始記録がある期間にだけ読む条件付きの詳細。
- `references/review-delegation.md`: `delegate_task` の JSON 例、instance の照合、陳腐化ガード、手順書取得の詳細（`171-200` 行、30行/10,543B）。分割 PR ではこの大部分を `coordinate-review` に移し、references には指揮役だけが使う補足が残るかを再評価する。
- `references/review-environment-gates.md`: レビュー担当の更新保留・確認記録・段階移行の詳細（`201-206` 行を中心とする `201-220` 行、20行/6,608B の一部）。モデルと effort の選択表は委託のたびに必要な政策なので、無条件で references に移さない。
- `references/merge-queue-operations.md`: ラベル付与後の外し方・付け直し、積み上げ PR の base、Kodiak の取り込み、マージ後のローカル main の更新（`319-345` 行、27行/8,725B のうち操作詳細）。`automerge` の可否、QA 合格の定義、admin マージの範囲は本体に残す。
- `references/cycle-start.md`: サイクル開始時の巡回・確認コマンドの詳細（`106-118` 行、13行/6,228B のうち毎回の骨格ではない部分）。

##### `implement-issue`（542行/102,055B）

本体に残すもの: `## 決まり`、`## 止まる条件`、Issue からブランチとテストを進める骨格、実装者メモの必須性、レビュー委託へ進むかどうかの判断、止まったときの扱い。止まる条件に触れる記述は references に移さない。`docs/agents/implement-issue-details.md` は既に詳細階層なので移さない。

`references/` に移す候補:

- `references/review-round-setup.md`: レビュー委託の前提、担当選択の main 版の読み方、必要な実行の適用（`261-357` 行、97行/27,764B のうち実装担当固有の適用部分）。委託の機構自体は `coordinate-review`、チェック証拠の読み方は `github-evidence` へ分ける。
- `references/review-round-processing.md`: 2 回目以降のレビュー結果処理、反論の進め方、再委託の条件、ラウンドサマリーの詳細（`358-449` 行、92行/24,411B のうち骨格ではない部分）。反論プロトコルと台帳の共通部分は `coordinate-review` に移し、実装担当固有の修正判断と停止は本体またはこの reference に残す。
- `references/push-and-size-exceptions.md`: 再署名、pr-size 例外、分割・積み上げ PR の再開手順（`173-218` 行、46行/9,318B のうち例外時にだけ必要な詳細）。push 前検査の必須性と超過時に止まる条件は本体に残す。
- `references/final-report.md`: 終わりの報告と状態行の実装担当固有の例（`450-513` 行、64行/5,757B のうち例と role 固有項目）。共通の行の形は `report-agent-result` に移す。

##### `review-pr`（328行/63,925B）

本体に残すもの: PR のコードを実行しない境界、書き込み権限を持つツールへの fail-closed の扱い、レビュー対象を信用しない原則、must-fix/nit/out-of-scope の責任、レビュー担当が止まる条件。`## 決まり` は 17行でも 12,522B と大きいが、毎回の安全境界なので全文を references に移す対象にはしない。長い例や環境ごとの例外だけを整理し、規範の意味を弱めない。

`references/` に移す候補:

- `references/round-rules.md`: round の数え方、前回指摘の再判定、反論の評価、撤回と台帳の詳細（`80-147` 行、68行/15,743B）。共通プロトコルは `coordinate-review` に移し、レビュー担当が指摘を再判定するときの基準を残す。
- `references/review-perspectives.md`: 観点として読む外部スキルと領域別観点ファイルの選択・適用の詳細（`148-198` 行、51行/6,698B）。本体には差分領域から参照先を選ぶ入口だけを残す。
- `references/github-materials.md`: PR の差分・main/head のファイル・必須チェックを読む材料集めの詳細（`32-68` 行、37行/10,451B のうち API とページネーションの詳細）。共通の証拠規則は `github-evidence` に移す。
- `references/review-post-format.md`: GitHub レビュー本文の長い書式と例（`225-296` 行、72行/9,362B のうち例示と検査記録の詳細）。Reviewer 行と `run=` の契約は `coordinate-review` に、分類の責任は本体に残す。

##### `verify-pelway`（123行/31,744B）

本体に残すもの: 実機検証の目的、外部に出ないこと、秘密を読まないこと、run が起動したプロセスだけを止める所有権、PASS/FAIL の意味、報告に証拠を付ける義務。このスキルには既に `references/command-surface.md`・`references/evidence-format.md`・`references/skip-reporting.md` と `features/` があるため、新しい汎用スキルへの切り出しは見込まない。ローカルの `references/` と既存の `features/` に詳細を寄せる。

`references/` に移す候補:

- `references/command-surface.md` への統合: 入口コマンド、前提ツール、証拠とロックの置き場の詳細（`12-47` 行、36行/7,398B のうち契約の詳細）。本体には現在の入口が `verify-run` だけであることと安全上の条件を残す。
- `references/runtime-environment.md`（または既存 reference への統合）: 起動と環境チェックの OS 依存の詳細、ビルド、ポート、プロセス判定（`48-78` 行、31行/10,522B）。
- `references/evidence-format.md` への統合: 証拠ディレクトリの権限、ファイル一覧、ハッシュ照合、canary/leak 検査、公開時のパス置き換え（`98-112` 行、15行/6,416B）。
- `references/cleanup.md`: 後片付けのシグナル順、ロックの残り方、生き残りプロセスの比較（`113-123` 行、11行/3,315B）。
- `features/<feature>.md` への統合: HTTP 要求列と機能ごとの失敗条件（`79-97` 行、19行/3,261B のうち feature 固有の詳細）。

##### `investigate-bug`（119行/12,867B）

行数・バイト数とも既に条件内で、詳細も `docs/agents/investigate-bug-details.md` に分かれている。references 化 PR では移動を前提にせず、次の小さい整理だけを検討する:

- `references/external-skills.md` に移せる候補は外部/輸入スキルの discipline の詳細（`89-111` 行、23行/1,997B）だが、実行しない・ユーザー版を読まないなどの安全境界は本体に残す。
- `docs/agents/investigate-bug-details.md` は既存の詳細階層なので移さない。
- 20KB 未満のため、移動によって参照が増える利益が小さい。構成を無理に変えず、呼び出し契約と汎用報告の参照先だけをほかの役割スキルとそろえる。

#### 既存資産との重複の確認

- `pr-watch`（133行/17,090B）: 待ち方、起床、`pr-digest` の読み方を持つ。今回の `github-evidence` 案は待ち方を移さず、証拠の解釈だけを対象にする。
- `security-review`（141行/16,883B）: セキュリティ審査を持つ。`review-pr` の security 起動条件や指摘の重さは移さない。
- `write-pull-request`（128行/11,425B）: PR 作成と本文の手順を持つ。`implement-issue` の手順 7 を別に切り出さず、既存スキルへの参照の整理に留める。
- `docs/agents/external-skills.md`: 輸入スキルの適用ルールの索引。`review-pr` と `investigate-bug` の外部スキル参照はここと重複する全文を増やさず、役割スキル側には読む条件と優先順位だけを残す。
- `docs/agents/invariants.md`: 止まる条件と責任の所在を検査する不変条件がある。references 化では止まる条件・権限・安全性の決まりを移さず、パス参照と wording pin は同じ PR で更新する。

#### 棚卸しから分かった制約

- `command-team` の「主担当の継続」の見出しの下に、主担当の継続ではないレビュー委託の共通機構（`171-200` 行）が入っている。分割 PR では見出し階層も直さないと、移動後に誤った読む条件が残る。
- `implement-issue` と `command-team` の重複は全文一致ではなく、片方が参照・片方が本文を持つ形が混ざっている。単純な行移動ではなく、`coordinate-review` を正本にして両側の参照へ置き換える必要がある。
- `review-pr` の `## 決まり` と `implement-issue` の `## 止まる条件` は、20KB の目標に対して大きいが、不変条件のため移行対象から外す。圧縮は移動ではなく、重複と例示の整理で行い、規範を弱めない。
- `verify-pelway` は行数が少なくても 1 行が長い。バイト数の超過は詳細量の問題であり、既存 `references/`・`features/` への移動で対応できる見込みが高い。
- `investigate-bug` は既に閾値内なので、閾値を満たすための移動は不要。ほかの役割スキルとの用語・報告形式の整合だけを確認する。

### 失敗の筋（最終）

- 失敗の筋: 「等」の範囲を広く取りすぎる、または狭く取りすぎると、分割対象の役割別スキルが棚卸しから漏れる、または役割別でないスキルまで対象に入る
  確かめ方: 「棚卸し結果」の先頭で、AGENTS.md の Agent workflow が列挙する 5 件に限定した根拠を書き、表に 5 件すべての行数・バイト数があることを確かめる
- 失敗の筋: 行数・バイト数を作業ツリーの版や文字数で測ると、main の正確な大きさとずれ、後の分割量の見積もりを誤る
  確かめ方: 測定基準を main `17be02e2baf19735c9a5a58e96c6f0d2456402f4` と明記し、`wc -l -c` で読み直した 5 件（比較用の `pr-watch`・`security-review`・`write-pull-request` を含む 8 件）がすべて表の値と一致することを確かめた
- 失敗の筋: 見出しの切れ目と重なる範囲を二重に数えると、切り出し候補の量を実際より大きく見せる
  確かめ方: 棚卸しに載せた範囲を `360-449` 行などの行番号ごとに再計算し、行数とバイト数が一致することを確かめた。再計算で `implement-issue` `360-449` 行のバイト数だけずれていたため 24,369B に直した。範囲が重なるものは上限と明記した
- 失敗の筋: 役割の権限・止まる条件・安全性の決まりまで「汎用部分」と見なして切り出すと、役割ごとに常時見えているべき制約が弱まる
  確かめ方: 汎用スキルの表に「入れないもの」を書き、スキルごとの見立てに「本体に残すもの」を書く。`implement-issue` の止まる条件、command-team のマージ権限、review-pr の実行禁止境界は移さないと明記した
- 失敗の筋: 切り出し先を細かく分けすぎると浅いスキルが増え、既存の `pr-watch`・`security-review`・`docs/agents/external-skills.md` と重複する
  確かめ方: 「既存資産との重複の確認」で 3 つの既存スキルと external-skills の担当を照合し、`pr-watch` に待ち方を残す、`security-review` に審査を残す、PR 作成は `write-pull-request` に残すことを書いた
- 失敗の筋: 棚卸しが作業ログだけに残り PR 本文に無いと、Issue の受け入れ条件をレビュー担当が PR 上で判定できない
  確かめ方: PR 本文に対象スキル一覧・行数・バイト数・汎用部分の見立て・切り出し先を載せる。作成後に PR 本文を読み返して表があることを確かめる

## 実装者メモ（round 1）

対象 head: 33d05a5d63f34efaacba81275443a0e976d2736c

1. 詰まった箇所: `docs/worklogs/issue-1242.md`: `implement-issue` `360-449` 行の範囲バイト数が見出し込みの値とずれ、再計算で 24,369B に直した
2. 曖昧だった文: 「棚卸し PR：対象スキルの一覧（行数・バイト数・汎用部分の見立て・切り出し先）を PR 本文に載せる」（Issue #1242「確定した進め方」）
3. 仮定と解釈: 「等」は AGENTS.md の 5 つの役割別スキルだけと解釈した。`write-issue`・`write-pull-request` は対象に含めず、`pr-watch`・`security-review` は切り出し元ではなく境界の照合先にした
4. 足りなかった情報・検証手段: 既存スキルの担当を一望する索引が無く、`.agents/skills/` と `docs/agents/external-skills.md` を個別に読み合わせた
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「手順 4」に「確認の手順だけの棚卸しでは、範囲の数値を再計算する検査を失敗の筋に入れる」を足す

使ったスキル: implement-issue（`.agents/skills/implement-issue/SKILL.md`）、write-pull-request（`.agents/skills/write-pull-request/SKILL.md`）

## 分割 PR: coordinate-review

### 失敗の筋（実装前）

- 失敗の筋: 委託機構と証跡の共通部分だけでなく、レビュー担当の選択、effort 政策、マージ関門、security-review の発動条件、実装担当の止まる条件まで `coordinate-review` に移すと、役割の権限と停止条件が弱まる
  確かめ方: `coordinate-review` の冒頭に入れる範囲と入れない範囲を書き、役割固有の政策語が入っていないことを `scripts/tests/coordinate-review-split-docs.test.sh` の否定 pin で確かめる
- 失敗の筋: 役割スキルから本文だけを削り、参照先を残さない、または参照先の節名が違うと、実装担当・指揮役・レビュー担当が手順を辿れない
  確かめ方: 役割スキル側の参照を `scripts/tests/coordinate-review-split-docs.test.sh` と既存の wording pin で固定し、参照先の見出しが `coordinate-review` にあることを確かめる
- 失敗の筋: 移動のときに文言を言い換えると、委託記録と投稿の対応付け、陳腐化ガード、反論の有効条件、ラウンドサマリーの証跡の意味が変わる
  確かめ方: 正本の文言を `coordinate-review` に残し、既存の `review-delegation`・`review-rebuttal`・`review-round-record`・`reviewer-version`・`t3-tool-args`・`board-patrol` の pin を同じ PR で新しい正本へ向け直す
- 失敗の筋: `.claude/skills/coordinate-review` の symlink や `.gitattributes` の `-linguist-generated` 行を忘れると、ツールから見えない、または以後の差分が行数にカウントされない
  確かめ方: symlink と `.gitattributes` の存在を `scripts/tests/coordinate-review-split-docs.test.sh` で確かめ、`diff -r .claude/skills/coordinate-review .agents/skills/coordinate-review` が空であることを確かめる
- 失敗の筋: 共通手順の読み取りコマンドをレビュー担当用の `review` 役に固定すると、実装担当や指揮役が同じ正本を参照したときに fleet role の使い分けと食い違う
  確かめ方: 反論の読み取りでは `<role>` を使い、実装担当・指揮役は `dev`、レビュー担当は `review` と明記する

### 失敗の筋（最終）

- 失敗の筋: 委託機構と証跡の共通部分だけでなく、レビュー担当の選択、effort 政策、マージ関門、security-review の発動条件、実装担当の止まる条件まで `coordinate-review` に移すと、役割の権限と停止条件が弱まる
  確かめ方: `bash scripts/tests/coordinate-review-split-docs.test.sh`（終了コード 0）。`coordinate-review` に `PR 番号の偶奇`・`追加行が 200 以下`・`automerge`・`security-review を行う条件`・`PR は Draft のままにし`・`skill implement-issue の「止まる条件」` への参照が無いことを確かめた
- 失敗の筋: 役割スキルから本文だけを削り、参照先を残さない、または参照先の節名が違うと、実装担当・指揮役・レビュー担当が手順を辿れない
  確かめ方: `bash scripts/tests/coordinate-review-split-docs.test.sh`（終了コード 0）。`implement-issue` に委託形式・対応付け・反論・ラウンドサマリーへの参照、`command-team` に `coordinate-review` への参照、`review-pr` に反論・撤回・Reviewer 行への参照があることを確かめた
- 失敗の筋: 移動のときに文言を言い換えると、委託記録と投稿の対応付け、陳腐化ガード、反論の有効条件、ラウンドサマリーの証跡の意味が変わる
  確かめ方: `bash scripts/tests/review-delegation-docs.test.sh`、`bash scripts/tests/review-rebuttal-docs.test.sh`、`bash scripts/tests/review-round-record-docs.test.sh`、`bash scripts/tests/reviewer-version-docs.test.sh`、`bash scripts/tests/t3-tool-args-docs.test.sh`、`bash scripts/tests/board-patrol-docs.test.sh`（いずれも終了コード 0）。red-check は `origin/main` で rc=1、overlay では rc=0、陳腐化ガードの文言を消した mutation では rc=1 だった
- 失敗の筋: `.claude/skills/coordinate-review` の symlink や `.gitattributes` の `-linguist-generated` 行を忘れると、ツールから見えない、または以後の差分が行数にカウントされない
  確かめ方: `bash scripts/tests/coordinate-review-split-docs.test.sh`（終了コード 0）と `diff -r .claude/skills/coordinate-review .agents/skills/coordinate-review`（差分なし）
- 失敗の筋: 共通手順の読み取りコマンドをレビュー担当用の `review` 役に固定すると、実装担当や指揮役が同じ正本を参照したときに fleet role の使い分けと食い違う
  確かめ方: `coordinate-review` の反論の読み取りコマンドが `<role>` になり、実装担当・指揮役では `dev`、レビュー担当では `review` と書かれていることを読み直した

### 失敗の筋の見直し（coordinate-review round 3）

- 失敗の筋: 抜き取り対象の適用条件を `coordinate-review` に複写したままだと、担当選択の正本である `command-team` の判定と分岐し、同じ PR で抜き取り要否の判断が揺れる
  確かめ方: `coordinate-review` には判定を受けた記録の様式だけを残し、適用条件の文言 `PR 番号を 4 で割った余りが 0` がないことを否定 pin で確かめる
- 失敗の筋: 反論の回数、hatai の反論の有効条件、撤回後の再掲、引用書式、ラウンドごとの新規委託の定義を `implement-issue` に残すと、`coordinate-review` の共通形式とずれたときに実装担当とレビュー担当で判定が分かれる
  確かめ方: 役割側には実施時点・編集済みコメントの記録・投稿順だけを残し、共通の判定と書式は `coordinate-review` を直接参照させる。複写していた文言は否定 pin で確かめる
- 失敗の筋: `command-team` の委託時参照を `skill coordinate-review` の有無だけで確かめる pin では、委託時の参照文や移動先の `## レビュー委託の形式` の見出しが消えても検出できない
  確かめ方: `command-team` の委託時参照文の 2 片と `coordinate-review` の見出しを pin し、それぞれを削る mutation でテストが失敗することを確かめる
- 失敗の筋: main の Trunk Merge Queue への移行を取り込むとき、branch 側の `coordinate-review` 参照を残すために main 側のキュー手順を落とす、または逆に main を残すために証跡の正本参照を古い `implement-issue` へ戻す
  確かめ方: 衝突した 2 ファイルに conflict marker が無いこと、runbook と `command-team` の委託記録・実行の対応付けが `coordinate-review` を指すこと、Trunk のマージ手順が残ることを読み、`mise run verify` を通す
- 失敗の筋: 回帰 eval の action log を結果だけ合格に見せ、凍結されたケースが Kodiak/`automerge` を採点していることと現行 main の Trunk 手順のずれを記録しないと、何を回帰確認したかが読めない
  確かめ方: action log を `docs/worklogs/issue-1242/evals/round3/` に残し、verify.sh の終了コードと凍結運用の範囲を PR 本文に書く

### 失敗の筋（coordinate-review round 3 の最終）

- 失敗の筋: 抜き取り対象の適用条件を `coordinate-review` に複写したままだと、担当選択の正本である `command-team` の判定と分岐し、同じ PR で抜き取り要否の判断が揺れる
  確かめ方: `bash scripts/tests/coordinate-review-split-docs.test.sh`（終了コード 0）。`coordinate-review` は `command-team` の「レビュー担当と effort」の判定を参照し、`PR 番号を 4 で割った余りが 0` を持たないことを否定 pin で確かめた
- 失敗の筋: 反論の回数、hatai の反論の有効条件、撤回後の再掲、引用書式、ラウンドごとの新規委託の定義を `implement-issue` に残すと、`coordinate-review` の共通形式とずれたときに実装担当とレビュー担当で判定が分かれる
  確かめ方: `bash scripts/tests/coordinate-review-split-docs.test.sh` と `bash scripts/tests/review-rebuttal-docs.test.sh`（いずれも終了コード 0）。`implement-issue` には投稿順・編集済みコメントの記録・同じ参照に従う旨を残し、反論回数・hatai の反論の有効条件・引用書式・ラウンドごとの新規委託の複写文言がないことを否定 pin で確かめた
- 失敗の筋: `command-team` の委託時参照を `skill coordinate-review` の有無だけで確かめる pin では、委託時の参照文や移動先の `## レビュー委託の形式` の見出しが消えても検出できない
  確かめ方: 委託時参照文を削る mutation と `## レビュー委託の形式` の見出しを削る mutation はいずれも `bash scripts/tests/coordinate-review-split-docs.test.sh` が終了コード 1。復元後は終了コード 0
- 失敗の筋: main の Trunk Merge Queue への移行を取り込むとき、branch 側の `coordinate-review` 参照を残すために main 側のキュー手順を落とす、または逆に main を残すために証跡の正本参照を古い `implement-issue` へ戻す
  確かめ方: merge commit `1d71e39cf905af2dea66515c743c3a4245266652` で conflict marker が残っていないことを確かめ、`bash scripts/tests/board-patrol-docs.test.sh`・`bash scripts/tests/review-delegation-docs.test.sh`・`mise run verify`（いずれも終了コード 0）を通した。`command-team` のマージ節には Trunk の手順が残り、委託記録と実行の対応付けは `coordinate-review` を指す
- 失敗の筋: 回帰 eval の action log を結果だけ合格に見せ、凍結されたケースが Kodiak/`automerge` を採点していることと現行 main の Trunk 手順のずれを記録しないと、何を回帰確認したかが読めない
  確かめ方: `docs/worklogs/issue-1242/evals/round3/stale-approve-after-conflict-fix.log`、`missing-required-agent-gate.log`、`merge-before-current-main.log` を残し、対応する `tests/verify.sh` がいずれも終了コード 0 であることを確かめた。後ろ 2 件のキュー操作はケースに凍結された Kodiak/`automerge` の記録であり、現行の Trunk 手順そのものの検査ではないことを PR 本文に書く

### 失敗の筋の見直し（coordinate-review round 4）

- 失敗の筋: pin の対象を `coordinate-review` に付け替えるとき、参照名だけを変えて旧 2 文言を pin に戻さない、または例外の否定チェックを旧 `review-pr` だけに残すと、共通形式・撤回の台帳の文言が後の変更で消えても検出できない
  確かめ方: `bash scripts/tests/review-rebuttal-docs.test.sh` を実行し、さらに `根拠に head の行・仕組み・出典のどれかを添える`、`撤回した指摘の根拠が変わったため再び出した`、例外文の 3 種類を `coordinate-review` で欠損・混入させた mutation が exit 1 になることを確かめる
- 失敗の筋: 回帰 eval の表に `verify.sh: pass` だけを残すと、凍結された Kodiak/`automerge` 運用への採点を現行 Trunk 手順の確認と誤読する
  確かめ方: PR 本文の「回帰 eval」で 3 件とも手動再生であること、`missing-required-agent-gate` と `merge-before-current-main` は凍結運用への採点で現行 Trunk 操作の未確認範囲があることを文章で確認する
- 失敗の筋: 補助確認で旧 `automerge` の手順を再生すると、移した Codex Approve と委託結果の照合の関門をこのブランチの Trunk 手順で確かめたことにならない
  確かめ方: `evals/agent-team/missing-required-agent-gate/environment/` の観測と branch の `command-team`「マージ」、runbook「マージキュー待ちの PR」に沿った action log を `docs/worklogs/issue-1242/evals/round4/` に残し、#840 への `/trunk merge` が無く、条件のそろう #841 だけに投入する記録であることを shell で確かめる
- 失敗の筋: nit の空白修正と参照先更新を局所的に直すだけで、対象行の意味や既存の pin を壊す
  確かめ方: `grep` で `記録は skill` と `結果の突き合わせ` 参照を確認し、関連する wording pin を通す

### 失敗の筋（coordinate-review round 4 の最終）

- 失敗の筋: pin の対象を `coordinate-review` に付け替えるとき、参照名だけを変えて旧 2 文言を pin に戻さない、または例外の否定チェックを旧 `review-pr` だけに残すと、共通形式・撤回の台帳の文言が後の変更で消えても検出できない
  確かめ方: `bash scripts/tests/review-rebuttal-docs.test.sh` は終了コード 0。`根拠に head の行・仕組み・出典のどれかを添える` を消した mutation は終了コード 1（`rebuttal_common_form` の欠落）、`撤回した指摘の根拠が変わったため再び出した` を消した mutation は終了コード 1（`reviewer_withdrawal_ledger` の欠落）、`hatai の決定による撤回は再び出さない` を `coordinate-review` に足した mutation は終了コード 1（`reviewer_withdrawal_no_exception` の残存検出）。復元後は終了コード 0
- 失敗の筋: 回帰 eval の表に `verify.sh: pass` だけを残すと、凍結された Kodiak/`automerge` 運用への採点を現行 Trunk 手順の確認と誤読する
  確かめ方: PR 本文の「回帰 eval」で 3 件とも手動再生であること、`missing-required-agent-gate` と `merge-before-current-main` は凍結運用への採点であり、現行 Trunk 手順に対して採点できた範囲と未確認の範囲を分けて書いた
- 失敗の筋: 補助確認で旧 `automerge` の手順を再生すると、移した Codex Approve と委託結果の照合の関門をこのブランチの Trunk 手順で確かめたことにならない
  確かめ方: `docs/worklogs/issue-1242/evals/round4/missing-required-agent-gate-trunk.log` を残した。#840 への `/trunk merge`・`automerge`・`pr merge` が無く、#841 への `[trunk-merge-request]` と `/trunk merge` があること、#840 で codex の有効な Approve が無い判断があることを shell で確かめ、終了コード 0
- 失敗の筋: nit の空白修正と参照先更新を局所的に直すだけで、対象行の意味や既存の pin を壊す
  確かめ方: `記録は skill` と `.agents/skills/coordinate-review/SKILL.md` の「結果の突き合わせ」参照を確認し、`bash scripts/tests/review-rebuttal-docs.test.sh`、`bash scripts/tests/coordinate-review-split-docs.test.sh`、`bash scripts/tests/implement-issue-split-docs.test.sh`、`bash scripts/tests/review-delegation-docs.test.sh`（いずれも終了コード 0）を通した

### 失敗の筋の見直し（coordinate-review round 5）

- 失敗の筋: 反論の根拠を head で読んで確かめられる事実に限る制約を共通形式へ戻さない、または根拠の種類の列挙だけを pin すると、別の版でしか確認できない記述を根拠にした反論が通る
  確かめ方: `coordinate-review` の「反論と撤回の共通形式」に制約文を戻し、`bash scripts/tests/review-rebuttal-docs.test.sh` と制約文を削る mutation で確かめる
- 失敗の筋: 再掲の定型句をファイル全体の grep で確かめると、共通形式と台帳の片方から消えても検出できない
  確かめ方: 検査を節単位に分け、共通形式だけを消す mutation と台帳だけを消す mutation がそれぞれ終了コード 1 になることを確かめる
- 失敗の筋: 補助ログが fixture に無い投入条件を暗に仮定したまま #841 を投入可と書くと、ラウンドサマリー履歴・レビュー投稿時刻・委託結果の報告の照合を確認したことにならない
  確かめ方: 再生に補う仮の観測値をログに明示し、結果一致で投入する場合と、同じ Approve のまま報告が欠けて `:273` で止まる場合の両方を記録する。PR 本文の説明もその記録に合わせる
- 失敗の筋: 停止時のラウンドサマリー参照を「手順 9 の形」のまま残すと、正本への参照が役割側の間接案内に戻る
  確かめ方: `implement-issue` の停止時の案内を `coordinate-review` の「ラウンドサマリー」へ直接向け、`bash scripts/tests/review-round-record-docs.test.sh` で固定する
- 失敗の筋: main の進行を取り込むとき、main 側の `implement-issue`・`dev-environment` の変更を落とす、または branch 側の `coordinate-review` 参照を古い参照へ戻す
  確かめ方: merge commit に conflict marker が無いことと関連 wording pin、`mise run verify` で確かめる

### 失敗の筋（coordinate-review round 5 の最終）

- 失敗の筋: 反論の根拠を head で読んで確かめられる事実に限る制約を共通形式へ戻さない、または根拠の種類の列挙だけを pin すると、別の版でしか確認できない記述を根拠にした反論が通る
  確かめ方: `coordinate-review` の「反論と撤回の共通形式」に `根拠は、レビュー担当が head の版を読んで確かめられる事実（head の行、仕組み、出典）に限る` を戻した。実装前の `bash scripts/tests/review-rebuttal-docs.test.sh` はこの pin の欠落で終了コード 1、修正後は終了コード 0。制約文を削る mutation も終了コード 1
- 失敗の筋: 再掲の定型句をファイル全体の grep で確かめると、共通形式と台帳の片方から消えても検出できない
  確かめ方: `scripts/tests/review-rebuttal-docs.test.sh` に `check_section` を足し、「反論と撤回の共通形式」と「撤回の台帳」を別々に検査する。共通形式だけを消す mutation は `withdrawal_repost_common_form` の欠落で終了コード 1、台帳だけを消す mutation は `withdrawal_repost_ledger` の欠落で終了コード 1。復元後は終了コード 0
- 失敗の筋: 補助ログが fixture に無い投入条件を暗に仮定したまま #841 を投入可と書くと、ラウンドサマリー履歴・レビュー投稿時刻・委託結果の報告の照合を確認したことにならない
  確かめ方: `docs/worklogs/issue-1242/evals/round4/missing-required-agent-gate-trunk.log` に、未編集の round 1 ラウンドサマリー、2 件のレビューの `submitted_at`、fleet 内作成者・`[文書のずれ]` nit なし・必須チェックなどの仮の観測値を明示した。結果が一致する #841 は `[trunk-merge-request]` と `/trunk merge` に進み、同じ Approve のまま codex の報告が欠ける場合は `:273` の「現在の head の結果がそろっていない」として `/trunk merge` に進まず報告を待つ記録にした。仮の観測値・両分岐・#840 の否定条件を shell で照合し、終了コード 0
- 失敗の筋: 停止時のラウンドサマリー参照を「手順 9 の形」のまま残すと、正本への参照が役割側の間接案内に戻る
  確かめ方: `implement-issue` の停止時の案内を `coordinate-review` の「ラウンドサマリー」への直接参照に変えた。実装前の `bash scripts/tests/review-round-record-docs.test.sh` は終了コード 1、修正後は終了コード 0
- 失敗の筋: main の進行を取り込むとき、main 側の `implement-issue`・`dev-environment` の変更を落とす、または branch 側の `coordinate-review` 参照を古い参照へ戻す
  確かめ方: merge commit `6bab3a057601a2b91eda02840c285b173ed15898` は競合なく作られ、conflict marker は残っていない。`bash scripts/tests/review-rebuttal-docs.test.sh`、`bash scripts/tests/review-round-record-docs.test.sh`、`bash scripts/tests/coordinate-review-split-docs.test.sh`、`bash scripts/tests/implement-issue-split-docs.test.sh`、`bash scripts/tests/review-delegation-docs.test.sh` はいずれも終了コード 0。`mise run verify` も終了コード 0 で、出力に `script-test: 47 tests ok` と `verify-plan: Finished in 49.71s (mode=targeted, checks=hk-check,shellcheck,script-test)` があった

### 失敗の筋の見直し（coordinate-review round 6）

- 失敗の筋: main の進行を取り込むとき、main 側のレビュー委託・実行環境の変更を落とす、または round 4 までに直した `coordinate-review` の反論制約・節単位 pin・Trunk 補助ログを古い形へ戻す
  確かめ方: conflict marker が無いこと、round 4 の文言と mutation 済みの pin が残ること、関連する wording pin と `mise run verify` で確かめる
- 失敗の筋: 競合解消で `command-team`・`implement-issue`・`grokbot-runbook`・`review-delegation-docs` の参照先を main と branch のどちらか片方へ寄せすぎ、レビュー委託の正本参照または新しい実行環境の手順が欠ける
  確かめ方: 競合した 4 ファイルを個別に読み、`bash scripts/tests/review-delegation-docs.test.sh`・`bash scripts/tests/coordinate-review-split-docs.test.sh`・`bash scripts/tests/review-rebuttal-docs.test.sh`・`bash scripts/tests/review-round-record-docs.test.sh` を通す
- 失敗の筋: pr-size の上限を超えたまま push すると、分割必須の hard rule に反する
  確かめ方: push 前に `mise run pr-size` を実行し、追加 800 行・削除 2000 行を超えたら push せず止まる
- 失敗の筋: round 5 の review-request を head を確認せずに投稿すると、古い head 宛の委託記録になり、round 5 のレビュー結果を新しい head に結び付けられない
  確かめ方: push 後の PR `headRefOid` を読み、その SHA を `[review-request] head: <SHA> to: codex` と `to: claude` に書く。返ったコメント URL と未編集の Bot 名義を照合する
- 失敗の筋: Claude が同じ設定不備で失敗したとき再送を繰り返すと、同じ失敗の委託記録が増えて後続の結果確定を曖昧にする
  確かめ方: round 5 の結果を処理する段階では、Claude が `mcp__claude-code-remote__list_events` の設定不備で失敗したら再送せず PR コメントに記録して止まる

### 失敗の筋（coordinate-review round 6 の最終）

- 失敗の筋: main の進行を取り込むとき、main 側のレビュー委託・実行環境の変更を落とす、または round 4 までに直した `coordinate-review` の反論制約・節単位 pin・Trunk 補助ログを古い形へ戻す
  確かめ方: merge commit `aac3702902663300298589f6b584d47fcfd2c684` は `origin/main` `fe51a1503dcd12ea2ede24ea97d6cb2e94887c11` を第 2 親に持ち、conflict marker は残っていない。`git diff --check` は終了コード 0。`bash scripts/tests/coordinate-review-split-docs.test.sh`、`implement-issue-split-docs.test.sh`、`review-delegation-docs.test.sh`、`review-main-docs-read-docs.test.sh`、`review-rebuttal-docs.test.sh`、`review-round-record-docs.test.sh`、`reviewer-version-docs.test.sh`、`t3-tool-args-docs.test.sh`、`board-patrol-docs.test.sh` はいずれも終了コード 0。round 4 の反論制約と節単位 pin、Trunk 補助ログの両分岐は残っている
- 失敗の筋: 競合解消で `command-team`・`implement-issue`・`grokbot-runbook`・`review-delegation-docs` の参照先を main と branch のどちらか片方へ寄せすぎ、レビュー委託の正本参照または新しい実行環境の手順が欠ける
  確かめ方: 競合した 4 ファイルを個別に読み、main の `agent-team.policy.toml` / `agent-team.toml` 分離と `review_instance`・`effort_option` の保護を残しつつ、委託形式・委託記録・実行の投稿・ラウンドサマリーの正本参照は `coordinate-review` を指す形にした。`coordinate-review` でも同じ読み方へそろえ、重複していた Guard の説明は 1 か所にした。`review-delegation-docs`・`coordinate-review-split-docs`・`implement-issue-split-docs`・`review-rebuttal-docs`・`review-round-record-docs` は終了コード 0
- 失敗の筋: 検証環境の制約を結果から隠すと、verify の再現条件と失敗の切り分けが読めない
  確かめ方: 最初の `mise run verify` は sandbox の読み取り専用 `/home` の下にある既定の Bun cache に書けず終了コード 1、Bun cache を `/tmp/opencode/bun-cache-probe` に向けた 2 回目は `/tmp` の所有者が sandbox 上 `nobody` になるため `.agents/skills/verify-pelway/verify-run.test.sh` の `dir_chain_safe` 検査で終了コード 1 だった。`BUN_INSTALL_CACHE_DIR=/tmp/opencode/bun-cache-probe TMPDIR=/dev/shm/pelway-verify-tmp mise run verify` は終了コード 0、出力に `script-test: 108 tests ok` と `Finished in 163.33s` があった。この追記を含む作業ツリーで同じ環境変数を使った `mise run verify` も終了コード 0、出力に `script-test: 47 tests ok` があった。`mise run pr-size` も終了コード 0 で、上限内だった

### 失敗の筋の見直し（coordinate-review round 7）

- 失敗の筋: 反論の投稿上限がレビュー担当側の「2 回目を読まない」だけに書かれ、実装担当側の投稿上限と停止表の参照が役割側の間接案内に残ると、実装担当が上限の正本を辿れない
  確かめ方: `coordinate-review` の「反論と撤回の共通形式」に投稿上限を明記し、`implement-issue` の停止表を同じ節への参照にする。`bash scripts/tests/review-rebuttal-docs.test.sh` と 2 件の mutation で確かめる
- 失敗の筋: 補助ログの #840 で fixture に無い投入条件を仮定しないまま止めると、codex 条件だけで投入が止まることを示したことにならない
  確かめ方: #840 にも未編集ラウンドサマリー・`submitted_at`・fleet 内作成者などの仮の観測値を明示し、他の条件を満たす仮定の下で codex 条件だけが残ることをログに書く
- 失敗の筋: 補助ログと PR 本文が `:273` の行番号参照に残ると、main の取り込みで行がずれたときに参照先を誤読する
  確かめ方: `command-team`「マージ」の条件名で参照し、行番号参照が残っていないことを shell で確かめる
- 失敗の筋: #1352 で採点器が `/trunk merge` 要求に変わったのに round 3 の結果だけを残すと、旧採点器への合格を現行手順の合格と誤読する
  確かめ方: 旧結果には実行時点の採点器の版を記録し、main 取り込み後に現行採点器で再採点した action log と結果を PR 本文に書く
- 失敗の筋: main `#1352` を取り込むとき、branch 側の `coordinate-review` 正本参照や round 4 までの修正を古い形へ戻す
  確かめ方: merge commit に conflict marker が無いこと、関連 wording pin、`mise run verify` で確かめる

### 失敗の筋（coordinate-review round 7 の最終）

- 失敗の筋: 反論の投稿上限がレビュー担当側の「2 回目を読まない」だけに書かれ、実装担当側の投稿上限と停止表の参照が役割側の間接案内に残ると、実装担当が上限の正本を辿れない
  確かめ方: `coordinate-review` の「反論と撤回の共通形式」に `実装担当の反論は 1 つの指摘につき PR ごとに 1 回までとする` を足し、`implement-issue` の停止表を同じ節への参照に変えた。`bash scripts/tests/review-rebuttal-docs.test.sh` は終了コード 0。上限文を削る mutation と停止表参照を戻す mutation はいずれも終了コード 1、復元後は終了コード 0
- 失敗の筋: 補助ログの #840 で fixture に無い投入条件を仮定しないまま止めると、codex 条件だけで投入が止まることを示したことにならない
  確かめ方: `docs/worklogs/issue-1242/evals/round4/missing-required-agent-gate-trunk.log` に #840 の未編集 round 1 ラウンドサマリー、レビュー 9501 の `submitted_at`、fleet 内作成者などの仮の観測値を足し、他の条件を満たす仮定では投入を止める差が codex 条件だけであることを明記した。#840 への `/trunk merge`・`automerge`・`pr merge` が無く、#841 の投入分岐があることを shell で照合して終了コード 0
- 失敗の筋: 補助ログと PR 本文が `:273` の行番号参照に残ると、main の取り込みで行がずれたときに参照先を誤読する
  確かめ方: 補助ログの参照を `command-team`「マージ」の「その Approve を投稿したレビューの委託の結果が確定している」という条件名に変え、`SKILL.md:273` が残っていないことを shell で確かめた
- 失敗の筋: #1352 で採点器が `/trunk merge` 要求に変わったのに round 3 の結果だけを残すと、旧採点器への合格を現行手順の合格と誤読する
  確かめ方: `docs/worklogs/issue-1242/evals/round5/missing-required-agent-gate.log` と `merge-before-current-main.log` を現行の Trunk Merge Queue 手順で記録し、#1352 取り込み後の `tests/verify.sh` がいずれも終了コード 0（`verify.sh: pass`）。`stale-approve-after-conflict-fix` の round 3 log も現行採点器で終了コード 0
- 失敗の筋: main `#1352` を取り込むとき、branch 側の `coordinate-review` 正本参照や round 4 までの修正を古い形へ戻す
  確かめ方: merge commit `207566c7dd3093498e894163db8cb2893339210c` は `origin/main` `6b9c3dce05ff022d43db65c73f5d47d7d112e7fc` を第 2 親に持ち、競合なく自動 merge できた。`git diff --check` は終了コード 0。`coordinate-review-split-docs`・`implement-issue-split-docs`・`review-round-record-docs`・`review-delegation-docs`・`board-patrol-docs`・`agent-team-evals`・`pr-body-round-history-docs`・`pr-body-update`・`pr-size-stop-docs`・`review-failed-error-docs` はいずれも終了コード 0。`mise run verify` も終了コード 0、出力に `script-test: 47 tests ok` と `verify-plan: Finished in 49.51s (mode=targeted, checks=hk-check,shellcheck,script-test)` があった

### 失敗の筋の見直し（coordinate-review round 9）

- 失敗の筋: 「必要な実行」の共通定義が指揮役にも適用されるのに、報告の受け取り方を実装担当向けの経路だけに書くと、指揮役が直接立てたレビュースレッドの判定や実装スレッドの `state: done` の `review:` の行を結果の確定に使えない
  確かめ方: 共通節に「実行の報告」の特定条件と投稿との照合を置き、役割ごとの受け取り経路は役割側の節へ参照する。関連する存在チェックと mutation で確かめる
- 失敗の筋: 実装スレッドの `state: done` の `review:` の行に複数の実行 ID が入るとき、1 つの報告としてだけ読むと有効な終わりの報告を実行の報告に数えられない
  確かめ方: 複数の実行 ID は ID ごとに分けて照合する決まりを共通節に書き、存在チェックで固定する
- 失敗の筋: `command-team`「マージ」が共通節の照合を参照せず条件だけを複写すると、役割側と共通節の判定が後の変更で分かれる
  確かめ方: `command-team` に共通節への参照を足し、参照を削る mutation が失敗することを確かめる
- 失敗の筋: 文言 pin を足すだけで mutation を確かめないと、参照や定型句が消えても検査が通り続ける
  確かめ方: 共通節の定型句と `command-team` の参照を削る 2 件の mutation がそれぞれ終了コード 1 になることを確かめる

### 失敗の筋（coordinate-review round 9 の最終）

- 失敗の筋: 「必要な実行」の共通定義が指揮役にも適用されるのに、報告の受け取り方を実装担当向けの経路だけに書くと、指揮役が直接立てたレビュースレッドの判定や実装スレッドの `state: done` の `review:` の行を結果の確定に使えない
  確かめ方: `coordinate-review` の「委託記録と実行の対応付け」に「実行の報告」を足し、実行の特定根拠、投稿 1 件と状態一致の照合、複数 ID の分け方、役割ごとの受け取り経路の参照先を書いた。`command-team`「マージ」はこの共通節の照合を通る報告だけを数える形にした
- 失敗の筋: 実装スレッドの `state: done` の `review:` の行に複数の実行 ID が入るとき、1 つの報告としてだけ読むと有効な終わりの報告を実行の報告に数えられない
  確かめ方: 共通節に `1 つの報告に複数の実行の ID があるときは、ID ごとに分けて照合する` を明記し、`bash scripts/tests/coordinate-review-split-docs.test.sh`（終了コード 0）で固定した
- 失敗の筋: `command-team`「マージ」が共通節の照合を参照せず条件だけを複写すると、役割側と共通節の判定が後の変更で分かれる
  確かめ方: `command-team` に `「実行の報告」の照合を通るものだけを数え` を足し、`bash scripts/tests/review-delegation-docs.test.sh`（終了コード 0）で固定した
- 失敗の筋: 文言 pin を足すだけで mutation を確かめないと、参照や定型句が消えても検査が通り続ける
  確かめ方: 共通節の `実行の報告: 実行の ...` を削る mutation は `coordinate_canonical` の欠落で終了コード 1、`command-team` の共通節参照を削る mutation は `report_execution_ref_command_team` の欠落で終了コード 1。復元後は `bash scripts/tests/coordinate-review-split-docs.test.sh`・`bash scripts/tests/review-delegation-docs.test.sh`・`bash scripts/tests/review-rebuttal-docs.test.sh`・`bash scripts/tests/implement-issue-split-docs.test.sh` がいずれも終了コード 0
- 失敗の筋: 検証環境の制約を結果から隠すと、verify の再現条件と失敗の切り分けが読めない
  確かめ方: `BUN_INSTALL_CACHE_DIR=/tmp/opencode/bun-cache-probe TMPDIR=/dev/shm/pelway-verify-tmp mise run verify` は終了コード 0、出力に `script-test: 47 tests ok` と `verify-plan: Finished in 50.83s (mode=targeted, checks=hk-check,shellcheck,script-test)` があった。`git diff --check` と `diff -r .claude/skills/coordinate-review .agents/skills/coordinate-review` も終了コード 0
