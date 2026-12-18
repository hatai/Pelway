# Issue #295 の作業ログ

## grilling（実装前）

このスレッドは指揮役を経由しない直接起動で、implement-issue は「迷っても質問で止まらない」と定める。そこで grilling の設計木をユーザへ逐語で問い直すのではなく、Issue 本文・hatai の最新判断（2026-11-25）・PR #463 のレビュー記録から判断材料を確かめ、次の frontier を詰めた。テストの seam は既存の `scripts/tests/agent-gh.test.sh` と同じく、公開界面である `scripts/agent-gh` の CLI を偽 `fnox`・`gh`・`git` で観測する形に置く。

1. 方式: PR #463 の許可リスト方式を今の main に写し直すか、サブコマンドだけを絞る最小方式にするか → PR #463 方式を採る。最小方式は `api -X PATCH`・`-F`・`--input` を残し、round 1〜3 の must-fix に反する。
2. `git`: 読み取り系だけを許すか、全拒否にするか → 全拒否にする。Issue 本文は `git show/diff/log/grep` を例示するが、より新しい hatai の判断が「git は全拒否」と明記し、review-pr は main の plain `git` を直接読む。
3. `gh`: 何を許すか → `api`（GET のみ）・`issue view`・`pr view`・`pr diff`・`pr checks`・`pr review`・`run list`・`run view`。`pr review` は書き込みだが、review-pr の唯一の投稿経路なので許す。`run list/view` は docs/dev-environment.md が実レビューで必要とする形として挙げる。
4. `api`: endpoint と方法の許可をどう決めるか → フラグの許可リストで GET に留める。`-f`・`-F`・`--input` は body を付けて POST になりうるため拒否し、短いオプションの束ね書きも 1 文字ずつ検査する。
5. トークン: `GH_TOKEN` で渡すか → 渡さない。`gh --jq '$ENV...'` で読めるため、0600 の一時 `GH_CONFIG_DIR/hosts.yml` に書き、継承した `token`・`GH_TOKEN`・`GITHUB_TOKEN`・`GH_ENTERPRISE_TOKEN`・`GITHUB_ENTERPRISE_TOKEN` を外す。
6. 拒否の終了コード: PR #463 と同じ 6 にするか → 当初は 2 と考えたが、最終的には review 許可外専用の 7 にする。今の main では 6 が `dev issue rewrite` の読み直し不一致に割り当て済みで、qa の引数誤り（2）と分けると、拒否がトークン発行前の境界であることを終了コードから区別できる。
7. 文書: どこまで更新するか → `docs/dev-environment.md` の現在の設定表とラッパー説明、残っている既知の経路の説明を更新する。過去の確認記録は当時の実測の記録なので書き換えない。

## 失敗の筋（実装前）

- 失敗の筋: `scripts/agent-gh review pr checkout`・`repo clone`・`auth status`・`release list` など許可外の gh サブコマンドがトークン発行後に実行され、レビュー名義で GitHub や worktree を変更できる
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `review_deny` 系テストで、終了コード 7・案内出力・fnox/gh/git 未呼出を確かめる
- 失敗の筋: `scripts/agent-gh review git switch`・`git -c alias.x='!<cmd>' x`・読み取り系に見える `git show` が通り、alias・`--output`・`git grep -O`・`--no-index` 経由で任意実行や書き込み・リポジトリ外の読み取りに届く
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `review_git_*` 拒否テスト
- 失敗の筋: `scripts/agent-gh review api` が `-X PATCH`・`-F key=@file`・`--input`・短いオプションの束ね書き（`-iX PATCH`・`-iftitle=x`）を通し、GET に見せかけた変更やファイル送信ができる
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `review_api_*` 拒否テストと許可テスト
- 失敗の筋: 許可した `gh` サブコマンドの `--jq '$ENV.GH_TOKEN'` で review トークンが出力に出る、または継承した `GH_TOKEN`/`GITHUB_TOKEN`/`token` が hosts.yml より優先されてレビューが別名義で通る
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `expect_review_auth` と `review_inherited_env` で、gh の環境にトークン値と認証変数が無く、0600 の hosts.yml にだけ review トークンがあることを確かめる
- 失敗の筋: 許可集合の変更が `docs/dev-environment.md`「レビュー担当の Claude」の設定表と食い違い、権限設定側の allow/deny が実際のラッパーの境界とずれる
  確かめ方: PR 本文に `docs/dev-environment.md` の該当文を引用し、設定表に挙がるサブコマンドとコードの許可集合を突き合わせる

## 実装者メモ（rebuild round 1）

