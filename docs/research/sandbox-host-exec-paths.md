# sandbox の中から書けるファイルがホストの権限で動くか（worktree の pitchfork 定義・ツールの置き場）

Issue #570 の調査報告（skill `investigate-bug`）。対象の版は main `a4d30423`、pitchfork は 2.33.1（`mise.toml` で固定。ソースは jdx/pitchfork のタグ `v2.33.1` を GitHub API で読んだ）。実測はすべて実装担当の sandbox の中から行った（下の「再現」）。

## 結論

経路はある。

- (a) pitchfork の supervisor は worktree の `pitchfork.toml` を **条件付きで読む**。supervisor の起動時のカレントディレクトリがプロジェクト内（本体 checkout か worktree）のときだけ全 worktree の定義を読み、cron 付きの daemon をホストの権限で起動する。login 時の起動（systemd の `supervisor run --boot`）はユーザーユニットに `WorkingDirectory=` が無いためカレントディレクトリが `$HOME` になり、読まない（supervisor のログで確認）。
- (b) ホストの `mise run agent-watch-install` は sandbox 書き込み可の `~/.cargo`・`~/.rustup`・`~/.local/share/mise` を **使う**。実行するファイル、読む設定、コマンドを探す PATH の順序の 3 つとも、sandbox の中のエージェントが書ける場所にあり、経路は無条件に開いている。
- (c) (a)(b) の外に、supervisor の PATH が `~/.local/share/mise/shims` を linuxbrew・`/usr/bin` より前に置いている（実測はしていない）。

塞ぐための Issue は #976（(b) と (c)）と #977（(a) の文書と手順）。

## 報告の読み取り

- 期待: 実装担当などの sandbox（`scripts/agent-sandbox/sandbox-shell`）の中から書けるファイルが、ホストの権限で実行される経路が無いこと。
- 実際: 経路があった（上の「結論」）。
- 対象: hatai の開発機（WSL2）の pitchfork の supervisor、mise・cargo のツールチェーン、実装担当の sandbox。
- 場所: pitchfork 2.33.1 の supervisor（`src/pitchfork_toml.rs`、`src/supervisor/watchers.rs`）、`mise run agent-watch-install`（`mise.toml`）、`~/.cargo`・`~/.rustup`・`~/.local/share/mise`。
- 版: Pelway main `a4d30423`、pitchfork 2.33.1、mise 2026.11.14、rust のツールチェーン 1.99.1、mbx 1.29.2。
- 時刻: 実測は 2026-12-02 15:52〜15:57 JST。supervisor のログは 2026-11-09〜2026-12-01 分を読んだ。
- 頻度: (a) は supervisor の起動時のカレントディレクトリがプロジェクト内なら毎回（ログで 4,170 回）。(b) は `mise run agent-watch-install` を実行するたびに毎回。
- 回帰か: いいえ（不具合ではなく、PR #561 のレビューで「PR 外・未確認」として挙がった経路の調査）。
- 最後に動いた版: 該当なし。
- 重さ: 重い。sandbox の中のエージェントがホストの権限でコードを動かせる。ホストの権限で動いたコードは sandbox が隠している秘密（`~/.ssh`、fnox の設定、GitHub の gh の設定など）も読める。データ損失は起きていない。回避策は「ホストで `mise run` を実行しない」「supervisor をプロジェクト内から起こさない」という運用だけで、開発を進めれば使う操作なので回避策と呼べない。

## 症状

sandbox の中のエージェントが `~/.cargo`・`~/.rustup`・`~/.local/share/mise`・worktree に置いたファイルが、ホストの権限で動くプロセス（`mise run agent-watch-install`、pitchfork の supervisor）から実行・読み込みされる。

## 修正済みか

該当なし。PR #561 の round 4・5 のレビューが (a)(b) を「PR 外・未確認」として挙げ、Issue #570 で調査することになった。同じ症状の過去の調査は `docs/worklogs/bugs/` に無い。

## 再現

(b) の実測。`strace` がこの環境に無いため、ptrace と seccomp（`SECCOMP_RET_TRACE`）で `execve`・`execveat` と open・stat・access・readlink 系の syscall を記録する小さなトレーサー（C で約 250 行。子孫の fork・clone をすべて追い、パスが 3 ディレクトリの下のときだけ記録する）を使った。3 ディレクトリは sandbox の中でもホストと同じ実体の bind なので、読まれるファイルはホストと同じである。ホストでの再現は `strace -f -e trace=execve,openat -o /tmp/agent-watch-install.strace mise run agent-watch-install` を本体 checkout で実行し、出力から 3 ディレクトリのパスを `grep` で取り出す。

