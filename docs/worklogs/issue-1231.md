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

## 失敗の筋（round 2 の最終）

- 失敗の筋: ロール検証や対象の gh の起動に外部コマンド `env` を使い、短命トークンがその argv に載る
  確かめ方: `scripts/tests/agent-gh.test.sh` の `env_review_pr_view`・`env_review_validation_failed`（review の検証が `GH_TOKEN` を持たず mode 0600 の `hosts.yml` を使うこと）、`env_qa_validation_failed`（qa の検証が呼ばれること）、および全体の成功系。実装は検証と `run_gh` の環境設定を shell の subshell / 関数で行い、外部コマンド `env` にトークンを渡さない
- 失敗の筋: トークンファイルのパスを検査してから開き直し、検査と読み取りの間に差し替えられる
  確かめ方: `env_dev_token_file`（mode 0600 の通常ファイルで成功）、`env_insecure_token_file`（mode 0644 を拒否）、`env_nonregular_token_file`（ディレクトリを拒否）。実装は一度開いた fd の種類と mode を検査し、同じ fd から読む
- 失敗の筋: `PELWAY_DEV_GIT_EMAIL` を空でないだけで信頼し、検証した App と無関係の作者で commit / push する
  確かめ方: `env_dev_git_commit_derived_email`（viewer の databaseId から導いた `9+pelway-dev[bot]@users.noreply.github.com` を使う）、`env_dev_git_commit`（一致する指定値を受け付ける）、`env_mismatched_git_email`（不一致を commit 前に終了コード 3 で拒否する）
- 失敗の筋: review / qa でロール検証を飛ばし、期限切れや検証不能のトークンでも対象コマンドを実行する
  確かめ方: `env_review_validation_failed`・`env_qa_validation_failed`。検証ログがあり、対象の gh の主ログが無く、終了コード 3 になること
- 失敗の筋: env provider の修正で従来の fnox 経路や review の `hosts.yml` 分離が壊れる
  確かめ方: `bash scripts/tests/agent-gh.test.sh` 全体が `ok`（既存の fnox・review・qa・push ゲートのテストを含む）

## 失敗の筋（round 3 の最終）

- 失敗の筋: トークンファイルを `/proc` 経由のパス再検査で済ませ、検査した開放済み fd そのものではない対象を見る、または書き手のいない FIFO で open が止まる
  確かめ方: `env_dev_token_file`（mode 0600 の通常ファイルで成功）、`env_insecure_token_file`（mode 0644 を拒否）、`env_nonregular_token_file`（書き手を閉じた後にデータと EOF を読める FIFO を拒否。書き手を開いたままでは種類検査を外した実装でも読み取りが終わらず試験が通ってしまうため）、`env_writerless_fifo_token_file`（書き手のいない FIFO が時間内に終了コード 3 で拒否される）
- 失敗の筋: viewer 検証の stdout と stderr を混ぜて capture し、成功時の debug / warning が login と databaseId の解析を壊す、または失敗時診断の扱いが曖昧になる
  確かめ方: `env_validation_success_stderr`（成功時 stderr 付きでも対象コマンドが実行される）と既存の `env_validation_failed`（失敗時は最初の診断 1 行だけを伏せて終了コード 3）
- 失敗の筋: fake の databaseId と fnox の email が同じ値なので、env_dev_git_commit_derived_email が databaseId 由来ではなく fnox 由来でも通ってしまう
  確かめ方: `env_dev_git_commit_derived_email` で `FAKE_GH_USER_DATABASE_ID=42` を使い、期待値を `42+pelway-dev[bot]@users.noreply.github.com` にする。fnox 由来値は空にし `.fnox-args` が無いことも確かめる
- 失敗の筋: 実装が外部コマンド `env` で短命トークンを渡す形へ戻っても、dev / qa / review 経路の試験が argv を見ていないため検出できない
  確かめ方: PATH 先頭の fake `env` が argv を記録し、`env_dev_pr_view`・`env_qa_issue_view`・`env_review_pr_view` で各注入トークンが argv に無いことを確かめる

## 実装者メモ（round 2）

対象 head: 0ee2f80fa1b612485aa92cbf8940e81bdbbea803

