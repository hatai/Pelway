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
