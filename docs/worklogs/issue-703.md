# Issue #703 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 許可した読み取り操作の引数形を厳密に解釈せず、有効な `issue view`・`pr view`・`pr diff`・`pr checks`・`api` を拒否する、または余分な引数を許して書き込み系の gh 操作へ拡張される
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_read_*`・`qa_rejects_*`）
- 失敗の筋: `qa api` に `-X POST`・`--input`・`-F`・`-f` などを通し、GET 以外の要求やローカルファイルの送信ができる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_rejects_api_write_method`・`qa_rejects_api_input`・`qa_rejects_api_field`）
- 失敗の筋: `qa api` の endpoint 許可リストの外（別リポジトリ、Git データ、Actions secrets など）を GET で読める
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_rejects_api_unlisted_path`）
- 失敗の筋: qa の読み取りで dev または review の秘密を読み、QA 用の資格情報と投稿名義の分離が崩れる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_read_pr_view`・`qa_read_api_comments` の fnox 呼び出しと token generate の App ID の確認）
- 失敗の筋: 分担経路の文書が投稿主体だけを決め、委託スレッドの識別情報・head SHA・run URL の記録を要求しないため、後から判定根拠を監査できない
  確かめ方: `docs/agents/qa-checklist.md` の該当節を読む手作業の確認。PR 本文に引用する
- 失敗の筋: `pelway-qa` の GitHub App 権限では PR のチェック状態を読めず、実装したコマンドがテストでは通るが実測で 403 になる
  確かめ方: 実装後に `scripts/agent-gh qa pr checks 650` または `scripts/agent-gh qa api repos/hatai/Pelway/commits/<sha>/check-runs --paginate` を実行し、終了コードをこのファイルに記録する

## round 1

### 実測（QA 用の資格情報）

`PELWAY_AGENT_FNOX_CONFIG=$HOME/.config/pelway-agent-qa/fnox.toml` を付けて実行した。秘密の値は出力していない。

| コマンド | 終了コード | 確認した効果 |
|---|---:|---|
| `scripts/agent-gh qa issue view 703 --json body --jq .body` | 0 | Issue #703 の本文を返した |
| `scripts/agent-gh qa pr view 650 --json headRefOid --jq .headRefOid` | 0 | `ea628d234061786e98e2749a9dea96d07348412e` を返した |
| `scripts/agent-gh qa pr diff 650 --name-only` | 0 | 変更ファイル一覧を返した（2 行） |
| `scripts/agent-gh qa pr checks 650 --required` | 0 | `mise run verify`・`pr-size` の pass と run URL を返した |
| `scripts/agent-gh qa api repos/hatai/Pelway/issues/650/comments --paginate` | 0 | コメント JSON を返した（104370 bytes）。先頭要素に `user.login`・`user.type`・`created_at`・`updated_at` があることを `.[0] | {login:.user.login,type:.user.type,created_at,updated_at}` で確かめた（終了コード 0） |
| `scripts/agent-gh qa api 'repos/hatai/Pelway/contents/docs/agents/qa-checklist.md?ref=ea628d234061786e98e2749a9dea96d07348412e' --jq .content` | 0 | 対象 SHA のファイル内容（base64）を返した（4967 bytes） |
| `scripts/agent-gh qa api repos/hatai/Pelway/commits/ea628d234061786e98e2749a9dea96d07348412e/check-runs --paginate` | 0 | check-runs JSON を返した（51339 bytes） |
| `scripts/agent-gh qa api 'repos/hatai/Pelway/compare/main...ea628d234061786e98e2749a9dea96d07348412e' --jq '.files[].filename'` | 0 | compare API を読めた（PR #650 は merge 済みで、この head に対する出力は空） |

詰まった箇所: compare endpoint の `main...<sha>` に含まれる `...` を、最初はパストラバーサル拒否の `..` 検査が一括で拒否していた。endpoint 許可リストが先に形を限定するため、compare を許しつつ contents のパスだけを検査する形に直した。


