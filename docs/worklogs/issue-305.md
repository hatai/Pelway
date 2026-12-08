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

## round 1 のレビュー指摘への対応（2026-12-08）

対象のレビュー: devin_review（codex 代行）の request-changes（must-fix 3・nit 3）。2 本目に立てた acpRegistry_devin のレビューは、1 本目と同じ `agent=devin` の担当と判定されて重複委託で失敗した（末尾行の担当がどちらも devin になるため。再委託のしかたは指揮役の判断待ち）。

### must-fix 1: `pr` の後ろに persistent flag を挟むと検査を通り抜ける（対応した）

cobra では `gh pr --repo <owner/repo> review ...` のように親の persistent flag を subcommand の前に置ける。`review_gh_args_allowed` で `-R`・`--repo`（`=` 形・短い形の結合を含む）を値ごと読み飛ばしてから subcommand を特定し、それ以外のフラグが subcommand より先に来る形は拒否側に倒すようにした。`--repo` を挟んだ `--body-file <file>` の拒否テスト 4 件と、分からないフラグの拒否・`--repo` を挟んだ `--body-file -` が通ることのテストを足した。

### must-fix 2: `api` の一律拒否が review-pr の graphql 手順と矛盾する（REST GET に改めて対応した）

reviewer の示した 2 択のうち、hatai の決定を要しない方（GET-only の方針に合わせてレビュー手順を REST の GET に改める）を取った。`.agents/skills/review-pr/SKILL.md` の 2 箇所（split-plan の確認・pr-size exception の確認）を `scripts/agent-gh review api --paginate repos/hatai/Pelway/issues/<N>/comments` の REST GET に書き換え、未編集の判定を graphql の `lastEditedAt` から REST の `created_at` == `updated_at` に読み替えた。head の tree SHA は `scripts/agent-gh review api repos/hatai/Pelway/git/commits/<sha> --jq .tree.sha` で読む手順を足した。この変更で差分が `.agents/skills/review-pr/` を触るため、再レビューの委託は implement-issue 手順 8 の委託しない条件に当たり、指揮役に回る（state: waiting-conductor）。

### must-fix 3: claude_review での実測が未実施（hatai の判断待ちのまま）

受け入れ条件の実測は、委譲の子が委託元のコミットを checkout する決まりとレビュー担当が PR のコードを実行しない決まりに衝突するため実施できず、受け入れ条件を変える hatai の決定も Issue に無い。実測の手順（merge 後に main のコミットで委譲して測る運用など）か受け入れ条件の変更を hatai に決めてもらう必要がある。この PR では直せず、判断待ちとしてラウンドサマリーに書く。

### nit（[文書のずれ] の 2 件だけ対応）

- docs/dev-environment.md: マージで残った古い箇条書き（`scripts/agent-gh review api --hostname example.com /` を使う確認手順）を消した（直前の行と重複し、#305 の検査で使えないコマンドだった）
- scripts/agent-gh の help: トークンの渡し方を役割ごとの説明に直した（dev・qa は GH_TOKEN、review の gh は一時 GH_CONFIG_DIR の hosts.yml、review の git は GH_TOKEN）

nit の残り（`pr review` の positive allowlist 化）は [文書のずれ] の印が無いため、この round では直さない（implement-issue 手順 9 の決まり）。

### round 1 の対象 head

- 対象 head: 7a16c6583f0626c8ef09e3f924f896dabd2f59b7
- 検証: `bash scripts/tests/agent-gh.test.sh` 終了コード 0、`mise run verify` 通過（377 秒、script-test 93 tests ok。TMPDIR はセッション内の `/v305t`）

## round 2 のレビュー指摘への対応（2026-12-08）

対象のレビュー: claude_review（指揮役が main から立てたレビュースレッド）の request-changes（reviewed: 70a88ac5、must-fix 3・nit 5）。

### must-fix 1: pr review と api 以外のサブコマンドが素通し（対応した）

