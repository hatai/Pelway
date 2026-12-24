# 実装者メモ（implementer-record コメント）

skill `implement-issue` の手順 5・10 と、止まるときで読む。「決まり」「止まる条件」「手順 N」「ターンの終わりの状態の行」は `SKILL.md` の節を指し、「詳細文書」は `docs/agents/implement-issue-details.md` を指す。止まる条件の正本は `SKILL.md` である。

## 投稿する時と書きためる場所

実装者メモは、元の Issue の 1 件のコメント（implementer-record コメント）として残す。投稿するのは、終わりの報告の前（手順 10）か、止まるとき（「止まる条件」の止まり方）の 1 回だけで、レビューの round ごとには投稿しない。「変更の段階」（skill `command-team`）が軽の PR では、止まらずに終わるなら投稿しない。

作業の途中で気づいたことは `<scratchpad>/implementer-record.md` に書きためる。1 行目は `<!-- implementer-record issue=<N> round=<R> -->` とする。`<R>` は同じ Issue の implementer-record コメントの連番で、最初は 1、停止からの再開や引き継ぎでは、Issue に残る `pelway-dev[bot]` の未編集の implementer-record コメントの最大 `<R>` の次から続ける。レビューのラウンドサマリーの `<R>` とは独立に数える。投稿後は編集せず、前のコメントは消さない。`docs/worklogs/issue-<N>.md` は新たに作らない。実装者メモは公開されるため、レビューの `out-of-scope:`（PR の範囲外の安全上の所見）は書かない。

## 形

```markdown
## 実装者メモ（round <R>）

対象 head: <投稿する時点の PR の head の 40 桁の SHA。PR がまだ無い停止では書かない>

1. 詰まった箇所: <手順の番号かファイルのパス>: <何が起きたか>
2. 曖昧だった文: 「<skill・Issue・AGENTS.md・docs の文をそのまま引用>」（<ファイルのパスと見出し>）
3. 仮定と解釈: <置いた仮定>。<選んだ解釈と、選ばなかった解釈>
4. 足りなかった情報・検証手段: <具体的な情報、ファイル、コマンド>
5. 改善案: <直すファイルのパス>の「<見出し>」に「<足す文、または直した後の文>」

使ったスキル: <この作業で使った skill 名を列挙する。輸入スキルは `.agents/skills/<name>` のパスで書き、`tdd` を使ったときは選んだ seam も併記する。無ければ「なし」>
```

- 5 項目を必ず書き、全体を 5〜10 行に収める。1 項目に複数あれば行を足す。
- 2 は引用が必須。いちばん迷った文を、1 文字も変えずに「」で引用する。
- 3 は仮定を 1 つ以上書く。仮定を置かずに済んだ場合も、前提にしたことを書く。
- 「特になし」「もっと情報が欲しかった」のような一般論は書かない。どの文・どのファイル・どのコマンドかを書く。
- 投稿の前に、同梱ヘルパー `.agents/skills/implement-issue/check-memo --issue <N> --round <R> <scratchpad>/implementer-record.md` で形式を確かめる。PR があるときは `--require-head` を付け、40 桁の対象 head も確かめる。

## 投稿と照合

投稿:

```bash
scripts/agent-gh dev issue comment <N> --body-file <scratchpad>/implementer-record.md
```

投稿後は、返ったコメント URL の ID について、`pelway-dev[bot]` 名義で未編集（`created_at` と `updated_at` が同じ）であり、本文の 1 行目が `<!-- implementer-record issue=<N> round=<R> -->` であることを `scripts/agent-gh dev api repos/hatai/Pelway/issues/comments/<コメント ID> --jq '{user: .user.login, created_at, updated_at, first_line: (.body | split("\n")[0])}'` で確かめる。確かめられなければ「止まる条件」の表の implementer-record の行で止まる。