1. 詰まった箇所: codex の round 1 レビューの must-fix 4 件。検証で得た `databaseId` を dev git の作者メールに使う必要がある一方、`token="$(role_token ...)"` のコマンド置換では subshell から親 shell へ値を返せないため、注入トークンの読み取りと viewer 検証を `validate_env_token` として親 shell で行い、`role_token` は検証済みトークンの出力だけに分けた
2. 曖昧だった文: 「検証した App に対応するメールを信頼できる情報から決め、指定値があれば照合してから commit/push すること」（codex の must-fix）に、`PELWAY_DEV_GIT_EMAIL` を今後も必須とするかは書かれていなかった
3. 仮定と解釈: GraphQL viewer の `databaseId` は検証済みトークン自身が返す信頼できる情報と解釈し、`<databaseId>+<login>@users.noreply.github.com` を導く。実トークンの `databaseId`（354990214）が round 1 の署名済みコミットの作者メール `354990214+pelway-dev[bot]@users.noreply.github.com` と一致することを確かめた。`PELWAY_DEV_GIT_EMAIL` は指定時の照合用とし、未指定なら導いた値を使う。argv にトークンを載せる同種の筋は、指摘された検証だけでなく対象の gh を起動する `run_gh` にも当て、`env` 外部コマンドを使わない形にした
4. 足りなかった情報・検証手段: 外部で発行した短命トークンを fnox の無い実環境へ注入する end-to-end 経路。round 1 と同じく fake gh / git で contract を固定し、実情報との対応は viewer の `databaseId` と署名済みコミット作者メールの一致で確かめた
5. 改善案: fake gh の validation 記録に、秘密そのものではなく `GH_TOKEN` の有無・`hosts.yml` の有無と mode だけを残す形をほかの認証分離テストにも広げると、意図しない環境漏れを検出しやすい

## round 2

- 対象 head: 0ee2f80fa1b612485aa92cbf8940e81bdbbea803
- 受け取った指摘: codex は request-changes（must-fix 4 件）、claude は approve（must-fix なし）。判定が割れたため request-changes 側を優先した。あわせて、両レビューの `[文書のずれ]` の nit を直した。
- 直したこと:
  - ロール検証を `validate_env_token <role>` に集約し、親 shell で一度だけ実行するようにした。トークン・login・databaseId を子プロセスの環境へ出さない変数名にし、Bash の export 属性も外した。検証用の `gh api graphql` は `validate_env_token` 内の subshell で環境を設定して直接呼び、外部コマンド `env` の argv にトークンを載せないようにした。
  - review のロール検証でも対象コマンドと同じ一時 `GH_CONFIG_DIR` / `hosts.yml` を使うようにした。認証設定は mode 0700 の一時ディレクトリの下に umask 077 で書き、検証後と対象コマンド後にトークン変数を消す。
  - トークンファイルは、先に fd を開き、`/proc/$$/fd/<fd>` で開いた実体の種類と mode を検査し、同じ fd から読むようにした。パスを開き直す TOCTOU をなくした。
  - env provider の作者メールは、検証した App identity の `login` と `databaseId` から `<databaseId>+<login>@users.noreply.github.com` として導くようにした。`PELWAY_DEV_GIT_EMAIL` は指定値と導出値の照合だけに使い、不一致は終了コード 3 にした。
  - review / qa の負例を追加し、検証が呼ばれること、終了コード 3 になること、対象コマンドが実行されないことを確かめるようにした。検証時の `GH_TOKEN` 非提示と `hosts.yml` 提示、注入元変数・内部変数が対象コマンドの環境に出ないことの試験も足した。
  - `[文書のずれ]` の nit として、`PELWAY_AGENT_TOKEN*` を外す範囲を「agent-gh 自身の環境」と書き、fnox の役割ごとの設定先は正本の `docs/dev-environment.md` を参照する形に直した。
- 仮定と解釈:
  - GraphQL `viewer` の応答は、レビュー指摘どおり `login` と `databaseId` を一度に取り、jq で `<login> <databaseId>` の 1 行にする。GitHub App の noreply メールは `<databaseId>+<login>@users.noreply.github.com` と解釈した。
  - 検証で得た token / login / databaseId は親 shell にだけ保持し、対象コマンドには `run_gh_command` の subshell か明示的な `unset` で必要なものだけを渡す。注入元の `PELWAY_AGENT_TOKEN*`、内部の検証結果、レビュー用トークンは対象コマンドの環境へ出さない。
  - fnox provider では従来どおり GitHub App 自身が installation token を発行するため、今回の databaseId 照合は env provider にだけ適用する。
- ずれ・落ちた経路: なし。`TMPDIR=/dev/shm/p1231-verify mise run verify` は exit 0（`script-test: 104 tests ok`、439.31 秒）だった。
- 残る未検証: fnox の無い実環境への短命トークン注入での `pr view` / `git fetch` は未実施。fake gh / fake git の契約試験と実トークンでの viewer 応答確認まで。

## 実装者メモ（round 3）