## 失敗の筋（最終）

- 失敗の筋: 許可した読み取り操作の引数形を厳密に解釈せず、有効な `issue view`・`pr view`・`pr diff`・`pr checks`・`api` を拒否する、または余分な引数を許して書き込み系の gh 操作へ拡張される
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_read_*`・`qa_rejects_*`）
- 失敗の筋: `qa api` に `-X POST`・`--input`・`-F`・`-f` などを通し、GET 以外の要求やローカルファイルの送信ができる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_rejects_api_write_method`・`qa_rejects_api_input`・`qa_rejects_api_field`・`qa_rejects_api_raw_field`）
- 失敗の筋: `qa api` の endpoint 許可リストの外（別リポジトリ、Git データ、Actions secrets、`..` を含む contents path）を GET で読める。一方で compare endpoint の `main...<sha>` に必要な `...` まで拒否し、正規の読み取りを使えなくする
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_read_api_compare`・`qa_rejects_api_unlisted_path`・`qa_rejects_api_traversal`・`qa_rejects_api_contents_traversal`・`qa_rejects_api_contents_encoded_traversal`・`qa_rejects_api_contents_reflike_traversal`）
- 失敗の筋: qa の読み取りで dev または review の秘密を読み、QA 用の資格情報と投稿名義の分離が崩れる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`expect_qa_only_secrets` を使う `qa_read_*`）
- 失敗の筋: `qa api`・`qa issue view`・`qa pr view` に渡した `--jq` から `env`・`$ENV`・`input`・`inputs` を使い、pelway-qa のトークンや追加入力を出力できる。反対に拒否が厳しすぎて、正規の読み取りに必要な式まで使えなくなる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_rejects_api_jq_env`・`qa_rejects_api_jq_env_whitespace`・`qa_rejects_api_jq_input`・`qa_rejects_api_jq_inputs`・`qa_rejects_issue_view_jq_env`・`qa_rejects_issue_view_jq_env_nested`・`qa_rejects_pr_view_jq_env`・`qa_rejects_pr_view_jq_inputs`）
- 失敗の筋: 呼び出し元の `GH_HOST`・`GH_ENTERPRISE_TOKEN` が gh に届き、トークンを使う要求先の解決に影響する
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_host_unset`。偽 gh の環境ログに `GH_HOST`・`GH_ENTERPRISE_TOKEN` が空で記録される）
- 失敗の筋: 分担経路の文書が投稿主体だけを決め、委託スレッドの識別情報・head SHA・run URL の記録を要求しないため、後から判定根拠を監査できない
  確かめ方: `docs/agents/qa-checklist.md` の「分担経路（当面の正規手順）」と「コメントの形」を読む手作業の確認。PR 本文に引用する
- 失敗の筋: `pelway-qa` の GitHub App 権限では PR のチェック状態を読めず、実装したコマンドがテストでは通るが実測で 403 になる
  確かめ方: round 1 の実測（`scripts/agent-gh qa pr checks 650 --required` と `scripts/agent-gh qa api repos/hatai/Pelway/commits/<sha>/check-runs --paginate` が終了コード 0）

## 実装者メモ（round 1）

対象 head: f5fbbea0a2605afd08e619ba0134306089e1e4ec

1. 詰まった箇所: `scripts/agent-gh`: compare endpoint の `main...<sha>` が `..` 拒否に巻き込まれ、contents の `%` エンコードと `ref=` に見える path を別途拒否する必要があった。検証では `/tmp` のディスク不足と sandbox 内の `/home`・`/tmp` の所有者が `nobody` に見える問題で `mise run verify` が失敗し、CI と同じ cargo 設定と `/dev/shm` の TMPDIR で再実行した
2. 曖昧だった文: 「QA 用の資格情報だけで必須チェックの状態を読める」（Issue #703「受け入れ条件」）
3. 仮定と解釈: 「状態を読める」は `pr checks` の表出力で足り、run URL と head の対応が必要なときだけ check-runs API を使うと解釈した。GitHub App の権限変更は対象外とした
4. 足りなかった情報・検証手段: `pelway-qa` App が check-runs を読めるかは権限表だけでは確かめられず、実測が必要だった
5. 改善案: `docs/dev-environment.md` の「QA 担当の GitHub App（pelway-qa）」に、読み取り操作追加時の実測コマンド一覧を足す

使ったスキル: `.agents/skills/implement-issue`・`.agents/skills/write-pull-request`・`.agents/skills/pr-watch`・`.agents/skills/write-issue`

## round 2

### レビュー指摘への修正

- `qa api`・`qa issue view`・`qa pr view` の `--jq` について、gojq から子プロセスの環境を読む `env`・`$ENV` と、入力を追加で読む `input`・`inputs` を含む式をトークン発行前に拒否するようにした。字句の厳密な解析はせず、部分文字列でも拒否側に倒した（`.environment` のような項目名も拒否されるが、QA の読み取りには不要）
- gh を実行する共通経路 `run_gh` で `GH_HOST`・`GH_ENTERPRISE_TOKEN` を外し、呼び出し元の enterprise host 設定でトークンを使う要求先を変えられないようにした
- `usage()` に QA の読み取り操作を足し、`docs/agents/qa-checklist.md` の確認コマンドを指揮役の `dev api` と QA 委託スレッドの `qa api` に分けた。QA 側は `qa api <endpoint> --paginate --jq <expr>` の形で書いた
- `--jq` の制限を `docs/agents/qa-checklist.md` に明記した
- `mise run verify` の cargo-deny が新しい RUSTSEC-2026-0620（curve25519-dalek 5.0.0）で失敗したため、`cargo update -p curve25519-dalek` で 5.1.0 に更新した。MSRV 1.99.1 対応の解決で、更新は 1 パッケージ。lock 上は tempfile の getrandom 解決が 0.4.3 から 0.3.4 に戻る差分も出た

### 検証

- `bash scripts/tests/agent-gh.test.sh`: exit=0 / `ok`
- `env -u PELWAY_AGENT_FNOX_CONFIG scripts/agent-gh qa api repos/hatai/Pelway/issues/880/comments --jq 'env.GH_TOKEN'`: exit=2。fnox・gh・git を呼ばず usage で拒否した（実際のトークンは表示していない）
- `CARGO_TARGET_DIR=target-ci mise run deny-check`: exit=0 / `advisories ok, bans ok, licenses ok, sources ok`
- `mkdir -p /dev/shm/tmp-verify-703 && TMPDIR=/dev/shm/tmp-verify-703 CARGO_INCREMENTAL=0 CARGO_PROFILE_DEV_DEBUG=0 CARGO_PROFILE_TEST_DEBUG=0 CARGO_TARGET_DIR=target-ci mise run verify`: exit=0 / `[script-test] script-test: 71 tests ok` / `Finished in 373.95s`
- `mise run pr-size`: exit=0 / `pr-size: +395 / -25（追加の上限 800、削除の上限 2000）`

cargo の 3 変数は `.github/workflows/verify.yml` と同じ CI 固有設定。`TMPDIR` は sandbox 内で `/home`・`/tmp` の所有者が `nobody` に見える問題を避けるため `/dev/shm` にした。round 2 の最初の verify は RUSTSEC-2026-0620 で cargo-deny が失敗し、依存更新後の再実行で終了コード 0 になった。

## 実装者メモ（round 2）

対象 head: 49c4b0d2d1513eb2bed7fd243ccf1c97fd2f3753

1. 詰まった箇所: gojq の `env` / `$ENV` が gh の組み込み設定で有効かを公開情報だけでは確かめ切れなかったため、挙動に依存せず拒否側に倒した。verify ではコードと無関係に新しく公開された RUSTSEC-2026-0620 が cargo-deny を落とし、lock の更新が必要だった
2. 曖昧だった文: レビューの「GH_HOST の件も、同じ修正で塞げるなら塞いでください」
3. 仮定と解釈: トークンを渡して gh を実行する共通経路は `run_gh` なので、そこで `GH_HOST`・`GH_ENTERPRISE_TOKEN` を外せばレビュー指摘の経路は塞げると解釈した。`gh token generate` 拡張は `api.github.com` を使う実装であり、通常の gh API 呼び出しの host 解決を通る経路ではないと判断した
4. 足りなかった情報・検証手段: gojq の環境参照を字句単位で安全に識別する軽量な方法がなく、部分文字列で拒否する保守的な検査にした
5. 改善案: QA の読み取りで `environment` や `input` を含む JSON 項目名が必要になったら、gojq の字句を理解する検査器を用意し、拒否しすぎを狭める

使ったスキル: `.agents/skills/implement-issue`・`.agents/skills/write-pull-request`・`.agents/skills/rust-supply-chain`

## 失敗の筋（round 4 の最終）

- 失敗の筋: 許可した読み取り操作の引数形を厳密に解釈せず、有効な `issue view`・`pr view`・`pr diff`・`pr checks`・`api` を拒否する、または余分な引数を許して書き込み系の gh 操作へ拡張される
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_read_*`・`qa_rejects_*`）
- 失敗の筋: `qa api` に `-X POST`・`--input`・`-F`・`-f` などを通し、GET 以外の要求やローカルファイルの送信ができる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_rejects_api_write_method`・`qa_rejects_api_input`・`qa_rejects_api_field`・`qa_rejects_api_raw_field`）
- 失敗の筋: `qa api` の endpoint 許可リストの外（別リポジトリ、Git データ、Actions secrets、`..` を含む contents path）を GET で読める。一方で compare endpoint の `main...<sha>` に必要な `...` まで拒否し、正規の読み取りを使えなくする
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_read_api_compare`・`qa_rejects_api_unlisted_path`・`qa_rejects_api_traversal`・`qa_rejects_api_contents_traversal`・`qa_rejects_api_contents_encoded_traversal`・`qa_rejects_api_contents_reflike_traversal`）
- 失敗の筋: qa の読み取りで dev または review の秘密を読み、QA 用の資格情報と投稿名義の分離が崩れる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`expect_qa_only_secrets` を使う `qa_read_*`）
- 失敗の筋: `qa api`・`qa issue view`・`qa pr view` に渡した `--jq` から `env`・`$ENV`・`input`・`inputs` を使い、pelway-qa のトークンや追加入力を出力できる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_rejects_api_jq_env`・`qa_rejects_api_jq_env_whitespace`・`qa_rejects_api_jq_input`・`qa_rejects_api_jq_inputs`・`qa_rejects_issue_view_jq_env`・`qa_rejects_issue_view_jq_env_nested`・`qa_rejects_pr_view_jq_env`・`qa_rejects_pr_view_jq_inputs`）
- 失敗の筋: 呼び出し元の `GH_HOST`・`GH_ENTERPRISE_TOKEN` が gh に届き、トークンを使う要求先の解決に影響する
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_host_unset`）
- 失敗の筋: `issue view`・`pr view`・`pr diff`・`pr checks` の読み取り先が cwd の remote や呼び出し元の `GH_REPO` で変わり、QA が hatai/Pelway 以外の応答を読む
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_read_*` が gh へ渡る引数の末尾に `--repo hatai/Pelway` があることを確かめる）
- 失敗の筋: 呼び出し元の `GH_FORCE_TTY` と攻撃者制御の `GH_PAGER`・`PAGER` が gh に届き、pager の子プロセスへ pelway-qa のトークンが継がれる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_pager_disabled`。偽 gh の環境ログで `GH_FORCE_TTY` が空、`GH_PAGER`・`PAGER` が `cat` に固定される）
- 失敗の筋: 分担経路の文書が投稿主体だけを決め、委託スレッドの識別情報・head SHA・run URL の記録を要求しないため、後から判定根拠を監査できない
  確かめ方: `docs/agents/qa-checklist.md` の「分担経路（当面の正規手順）」と「コメントの形」を読む手作業の確認。PR 本文に引用する
