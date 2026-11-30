# Issue #701 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 一時フックが Bash のままだと、`BASH_ENV` がフック本体の先頭より先に実行され、名義確認を通さずに push が成功する
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `shell_env_hook_block` が、実装前は payload による bypass で失敗する
- 失敗の筋: Bash ゲートをそのまま `bash <ゲート>` で呼ぶと、`BASH_ENV`・`ENV`・`SHELLOPTS`・`BASH_FUNC_*` が子 Bash に届く
  確かめ方: `bash scripts/tests/agent-gh-clean-env.test.sh` が、実装前は helper 不在で失敗する
- 失敗の筋: 許可リストに必要な変数が無いと、正しい `pelway-dev[bot]` 名義で verify ゲートと pr-size ゲートを通る push まで止まる
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `shell_env_valid_push` が成功を確かめる

## 実装中の記録（round 1）

- grilling の結果、防御対象は一時 pre-push フックと Bash ゲートだけとし、`BASH_ENV`・`ENV`・`SHELLOPTS`・`BASH_FUNC_*` を対象にする。外側の `agent-gh` 本体、一般の環境変数、元の pre-push は対象外とし、脅威モデルに残存リスクとして書く。Issue #701 の本文はこの判断を反映済み。
- `scripts/red-check 75962257 --keep scripts/tests/agent-gh.test.sh -- bash scripts/tests/agent-gh.test.sh` は exit 1 で、実装前は `shell_env_hook_block` が remote 更新を許し、`shell_func_purge` で exported function が残ることを確認した。
- `scripts/red-check 75962257 --keep scripts/tests/agent-gh-clean-env.test.sh -- bash scripts/tests/agent-gh-clean-env.test.sh` は exit 1 で、実装前は helper 不在のため `clean_env_exec` と `bash_function_removed` が失敗することを確認した。
- `bash scripts/tests/agent-gh.test.sh`、`bash scripts/tests/agent-gh-clean-env.test.sh`、`bash scripts/tests/agent-gh-verify-gate.test.sh`、`scripts/shellcheck.sh` は通った。
- 最初の `mise run verify` は `curve25519-dalek` の RUSTSEC-2026-0620 で失敗した。検証を通すため `Cargo.lock` では `curve25519-dalek` だけを 5.1.0 に更新し、`mise run deny-check` が通ることを確認した。同じ更新は PR #887 にもあるため、PR 本文で重複を明示する。
- 2 回目の `mise run verify` は `.agents/skills/verify-pelway/verify-run.test.sh` のみ失敗した。sandbox の `/tmp` の所有者条件が `make_run_dir` の安全確認に合わず証拠ディレクトリを作れないことが原因で、所有する `TMPDIR=/dev/shm/pelway-701-tmp` を指定すれば再現しないことを確認した。
- `/bin/sh` が Bash の場合は exported function を import することを確認し、生成フックの先頭で import 済み関数を落とす処理を追加した。`builtin` という名前の関数も先に `unset -f` で落とす。Dash ではこの分岐は実行されない。
- 所有する TMPDIR を指定した verify では script-test まで進んだが、並行して残っていた古い verify プロセスと同じログへ書き込んでしまい、`conductor-rebuild.test.sh` の時間依存の確認 `term-ignoring read killed: returns after the grace` が一度だけ失敗した。同じ試験は単独実行で通った。
- 古いプロセスが無いことを確認して clean なログでやり直した verify では、今度は `.agents/skills/verify-pelway/verify-run.test.sh` の `publish_verdict: report digest failure` だけが失敗した。この試験も `TMPDIR=/dev/shm/pelway-701-vrtest` を指定した単独実行では通った。差分は `.agents/skills/verify-pelway` に触れていないため、実装起因ではなく環境・負荷依存の失敗と判断し、push は `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で行う。

## 失敗の筋の見直し（round 2）

- 追加: verify ゲートと pr-size ゲートを `agent-gh-clean-env` 経由で呼ぶ配線が外れると、`BASH_ENV` が Bash ゲートの中で実行され、verify の印や pr-size の例外が無い push が通る。確かめ方は `bash scripts/tests/agent-gh.test.sh` の `shell_env_gate_block`。
- 追加: core.hooksPath が空文字のときに空文字を相対パスとして扱うと、既定の `<git-common-dir>/hooks` にある元の pre-push を見逃す。確かめ方は `bash scripts/tests/agent-gh.test.sh` の `orighook_empty_path`。
- 変更なし（理由: round 1 の防御境界と受け入れ条件はレビューでも維持されているため）。

## 失敗の筋（最終）

- `BASH_ENV` が一時フックを即座に成功させ、名義確認を通さない push が remote に入る。
- `ENV`・`SHELLOPTS`・`BASH_FUNC_*` が Bash ゲートの起動時に効き、verify や pr-size の判定を変える。
- `/bin/sh` が Bash の環境で、起動時に import された関数がフック内のコマンド名を差し替える。
- 環境の許可リストに必要な変数が足りず、条件を満たす push が止まる。
- フックの POSIX shell 化で stdin の複数回利用・全ゼロ sha の扱い・名義の集計を誤り、正しい push が止まるか不正な push が通る。
- NUL 区切りの core.hooksPath を shell で誤って分割し、タブや改行を含む元のフックの場所を壊す、または元のフックを見逃す。

## 実装者メモ（round 1）

対象 head: 9723b48e3ff82d933b4c697e2f5b0fd7e3e8f07b

1. 詰まった箇所: 手順 6: sandbox の `/tmp` で `verify-run.test.sh` が証拠ディレクトリを作れず、所有する TMPDIR を使う必要があった。さらに full verify では `conductor-rebuild.test.sh` と `verify-run.test.sh` が実行ごとに別の箇所で落ち、どちらも単独実行では通ったため、環境・負荷依存と切り分けた。
2. 曖昧だった文: 「shell の起動時の環境注入」（Issue #701「目的」）
3. 仮定と解釈: 「shell 起動時の注入」は `BASH_ENV`・`ENV`・`SHELLOPTS`・`BASH_FUNC_*` に限り、`PATH` や `TMPDIR` など一般変数は対象外と解釈した。元の pre-push は利用者フックとの互換性を優先して消毒しない解釈を選び、利用者フックにも `env -i` をかける解釈は選ばなかった。
4. 足りなかった情報・検証手段: 依存 advisory だけを直す PR #887 と本 Issue の検証をどう両立させるかの運用判断が無かった。verify-run の sandbox TMPDIR 制約は `# mise run verify` の手順だけからは分からなかった。
5. 改善案: `.agents/skills/implement-issue/SKILL.md`の「検査してコミットし、行数を確かめてから push する」に「sandbox で verify-run.test.sh が TMPDIR の所有者確認に失敗するときは、所有する TMPDIR を作って指定する」を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、`grilling`、`diagnosing-bugs`