対象 head: 3b9dbfc526a78f6a887411086d444f95066ac94a

1. 詰まった箇所: `scripts/agent-gh`: Bash だけでは開いた fd を fstat できず、`/proc/$$/fd` の再参照ではレビュー指摘を解けなかった。Python に開放・fstat・読み取りをまとめさせ、トークンは stdout のパイプだけに通す形にした
2. 曖昧だった文: 「承認済みの環境で実測し、実行結果と確認したコミットの SHA を記録してください。」（codex round 2 レビューの must-fix）
3. 仮定と解釈: `O_NONBLOCK` で開いた同じ fd を fstat すれば `/proc` 経由の再参照をなくせると解釈した。`GET /user` を使う受け入れ条件は実トークンで 403 になる実測と衝突するため、実装側で GraphQL への変更を確定せず hatai の判断待ちとする
4. 足りなかった情報・検証手段: 外部発行者が用意した `pelway-dev` の短命 installation token。この環境には注入トークンが無く、fnox の秘密鍵から検証用 token を自分で発行すると外部注入の経路を確かめたことにならず、認証情報の取り扱いも広がるため、fnox の無い実環境での `pr view` / `git fetch` / Verified push は未検証のまま残る
5. 改善案: `docs/dev-environment.md`の「agent-gh のトークンプロバイダ」に「env プロバイダの実機検証では、検証用の短命 installation token を外部発行者が mode 0600 のファイルで注入する」を足す

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`ja-text-communication`

## round 3

- 対象 head: 3b9dbfc526a78f6a887411086d444f95066ac94a
- 受け取った指摘: codex は request-changes（must-fix 6 件）、claude は approve（must-fix なし）。判定が割れたため request-changes 側を優先した。あわせて、codex の `[文書のずれ]` の nit を直した。
- 直したこと:
  - トークンファイルは `O_NONBLOCK` で一度だけ開き、Python が開いた fd そのものを fstat して種類と mode を確かめ、同じ fd から読むようにした。`/proc/$$/fd` の再参照をやめた。読めるデータのある FIFO と書き手のいない FIFO の拒否を試験に固定した。
  - viewer 検証の stdout と stderr を分け、stdout だけを login / databaseId の照合に使うようにした。失敗時は stderr の先頭行を優先して伏せ字にし、成功時の診断が混ざる試験を足した。
  - 作者メール導出の試験で viewer の ID を 42、fnox 由来のメールを空にし、fnox 未呼び出しと `42+pelway-dev[bot]@users.noreply.github.com` を固定した。
  - PATH 先頭に fake `env` を置き、dev / review / qa の成功系で注入トークンが外部コマンド `env` の argv に無いことを確かめるようにした。
  - `run_gh` のコメントを実装に合わせ、#1220 との重なりを PR 本文に記録する。`docs/dev-environment.md` にファイル主形式・役割分離・`/proc` 非依存を書き、round 2 のメモの head・検証状態・検証呼び出し元を実態に揃えた。
- 未対応・判断待ち:
  - Issue の受け入れ条件は `GET /user` 照合のままだが、実トークンでは REST `GET /user` が 403、GraphQL `viewer` が使える。この条件を GraphQL に更新するかは hatai の判断が要る。
  - この環境には外部発行の短命 installation token が無いため、fnox の無い実環境での `pr view` / `git fetch` / Verified push は実測できない。
- 検証: `bash scripts/tests/agent-gh.test.sh` は `ok`。`TMPDIR=/dev/shm/p1231-verify-r3 mise run verify` は exit 0（`script-test: 104 tests ok`、435.97 秒）。実装コミット時点の `mise run pr-size` は `pr-size: +625 / -46（追加の上限 800、削除の上限 2000）`。

## 失敗の筋（round 4 の最終）

- 失敗の筋: 呼び出し元が export した名前と同じ変数に秘密を入れると、Bash の local が export 属性を受け継ぎ、伏せ字前の診断やループ変数の値が sed・rm などの子プロセスの環境に出る
  確かめ方: `env_validation_export_attrs`。`line`・`v`・`validation_stderr_first` などを呼び出し元で export し、検証失敗時に rm（検証診断の後始末）と sed（伏せ字）の環境を記録して、トークンの値が内部変数の行に出ないことを確かめる。種類検査を外した変異ではなく export scrub を外した変異でこの試験が落ちることを変異テストで確かめた
- 失敗の筋: mode 0600 の通常ファイルでも読み取り量に上限が無く、巨大なファイルでメモリを使い切る
  確かめ方: `env_oversized_token_file`（4097 バイトの通常ファイルを終了コード 3 で拒否し、検証も対象コマンドも呼ばない）