- 失敗の筋: `pelway-qa` の GitHub App 権限では PR のチェック状態を読めず、実装したコマンドがテストでは通るが実測で 403 になる
  確かめ方: round 1 の実測（`scripts/agent-gh qa pr checks 650 --required` と `scripts/agent-gh qa api repos/hatai/Pelway/commits/<sha>/check-runs --paginate` が終了コード 0）

## round 3

### レビュー指摘への修正

- `run_gh` で gh を起動するときに `GH_FORCE_TTY` を外し、`GH_PAGER=cat`・`PAGER=cat` を固定した。gh は `pagerCommand == "cat"` で pager を起動しないため、pager の子プロセスへ `GH_TOKEN` が継がない
- 偽 gh が `GH_FORCE_TTY`・`GH_PAGER`・`PAGER` を環境ログに記録するようにし、攻撃者制御の値を付けた `qa pr diff` で固定後の値を確かめる `qa_pager_disabled` を追加した

### 検証

- `bash scripts/tests/agent-gh.test.sh`: exit=0 / `ok`
- `PELWAY_AGENT_FNOX_CONFIG=$HOME/.config/pelway-agent-qa/fnox.toml scripts/agent-gh qa issue view 703 --json number --jq .number`: exit=0 / `703`（実際のトークンは表示していない）
- `TMPDIR=/dev/shm/issue-703-verify.AKW8Y5 CARGO_INCREMENTAL=0 CARGO_PROFILE_DEV_DEBUG=0 CARGO_PROFILE_TEST_DEBUG=0 CARGO_TARGET_DIR=target-ci mise run verify`: exit=0 / `[script-test] script-test: 75 tests ok` / `Finished in 324.11s`
- `mise run pr-size`: exit=0 / `pr-size: +443 / -25（追加の上限 800、削除の上限 2000）`