対象 head: 627b4ec7（実装コミット。メモコミットはこのあと）

1. 詰まった箇所: 旧 PR #463 は設計の参照に使えたが、そのまま移植はできなかった。main では終了コード 6 が `dev issue rewrite` の読み直し不一致に割り当て済みで、`run_gh` は hint 行の絞り込みを持ち、qa ロールと Issue rewrite が増えていた。このため許可リストと hosts.yml 認証は現在の `run_gh`・qa・Issue rewrite の構造に合わせて書き直した。実機確認では `scripts/agent-gh review api /installation/repositories --jq '.total_count'` が 0 で返り、hosts.yml だけで review 名義の認証が成立することを確かめた。
2. 曖昧だった文: 「review-pr スキルが実際に使う読み取り系（`gh api`, `gh pr diff/view/checks`, `git show/diff/log/grep` 等）に限定される」（Issue #295「受け入れ条件」）
3. 仮定と解釈: Issue 本文は読み取り系 git を例示するが、より新しい hatai のコメント（2026-11-25）が旧 PR #463 の方針を「review の gh は読み取り系だけ・git は全拒否・トークンは hosts.yml・継承した認証環境変数を外す」と要約しているため、git は読み取り形も含めて `agent-gh review` では全拒否とした。レビューで main の git を直接読む経路は残る。`gh` の許可集合は `api`（GET のみ）・`issue view`・`pr view`・`pr diff`・`pr checks`・`pr review`・`run list`・`run view` とした。`pr review` は書き込みだが、review-pr が Approve/request-changes を投稿する唯一の経路なので許可した。`run list/view` は docs/dev-environment.md が実レビューで必要とする形として挙げているため許可した。拒否の終了コードは旧 PR と同じ 6 にせず、最終的には review 許可外専用の 7 とした（main では 6 が `dev issue rewrite` に割り当て済みで、qa の引数誤り 2 とも分ける）。
4. 足りなかった情報・検証手段: review 名義の正当な呼び出しの全網羅リストは無い。リポジトリ内の `agent-gh review` 出現箇所と `docs/dev-environment.md` のレビュー担当の節を洗って許可集合を決めた。`gh api` の pflag の束ね書きは実機仕様として個別に再検証せず、旧 PR のレビューで確かめられた解釈を引き継ぎ、偽 gh への argv で検査した。`docs/dev-environment.md` の読み取り系 git の列挙に `git blame` が無い一方 `.agents/skills/review-pr` にはある既知の齟齬は、外部の実設定をこちらから確かめられないため残した。
5. 改善案: `scripts/tests/agent-gh.test.sh` は fake gh/git で公開 CLI を検査する大きな結合テストになっている。許可リストの unit 的な表（許可形と拒否形）を小さなテストに分けると、今回のような大量ケースの失敗箇所を速く読める。`docs/dev-environment.md` の確認記録は歴史記録と現在の設定説明が同じ節にあり、ラッパー変更時にどこを更新するか迷う。現在の設定・確認手順・過去の記録を分けるとよい。

検証:
- red: `bash scripts/tests/agent-gh.test.sh`（実装前）は終了コード 1。`review_mints_token` が GH_TOKEN 経由であること、許可外 git/gh が終了コード 2 にならないこと、fnox/gh/git が呼ばれることを確認（出力 `/tmp/agent-gh-red.log`）。
- 実機の read-only API: `scripts/agent-gh review api /installation/repositories --jq '.total_count'` → 終了コード 0・出力 `1`（stderr なし）。

使ったスキル: `.agents/skills/implement-issue`、`grilling`、`tdd`

## 失敗の筋（最終）

- 失敗の筋: 許可外の gh サブコマンド（`pr checkout`・`repo clone`・`auth`・`release`・`run download/rerun/cancel/delete/watch` など）が review 名義のトークンで実行され、GitHub や worktree が変更できる
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `review_deny` 系が終了コード 7・案内出力・fnox/gh/git 未呼出を確かめる
- 失敗の筋: `agent-gh review git` の読み取り形に見える呼び出しが、`--output`・`git grep -O`・`--no-index`・`-c alias` を通して書き込み・任意実行・リポジトリ外の読み取りに届く
  確かめ方: 同テストの `review_git_*` が `git show/log/diff/grep/blame` を含む git 全形の拒否を確かめる
- 失敗の筋: `gh api` が `-X PATCH`・`-F`・`--input`・短いオプションの束ね書きを通し、GET に見せかけた変更やファイル送信ができる
  確かめ方: 同テストの `review_api_*` 拒否系と GET 許可系