レビューの引用どおり、hatai の決定コメントは「`--body-file`（`-` 以外）…は、すべて拒否する」でサブコマンドを限っていなかった。`pr comment`・`pr edit` などでも `--body-file <file>` が通り、#305 が塞ぐ経路と同じ筋が残っていた。サブコマンドを問わず全引数に掛かる通用の検査 `review_args_file_input_free` を足し、`--input`・`--body-file` / `-F` のファイル指定（`-` 以外）を一律に拒否するようにした。あわせて `pr review` の長いオプションを正の許可リスト（`--approve`・`--request-changes`・`--comment`・`--body`・`--repo`・`--body-file`）にした（前 round の nit でもあった指摘）。拒否テスト 8 件と通過テスト 1 件を足した。通用の検査は値を取る短いオプションの結合形（`-R<値>` など）を誤って拒否することがあるが、拒否側にだけ倒れる設計で、レビュー手順が使う形（`-F -`・`--body-file -`・長い形の `--repo`）は通る。

### must-fix 2: 「3 担当に共通して効く」は確かめた範囲を超えた断定（文書を分けた）

docs/dev-environment.md の記述を「確かめた事実」（wrapper 経由の呼び出しには効く・claude_review は settings で wrapper に絞られる）と「未確定の点」（codex_review・devin_review は sandbox から review の fnox 設定が読め、自分でトークンを作って素の gh で同じ経路を使える。wrapper の検査は 2 担当にとっての境界でない）に分けた。迂回経路を塞ぐか受け入れるかは sandbox の構成の決定で、この PR の範囲を超えるため、hatai の判断を仰ぐ論点としてラウンドサマリーに書く。

### must-fix 3: claude_review での実測が未実施（round 1 と同じく hatai の判断待ち）

round 1 と同じ論点。実測の手順か受け入れ条件の変更を hatai に決めてもらう必要がある。

### nit（[文書のずれ] の 3 件だけ対応）

- docs/dev-environment.md（claude_review の egress 確認手順）: `api --hostname example.com` は #305 の検査で拒否され実測にならないため、フル URL の GET 形（`api https://example.com/`）に替えた
- scripts/agent-gh（unicode 拒否の案内）: review 名義では `--body-file` のファイル指定と `api --input` が拒否されるため、案内を `--body-file -`（標準入力）に分けた
- PR 本文: 「CI（この PR のレビュー投稿自体）が end-to-end の実測になる」はレビュー担当が main の worktree で投稿するため成り立たない。消し、マージ後の確認手順に回す文に替えた

印の無い nit（残る経路への stdin リダイレクトの記録・束ね書きテストの経路名）は implement-issue 手順 9 の決まりで直さない。

### round 2 の対象 head

- 対象 head: 3265f77a10756b6905c89591dd9a9c70bd064ca8（実装コミット。メモコミットはこのあと）
- 検証: `bash scripts/tests/agent-gh.test.sh` 終了コード 0、`mise run verify` 通過（364 秒、script-test 93 tests ok。TMPDIR はセッション内の `/v305t`）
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

## round 1 のレビュー指摘への対応（2026-12-08）

対象のレビュー: devin_review（codex 代行）の request-changes（must-fix 3・nit 3）。2 本目に立てた acpRegistry_devin のレビューは、1 本目と同じ `agent=devin` の担当と判定されて重複委託で失敗した（末尾行の担当がどちらも devin になるため。再委託のしかたは指揮役の判断待ち）。

### must-fix 1: `pr` の後ろに persistent flag を挟むと検査を通り抜ける（対応した）

cobra では `gh pr --repo <owner/repo> review ...` のように親の persistent flag を subcommand の前に置ける。`review_gh_args_allowed` で `-R`・`--repo`（`=` 形・短い形の結合を含む）を値ごと読み飛ばしてから subcommand を特定し、それ以外のフラグが subcommand より先に来る形は拒否側に倒すようにした。`--repo` を挟んだ `--body-file <file>` の拒否テスト 4 件と、分からないフラグの拒否・`--repo` を挟んだ `--body-file -` が通ることのテストを足した。

### must-fix 2: `api` の一律拒否が review-pr の graphql 手順と矛盾する（REST GET に改めて対応した）