1. `traceopen … -- mise run agent-watch-install`（カレントディレクトリは main と同じ `mise.toml` の worktree）。cargo は `~/.local/.crates.toml` を開く時点で `Read-only file system` で止まる（`~/.local` は sandbox では読み取り専用）。そこまでの記録が 2,641 行。
2. ビルド段階も見るため、同じ mise の環境で `mise exec -- cargo install --path crates/pelway-agent-watch --locked --root /tmp/<一時ディレクトリ> --force` を記録した（54 秒、33,505 行）。タスクとの違いは `--root` の指定先だけである。

(a) の実測（worktree に試しの定義を置く）は Issue #570 の未決事項のまま行っていない。ソースの参照と、すでに残っていた supervisor のログで判定した。

## 根本原因

### (a) pitchfork 2.33.1 の supervisor と worktree の pitchfork.toml

読む条件は `src/pitchfork_toml.rs:1234-1296` の `all_merged_all_namespaces_from_blocking(start_dir)` にある。

- `:1237-1259`: グローバル設定の `[namespaces]` それぞれの `dir` に対して `all_merged_from(&entry.dir)` を読む。ホストでは本体 checkout `/home/hatai/repos/hatai/Pelway` の `pitchfork.toml`。
- `:1270-1293`: `settings().general.worktree`（既定 true。`src/settings.rs:300-314`）かつ `find_project_root(start_dir)`（`:649-661`。カレントディレクトリから `.git` か `.jj` を持つ直近の祖先）が見つかるとき、`discover_worktrees`（`src/proxy/worktree.rs:185-234`。本体 checkout では `git worktree list --porcelain`。worktree の中からでも全 worktree を返す）で全 worktree を列挙し、それぞれの `all_merged_from(&wt.path)` の daemons を追加する。コメント（`:1261-1264`）に "so daemons defined in a worktree are visible to supervisor background tasks (cron registration, boot_start, file watch)" とある。
- daemon の ID の名前空間は設定ファイルの親ディレクトリ名（`:572-597`）。worktree は `t3-<id>` なので `t3-<id>/agent-worktree-prune` になり、本体の `Pelway/...` と重ならない。ログの ID と一致する。

読んだ定義の使い方は次の 2 つ。

- cron: `src/supervisor/watchers.rs:757-769` が `supervisor.cron_check_interval`（既定 10 秒。`src/settings.rs:1322`）ごとに `check_cron_schedules`（`:849-1029`）を呼ぶ。`:781-846` の `register_config_cron_daemons` が `all_merged_all_namespaces()` にあって state に無い cron 付き daemon を登録し、期限が来ると `run_options_from_config`（`src/supervisor/state.rs:336-374`）→ `to_run_options`（`src/pitchfork_toml.rs:2611-2623`。カレントディレクトリは定義のディレクトリ）で起動する。
- boot_start: `src/supervisor/autostop.rs:257-336` の `start_boot_daemons` が同じく `all_merged_all_namespaces()` の `boot_start` の daemon を起動する。呼ばれるのは `--boot` のときだけ（`src/supervisor/mod.rs:766-775`）。

`start_dir` は `env::CWD`（プロセスのカレントディレクトリ。`src/env.rs:16`）。`pitchfork supervisor start` は `start_in_background`（`src/supervisor/mod.rs:363-419`）で `pitchfork supervisor run` をカレントディレクトリを変えずに起動する。supervisor が動いていないときの CLI 接続も、`settings.supervisor.auto_start`（既定 true。`src/settings.rs:782`）なら同じく起動する（`src/ipc/client.rs:54-56` → `src/supervisor/mod.rs:186-202`）。つまり本体 checkout や worktree で `pitchfork start`・`pitchfork supervisor start` をすると、その supervisor は動いている間ずっと worktree の定義を読む。

ホストの状態とログ:

