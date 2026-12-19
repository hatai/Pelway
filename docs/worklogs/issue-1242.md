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