## 実装中の記録（round 2）

- レビューの must-fix に従い、`shell_env_gate_block` を追加した。最初は `shell_env` の同じ remote を使ったが、red-check では先行試験が remote を進めるため非 fast-forward と混ざり、helper を外した版で狙った red にならなかった。別の `shell_env_gate` の push 先を使う形に直し、red-check で `shell_env_gate_block: exit 0, want non-zero`・`remote ref changed`・`not stopped by the verify gate` を確認した。
- `bash scripts/tests/agent-gh.test.sh` は exit 0。`bash scripts/tests/agent-gh-clean-env.test.sh` は exit 0。`bash scripts/shellcheck.sh` は 0 findings。`python3 -m py_compile scripts/agent-gh-run-original-hook` は exit 0。`TMPDIR=/dev/shm/pelway-701-tmp-r2 mise run verify` は exit 0（`Finished in 295.55s`）。
- nit に従い、pr-size の gate 用の応答ファイルを 4 節の終わりで既定へ戻し、core.hooksPath が空文字のときは既定の hooks dir を使うようにし、`SHELLOPTS` の説明を脅威モデルへ足した。core.hooksPath の空文字は `orighook_empty_path` で確かめる。

## 失敗の筋（round 2 の最終）

- `BASH_ENV` が一時フックを即座に成功させ、名義確認を通さない push が remote に入る。
- `BASH_ENV`・`ENV`・`SHELLOPTS`・`BASH_FUNC_*` が Bash ゲートの起動時に効き、verify や pr-size の判定を変える。
- verify ゲートと pr-size ゲートを `agent-gh-clean-env` 経由で呼ぶ配線が外れ、verify の印や pr-size の例外が無い push が通る。
- `/bin/sh` が Bash の環境で、起動時に import された関数がフック内のコマンド名を差し替える。
- 環境の許可リストに必要な変数が足りず、条件を満たす push が止まる。
- フックの POSIX shell 化で stdin の複数回利用・全ゼロ sha の扱い・名義の集計を誤り、正しい push が止まるか不正な push が通る。
- NUL 区切りの core.hooksPath を誤って分割し、タブや改行を含む元のフックの場所を壊す、または元のフックを見逃す。
- core.hooksPath が空文字のときに空文字を相対パスとして扱い、既定の `<git-common-dir>/hooks` にある元の pre-push を見逃す。
## 失敗の筋の見直し（round 3）

- 追加: pr-size ゲートを `agent-gh-clean-env` 経由で呼ぶ配線だけが外れると、verify の配線は残っていても、pr-size ゲートだけを成功させる `BASH_ENV` で上限超えの push が通る。確かめ方は `bash scripts/tests/agent-gh.test.sh` の `gate_bash_env_pr_size`。
- 変更なし（理由: round 2 の防御境界と受け入れ条件はレビューでも維持されているため）。

## 実装中の記録（round 3）