- 失敗の筋: 許可した `--jq` や継承した認証環境変数を通して review トークンが漏れる、または review の操作が別名義で通る
  確かめ方: 同テストの `expect_review_auth`・`review_inherited_env` が gh の環境にトークン値と認証変数が無いこと、fake gh の起動時点で hosts.yml の mode が 600 であること、hosts.yml にだけ review トークンがあることを確かめる
- 失敗の筋: 許可した閲覧系に `--web` / `-w` を付けると gh がブラウザー起動の外部プログラムを呼び、読み取り境界を越える
  確かめ方: 同テストの `review_*_web*` 拒否系が、issue view・pr view/diff/checks・run view の `--web`・`-w`・束ね書きを終了コード 7・fnox/gh/git 未呼出で止めることを確かめる。`run list` の `-w` は `--workflow` なので許可ケースで確かめる
- 失敗の筋: `run view --log` / `--log-failed` が未取得のログをホームの cache に書き、レビューの読み取り専用ホームでは表示に失敗する、または一時領域の外へ書く
  確かめ方: 同テストの `expect_review_auth` が `XDG_CACHE_HOME` を一時 `GH_CONFIG_DIR` の下に固定し、空の cache に書けることと終了後に一時ディレクトリごと消えることを確かめる
- 失敗の筋: main の #701（shell 起動時の環境注入対策）との merge で、review 拒否の検査が pr-size ゲート用の fake gh fixture 変更と食い違い、拒否前に fnox/gh が呼ばれる退行を見逃す
  確かめ方: merge 後の `bash scripts/tests/agent-gh.test.sh` を実行し、終了コード 0・`ok` を確かめる

## 実装者メモ（merge main round 1 補足）

1. 詰まった箇所: 手順 6: verify の `deny-check` が `curve25519-dalek 5.0.0` の RUSTSEC-2026-0620 で失敗した。自分の差分は `Cargo.lock` に触れていなかったが、`origin/main` はすでに `5.1.0` へ更新済みだったため、main を merge して解消した。merge は `scripts/agent-gh`・`scripts/tests/agent-gh.test.sh` で conflict し、main の #701 の環境注入対策と fake gh fixture 化を残しつつ、review 制限と認証検査を再適用した。review push の旧試験は仕様変更で不要になったため外した。
2. 追加の退行: main 取り込み後の verify で `scripts/tests/agent-gh-verify-gate.test.sh` の `push_review_role` が失敗した。これは review の git push が verify ゲートまで届く前提のまま残っていたためで、拒否が verify ゲートより前に移った現在の仕様に合わせ、終了コード 7 と `review 名義` の案内を期待する形へ直した。`TMPDIR` を worktree に置くと hk がログを走査し、`/dev/shm` の TMPDIR は sandbox の exec ごとに消えるため、各 verify と同じ shell で作り直す必要があった。

## 実装者メモ（停止: push 名義ゲート）

対象 head: なし（停止。実装の実体を含む最後のコミットは ae75636964368e1a9afb586169967eff3f54730a）

1. 詰まった箇所: 手順 6: `mise run verify` は終了コード 0（`Finished in 265.62s`）で通り、merge commit `ae756369` も `pelway-dev[bot]` 名義で作れたが、最初の実装コミット `627b4ec79f36aae7073caef8b9653f4696393e32` が `author=hatai committer=hatai` のため `scripts/agent-gh dev git push origin HEAD` が名義ゲートで停止した。remote にはまだ `agent/295-review-readonly-rebuild` が無い。続けるには未 push 履歴の作り直し（履歴の書き換え）が要る。
2. 曖昧だった文: 「作業の継続に force push・rebase・履歴の書き換えが必要」（.agents/skills/implement-issue/SKILL.md「止まる条件」）
3. 仮定と解釈: remote に無いブランチでも、履歴の書き換えが必要な時点では自分で判断せず止める、と解釈した。既存コミットを保持したまま新しい corrected branch に切り替える方法も履歴の作り直しに当たるため実行しなかった。
4. 足りなかった情報・検証手段: 停止条件の例外として、未 push のブランチの誤った名義を直してよいかの明示が無い。過去の worklog（issue-836）には push 前の作り直し例があるが、今回は実装コミットの上に merge commit が積み上がっている。
5. 改善案: implement-issue の手順 6 に、最初の push 前に `git log --format='%h %an %cn' origin/main..HEAD` で名義を確認する一段を足す。

使ったスキル: .agents/skills/implement-issue、write-pull-request（本文準備）、grilling、tdd、fix-merge-conflicts

記録時刻: 2026-12-01 21:41 JST

