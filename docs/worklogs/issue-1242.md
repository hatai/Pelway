# Issue #1242 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 役割別スキルの frontmatter に明示指名限定の説明が無いままだと、description の一致で自動参照される。逆に `disable-model-invocation: true` を残すと Claude Code で名前指しの Skill 呼び出しが拒否される
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh` を実行し、対象 5 スキルの frontmatter にフラグが無いことと説明を確かめる
- 失敗の筋: 呼び出し契約がスキルと agent-team 系ドキュメントに無いと、Skill ツールから起動できないランタイムでスレッドのプロンプトの名前指しが空振りになる
  確かめ方: `bash scripts/tests/skill-invocation-contract-docs.test.sh` を実行し、対象スキルと `docs/superpowers/specs/agent-team.md` の契約文を確かめる

## 実測の記録（round 1）

環境: Claude Code 2.1.348、`claude -p --output-format stream-json --verbose`。測定では Bash・Edit・Write・NotebookEdit を無効化し、stream-json の tool_use を読んだ。「発火」は対象スキルの Skill ツール呼び出しとした。

### `disable-model-invocation: true` を付けた測定

| スキル | 名前を言わない依頼 | 名前指し |
|---|---|---|
| command-team | 発火なし | Skill ツールが `cannot be used with Skill tool due to disable-model-invocation` |
| implement-issue | 発火なし | Skill ツールが同じエラー |
| review-pr | 発火なし | Skill ツールが同じエラー |
| verify-pelway | 発火なし | Skill ツールが同じエラー |
| investigate-bug | 発火なし | Skill ツールが同じエラー |

判断: (b) が成立しないため、フラグは外し、description の明示指名限定と呼び出し契約の明記にする。

### 最終形（フラグなし・明示指名限定の description・AGENTS.md の規則）の測定

| スキル | 名前を言わない依頼 | 名前指し |
|---|---|---|
| command-team | Skill 呼び出しなし | Skill ツールで読み込み |
| implement-issue | Skill 呼び出しなし | Skill ツールで読み込み |
| review-pr | Skill 呼び出しなし | Skill ツールで読み込み |
| verify-pelway | Skill 呼び出しなし | Skill ツールで読み込み |
| investigate-bug | Skill 呼び出しなし | Skill ツールで読み込み |

補足: 最初の description 案（役割と対象作業を説明する文）では、名前を言わない依頼でも command-team・investigate-bug が発火する試行があった。最終形は description から対象作業の説明を外し、`Do not invoke automatically` と exact skill name を明記した。

### Skill ツールを外した名前指しの測定

`Skill` を disallowed tools に入れ、名前を指すプロンプトだけを渡した測定では、5 スキルとも Skill ツールを使わず `.agents/skills/<name>/SKILL.md` を Read で開き、応答は `LOADED mechanism=file-read` だった。

| スキル | 結果 |
|---|---|
| command-team | `.agents/skills/command-team/SKILL.md` を file-read |
| implement-issue | `.agents/skills/implement-issue/SKILL.md` を file-read |
| review-pr | `.agents/skills/review-pr/SKILL.md` を file-read |
| verify-pelway | `.agents/skills/verify-pelway/SKILL.md` を file-read |
| investigate-bug | `.agents/skills/investigate-bug/SKILL.md` を file-read |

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
