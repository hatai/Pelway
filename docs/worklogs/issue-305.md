# Issue #305 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: review ロールで `api --input <file>` や `api -F key=@<file>` を呼ぶと、ローカルファイルの内容が GitHub API へ送られる
  確かめ方: `scripts/tests/agent-gh.test.sh` で偽 gh・偽 fnox を使い、これらの呼び出しが終了コード 7 で拒否され、fnox・gh・git が呼ばれないことを確かめる
- 失敗の筋: review ロールで `pr review --body-file <file>` を呼ぶと、ローカルファイルの内容が公開レビュー本文になる
  確かめ方: `scripts/tests/agent-gh.test.sh` でファイル指定・`=ファイル` 指定が終了コード 7 で拒否され、`--body-file -` だけが通ることを確かめる
- 失敗の筋: GET 以外の `api` 呼び出しや `-X` の束ね書き・省略形を通すと、読み取りに見せた書き込みができる
  確かめ方: `scripts/tests/agent-gh.test.sh` で `-X PATCH`・`-XPOST`・`-iX PATCH`・`--method=POST` などが拒否され、GET 明示形だけが通ることを確かめる
- 失敗の筋: 許可した読み取りコマンドの `--jq` / `--template` から環境変数を読めると、review トークンが出力に出る
  確かめ方: `scripts/tests/agent-gh.test.sh` で review の gh 環境にトークンと認証変数が無く、一時 `GH_CONFIG_DIR/hosts.yml` にだけトークンが渡ることを確かめる

## 失敗の筋（最終）

実装前に挙げた 4 件は、いずれも `scripts/tests/agent-gh.test.sh`（終了コード 0）で確かめた。

- `api --input` / `api -F key=@<path>` などのファイル入力は終了コード 7 で拒否され、fnox・gh・git のどれも呼ばれない
- `pr review --body-file <path>`（`=` 形・`-F` 形を含む）は終了コード 7 で拒否され、`--body-file -` は通る
- `-X PATCH`・`-XPOST`・`-iX PATCH`・`--method=POST`・`X-HTTP-Method-Override` は拒否され、GET 明示形は通る
- review の gh の環境変数にトークンと認証変数（呼び出し元から継承した GH_TOKEN などを含む）が無く、一時 GH_CONFIG_DIR の hosts.yml（0600）にだけトークンが渡り、終了後に消える

## 実装者メモ

### 使ったスキル

- triage（disable-model-invocation の外部スキルで Skill ツールからは起動できず、SKILL.md を読んで手順を適用。triage コメントに disclaimer を付けた）
- implement-issue / investigate-bug / write-pull-request / pr-watch（本スレッドの進行）

### 詰まった箇所

- `.agents/skills/triage` は `disable-model-invocation: true` で Skill ツールの一覧に出ず、`skill triage` は "not found"。ユーザーの指示は「triage スキルを使うこと」だったため、SKILL.md を直接読んで手順を適用した。起動できないスキルを「使う」指示の解釈が曖昧だった。
- テストの赤確認の初回実行（green1）で、api 系の拒否テストだけが検査の反映前の挙動を示す結果が一度出た。同じ内容の再実行（green2）では再現せず、最終版では全件合格。原因は特定できていない（並行する別エージェントのファイル書き込みと race した可能性。`git branch -m` でも `.git/config` が "Device or resource busy" になり、共有の git ディレクトリを別プロセスが触っている気配があった）。

### 曖昧だった指示と置いた仮定

- 受け入れ条件は「`api` `-F`/`--body-file` など」と「`pr review --body-file <file>`」を挙げるが、実際の gh api のファイル入力は `--input` と `-F key=@<path>` で、`api` に `--body-file` は無い。hatai の決定コメント（`--input` を明示列挙）に従い、api は `--input`・`-f`・`-F`・`--field`・`--raw-field` を拒否する形にした。
- hatai の決定コメントは「#295 の枠組みが先」の順序だったが、#295 は open のまま。このスレッドは hatai の直接指示で #305 を優先するとあったため、#295 のサブコマンド絞り込み（git や pr checkout の制限）は scope 外とし、#305 のファイル送信経路だけを実装した（triage コメントに記録済み）。当初 subcommand 全体を制限する実装を入れて `review git push` の既存テスト（#613）を壊し、scope を絞り直した。
- 「claude_review の委譲スレッドで実測」は、委譲の子が委託元のコミットを checkout する決まりと「レビュー担当は PR のコードを実行しない」決まりに衝突するため実施せず、docs/dev-environment.md に未実施と理由を記録した。測り方は hatai の判断待ち。
- `--body` などファイルを読まない引数は拒否していない（Read 済みの内容の直接投稿と等価で、ファイル送信経路ではないため）。

### 足りなかった情報・改善案

- claude_review での実測を両立させるには、「検査対象の wrapper だけを sandbox で実行する」ための安全な手順（例: merge 後に main のコミットで委譲して測る運用）を決める必要がある。wrapper の検査はネットワーク前に fail-closed なので、merge 後の実測でも risk は小さい。
- triage スキルを Skill ツールから起動できるようにするか、「SKILL.md を読んで適用する」運用を明記すると迷いが減る。

## 検証の記録

- `bash scripts/tests/agent-gh.test.sh` → 終了コード 0（FAIL なし）
- `bash -n scripts/agent-gh` → OK
- `mise run verify` → 途中の `[script-test]` グループ（agent-gh 系を含む）はすべて ok まで進んだが、`[clippy]` のコンパイルが `No space left on device (os error 28)` で失敗（verify 全体 3563 秒で中断）。/dev/sdc（/home・/tmp）が 100%（空き 136MB）で、この worktree の target は 18GB。コードの失敗ではなく環境のディスク枯渇。verify の再実行と push にはディスクの回復が必要

## TMPDIR の逸脱（2026-12-01）

sandbox 内では `/tmp`・`/home` が `nobody:nogroup` 所有に見え（ホストでは root:root）、verify-pelway の `dir_chain_safe` が `mktemp` の一時ディレクトリを全て拒否して verify が `make_run_dir` / `locks_dir_ready` で失敗する。sandbox 内で所有者が自分（または root）に見えて書ける場所は `/dev/shm`（hatai:hatai・tmpfs 20GB）だけだったため、`TMPDIR=/dev/shm mise run verify` で実行する。`TMPDIR=/dev/shm bash .agents/skills/verify-pelway/verify-run.test.sh` が全件合格することを確認済み。安全チェック自体は正当に動いており、検査を弱める変更ではない（一時ディレクトリの置き場を変えるだけ）。