reviewer の示した 2 択のうち、hatai の決定を要しない方（GET-only の方針に合わせてレビュー手順を REST の GET に改める）を取った。`.agents/skills/review-pr/SKILL.md` の 2 箇所（split-plan の確認・pr-size exception の確認）を `scripts/agent-gh review api --paginate repos/hatai/Pelway/issues/<N>/comments` の REST GET に書き換え、未編集の判定を graphql の `lastEditedAt` から REST の `created_at` == `updated_at` に読み替えた。head の tree SHA は `scripts/agent-gh review api repos/hatai/Pelway/git/commits/<sha> --jq .tree.sha` で読む手順を足した。この変更で差分が `.agents/skills/review-pr/` を触るため、再レビューの委託は implement-issue 手順 8 の委託しない条件に当たり、指揮役に回る（state: waiting-conductor）。

### must-fix 3: claude_review での実測が未実施（hatai の判断待ちのまま）

受け入れ条件の実測は、委譲の子が委託元のコミットを checkout する決まりとレビュー担当が PR のコードを実行しない決まりに衝突するため実施できず、受け入れ条件を変える hatai の決定も Issue に無い。実測の手順（merge 後に main のコミットで委譲して測る運用など）か受け入れ条件の変更を hatai に決めてもらう必要がある。この PR では直せず、判断待ちとしてラウンドサマリーに書く。

### nit（[文書のずれ] の 2 件だけ対応）

- docs/dev-environment.md: マージで残った古い箇条書き（`scripts/agent-gh review api --hostname example.com /` を使う確認手順）を消した（直前の行と重複し、#305 の検査で使えないコマンドだった）
- scripts/agent-gh の help: トークンの渡し方を役割ごとの説明に直した（dev・qa は GH_TOKEN、review の gh は一時 GH_CONFIG_DIR の hosts.yml、review の git は GH_TOKEN）

nit の残り（`pr review` の positive allowlist 化）は [文書のずれ] の印が無いため、この round では直さない（implement-issue 手順 9 の決まり）。

### round 1 の対象 head

- 対象 head: 7a16c6583f0626c8ef09e3f924f896dabd2f59b7
- 検証: `bash scripts/tests/agent-gh.test.sh` 終了コード 0、`mise run verify` 通過（377 秒、script-test 93 tests ok。TMPDIR はセッション内の `/v305t`）

## round 2 のレビュー指摘への対応（2026-12-08）

対象のレビュー: claude_review（指揮役が main から立てたレビュースレッド）の request-changes（reviewed: 70a88ac5、must-fix 3・nit 5）。

### must-fix 1: pr review と api 以外のサブコマンドが素通し（対応した）

レビューの引用どおり、hatai の決定コメントは「`--body-file`（`-` 以外）…は、すべて拒否する」でサブコマンドを限っていなかった。`pr comment`・`pr edit` などでも `--body-file <file>` が通り、#305 が塞ぐ経路と同じ筋が残っていた。サブコマンドを問わず全引数に掛かる通用の検査 `review_args_file_input_free` を足し、`--input`・`--body-file` / `-F` のファイル指定（`-` 以外）を一律に拒否するようにした。あわせて `pr review` の長いオプションを正の許可リスト（`--approve`・`--request-changes`・`--comment`・`--body`・`--repo`・`--body-file`）にした（前 round の nit でもあった指摘）。拒否テスト 8 件と通過テスト 1 件を足した。通用の検査は値を取る短いオプションの結合形（`-R<値>` など）を誤って拒否することがあるが、拒否側にだけ倒れる設計で、レビュー手順が使う形（`-F -`・`--body-file -`・長い形の `--repo`）は通る。

### must-fix 2: 「3 担当に共通して効く」は確かめた範囲を超えた断定（文書を分けた）

docs/dev-environment.md の記述を「確かめた事実」（wrapper 経由の呼び出しには効く・claude_review は settings で wrapper に絞られる）と「未確定の点」（codex_review・devin_review は sandbox から review の fnox 設定が読め、自分でトークンを作って素の gh で同じ経路を使える。wrapper の検査は 2 担当にとっての境界でない）に分けた。迂回経路を塞ぐか受け入れるかは sandbox の構成の決定で、この PR の範囲を超えるため、hatai の判断を仰ぐ論点としてラウンドサマリーに書く。