- `bash scripts/tests/agent-gh.test.sh` は exit 0。pr-size ゲートだけを成功させる `BASH_ENV` を使う `gate_bash_env_pr_size` を追加し、同ゲートの helper 配線だけを外した一時変更では `FAIL gate_bash_env_pr_size` と `remote refs/heads/agent/642-x changed` で red になることを確認した。変更は検証後に元へ戻した。
- Approve に付いた `[文書のずれ]` nit の再対応では、round 3 の失敗の筋を round 2 の 8 項目へ戻し、改善案の重複を直し、`BASHOPTS` と Python 経由の `LC_CTYPE` の差を文書に足した。`TMPDIR=/dev/shm/pelway-701-tmp-nit mise run verify` は exit 0（`Finished in 398.47s`）。

## 失敗の筋（round 3 の最終）

- `BASH_ENV` が一時フックを即座に成功させ、名義確認を通さない push が remote に入る。
- `BASH_ENV`・`ENV`・`SHELLOPTS`・`BASH_FUNC_*` が Bash ゲートの起動時に効き、verify や pr-size の判定を変える。
- verify ゲートと pr-size ゲートを `agent-gh-clean-env` 経由で呼ぶ配線が外れ、verify の印や pr-size の例外が無い push が通る。確かめ方は `shell_env_gate_block`（verify）と `gate_bash_env_pr_size`（pr-size）。
- `/bin/sh` が Bash の環境で、起動時に import された関数がフック内のコマンド名を差し替える。
- 環境の許可リストに必要な変数が足りず、条件を満たす push が止まる。
- フックの POSIX shell 化で stdin の複数回利用・全ゼロ sha の扱い・名義の集計を誤り、正しい push が止まるか不正な push が通る。
- NUL 区切りの core.hooksPath を誤って分割し、タブや改行を含む元のフックの場所を壊す、または元のフックを見逃す。
- core.hooksPath が空文字のときに空文字を相対パスとして扱い、既定の `<git-common-dir>/hooks` にある元の pre-push を見逃す。

## 実装者メモ（round 2）

対象 head: baa1eb3eb35c5a9858e7e13f7dfb94b890ddaa4e

1. 詰まった箇所: `scripts/tests/agent-gh.test.sh`: `shell_env_gate_block` の red-check は、先行試験が進めた同じ remote の非 fast-forward と混ざった。別の push 先を使って、helper を外した版で確実に red になる形に直した。
2. 曖昧だった文: 「PR 本文の失敗の筋の確かめ方にもその試験名を書く。」（PR #888 のレビュー「must-fix」）
3. 仮定と解釈: `python3 -I` の実行時依存は、verify ゲートが既に `python3 -I` を使うため許容できると解釈した。`PELWAY_AGENT_SKIP_VERIFY_GATE=1` のときは新たに python3 が必要になるが、Pelway の開発環境では verify 基盤のために既に必要な依存とみなし、POSIX shell だけで NUL 区切りを安全に読む実装には戻さなかった。
4. 足りなかった情報・検証手段: macOS の `/bin/sh` での posix モードと、Bash 版 `/bin/sh` が import した `SHELLOPTS` の細かい挙動は、この Linux 環境では確かめられなかった。
5. 改善案: `docs/agents/review/tests.md`の「must-fix で報告するもの」に「複数の安全 gateを直列に通す試験では、gate ごとに、前の gate を通過したうえでその gate だけが止める negative fixture を置く」を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、`receiving-code-review`、`diagnosing-bugs`
## 実装者メモ（round 3）

対象 head: 7531a270b60ffc65efc034a5dbc71f8e80d576af

1. 詰まった箇所: `scripts/tests/agent-gh.test.sh`: verify の試験では pr-size ゲートまで進まないため、verify を外す pr-size の節に別の negative fixture が必要だった。
2. 曖昧だった文: 「verify の印が無いコミット（または pr-size の上限を超えるコミット）」（PR #888 の round 2 レビュー）
3. 仮定と解釈: 同じ種類の must-fix が続いたため、安全 gate の配線ごとに independent な negative fixture を置く決まりとし、verify は `shell_env_gate_block`、pr-size は `gate_bash_env_pr_size` で確かめる。
4. 足りなかった情報・検証手段: なし。
5. 改善案: `docs/agents/review/tests.md`の「must-fix で報告するもの」に「複数の安全 gateを直列に通す試験では、gate ごとに、前の gate を通過したうえでその gate だけが止める negative fixture を置く」を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、`receiving-code-review`
## 実装者メモ（round 3）

対象 head: 6945ba08c5376399516d87a8519d01d089372913

1. 詰まった箇所: `docs/worklogs/issue-701.md`: round ごとの最終の失敗の筋を round 2 から引き継ぐ必要があり、round 3 で追加した筋だけに窄めていた。
2. 曖昧だった文: 「nit だけを直す再対応」（`.agents/skills/implement-issue/SKILL.md` 手順 9）
3. 仮定と解釈: 印 nit の再対応は新しいラウンドではなく round 3 の再対応と解釈し、`<R>` を増やさない。python3 の locale 強制はコードを変えず、残存リスクとして文書に書く解釈を選んだ。
4. 足りなかった情報・検証手段: `TMPDIR=/dev/shm/pelway-701-tmp-nit mise run verify` → exit 0、`Finished in 398.47s`。`mise run pr-size` → `+544 / -67`。
5. 改善案: なし。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、`receiving-code-review`
