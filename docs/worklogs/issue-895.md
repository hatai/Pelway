# Issue #895 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `pr-digest` に head・担当ごとの approve・QA の sha を 1 行で出す行が無いため、指揮役が指示の前提を GitHub から取り直して指示に書き写せない
  確かめ方: `bash .agents/skills/pr-watch/pr-digest.test.sh` の `shas_line` が、実装前は `shas head=<40 桁> approve:codex=<40 桁> … qa=<40 桁>` の行が出力に無いため失敗する
- 失敗の筋: 編集された QA の合格コメント（`created_at` と `updated_at` が違う）を QA の sha に数えると、`sha:` を書き換えられた古い合格を今の合格と誤る
  確かめ方: `pr-digest.test.sh` の `shas_qa_edited` が、実装前は `shas` 行が出ず失敗する（実装後は編集済みの新しい方に出ず、未編集の古い方の sha が出る）
- 失敗の筋: `pelway-qa[bot]` 以外（hatai・`pelway-dev[bot]`・`pelway-qa` という Bot でない名義）が書いた `QA: pass` を QA の sha に数える
  確かめ方: `pr-digest.test.sh` の `shas_qa_other_author` が、実装前は `shas` 行が出ず失敗する（実装後は `qa=none`）
- 失敗の筋: `DISMISSED` になった Approve を approve の sha に数えると、push で失効した approve が揃っていると見える
  確かめ方: `pr-digest.test.sh` の `shas_approve_dismissed` が、実装前は `shas` 行が出ず失敗する（実装後は `approve:codex=none`）
- 失敗の筋: skill `command-team`「手当て・引き継ぎの前の確認」に、状態を前提にした指示の前に `pr-digest` でその行を取り直し `前提:` の行に書き写す決まりが無い
  確かめ方: PR 本文の「確認方法/検証」に該当の文を引用する（実装前に節に無いことを確かめる。`.agents/skills/command-team/SKILL.md` の「手当て・引き継ぎの前の確認」）
- 失敗の筋: 同じ節に、`前提:` の行の head が受け取った時点の `headRefOid` と違えば受け取った側が指示を実行せず今の値を返すこと（指揮役が指示の本文にこの一文を入れる形）が書かれていない
  確かめ方: PR 本文の「確認方法/検証」に該当の文を引用する
- 失敗の筋: 同じ節に、取り直した値が指示の前提と合わなければ指示を送らず巡回で扱い直すことが書かれていない
  確かめ方: PR 本文の「確認方法/検証」に該当の文を引用する
- 失敗の筋: runbook「11. 代行」の「引き継ぎの発動条件と順序」の 1 に、引き継いだ PR の状態の確認に同じ行を使うことが書かれていない
  確かめ方: PR 本文の「確認方法/検証」に該当の文を引用する（`docs/agents/grokbot-runbook.md`）
- 失敗の筋: 差分が `mise run verify` を壊す
  確かめ方: CI の必須チェック `mise run verify` が pass
- 失敗の筋: PR がマージまで届かない
  確かめ方: PR の state が `MERGED`

## 実装中の記録（round 1）

- `bash .agents/skills/pr-watch/pr-digest.test.sh` は実装前に 5 失敗（`shas_line`・`shas_qa_edited`・`shas_qa_edited_only`・`shas_qa_other_author`・`shas_approve_dismissed`。すべて `shas` 行の出力欠落）で exit 1、実装後は `pr-digest.test: ok` で exit 0。
- 実 PR（#882・#857・#834）で読み出したところ、#834 だけ `shas` 行が出ず `/usr/bin/jq: Argument list too long` が出た。レビューとコメントの JSON を `jq --argjson` の引数で渡していたため（コメント 32 件・レビュー 16 件で 1 引数の上限 128 KiB を超える）。標準入力（`input`）で渡す形に直し、試験 `shas_large_comments`（200 コメント × 1000 バイト）を足した。`--argjson` の版に戻した一時ファイルで同じ試験を実行すると `shas_large_comments` だけが 2 失敗（行の欠落と `Argument list too long` の出力）になることを確かめた。
- `diff -r .claude/skills/pr-watch .agents/skills/pr-watch` と `diff -r .claude/skills/command-team .agents/skills/command-team` は空（symlink）。
- `shellcheck --severity=warning` の `pr-digest` は 0 findings。`pr-digest.test.sh` の SC2034（`new_fixture` の `name`）は既存の指摘。
- 1 回目の `mise run verify` は `.agents/skills/verify-pelway/verify-run.test.sh` だけが失敗して exit 1（`make_run_dir` 4 項目・`locks_dir_ready` 2 項目。`pr-digest.test: ok` を含めほかのタスクはすべて通った）。原因はこの sandbox の `/tmp` が `nobody:nogroup` の所有で、`verify-run` の `dir_chain_safe`（root までの祖先は自分か root の所有）に外れるため。`.agents/skills/diagnosing-bugs` の Phase 2 で切り分けた: 単独実行で同じ 6 失敗、`git archive HEAD` で出した変更を含まない版でも同じ 6 失敗（一時パスだけが違う）、`TMPDIR=/dev/shm/pelway-895-tmp`（呼び出しごとに消える、自分が所有する tmpfs）では `verify-run.test.sh: all checks passed`。`/dev/shm` はシェルの呼び出しごとに空になるため、`mkdir -p` と同じ呼び出しで `TMPDIR` を指定した 2 回目の `mise run verify` は exit 0（`Finished in 266.12s`、`script-test: 72 tests ok`）。