### must-fix 3: claude_review での実測が未実施（round 1 と同じく hatai の判断待ち）

round 1 と同じ論点。実測の手順か受け入れ条件の変更を hatai に決めてもらう必要がある。

### nit（[文書のずれ] の 3 件だけ対応）

- docs/dev-environment.md（claude_review の egress 確認手順）: `api --hostname example.com` は #305 の検査で拒否され実測にならないため、フル URL の GET 形（`api https://example.com/`）に替えた
- scripts/agent-gh（unicode 拒否の案内）: review 名義では `--body-file` のファイル指定と `api --input` が拒否されるため、案内を `--body-file -`（標準入力）に分けた
- PR 本文: 「CI（この PR のレビュー投稿自体）が end-to-end の実測になる」はレビュー担当が main の worktree で投稿するため成り立たない。消し、マージ後の確認手順に回す文に替えた

印の無い nit（残る経路への stdin リダイレクトの記録・束ね書きテストの経路名）は implement-issue 手順 9 の決まりで直さない。

### round 2 の対象 head

- 対象 head: 3265f77a10756b6905c89591dd9a9c70bd064ca8（実装コミット。メモコミットはこのあと）
- 検証: `bash scripts/tests/agent-gh.test.sh` 終了コード 0、`mise run verify` 通過（364 秒、script-test 93 tests ok。TMPDIR はセッション内の `/v305t`）

## round 3 のレビュー指摘への対応（2026-12-09）

対象のレビュー: claude_review の request-changes（reviewed: 769e499d、run=7521405751）。must-fix 2 件はどちらも [残る] で、hatai の決定が無いと解消できない。

### must-fix 1 [残る]: codex_review・devin_review の wrapper 迂回（hatai の判断待ち）

塞ぐ手段は sandbox 側の構成（リポジトリの外にある codex/devin の sandbox 設定）の変更で、この PR の差分では実現できない。受け入れ済みリスクとするにも hatai の決定が Issue に要る。反論の筋（指摘の前提の事実誤認）は無いため、判断待ちとして止まる。

### must-fix 2 [残る]: claude_review での実測（round 1 から継続して hatai の判断待ち）

同上。実測の手順か受け入れ条件の変更を hatai が Issue に記録する必要がある。

### nit（[文書のずれ] の 3 件だけ対応）

- scripts/agent-gh の `--help`: 終了コードの一覧に `7 = review 名義で許可されていない呼び出し` を追加。unicode の案内に review 名義の扱いを追記
- scripts/agent-gh のヘッダと拒否の案内: 共通の検査（`--input`・`--body-file` / `-F` のファイル指定の拒否）を含めた説明に直し、拒否時に理由が分かるようにした
- PR 本文: round 2 の変更（正の許可リスト・共通の検査）を「変更内容」「失敗の筋」「リスク」に反映。docs/dev-environment.md の `pr review` の項に正の許可リストを追記

印の無い nit（`--field` の `@` 値・`--notes-file` など api の外で通る長いフラグ）は手順 9 の決まりで直さない（#295 のサブコマンド正の許可リストで扱う筋のもの）。

### round 3 の対象 head

- 対象 head: 1ac92be1b0af87950c3b37d72502ba5a05a1db7d（実装コミット。メモコミットはこのあと）
- 検証: `bash scripts/tests/agent-gh.test.sh` 終了コード 0、`mise run verify` 通過（314 秒、script-test 93 tests ok）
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

## round 1 のレビュー指摘への対応（2026-12-08）

対象のレビュー: devin_review（codex 代行）の request-changes（must-fix 3・nit 3）。2 本目に立てた acpRegistry_devin のレビューは、1 本目と同じ `agent=devin` の担当と判定されて重複委託で失敗した（末尾行の担当がどちらも devin になるため。再委託のしかたは指揮役の判断待ち）。

### must-fix 1: `pr` の後ろに persistent flag を挟むと検査を通り抜ける（対応した）