- `~/.config/systemd/user/pitchfork.service` に `WorkingDirectory=` が無い（`ExecStart=/home/hatai/.local/share/mise/installs/pitchfork/2.33.1/pitchfork supervisor run --boot`）。`WorkingDirectory=` が無いときのカレントディレクトリは、ユーザーインスタンスではユーザーのホームディレクトリになる（`systemd.exec(5)` の `WorkingDirectory=`）。`$HOME` に `.git` は無い。
- `~/.config/pitchfork/config.toml` は `[namespaces.pelway] dir = "/home/hatai/repos/hatai/Pelway"`。
- `~/.local/state/pitchfork/logs/pitchfork/pitchfork.log`:
  - `cron: triggering daemon t3-*/agent-worktree-prune (retrigger: Finish)` が 4,170 行。最後は `2026-11-21 12:00:13`。
  - `registered config-only cron daemon t3-*/agent-worktree-prune into state` は 2026-11-19 に 136 行、11-20 に 80 行、11-21 に 67 行。`2026-11-21 12:55:41` 以降は 0 行。
  - `Boot start mode enabled` のある起動（2026-11-21 12:55:41 から 2026-12-01 09:31:56 まで 7 回。すべて `--boot`）のうち、最初の 1 回は `No daemons configured with boot_start = true`、あとの 6 回は `Found 1 daemon(s) to start at boot` で `Starting boot daemon: Pelway/agent-watch` の 1 つだけ。`t3-*/agent-watch` はログに無い。
  - 現在の worktree は `git worktree list` で 264。`~/.local/state/pitchfork/state.toml` に worktree の daemon は無い。
- 調査時（2026-12-02）に動いていた supervisor（`pitchfork supervisor run --boot`、pid 395）の `/proc/395/cwd` は sandbox から読めなかった（`Permission denied`）。カレントディレクトリが `$HOME` であることは、systemd の既定と上のログからの推定。

判定: 経路は「supervisor の起動時のカレントディレクトリがプロジェクト内」のときに開く。調査時に動いていた login 時の supervisor（pid 395）には当たらない。開くのは、supervisor が止まっている間に本体 checkout や worktree で `pitchfork start`・`pitchfork supervisor start` をしたときである。

### (b) ホストの mise run agent-watch-install と sandbox 書き込み可のツールの置き場

`sandbox-shell` が書き込み可で渡すディレクトリ（`scripts/agent-sandbox/sandbox-shell:123-128` の `tool_dirs`、`:139-143` の bind）のうち、`mise run agent-watch-install` が実行・読み込みしたものは次のとおり。

実行したファイル（`execve` が成功し、`/proc/<pid>/exe` が指した先）:

| ファイル | run 1（`mise run`） | run 2（ビルドまで） |
|---|---|---|
| `~/.local/share/mise/command-wrappers/bin/cargo`（`/usr/bin/mise` への symlink） | 1 | 1 |
| `~/.local/share/mise/installs/mr-boxington/1.29.2/mbx` | 4 | 31 |
| `~/.cargo/bin/cargo` → `~/.cargo/bin/rustup` | 3 | 1 |
| `~/.cargo/bin/rustup` | 2 | 2 |
| `~/.rustup/toolchains/1.99.1-x86_64-unknown-linux-gnu/bin/cargo` | 3 | 1 |
| `~/.rustup/toolchains/1.99.1-x86_64-unknown-linux-gnu/bin/rustc` | 2 | 34 |
| `~/.rustup/toolchains/1.99.1-x86_64-unknown-linux-gnu/lib/rustlib/x86_64-unknown-linux-gnu/bin/rust-lld` | 0 | 9 |
| `~/.rustup/toolchains/1.99.1-x86_64-unknown-linux-gnu/lib/rustlib/x86_64-unknown-linux-gnu/bin/gcc-ld/ld.lld` | 0 | 9 |

コマンドを名前で探して見つからなかった `execve`（その場所に実行ファイルを置けば、本物より先に実行される）:

| 名前 | run 1 | run 2 | 本物の前に探した場所 |
|---|---|---|---|
| `git` | 286 | 264 | `~/.cargo/bin/git`、`~/.local/share/mise/command-wrappers/bin/git`、`~/.local/share/mise/installs/<tool>/<version>/…/git`（あわせて 22 ディレクトリ）。本物は linuxbrew |
| `cc` | 0 | 216 | `~/.rustup/toolchains/1.99.1-*/lib/rustlib/x86_64-unknown-linux-gnu/bin/{cc,self-contained/cc}`、`~/.cargo/bin/cc`、`~/.local/share/mise/{command-wrappers,installs/*}/cc`（あわせて 24 ディレクトリ）。本物は `/usr/bin/cc` |
| `sh` | 23 | 0 | `~/.local/share/mise/command-wrappers/bin/sh`、`~/.cargo/bin/sh`、`~/.local/share/mise/installs/<tool>/<version>/…/sh`（あわせて 23 ディレクトリ）。本物は `/usr/bin/sh` |

探す順序から復元したタスクの PATH は、`~/.local/share/mise/command-wrappers/bin` → `~/.cargo/bin` → `~/.local/share/mise/installs/{mr-boxington,hk,fnox,pitchfork,typos,jactionlint,yq,octocov,socat,cargo-llvm-cov,cargo-deny,age,pnpm,node,bun,shellcheck,cargo-mutants,cargo-nextest,poetry,python}/…` → `~/.local/share/mise/shims` → linuxbrew → … → `/usr/bin` である。先頭から shims までが sandbox 書き込み可。