cargo の 3 変数は `.github/workflows/verify.yml` と同じ CI 固有設定。最初に `/tmp` 直下へ `mktemp -d` した TMPDIR では、sandbox 内の所有者検査に合わず `verify-run.test.sh` が失敗した（exit=1）。`/dev/shm` に `mktemp -d` した自分所有の TMPDIR で再実行し、終了コード 0 を確認した。

## 実装者メモ（round 3）

対象 head: c25b13306656343d71b17b6a16f9cb58cca17467

1. 詰まった箇所: `scripts/agent-gh`: `GH_PAGER=cat` を固定するだけでなく、gh が `cat` を pager を起動しない特別な値として扱うことを一次情報（cli/cli `iostreams.StartPager`）で確かめる必要があった。最初の verify は `/tmp` 直下に作った TMPDIR が sandbox 内の所有者検査に合わず `verify-run.test.sh` で失敗し、所有者が自分になる `/dev/shm` の mktemp へ変えた
2. 曖昧だった文: 「run_gh で pager を無効にし（例: GH_PAGER=cat・PAGER=cat を固定、GH_FORCE_TTY を外す）」（PR #880 の round 2 レビュー）
3. 仮定と解釈: gh では `GH_PAGER` が `PAGER` より優先されるが、両方を `cat` に固定し、TTY 強制だけは外すと解釈した。`cat` は pager の代替プロセスを起動する指定ではなく、gh が pager を起動しない指定として扱うため、トークンを継ぐ pager 子プロセスはできない
4. 足りなかった情報・検証手段: 実物の gh に攻撃者制御の pager を起動させずにトークン非継承を直接観測する安全な方法。偽 gh への環境ログで wrapper が固定したことを確かめ、gh 本体の `cat` 特別扱いは upstream のソースで確かめた
5. 改善案: `docs/agents/agent-gh-threat-model.md` に、認証情報を子プロセスへ渡す wrapper では pager・TTY・host 解決・jq の環境参照を入力として扱う脅威を明記する