cobra では `gh pr --repo <owner/repo> review ...` のように親の persistent flag を subcommand の前に置ける。`review_gh_args_allowed` で `-R`・`--repo`（`=` 形・短い形の結合を含む）を値ごと読み飛ばしてから subcommand を特定し、それ以外のフラグが subcommand より先に来る形は拒否側に倒すようにした。`--repo` を挟んだ `--body-file <file>` の拒否テスト 4 件と、分からないフラグの拒否・`--repo` を挟んだ `--body-file -` が通ることのテストを足した。

### must-fix 2: `api` の一律拒否が review-pr の graphql 手順と矛盾する（REST GET に改めて対応した）

reviewer の示した 2 択のうち、hatai の決定を要しない方（GET-only の方針に合わせてレビュー手順を REST の GET に改める）を取った。`.agents/skills/review-pr/SKILL.md` の 2 箇所（split-plan の確認・pr-size exception の確認）を `scripts/agent-gh review api --paginate repos/hatai/Pelway/issues/<N>/comments` の REST GET に書き換え、未編集の判定を graphql の `lastEditedAt` から REST の `created_at` == `updated_at` に読み替えた。head の tree SHA は `scripts/agent-gh review api repos/hatai/Pelway/git/commits/<sha> --jq .tree.sha` で読む手順を足した。この変更で差分が `.agents/skills/review-pr/` を触るため、再レビューの委託は implement-issue 手順 8 の委託しない条件に当たり、指揮役に回る（state: waiting-conductor）。

### must-fix 3: claude_review での実測が未実施（hatai の判断待ちのまま）

受け入れ条件の実測は、委譲の子が委託元のコミットを checkout する決まりとレビュー担当が PR のコードを実行しない決まりに衝突するため実施できず、受け入れ条件を変える hatai の決定も Issue に無い。実測の手順（merge 後に main のコミットで委譲して測る運用など）か受け入れ条件の変更を hatai に決めてもらう必要がある。この PR では直せず、判断待ちとしてラウンドサマリーに書く。

### nit（[文書のずれ] の 2 件だけ対応）

- docs/dev-environment.md: マージで残った古い箇条書き（`scripts/agent-gh review api --hostname example.com /` を使う確認手順）を消した（直前の行と重複し、#305 の検査で使えないコマンドだった）
- scripts/agent-gh の help: トークンの渡し方を役割ごとの説明に直した（dev・qa は GH_TOKEN、review の gh は一時 GH_CONFIG_DIR の hosts.yml、review の git は GH_TOKEN）

nit の残り（`pr review` の positive allowlist 化）は [文書のずれ] の印が無いため、この round では直さない（implement-issue 手順 9 の決まり）。

### round 1 の対象 head

- 対象 head: 7a16c6583f0626c8ef09e3f924f896dabd2f59b7
- 検証: `bash scripts/tests/agent-gh.test.sh` 終了コード 0、`mise run verify` 通過（377 秒、script-test 93 tests ok。TMPDIR はセッション内の `/v305t`）

## round 2 のレビュー指摘への対応（2026-12-08）

対象のレビュー: claude_review（指揮役が main から立てたレビュースレッド）の request-changes（reviewed: 70a88ac5、must-fix 3・nit 5）。

### must-fix 1: pr review と api 以外のサブコマンドが素通し（対応した）

レビューの引用どおり、hatai の決定コメントは「`--body-file`（`-` 以外）…は、すべて拒否する」でサブコマンドを限っていなかった。`pr comment`・`pr edit` などでも `--body-file <file>` が通り、#305 が塞ぐ経路と同じ筋が残っていた。サブコマンドを問わず全引数に掛かる通用の検査 `review_args_file_input_free` を足し、`--input`・`--body-file` / `-F` のファイル指定（`-` 以外）を一律に拒否するようにした。あわせて `pr review` の長いオプションを正の許可リスト（`--approve`・`--request-changes`・`--comment`・`--body`・`--repo`・`--body-file`）にした（前 round の nit でもあった指摘）。拒否テスト 8 件と通過テスト 1 件を足した。通用の検査は値を取る短いオプションの結合形（`-R<値>` など）を誤って拒否することがあるが、拒否側にだけ倒れる設計で、レビュー手順が使う形（`-F -`・`--body-file -`・長い形の `--repo`）は通る。