読んだ設定とソース:

| パス | 読んだプロセス | 備考 |
|---|---|---|
| `~/.cargo/config`、`~/.cargo/config.toml` | cargo、mbx | 今は無い。置けば読む（`build.rustc-wrapper` などの設定として） |
| `~/.rustup/settings.toml` | rustup、cargo | あり |
| `~/.rustup/toolchains/1.99.1-*/lib/rustlib/multirust-config.toml` | rustup | あり |
| `~/.local/share/mise/installs/.mise-installs.toml`、`installs/*/.mise.backend.toml`、`installs/rust/*` の symlink、`plugins/poetry/mise.plugin.toml` | mise | あり |
| `~/.cargo/registry/src/**`（run 2 で 942 ファイル。rustc のカレントディレクトリは `registry/src/<index>/<crate>`） | rustc | 依存クレートのソース |
| `~/.cargo/registry/index/**`、`~/.cargo/.package-cache`（`O_RDWR\|O_CREAT`）、`~/.cargo/.global-cache` | cargo | run 2 で書き込みもした |

根本原因は、`sandbox-shell` がツールの置き場を「キャッシュ」として丸ごと書き込み可にしていること（`scripts/agent-sandbox/sandbox-shell:123-128`。`docs/dev-environment.md`「bwrap が作る名前空間の要点」）。その中に、ホストがそのまま実行するファイル（ツールチェーン、rustup の proxy、mbx、mise の command-wrapper）、ホストが読む設定（`~/.cargo/config.toml`、`~/.rustup/settings.toml`）、PATH の先頭に来るディレクトリが含まれる。共有 git dir には `config`・`hooks/` に読み取り専用を重ねている（`:97-104`）が、ツールの置き場には同じ扱いが無い。`~/.cache/mbx` を「ハードリンクキャッシュ経由の書き換え経路として意図的に含めない」（`docs/dev-environment.md`）と決めたのと同じ問題が、ツールの置き場でも起きている。

### (c) 追加で見つけた経路: supervisor の PATH

`docs/dev-environment.md`「pitchfork について」の手順 3 で作る drop-in（`~/.config/systemd/user/pitchfork.service.d/path.conf`）は `PATH=/home/hatai/.local/bin:/home/hatai/.local/share/mise/shims:/home/linuxbrew/.linuxbrew/bin:/usr/local/bin:/usr/bin:/bin`。`~/.local/share/mise/shims` は sandbox から書ける（`test -w` で確認。283 項目。`fnox`・`hk`・`pitchfork` は `/usr/bin/mise` への symlink で、`bash`・`git`・`mise` は今は無い）。`pitchfork.toml` の `agent-worktree-prune` は `mise exec -- bash scripts/agent-worktree-prune --auto` で `mise` と `bash` を名前で起動し、`mise exec` は子に (b) と同じ PATH を渡す。agent-watch が秘密を読むために呼ぶ `fnox` も `shims/fnox` が先に見つかる。実測はしていない（試しのファイルを置く必要があるため）。

## 修正案

- (b)(c): Issue #976。sandbox の中から書ける場所を、ホストが実行・読み込みするものと分ける。方式は hatai が選ぶ（読み取り専用の重ねマウント、またはホストと sandbox でツールの置き場を分ける）。最小の修正は、`sandbox-shell` で上の表のパスに `--ro-bind` を重ねること（共有 git dir の `config`・`hooks/` と同じ型）。ただし `~/.cargo/registry/src` などキャッシュは書き込み可に残るため、どこまでを読み取り専用にするかは #976 の未決事項で決める。
- (a): Issue #977。文書を pitchfork 2.33.1 の実装とログに合わせて直し、プロジェクト内から supervisor を起こさない手順と、hatai がホストで行う設定を置く。
- bwrap をやめて VM 型の sandbox に変えればこのクラスの経路が消える（`docs/research/microsandbox.md`、Issue #836）。この報告では触れるだけにする。

## 未解決の問い