使ったスキル: `.agents/skills/implement-issue`・`.agents/skills/write-pull-request`

## round 4

### レビュー指摘への修正

- `Cargo.lock` を merge-base（main `b4ad5cb58540b28aa7364c72007f85c2e299f89c`）の版に戻し、この PR の差分から lockfile を外した。`tempfile` の `getrandom` 解決を 0.3.4 に差し替える 1 行は残さない
- PR 本文は round 3 の pager 無害化に更新済みだったが、この round の実装後に「最後に検証した sha」と `HEAD` を新しい値へ更新する
- nit への対応として、`qa issue`・`qa pr` の読み取りで gh に `--repo hatai/Pelway` を付け、読み取り先が cwd の remote や `GH_REPO` に依存しないようにした。`docs/agents/qa-checklist.md` の陳腐化ガードどおりの `--jq` 式を通す受入れ試験 `qa_read_api_stale_guard_jq` を足した。`docs/dev-environment.md` に `--jq` の制限・環境変数の固定・リポジトリの固定を足した

### 検証

- `bash scripts/tests/agent-gh.test.sh`（実装前）: exit=1。`qa_read_*` が `--repo hatai/Pelway` を欠く red を確認
- `bash scripts/tests/agent-gh.test.sh`（実装後）: exit=0 / `ok`
- `PELWAY_AGENT_FNOX_CONFIG=$HOME/.config/pelway-agent-qa/fnox.toml scripts/agent-gh qa pr view 880 --json headRefOid --jq .headRefOid`: exit=0（実際のトークンは表示していない）
- `git diff --exit-code b4ad5cb58540b28aa7364c72007f85c2e299f89c -- Cargo.lock`: exit=0（merge-base と同じ版）
- `TMPDIR=/dev/shm/issue-703-verify-r4.bckEng CARGO_INCREMENTAL=0 CARGO_PROFILE_DEV_DEBUG=0 CARGO_PROFILE_TEST_DEBUG=0 CARGO_TARGET_DIR=target-ci mise run verify`: exit=0 / `[script-test] script-test: 75 tests ok` / `Finished in 321.87s`
- `mise run pr-size`: exit=0 / `pr-size: +501 / -25（追加の上限 800、削除の上限 2000）`