### must-fix 2: 「3 担当に共通して効く」は確かめた範囲を超えた断定（文書を分けた）

docs/dev-environment.md の記述を「確かめた事実」（wrapper 経由の呼び出しには効く・claude_review は settings で wrapper に絞られる）と「未確定の点」（codex_review・devin_review は sandbox から review の fnox 設定が読め、自分でトークンを作って素の gh で同じ経路を使える。wrapper の検査は 2 担当にとっての境界でない）に分けた。迂回経路を塞ぐか受け入れるかは sandbox の構成の決定で、この PR の範囲を超えるため、hatai の判断を仰ぐ論点としてラウンドサマリーに書く。

### must-fix 3: claude_review での実測が未実施（round 1 と同じく hatai の判断待ち）

round 1 と同じ論点。実測の手順か受け入れ条件の変更を hatai に決めてもらう必要がある。

### nit（[文書のずれ] の 3 件だけ対応）

- docs/dev-environment.md（claude_review の egress 確認手順）: `api --hostname example.com` は #305 の検査で拒否され実測にならないため、フル URL の GET 形（`api https://example.com/`）に替えた
- scripts/agent-gh（unicode 拒否の案内）: review 名義では `--body-file` のファイル指定と `api --input` が拒否されるため、案内を `--body-file -`（標準入力）に分けた
- PR 本文: 「CI（この PR のレビュー投稿自体）が end-to-end の実測になる」はレビュー担当が main の worktree で投稿するため成り立たない。消し、マージ後の確認手順に回す文に替えた

印の無い nit（残る経路への stdin リダイレクトの記録・束ね書きテストの経路名）は implement-issue 手順 9 の決まりで直さない。

### round 2 の対象 head

- 対象 head: 3265f77a10756b6905c89591dd9a9c70bd064ca8（実装コミット。メモコミットはこのあと）
- 検証: `bash scripts/tests/agent-gh.test.sh` 終了コード 0、`mise run verify` 通過（364 秒、script-test 93 tests ok。TMPDIR はセッション内の `/v305t`）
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

## round 1 のレビュー指摘への対応（2026-12-08）

対象のレビュー: devin_review（codex 代行）の request-changes（must-fix 3・nit 3）。2 本目に立てた acpRegistry_devin のレビューは、1 本目と同じ `agent=devin` の担当と判定されて重複委託で失敗した（末尾行の担当がどちらも devin になるため。再委託のしかたは指揮役の判断待ち）。

### must-fix 1: `pr` の後ろに persistent flag を挟むと検査を通り抜ける（対応した）

cobra では `gh pr --repo <owner/repo> review ...` のように親の persistent flag を subcommand の前に置ける。`review_gh_args_allowed` で `-R`・`--repo`（`=` 形・短い形の結合を含む）を値ごと読み飛ばしてから subcommand を特定し、それ以外のフラグが subcommand より先に来る形は拒否側に倒すようにした。`--repo` を挟んだ `--body-file <file>` の拒否テスト 4 件と、分からないフラグの拒否・`--repo` を挟んだ `--body-file -` が通ることのテストを足した。

### must-fix 2: `api` の一律拒否が review-pr の graphql 手順と矛盾する（REST GET に改めて対応した）

reviewer の示した 2 択のうち、hatai の決定を要しない方（GET-only の方針に合わせてレビュー手順を REST の GET に改める）を取った。`.agents/skills/review-pr/SKILL.md` の 2 箇所（split-plan の確認・pr-size exception の確認）を `scripts/agent-gh review api --paginate repos/hatai/Pelway/issues/<N>/comments` の REST GET に書き換え、未編集の判定を graphql の `lastEditedAt` から REST の `created_at` == `updated_at` に読み替えた。head の tree SHA は `scripts/agent-gh review api repos/hatai/Pelway/git/commits/<sha> --jq .tree.sha` で読む手順を足した。この変更で差分が `.agents/skills/review-pr/` を触るため、再レビューの委託は implement-issue 手順 8 の委託しない条件に当たり、指揮役に回る（state: waiting-conductor）。

