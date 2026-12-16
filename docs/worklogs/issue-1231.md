# Issue #1231 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `PELWAY_AGENT_TOKEN_PROVIDER=env` を指定しても fnox の秘密を読み、fnox 設定の無い環境で dev の gh / git fetch が動かない
  確かめ方: `scripts/tests/agent-gh.test.sh` の `env_dev_pr_view`（fnox の秘密を空にして dev の gh 読み取りが成功し fnox を呼ばないこと）と `env_dev_git_fetch`（同じく git fetch が成功すること）
- 失敗の筋: 注入トークンのロール確認をせず、別ロールや期限切れのトークンで対象の gh / git を呼んでしまう
  確かめ方: `scripts/tests/agent-gh.test.sh` の `env_role_mismatch`・`env_validation_failed`（対象の gh / git のログを作らず終了コード 3 になること）
- 失敗の筋: env provider の分岐が dev / qa の許可リストや push の verify / pr-size ゲートより前に迂回経路を作る
  確かめ方: `scripts/tests/agent-gh.test.sh` の `env_dev_rejects_git_ref_create`・`env_qa_rejects_api_jq_env`・`env_shell_env_gate_block`・`env_gate_over`
- 失敗の筋: 注入したトークンや注入元の環境変数が標準出力・標準エラー・子プロセスの環境に残る
  確かめ方: `scripts/tests/agent-gh.test.sh` の `env_dev_pr_view`・`env_validation_failed`・`env_review_pr_view`（出力と偽 gh / git が記録した環境に値が無いこと）
- 失敗の筋: 環境変数だけを実装してトークンファイル注入が使えない、または環境変数とファイルの両方指定を曖昧に扱う
  確かめ方: `scripts/tests/agent-gh.test.sh` の `env_dev_token_file`（ファイルで成功すること）と `env_ambiguous_token_source`（終了コード 3 で拒否すること）

## 失敗の筋（最終）

- 失敗の筋: `env` を選んでも fnox の App 秘密鍵を読み、fnox 設定の無い環境で dev の gh / git fetch が動かない
  確かめ方: `scripts/tests/agent-gh.test.sh` の `env_dev_pr_view` と `env_dev_git_fetch`。fnox 由来の fake secret を空にして成功し、`.fnox-args` が残らないこと
- 失敗の筋: 別ロール・期限切れ・検証不能の注入トークンで対象の gh / git を呼んでしまう
  確かめ方: 同テストの `env_role_mismatch` と `env_validation_failed`。終了コード 3 で対象ログが無く、検証ログだけがあること
- 失敗の筋: REST `GET /user` を検証に使うと、有効な installation token でも 403 になり env provider が常に使えない
  確かめ方: 実トークンでの `scripts/agent-gh dev api user`（HTTP 403）と `scripts/agent-gh dev api graphql -f 'query=query { viewer { login } }' --jq .data.viewer.login`（`pelway-dev[bot]`）。実装は GraphQL viewer を使い、同テストの成功系で検証呼び出し形を固定する
- 失敗の筋: env provider の分岐が dev / qa の許可リストや push の verify / pr-size ゲートを迂回する
  確かめ方: `env_dev_rejects_git_ref_create`・`env_dev_rejects_graphql_mutation`・`env_qa_rejects_api_jq_env`・`env_shell_env_gate_block`・`env_gate_over`
- 失敗の筋: 注入トークンや注入元変数が標準出力・標準エラー・対象子プロセスの環境に残る。review では `--jq` から読める環境に出る
  確かめ方: `env_dev_pr_view`・`env_validation_failed`・`env_review_pr_view`。出力・fake gh の env・validation の記録に値が無く、review token は `hosts.yml` にだけあること
- 失敗の筋: トークンファイルがほかの利用者に読める、または環境変数とファイルの両方指定でどちらを使うか曖昧なまま進む
  確かめ方: `env_insecure_token_file`・`env_ambiguous_token_source`。対象と検証のどちらも呼ばず終了コード 3。`env_dev_token_file` は mode 0600 で成功
- 失敗の筋: dev git の作者メールを全コマンドで要求して fetch まで止める、または commit / push で未設定のまま進む
  確かめ方: `env_dev_git_fetch`（メール無しで成功）・`env_missing_git_email`（commit が終了コード 3）・`env_dev_git_commit`（注入メールが `-c user.email` に使われる）
- 失敗の筋: provider 分岐で従来の fnox 経路が壊れる
  確かめ方: 既存の `dev_mints_token`・`missing_token_fails_closed`・`missing_email_fails_closed` と review / qa の既存テスト。全体は `bash scripts/tests/agent-gh.test.sh` が `ok`

## 実装者メモ（round 1）

対象 head: 7cbb662d94f66c3bf641c98532132890e21df6ad

1. 詰まった箇所: 手順 6: 初回の `mise run verify` は mbx の target symlink が実ディレクトリに戻った状態で cargo が temp dir を作れず失敗し、修復後は `/tmp` が uid 65534 所有に見えるため `verify-run.test.sh` だけが失敗した。`TMPDIR=/dev/shm/p1231-verify mise run verify` は exit 0（`script-test: 104 tests ok`、467.47 秒）だった
2. 曖昧だった文: 「実装時は `GET /user` が返す bot の login（`pelway-dev[bot]` など）と役割の App slug を照合する形が候補になります（要確認）。」（Issue #1231 の pullfrog コメント「ロール検証の方法」）
3. 仮定と解釈: `GET /user` を使えるとは仮定せず実トークンで確かめた。`scripts/agent-gh dev api user` は HTTP 403、GraphQL viewer は `pelway-dev[bot]` を返したため viewer 検証を選んだ。dev の作者メールは commit / merge / pull / push だけに必須と解釈し、fetch では要求しない
4. 足りなかった情報・検証手段: fnox を隠した実環境へ外部発行の短命トークンを注入する実機経路。素の `gh` でトークンを発行する経路は agent-gh 経由の決まりに反するため、今回は fake gh / git で contract を固定し、実トークンでは GraphQL / REST の応答だけを確かめた。`mise run pr-size` は +301 / -30
5. 改善案: `docs/dev-environment.md`の「専用 home での確認」に「sandbox の `/tmp` が nobody 所有で `verify-run.test.sh` だけが落ちるときは、自分所有の TMPDIR を指定して `mise run verify` をやり直す」を足す

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`ja-text-communication`

レビュー委託の扱い: 差分が `scripts/agent-gh` と `AGENTS.md` を変えるため、`.agents/skills/implement-issue` 手順 8 の委託しない条件に当たる。指揮役の指示とも一致するため、自分では委託せず `waiting-conductor` で終える