## 実装中の記録（main の取り込み）

- `origin/main`（`9089196d`、PR #889 まで）を merge で取り込んだ。衝突は `.agents/skills/command-team/SKILL.md` の「決まり」の 1 行のみ: main 側が pr-size 例外の伝達を `<!-- pr-size-exception tree=<tree SHA> -->` の承認コメントに替えた行（`7bccbdc8`）と、このブランチが同じ行の末尾に `前提:` の決まりを足した変更が重なった。main の文言を採り、末尾の `前提:` の文を残して両立させた。`docs/agents/grokbot-runbook.md`・`pr-watch` は自動でマージされ、再実行した `bash .agents/skills/pr-watch/pr-digest.test.sh` は `pr-digest.test: ok`（exit 0）。

## 失敗の筋（最終）

- `pr-digest` に head・担当ごとの approve・QA の sha を 1 行で出す行が無いため、指揮役が指示の前提を GitHub から取り直して指示に書き写せない（`shas_line`）。
- 編集された QA の合格コメントを QA の sha に数えると、`sha:` を書き換えられた古い合格を今の合格と誤る（`shas_qa_edited`・`shas_qa_edited_only`）。
- `pelway-qa[bot]` の Bot 以外が書いた `QA: pass` を QA の sha に数える（`shas_qa_other_author`）。
- `DISMISSED` になった Approve を approve の sha に数えると、push で失効した approve が揃っていると見える（`shas_approve_dismissed`）。
- コメントやレビューの多い PR で `shas` 行の組み立てが失敗し、行が出ない（`shas_large_comments`）。
- skill `command-team`「手当て・引き継ぎの前の確認」に、状態を前提にした指示の前に `pr-digest` でその行を取り直し `前提:` の行に書き写す決まり・head が違えば受け取った側が止まる一文・前提と合わなければ送らず巡回で扱い直す決まりが無い（PR 本文に引用）。
- runbook「11. 代行」の「引き継ぎの発動条件と順序」の 1 に、引き継いだ PR の状態の確認に同じ行を使うことが書かれていない（PR 本文に引用）。
- 差分が `mise run verify` を壊す（CI の必須チェック）。
- PR がマージまで届かない（PR の state が `MERGED`）。

## 実装者メモ（round 1）

対象 head: 72b0e977116988b8e2e03bf3016f77bba815a0fd

1. 詰まった箇所: `.agents/skills/pr-watch/pr-digest`: 実 PR #834 で `shas` 行が出ず `/usr/bin/jq: Argument list too long` となった（レビューとコメントの JSON を `jq --argjson` の引数で渡したため）。標準入力に替え、`shas_large_comments` を足した。手順 6: `mise run verify` が `.agents/skills/verify-pelway/verify-run.test.sh` だけで落ちた（この sandbox の `/tmp` が `nobody:nogroup` の所有）。`diagnosing-bugs` の Phase 2 で変更と無関係と切り分け、`TMPDIR=/dev/shm/pelway-895-tmp` で通した。
2. 曖昧だった文: 「`pelway-review` の担当ごとの最新の Approve の commit の SHA（無ければ `none`）」（Issue #895「受け入れ条件」）
3. 仮定と解釈: 担当はレビュー本文の末尾行 `Reviewer: agent=` で区別すると解釈した。`codex`・`claude`・`devin` はレビューが無くても常に出し、ほかの担当（実データにある `glm` など）は Approve のあるものだけ出し、末尾行で担当を見分けられない Approve は `approve:unknown` で隠さずに出す形を選んだ。担当を 3 種に限定する解釈と、見分けられない Approve を出さない解釈は選ばなかった（実 PR に `agent=glm` の Approve があり、隠すと前提の照合で Approve の存在を見落とすため）。approve の有効性（委託記録との結び付け・`run=`）はこの行では判定せず skill `command-team` の「マージ」に委ねた。QA は `qa-checklist.md` の条件のうち head との一致だけを読む側に残し、ほか（作成者・未編集・1 行目・`sha:`・`run:`）で絞った。指示に `Assigned:` 行が無かったため `Implementer:` は `model=unknown effort=unknown` とした。command-team の「決まり」の「指示は Issue 番号か PR 番号と skill 名だけにする」に `前提:` の行の例外を 1 文足した（Issue の変更先の列挙には無いが、足さないと決まりと矛盾するため）。
4. 足りなかった情報・検証手段: 引数の上限は小さい fixture の試験では分からず、実 PR（#834。コメント 32 件・レビュー 16 件）で読むまで見えなかった。sandbox の `/tmp` の所有者と `verify-run.test.sh` の `dir_chain_safe` の関係は手順 6 からは分からず、`docs/dev-environment.md` に `TMPDIR` の指定についての記述が無い。指示の「12/3 9:15 JST までは GLM と Devin の両方の approve で代替可」について、この環境で子タスクを委託できるレビュー用インスタンスは `codex_review` と `claude_review` のみで（`devin_review` は無効、GLM のレビュー用インスタンスは一覧に無い）、main の `docs/agents/decisions.md` に該当する決定の行が無い。
5. 改善案: `.agents/skills/implement-issue/SKILL.md`の「検査してコミットし、行数を確かめてから push する」に「sandbox の `/tmp` が自分の所有でないときは `verify-run.test.sh` が `make_run_dir` で落ちる。自分が所有する `TMPDIR` を指定してやり直す」を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、`.agents/skills/diagnosing-bugs`