## 実装者メモ（v2 rebuild round 1）

対象 head: 1e4690ea0b623c336600fdc7ab6fd47c374ff6e0

1. 詰まった箇所: 手順 6: 旧ブランチの先端と現在の `origin/main` を直接 diff すると、main の 1 週間分の進行を巻き戻す逆適用が混ざる。このため、旧 merge commit が取り込んだ main（fc7470a5）と旧先端（ae756369）の論理差分だけを patch 化し、現在の main（dcd2a412）へ `--3way` で適用した。`scripts/agent-gh`・`scripts/tests/agent-gh.test.sh`・`docs/dev-environment.md` は conflict し、main 側の QA 読み取り許可・環境衛生・#639/#306 の記録を残しつつ review 制限を再適用した。
2. 曖昧だった文: 「旧ブランチの先端と origin/main の差分（実装と試験と worklog）を、新ブランチにパッチとして適用する（例: `git diff origin/main agent/295-review-readonly-rebuild | git apply`」（再開指示）
3. 仮定と解釈: 例示のコマンドは main が進んでいないときの略式と解釈した。現在の main では逆適用を避けるため、merge 済みだった旧 main を起点にした論理差分を使う。worklog は旧ブランチのコミットに入っていない untracked ファイルなので patch には含まれず、worktree に残る同じファイルを新ブランチで引き継ぐ。
4. 足りなかった情報・検証手段: main の進行で QA ロールに読み取り許可と gh 実行時の環境衛生が増えていた。review の制御を保ちつつ、dev/qa では main 側の `env -u GH_HOST -u GH_ENTERPRISE_TOKEN -u GH_FORCE_TTY GH_PAGER=cat PAGER=cat` を残し、review ではさらに認証変数を外す形にした。
5. 改善案: implement-issue の引き継ぎ手順に「merge 済みブランチを新 main へ載せ直すときは、現在の main と旧先端ではなく、旧先端が取り込んだ main と旧先端の論理差分を使う」を足す。

使ったスキル: .agents/skills/implement-issue、write-pull-request、fix-merge-conflicts

### v2 verify 停止記録（2026-12-08）

実装コミット `741692ee8`（author/committer はどちらも `pelway-dev[bot]`）を作成したが、`TMPDIR=/dev/shm/pelway-verify-295-v2-<pid> mise run verify` が環境起因と見られる Rust ビルドキャッシュの不整合で失敗した。失敗は `target/debug` / `target/check/debug` の `.fingerprint` や `.rmeta` が存在しないという cargo / mbx のエラーで、変更した shell の試験・shellcheck・script-test は通っている。`target` 以下の所有者は `hatai`、権限は `drwxr-xr-x`。verify ゲート無効化 env は使わず、push・PR 作成は行っていない。

### v2 verify 再現確認の停止記録（2026-12-08 夜）

1. 手順: この worktree で `cargo clean` 後、実装を含むツリーで `TMPDIR=/dev/shm/pelway-verify-295-v2-<pid> mise run verify` を実行した。Rust の `cargo test` / `cargo clippy` が `target/debug` / `target/check/debug` の dep-info・`.fingerprint`・`.rmeta`・build script 出力について `No such file or directory` / `extern location ... does not exist` で失敗し、verify は 25.73 秒で終了した（出力 `/tmp/pelway-295-v2-verify-clean.log`）。
2. 切り分け: 実装の 4 ファイル（`docs/dev-environment.md`、`scripts/agent-gh`、`scripts/tests/agent-gh-verify-gate.test.sh`、`scripts/tests/agent-gh.test.sh`）を一時的に `origin/main` の内容へ戻した同じ worktreeで、同じ形の `TMPDIR=/dev/shm/pelway-verify-295-v2-baseline2-<pid> mise run verify` を最初から実行した。最初の baseline 実行はこちらの待機時間切れで途中停止したため判定に使わず、実行し直した 2 回目は終了コード 0、`script-test: 93 tests ok`、`Finished in 839.94s` だった（出力 `/tmp/pelway-295-v2-verify-baseline2.log`）。このため、指示の「変更を退避した同じツリーで再現するか」の確認では再現しなかった。
3. 環境の手がかり: baseline 成功時の mbx ログには、キャッシュ disk の空きが 14.8 GiB で 50.0 GiB の最小値を下回り、shared cache objects / action results を eviction した記録がある。実装側の失敗は mbx / cargo の生成物がビルド中に見つからない形で、低 disk 空きと cache eviction・並行ビルドの影響を疑わせるが、baseline で同じ失敗を再現できなかったため、`PELWAY_AGENT_SKIP_VERIFY_GATE=1` の例外条件には使わない。
4. 復元: baseline 確認に使った退避は stash ではなく、`origin/main` からの一時 checkout だった。確認後に `git checkout HEAD -- docs/dev-environment.md scripts/agent-gh scripts/tests/agent-gh-verify-gate.test.sh scripts/tests/agent-gh.test.sh` で実装コミット `741692ee8` の内容へ戻し、worktree が HEAD と一致することを確かめた。このメモだけが untracked のまま残る。push・Draft PR 作成・レビュー委託は行っていない。