### must-fix 3: claude_review での実測が未実施（hatai の判断待ちのまま）

受け入れ条件の実測は、委譲の子が委託元のコミットを checkout する決まりとレビュー担当が PR のコードを実行しない決まりに衝突するため実施できず、受け入れ条件を変える hatai の決定も Issue に無い。実測の手順（merge 後に main のコミットで委譲して測る運用など）か受け入れ条件の変更を hatai に決めてもらう必要がある。この PR では直せず、判断待ちとしてラウンドサマリーに書く。

### nit（[文書のずれ] の 2 件だけ対応）

- docs/dev-environment.md: マージで残った古い箇条書き（`scripts/agent-gh review api --hostname example.com /` を使う確認手順）を消した（直前の行と重複し、#305 の検査で使えないコマンドだった）
- scripts/agent-gh の help: トークンの渡し方を役割ごとの説明に直した（dev・qa は GH_TOKEN、review の gh は一時 GH_CONFIG_DIR の hosts.yml、review の git は GH_TOKEN）

nit の残り（`pr review` の positive allowlist 化）は [文書のずれ] の印が無いため、この round では直さない（implement-issue 手順 9 の決まり）。

### round 1 の対象 head

- 対象 head: 7a16c6583f0626c8ef09e3f924f896dabd2f59b7
- 検証: `bash scripts/tests/agent-gh.test.sh` 終了コード 0、`mise run verify` 通過（377 秒、script-test 93 tests ok。TMPDIR はセッション内の `/v305t`）

## round 2 のレビュー指摘への対応（2026-12-08）

対象のレビュー: claude_review（指揮役が main から立てたレビュースレッド）の request-changes（reviewed: 70a88ac5、must-fix 3・nit 5）。

### must-fix 1: pr review と api 以外のサブコマンドが素通し（対応した）

レビューの引用どおり、hatai の決定コメントは「`--body-file`（`-` 以外）…は、すべて拒否する」でサブコマンドを限っていなかった。`pr comment`・`pr edit` などでも `--body-file <file>` が通り、#305 が塞ぐ経路と同じ筋が残っていた。サブコマンドを問わず全引数に掛かる通用の検査 `review_args_file_input_free` を足し、`--input`・`--body-file` / `-F` のファイル指定（`-` 以外）を一律に拒否するようにした。あわせて `pr review` の長いオプションを正の許可リスト（`--approve`・`--request-changes`・`--comment`・`--body`・`--repo`・`--body-file`）にした（前 round の nit でもあった指摘）。拒否テスト 8 件と通過テスト 1 件を足した。通用の検査は値を取る短いオプションの結合形（`-R<値>` など）を誤って拒否することがあるが、拒否側にだけ倒れる設計で、レビュー手順が使う形（`-F -`・`--body-file -`・長い形の `--repo`）は通る。

### must-fix 2: 「3 担当に共通して効く」は確かめた範囲を超えた断定（文書を分けた）

docs/dev-environment.md の記述を「確かめた事実」（wrapper 経由の呼び出しには効く・claude_review は settings で wrapper に絞られる）と「未確定の点」（codex_review・devin_review は sandbox から review の fnox 設定が読め、自分でトークンを作って素の gh で同じ経路を使える。wrapper の検査は 2 担当にとっての境界でない）に分けた。迂回経路を塞ぐか受け入れるかは sandbox の構成の決定で、この PR の範囲を超えるため、hatai の判断を仰ぐ論点としてラウンドサマリーに書く。

### must-fix 3: claude_review での実測が未実施（round 1 と同じく hatai の判断待ち）

round 1 と同じ論点。実測の手順か受け入れ条件の変更を hatai に決めてもらう必要がある。

### nit（[文書のずれ] の 3 件だけ対応）