- 失敗の筋: 検証用の一時ファイルや review の hosts.yml を作れないとき、set -e の終了コード 1 で止まり、docs の「検証不能は終了コード 3」と食い違う
  確かめ方: `env_validation_mktemp_failed`（一時ファイルを作れないとき終了コード 3）と `env_review_hosts_unwritable`（hosts.yml を書けないとき終了コード 3）。どちらも対象コマンドと検証を呼ばない
- 失敗の筋: symlink のトークンファイルをたどると、同じ利用者の別の mode 0600 のファイルの中身をトークンとして送る。また `python3 -I` が無いと、呼び出し元の PYTHONPATH や利用者の site-packages がトークンを読むプロセスの中で動く
  確かめ方: `env_symlink_token_file`（mode 0600 の通常ファイルへの symlink を終了コード 3 で拒否し、検証も対象コマンドも呼ばない。O_NOFOLLOW を外した変異で試験が落ちることを変異テストで確かめた）
- 失敗の筋: データ入り FIFO の試験で書き手を開いたままにすると、種類検査を外した実装でも読み取りが終わらず試験が通る（oracle にならない）
  確かめ方: データを書いた後に同じ FIFO を読み取り専用でもう 1 つ開き、読み書き両用の fd を閉じてから実行する fixture に直した `env_nonregular_token_file`。種類検査を外した変異で試験が落ちることを変異テストで確かめた

## 実装者メモ（round 4）

対象 head:（pr-size の上限で push が止まっている。再開時に記入）

1. 詰まった箇所: Bash の export 属性の挙動。関数の内側で `export -n` してもグローバルの同名変数の値が子プロセスに届く（local の値は出ない）。グローバルの段階で外すと local も含めて子プロセスの環境に出ないことを、小さな script で確かめてから実装に反映した
2. 曖昧だった文: なし
3. 仮定と解釈: 読み取り量の上限は 4096 バイトとした。GitHub App の installation token は数十バイトで、上限を大きく超えるため余裕を持たせた値。review 検証で使う `write_review_hosts` は検証以外の経路（fnox provider の review 本流）からも呼ばれるが、認証の準備に失敗したときに対象コマンドへ進めないのはどちらでも同じため、関数自体の終了コードを 3 に揃えた
4. 足りなかった情報・検証手段: round 3 と同じく、外部発行の短命 installation token は無いまま
5. 改善案: なし

使ったスキル: `.agents/skills/implement-issue`、`ja-text-communication`

## round 4

- 対象 head: 7fb93228fce4e9b2d04b86fd902d2d9822efe20f
- 受け取った指摘: codex は request-changes（must-fix 4 件）、claude も request-changes（FIFO 試験の指摘。codex の 4 件目と同じ筋で、詳細な直し方つき）。
- 直したこと:
  - 秘密を保持する変数（`validation_stderr_first`・`line`・`v`・`value`・`key`・`response` など）を起動時のグローバルの export scrub に追加した。関数内の `export -n` ではグローバルの値が子プロセスに届くため、グローバルの段階で外す。
  - トークンファイルの読み取りに 4096 バイトの上限を設け、超過を終了コード 3 で拒否する試験（`env_oversized_token_file`）を足した。
  - 検証用の一時ファイルを作れないときと review の hosts.yml を書けないときを終了コード 3 に揃え、それぞれの試験（`env_validation_mktemp_failed`・`env_review_hosts_unwritable`）を足した。
  - データ入り FIFO の試験を、書き手を閉じてデータと EOF を読める fixture に直し、「通常ファイルで mode 0600 にしてください」が出ることも確かめるようにした。
  - 4 件すべてで変異テスト（種類検査・export scrub・上限・ガードを外した版）により試験が落ちることを確かめた。
  - 印付き nit も直した。トークンファイルを読む Python を `python3 -I` にし `O_NOFOLLOW` を足して symlink を拒否する試験（`env_symlink_token_file`）を追加、失敗の筋の見出しを `round <R> の最終` の形に修正し、欠けていた round 2・3 のラウンドサマリーを PR に記録する。
- 未対応・判断待ち: round 3 と同じ 2 件（実環境での注入検証は hatai 側の環境とトークン注入の用意待ち、受け入れ条件の REST `GET /user` と GraphQL `viewer` のずれの Issue 反映は hatai の判断待ち）。
- 検証: `bash scripts/tests/agent-gh.test.sh` は `ok`。`TMPDIR=/dev/shm/p1231-verify-r4 mise run verify` は exit 0（`script-test: 104 tests ok`、432.08 秒）。