### v2 verify 再実行と Draft PR（2026-12-08 19:34 JST）

1. 開発リードの指示に従い、cargo clean はせず実装込みのツリーで `TMPDIR=/dev/shm/pelway-verify-295-v2-retry-<pid> mise run verify` を再実行した。終了コード 0、`script-test: 93 tests ok`、`Finished in 491.42s`（出力 `/tmp/pelway-295-v2-verify-retry.log`）。直接試験も `bash scripts/tests/agent-gh.test.sh` = 0 / `ok`、`bash scripts/tests/agent-gh-verify-gate.test.sh` = 0 / `ok`、`mise run shellcheck` = 0 / 0 findings。
2. `scripts/agent-gh dev git push origin HEAD` は終了コード 0。push 後の署名付け替えで head は `741692ee8` から `1e4690ea0b623c336600fdc7ab6fd47c374ff6e0` に変わり、remote の `agent/295-review-readonly-v2` と一致した。
3. Draft PR #1073 `https://github.com/hatai/Pelway/pull/1073` を作り、日本語タイトルを PATCH で設定した。author は `app/pelway-dev`、isDraft=true、headRefName は `agent/295-review-readonly-v2`。
4. 開発リードの指示により、このメモはコミットしていない。この PR は `scripts/agent-gh` を変えるため、implement-issue 手順 8 の特別な扱いに従い、実装担当からはレビューを委託せず `waiting-conductor` で終える。

### v2 main 取り込みと push（2026-12-14）

対象 head: 94cb782ddbfadfe752087c1483e1634ef72c09c5（PR #1073 の head。merge commit を含むため署名付け替え無し）

1. 詰まった箇所: 再開時に指定された main `12221c43b260f6660c98b857e2255ca98bfc33b6` を merge で取り込んだあと、作業中に main が `9e24bb907788e6091c2bebaab954fc865a87f79f`（#877）へ進み、同じ `scripts/agent-gh`・`scripts/tests/agent-gh.test.sh` に触れていた。最初の main との conflict 解消後に verify を始めたが、新しい main を入れないと PR が conflict のままになるため中断し、2 回目の merge も行った。2 回目の conflict は help 文 1 箇所だけで、#877 の「今回 push したコミット」の文と resign の fail-closed 化を残し、#295 の review git 全拒否に合わせて名義の文を dev だけにした。
2. 曖昧だった文: 「署名付きで `scripts/agent-gh dev git push origin HEAD:agent/295-review-readonly-v2` する」（再開指示）
3. 仮定と解釈: merge commit は `createCommitOnBranch` で表現できず、今回の push 範囲にも署名済みと署名なしのコミットが混在するため、署名付け替えはできないと解釈した。実際の push は終了コード 0 で、agent-gh-resign は「署名済みと署名なしのコミットが混在しているため、この push は署名なしのままにします」を出した。これは AGENTS.md が説明する merge commit を含む push の既知の制限で、履歴の書き換えをしない指示と両立する範囲では remote head `94cb782ddbfadfe752087c1483e1634ef72c09c5` を確かめることを優先した。
4. 検証: `TMPDIR=/dev/shm/pelway-verify-295-merge2-<suffix> mise run verify` は終了コード 0、`script-test: 102 tests ok`、`Finished in 502.94s`（出力 `/tmp/pelway-295-merge2-verify.log`）。直接試験は `bash scripts/tests/agent-gh.test.sh` = 0 / `ok`、`bash scripts/tests/agent-gh-verify-gate.test.sh` = 0 / `ok`、`mise run shellcheck` = 0 / `139 files checked ... 0 findings`。実機確認は `scripts/agent-gh review api /rate_limit --jq .rate.limit` = 0 / `5000`、`scripts/agent-gh review git status` = 7 / `review 名義`。`mise run pr-size` = 0 / `+184 / -79`。
5. 改善案: main が高速で進むときは、merge を始める前だけでなく verify の直前にも `origin/main` の SHA を確認し、進んでいたら verify 前に切り分けるとよい。merge commit を含む push の署名扱いは、指示文で「署名付き」が既知の制限に当たるのかどうか分かりにくいため、implement-issue の詳細に merge commit 例外の言い回し例を足すとよい。