- docs/dev-environment.md（claude_review の egress 確認手順）: `api --hostname example.com` は #305 の検査で拒否され実測にならないため、フル URL の GET 形（`api https://example.com/`）に替えた
- scripts/agent-gh（unicode 拒否の案内）: review 名義では `--body-file` のファイル指定と `api --input` が拒否されるため、案内を `--body-file -`（標準入力）に分けた
- PR 本文: 「CI（この PR のレビュー投稿自体）が end-to-end の実測になる」はレビュー担当が main の worktree で投稿するため成り立たない。消し、マージ後の確認手順に回す文に替えた

印の無い nit（残る経路への stdin リダイレクトの記録・束ね書きテストの経路名）は implement-issue 手順 9 の決まりで直さない。

### round 2 の対象 head

- 対象 head: 3265f77a10756b6905c89591dd9a9c70bd064ca8（実装コミット。メモコミットはこのあと）
- 検証: `bash scripts/tests/agent-gh.test.sh` 終了コード 0、`mise run verify` 通過（364 秒、script-test 93 tests ok。TMPDIR はセッション内の `/v305t`）

## round 3 のレビュー指摘への対応（2026-12-09）

対象のレビュー: claude_review の request-changes（reviewed: 769e499d、run=7521405751）。must-fix 2 件はどちらも [残る] で、hatai の決定が無いと解消できない。

### must-fix 1 [残る]: codex_review・devin_review の wrapper 迂回（hatai の判断待ち）

塞ぐ手段は sandbox 側の構成（リポジトリの外にある codex/devin の sandbox 設定）の変更で、この PR の差分では実現できない。受け入れ済みリスクとするにも hatai の決定が Issue に要る。反論の筋（指摘の前提の事実誤認）は無いため、判断待ちとして止まる。

### must-fix 2 [残る]: claude_review での実測（round 1 から継続して hatai の判断待ち）

同上。実測の手順か受け入れ条件の変更を hatai が Issue に記録する必要がある。

### nit（[文書のずれ] の 3 件だけ対応）

- scripts/agent-gh の `--help`: 終了コードの一覧に `7 = review 名義で許可されていない呼び出し` を追加。unicode の案内に review 名義の扱いを追記
- scripts/agent-gh のヘッダと拒否の案内: 共通の検査（`--input`・`--body-file` / `-F` のファイル指定の拒否）を含めた説明に直し、拒否時に理由が分かるようにした
- PR 本文: round 2 の変更（正の許可リスト・共通の検査）を「変更内容」「失敗の筋」「リスク」に反映。docs/dev-environment.md の `pr review` の項に正の許可リストを追記

印の無い nit（`--field` の `@` 値・`--notes-file` など api の外で通る長いフラグ）は手順 9 の決まりで直さない（#295 のサブコマンド正の許可リストで扱う筋のもの）。

### round 3 の対象 head

- 対象 head: 1ac92be1b0af87950c3b37d72502ba5a05a1db7d（実装コミット。メモコミットはこのあと）
- 検証: `bash scripts/tests/agent-gh.test.sh` 終了コード 0、`mise run verify` 通過（314 秒、script-test 93 tests ok）

## round 4 の対応（2026-12-09）

hatai の決定（2026-12-09 00:20 JST、開発リード経由）が下りた:

1. claude_review での実測はマージ後に main のコミットで実測する運用（決定を Issue #305 コメント 7521958239 に記録）
2. codex_review・devin_review の wrapper 迂回は別 Issue #1076（milestone 8）に切り分け、#932 では文書に「未対応（別 Issue）」と書くだけ

round 3 のレビュー 2 件（claude run=7521405751・devin run=7521404554）はどちらもこの 2 件が must-fix で、ほかに直すものは無かった（devin の [文書のずれ] nit は round 3 で対応済み。印の無い nit は直さない）。文書を決定どおりに更新した:

- 「未確定の点」の見出しを「未対応の点（別 Issue #1076）」に変更
- 実測の記録を「マージ後に main のコミットで実測する運用」に変更し、実測のやることが #1076 に繰り越されたことを注に書いた

### round 4 の対象 head

- 対象 head: 89df18a572bfdaee50b575cae53694f08ea28d9e（実装コミット。メモコミットはこのあと）
- 検証: `mise run verify` 通過（303 秒、script-test 93 tests ok）