cargo の 3 変数は `.github/workflows/verify.yml` と同じ CI 固有設定。最初に別の shell で作った `/dev/shm/issue-703-verify-r4.vCS82I` を TMPDIR に指定した実行は、sandbox をまたいだパスが mise から見えず exit=1 となったため、TMPDIR の作成と verify を同じ shell で行って再実行した。

## 実装者メモ（round 4）

対象 head: 25ded0cc50852239e0b9d3b57466a5c80313ed2c

1. 詰まった箇所: `Cargo.lock`: `git diff <merge-base>..HEAD` は worktree を見ないため、戻した後も差分があるように見えた。verify では `/dev/shm` の TMPDIR を別の shell で作ると sandbox をまたいで見えず、mise が path missing で落ちた
2. 曖昧だった文: 「直し方: この PR は Cargo.toml を変えないため、Cargo.lock を main の版に戻す。」（PR #880 の GLM レビュー）
3. 仮定と解釈: 「main の版」は移動しうる現在の `origin/main` ではなく、PR の差分を消す merge-base の版と解釈した。`--repo` は利用者の引数形に加えず、wrapper が gh へ渡す引数の末尾に固定で付ける解釈にした
4. 足りなかった情報・検証手段: gh の `--repo` と `GH_REPO` の優先順位をネットワークへ出さずに確かめる実行手段。代わりに各コマンドの `--repo` 対応を help で確かめ、実物の `qa pr view` が終了コード 0 になることで引数位置を確かめた
5. 改善案: `.agents/skills/verify-pelway` の TMPDIR の案内に、sandbox 内では TMPDIR の作成と `mise run verify` を同じ shell で行うことを足す

使ったスキル: `.agents/skills/implement-issue`・`.agents/skills/write-pull-request`