使ったスキル: .agents/skills/implement-issue、write-pull-request、fix-merge-conflicts

## 失敗の筋の見直し（round 2）

- 追加: 許可した閲覧系（`issue view`・`pr view`・`pr diff`・`pr checks`・`run view`）に `--web` / `-w` を付けると、読み取りのはずの gh がブラウザー起動の外部プログラムを呼ぶ。`run list` の `-w` は `--workflow` であり同じ文字でも意味が違うため、サブコマンドごとの引数許可リストで確かめる。
- 追加: `run view --log` / `--log-failed` は未取得のログの ZIP を gh の cache に保存する。cache 先がホームのままだと、読み取り専用ホームのレビュー環境でログを表示できず、一時領域の外へ書く。
- 追加: hosts.yml の内容だけを確かめる試験では mode 0600 の退行を見逃し、実 git を使う push 形の拒否試験では git の未呼び出しを観測できない。`git grep`・`git blame` の拒否ケースも不足していた。
- 変化なし: `api` の GET 限定、review 名義の git 全拒否、許可外 gh サブコマンドの拒否、継承した認証環境変数の除去は round 1 の筋を引き続き確かめる。

## 実装者メモ（round 2）

対象 head: 8a9a5a61ccf2d3e6f30f354790c64d6c42df1c7d

1. 詰まった箇所: 手順 6: 最初の verify は mbx/cargo が `target/debug`・`target/check/debug` の dep-info・`.fingerprint`・`.rmeta`・build script 出力を `No such file or directory` で参照できず 37.15 秒で失敗した。同時刻にはほかの worktree の verify が動いており、mbx は target 整理を報告していた。再試行は Rust の検査を通り抜けたが、`review_push_denied` が guidance の pin で失敗した。原因は browser 起動の拒否を足すときに `git は使えません` の句を書き換えたことで、句を残して browser 拒否を別文に分けた。修正後の `bash scripts/tests/agent-gh.test.sh` は終了コード 0・`ok`。最終の `TMPDIR=/dev/shm/pelway-verify-295-round2-final-<pid> mise run verify` は終了コード 0・`script-test: 102 tests ok`・`Finished in 585.79s`（出力 `/tmp/pelway-295-round2-verify-final.log`）。
2. 曖昧だった文: 「review-pr スキルが実際に使う読み取り系（`gh api`, `gh pr diff/view/checks`, `git show/diff/log/grep` 等）に限定される」（Issue #295「受け入れ条件」）
3. 仮定と解釈: 同じ `-w` でも `run list` では `--workflow`、issue/pr/run view では `--web` なので、共通の禁止リストではなくサブコマンドごとの正の許可リストにした。`--web=false` のような無効化形もレビュー境界では必要ないため許可しない。`run view --log` の cache は読み取り結果の再現にだけ使う一時データと解釈し、認証設定と同じ一時ディレクトリの下に閉じ込めた。
4. 足りなかった情報・検証手段: gh の `--help` にはログ cache の場所が出ず、go-gh の `CacheDir()` が `XDG_CACHE_HOME/gh` を優先することをソースで確かめた。fake gh は ZIP 展開を再現しないため、fixture では cache パスと書き込み可否を確かめ、実機では `scripts/agent-gh review run view 49514129118 --log` が終了コード 0 で返ることを確かめた。
5. 改善案: `scripts/agent-gh` の review 引数許可リストは gh のフラグ変更に追従する必要がある。`docs/agents/implement-issue-details.md` か `docs/dev-environment.md` に、gh を上げるときは許可対象サブコマンドの `--help` と既知の危険フラグ（browser 起動・端末制御・ファイル入力）を突き合わせる確認手順を足すとよい。

使ったスキル: .agents/skills/implement-issue、write-pull-request、.agents/skills/diagnosing-bugs（verify 失敗の切り分け）

## 失敗の筋（round 3 の最終）

- 追加: 長いオプション名を CSV 全体への部分列で照合すると、`--jq,json`・`--interval,jq`・`--required,watch` のように区切りを含む未知の長名が、隣接した許可要素をまたいで受理される。gh はその長名を未知として拒否するが、ラッパーは先に review トークンを発行する。
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `review_*comma_*` 拒否試験で、issue view・pr view/diff/checks・run list/view の区切りを含む未知の長名が終了コード 7・fnox/gh/git 未呼出で止まることを確かめる
- 変化なし: round 2 までの筋（許可外 gh・review 名義の git・GET 以外の api・persistent flag の読み違い・認証情報の漏えい・ブラウザー起動・run ログ cache・merge での検査の食い違い）は、この round でも同じ試験で確かめる。