- (a) の supervisor のカレントディレクトリ `$HOME` の直接確認（ホストで `readlink /proc/<pid>/cwd`）。
- (a) の実測（worktree に試しの定義を置く）は Issue #570 の未決事項のまま。ログが代わりの証拠。
- (c) の実測。
- `~/.cargo/registry/src` の改ざんを cargo が検知するか。未確認。
- `~/.local/state/mise`・`~/.cache/mise`・`~/.cache/pkl`・`~/.pkl`・`~/.npm`・`~/.cache/fnox`（`sandbox-shell:125-127` で書き込み可で渡すほかのキャッシュ）をホストのプロセスが実行・読み込みするか。未確認。
- sandbox の中から `/proc/<ホストの pid>/cwd`・`environ` は読めない（`Permission denied`）が、プロセス一覧とコマンドライン（`pgrep -a`）は見える。`sandbox-shell` の bwrap の引数に `--unshare-pid` が無いため。ホストのプロセスへの signal 等は試していない。
- PR #561 のレビューが挙げた共有 git dir の `commondir`（git の `config` の読み替え）は、Issue #570 の範囲外のため調べていない。
- mbx が `~/.local/share/mise/installs/mr-boxington/1.29.2/mbx` への hardlink を worktree の `target/release/.mbx-build-script-shims/` に作る（`linkat` 7 回）。worktree の `target/` も書けるため新たな経路にはならない。

## 文書とコードの食い違い

`AGENTS.md` の「Code over docs」で報告する。いずれも Issue #977 で直す。

1. `pitchfork.toml:9-10`「worktree の同じ定義も起動を試みられるが、agent-watch 自身が worktree からの起動を終了コード 0 で拒否する」。login 時の supervisor は worktree の定義を読まない（ログに `t3-*/agent-watch` が無く、boot_start の daemon は `Pelway/agent-watch` の 1 つだけ）。
2. `pitchfork.toml:17-18`「supervisor は各 worktree のこの定義も動かすが」。カレントディレクトリがプロジェクト内の supervisor のときだけ。
3. `docs/dev-environment.md`「pitchfork について」の「supervisor は各 worktree の `pitchfork.toml` の cron も動かすが」。同じくカレントディレクトリがプロジェクト内のときだけ。
4. `docs/dev-environment.md`「pitchfork について」の「起動時の supervisor は各 worktree の同じ定義からも agent-watch の起動を試みが、…」と「worktree 側の起動の拒否が 1 行ずつ出て終わっていることも、同じくログで確かめる」。login 時の起動は worktree の定義に対して起動を試みない。ログで確かめられるのは `Found 1 daemon(s) to start at boot` と `Starting boot daemon: Pelway/agent-watch` だけであること。
5. `docs/dev-environment.md`「pitchfork について」の「読むのはユーザーの設定と、その `[namespaces]` に登録されたプロジェクト（とその全 worktree）の `pitchfork.toml` だけ」。「とその全 worktree」はカレントディレクトリがプロジェクト内のときだけ。

## 既定からの離脱

- 離脱した既定: skill `investigate-bug` 手順 4 の止まる条件「原因が脆弱性の疑い」（報告の保存と起票を止め、概要だけをスレッドで報告する）。
- 脆弱性の疑いと判断した理由: 原因は「認証・認可を迂回できる」（sandbox の境界）と「秘密が漏れる」（ホストの権限で動いたコードは sandbox が隠している秘密を読める）につながる。コードか docs に意図した制限として明記されていない（`docs/dev-environment.md`「bwrap が作る名前空間の要点」は書き込み可の一覧を述べるだけで、`~/.cache/mbx` は逆に「書き換え経路として意図的に含めない」とある）。
- 承認した指示: T3 スレッドで hatai が「Issue の受け入れ条件どおり進める」を選んだ（2026-12-02）。Issue #570 の受け入れ条件「経路が見つかったときは、塞ぐための Issue を write-issue の形で立て、その番号を報告書に書く」による（`docs/agents/human-actions.md` の H38）。
- 範囲: この報告書の (a)(b)(c) の測定結果と、Issue #976・#977 の起票。置いたファイルがどう実行されるかの手順は書いていない。

## 使ったスキル

`investigate-bug`、`write-issue`、`write-pull-request`、`security-review`（`investigate-bug` の詳細文書の指示で「1. ファイルごとに危険度を決める」の HIGH の行と「3. 観点の一覧を当てる」の「安全でない既定値」だけを読んだ）。

## 出典

- pitchfork 2.33.1: <https://github.com/jdx/pitchfork/tree/v2.33.1>（`src/pitchfork_toml.rs`、`src/proxy/worktree.rs`、`src/supervisor/watchers.rs`、`src/supervisor/autostop.rs`、`src/supervisor/mod.rs`、`src/supervisor/state.rs`、`src/cli/supervisor/start.rs`、`src/ipc/client.rs`、`src/settings.rs`、`src/env.rs`）
- PR #561 の round 4・5 のレビュー: <https://github.com/hatai/Pelway/pull/561>（(a)(b) を PR 外の所見として挙げた）
- Issue #570、Issue #976、Issue #977