## 実装者メモ（round 3）

対象 head: 20f0e50c53d77dcca871f9d9ae127115ba0c7ad6

1. 詰まった箇所: scripts/agent-gh:682: `jq` と `json` が CSV で隣接していると、入力の `jq,json` がその並びに一致し、未知の長名でもトークン発行前の検査を通った。公開界面の fake fnox/gh/git で観測する拒否試験を先に足すと 7 件とも終了コード 0 になり、完全一致化後は 0 / `ok` になった。
2. 曖昧だった文: 「2 回目以降のラウンドサマリーの `<R>` は、PR の未編集のラウンドサマリー履歴に残る最大 `<R>` から続ける。」（.agents/skills/implement-issue/SKILL.md「9. レビュー結果を処理する」）
3. 仮定と解釈: この PR では前の実装スレッドが round 1・2 のラウンドサマリーを残していないため、履歴だけでは `<R>` を再構成できない。開発リードの 2026-12-15 の指示（「次の head は round 3。round 1・2 の指摘への応答コメントも今回はラウンドサマリーに含める」）を、この PR だけに適用する補正と解釈し、GitHub のレビュー記録に基づいて round 1・2 のサマリーを遅れて残す。サマリーの番号は処理したレビューの round に合わせ、新しい head は round 3 のレビュー対象とする。
4. 足りなかった情報・検証手段: 許可リストの helper に直接の単体試験は無く、入力が CSV の区切りをまたぐ敵対形も無かった。pflag の長名検索は完全一致なので、ラッパー側も要素ごとの完全一致でよいことをレビュー本文の参照先と実装で確かめた。
5. 改善案: `scripts/tests/agent-gh.test.sh` の許可リスト試験に、区切りを含む未知の長名を各閲覧系で試す決まりを残す。今後フラグを足すときも、隣接する許可要素を連結した入力を拒否試験に足す。

使ったスキル: .agents/skills/implement-issue、tdd（seam: `scripts/agent-gh` の CLI を fake fnox/gh/git で観測）

## 失敗の筋の見直し（round 4）

- 追加: main の再署名条件の説明と、この PR の review 名義の git 全拒否・dev 名義限定が同じ help 文で衝突すると、片側だけを残す解消で運用境界の説明が実装とずれる。解消後の help が両方を保持することと、merge 後の `scripts/tests/agent-gh.test.sh` / `scripts/tests/agent-gh-verify-gate.test.sh` / `mise run verify` で確かめる。
- 変化なし: round 3 までの筋（許可外の gh、review 名義の git、GET 以外の api、persistent flag の読み違い、認証情報の漏えい、ブラウザー起動、run ログ cache、CSV の区切りを含む未知の長名）は、main を取り込んだ後でも同じ試験で確かめる。

## 実装者メモ（round 4）

対象 head: e51259d46c8de7f575cad33b47be91de40c3cde6

1. 詰まった箇所: 手順 9（修正依頼）: main の #1074 側が `scripts/agent-gh` の help で再署名を止める条件を厳しく書き、この PR が同じ箇所で review 名義の git を使えない説明と名義ゲートの dev 限定に変えていたため、help の 3 行が 1 つの conflict になった。解消は、トークンの受け渡しの行はこの PR（review の git を使わない説明）、再署名の行は main（`PELWAY_AGENT_SKIP_RESIGN=1` の条件）、名義ゲートの行はこの PR（dev の App だけ）を残す形にした。main の再署名失敗時の案内は自動 merge で取り込み、落とした変更はない。
2. 曖昧だった文: 「競合の解消で中身を変えたところは、ラウンドサマリーと作業ログに書く」「新しい head は round 4」（開発リードの衝突解消指示）
3. 仮定と解釈: round 3 の Codex・Claude の approve は衝突解消の指示が来る前に投稿済みだが、このスレッドではまだラウンドサマリーを残していなかった。round 3 の結果の処理と衝突解消を同じ応答に入れ、round 3 のサマリーに競合解消の内容を書く。このため衝突解消後の head は round 4 のレビュー対象とし、round 3 の approve と QA pass（コメント 7736442798）は新しい head には使わない。選ばなかった解釈: 衝突解消だけを `review: none` の round 4 サマリーにし、round 3 の approve をサマリーなしのまま残す。
4. 足りなかった情報・検証手段: 詳細文書が参照する `pr-digest` はこの worktree では実行できず（`scripts/` にも PATH にも無い）、実状態の照合は `pr view` と `.agents/skills/implement-issue/required-checks` で行った。また、main の #1195 で `bun` が stable 1.4.5 に変わったあとの `client:verify` は、`bun run lint` が `node scripts/canary-bun.ts lint` を再帰的に出して `E2BIG` を表示しながらも終了コード 0 で `bun check` へ進む。今回の `mise run verify` は終了コード 0 だが、この lint が有効に実行されたとは読めない。これは main 側の既存のずれで、この PR の競合解消では直さなかった。
5. 改善案: `docs/agents/implement-issue-details.md` の `pr-digest` 参照を実在する道具へ合わせる。`bun` の stable 版と canary の `bun lint` の関係は、別 Issue で調べて lint が実際に効く形に直す。

使ったスキル: .agents/skills/implement-issue、fix-merge-conflicts

## 失敗の筋の見直し（round 5）

- 追加: main の workflow_dispatch 許可の説明と、この PR の review 名義の gh 許可集合の説明が同じ help 文の連続した行で衝突すると、片側だけを残す解消で dev 側の許可条件または review 側の拒否条件の説明が実装とずれる。解消後の help が両方を保持し、main の dispatch 判定・試験とこの PR の review 拒否試験が `bash scripts/tests/agent-gh.test.sh` / `mise run verify` で通ることを確かめる。
- 変化なし: round 4 までの筋（許可外の gh、review 名義の git、GET 以外の api、persistent flag の読み違い、認証情報の漏えい、ブラウザー起動、run ログ cache、CSV の区切りを含む未知の長名、help 文の競合解消の食い違い）は、main を取り込んだ後でも同じ試験で確かめる。

## 実装者メモ（round 5）

対象 head: f1048128d474d6d457c4611da986d537a6e5ebb7

1. 詰まった箇所: 手順 9（修正依頼）: main の #1197 が `scripts/agent-gh` の dev gh 許可リストに `pullfrog.yml` の workflow_dispatch を `ref=main` に限って許す条件と試験を足し、この PR が同じ help の直後の行で review 名義の gh 許可集合とブラウザー起動拒否を説明していたため、help の 2 行が 1 つの conflict になった。解消は、dev の説明は main の workflow_dispatch の条件を残し、review の説明はこの PR の許可集合と `--web` / `-w` 拒否を残す形にした。main の dispatch 判定と試験、#891 を含む client 側の変更は自動 merge で取り込み、落とした変更はない。`bash scripts/tests/agent-gh.test.sh` は解消後に終了コード 0・`ok`。
2. 曖昧だった文: 「直した箇所は報告に書く」「セキュリティの must-fix に当たる事情があれば直さずに止まって報告する」（開発リードの衝突解消指示）
3. 仮定と解釈: round 4 の Codex・Claude はどちらも approve で must-fix は無く、QA pass（コメント 7743806533）も同じ head `2421b851f67394513e12548d08fe895fbefb5290` を指す。したがって「セキュリティの must-fix に当たる事情」には当たらないと解釈して競合解消を進めた。ただし競合解消は変更なので、round 4 の approve と QA pass は round 5 の head には使わない。Codex の最初の round 4 委託 7737475195 は投稿の無い failed で、ラウンドサマリーでは投稿がちょうど 1 件ある再委託 run 7737714094 を使う。Claude の round 4 の nit（`pr-digest` の実在パス）は、レビュー本文がこの PR での修正は不要と判断したため直さず、改善案として残す。
4. 足りなかった情報・検証手段: round 4 と同じく、`client:verify` の `bun run lint` は `node scripts/canary-bun.ts lint` の再帰出力のあと `E2BIG` を表示しながら終了コード 0 で `bun check` へ進んだ。`✓ No type errors in 58 files across 3 projects` は確認できたが、lint が有効に実行されたとは読めない。これは main 側の既存のずれで、この PR の競合解消では直さなかった。最終の `TMPDIR=/dev/shm/pelway-verify-295-round5-1313162 mise run verify` は終了コード 0・`script-test: 104 tests ok`・`Finished in 611.65s`（出力 `/tmp/pelway-295-round5-verify.log`）。
5. 改善案: dev・review・qa の独立した許可条件を同じ help の連続した段落に並べると、別々の PR が同じ conflict に当たりやすい。help を役割ごとの節に分けるか、許可条件の正本を生成元に寄せると、文章だけの競合を減らせる。`bun` stable と canary の lint 経路は round 4 の改善案どおり別 Issue で直す。

使ったスキル: .agents/skills/implement-issue、fix-merge-conflicts
