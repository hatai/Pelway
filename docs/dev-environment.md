# ローカル開発環境の構築と手順

- 対象: Windows 11 + WSL2（Ubuntu 24.04、systemd 有効）上のこのリポジトリ。
- 位置づけ: **開発環境の設定と手順の記録**。製品機能の実装ではない。`crates/dev-smoke` とルートの `Cargo.toml` はビルド・試験の経路確認用スケルトンであり、製品コードではない。
- 上位の設計は [技術仕様 統合版 v0.7 の05章](technical/v0.7/body/05-local-dev.md)（backend に WSL2 内ランタイム、macOS に Apple container を想定した構成案。実行承認前の設計であり、実施報告ではない）。

## ツール構成と採否

ツールのバージョンはすべて `mise.toml` を単一の管理元とする（ここには版番号を複写しない）。

| ツール | 役割 | このリポジトリでの採否 |
|---|---|---|
| [mise](https://mise.jdx.dev) | 言語・ツール・環境変数の管理 | 採用。`mise.toml` がバージョンの単一管理元。グローバル設定（`mise use -g`）は使わない |
| Rust（rustc / cargo / rustfmt / clippy） | 言語とビルド | 採用。`mise.toml` の `rust` 定義で固定し、`components` に rustfmt・clippy 等を明示する。`rust-toolchain.toml` は置かない（バージョン宣言を `mise.toml` に一本化するため） |
| [mr boxington](https://mr-boxington.jdx.dev)（`mbx`） | Cargo ビルドの共有キャッシュ | 採用。`mise.toml` の `wrappers.cargo`（`command = "mbx"`）で cargo をラップし、ローカルでも CI でも常に mbx を通す（`rust` の `mr_boxington = true` も併記してあるが、`wrappers.cargo` が優先する）。ローカルキャッシュのみで、リモートキャッシュは設定しない |
| [hk](https://hk.jdx.dev) | git hook の管理 | 採用。`hk.pkl` に手順を定義し、フックはリポジトリローカルの Git 設定にインストール |
| [typos](https://github.com/crate-ci/typos) | スペルチェッカ | 採用。`hk.pkl` の `Builtins.typos` ステップ（pre-commit と `hk check --all`＝CI で実行）。除外は `typos.toml` に置く |
| [fnox](https://fnox.jdx.dev) | シークレットの管理 | 採用。`fnox.toml` にはシークレットの名前と秘密を含まないテンプレートだけを置く |
| [pitchfork](https://pitchfork.jdx.dev) | ローカル開発用プロセスマネージャー | 採用。`pitchfork.toml` に AI 開発チームの見張り役 `agent-watch` を定義する |
| [cargo-deny](https://embarkstudios.github.io/cargo-deny/) | 依存クレートの脆弱性（RustSec）・ライセンス・重複・取得元の検査 | 採用。ポリシーは `deny.toml` / `deny-warn.toml` に置き、`verify-static`（CI の static ジョブ）で実行 |
| Node・[bun](https://bun.sh) | `client/`（Electron と Octane の画面。ADR 0014）の開発の道具 | 採用。依存の入れ方・整形・lint・型検査・試験は `client/README.md`。`client:verify` タスク（`verify-static`・CI の static ジョブ）で実行 |
| [shellcheck](https://github.com/koalaman/shellcheck) | シェルスクリプトの静的検査 | 採用。`shellcheck` タスク（`verify-static`・CI の static ジョブ）が `scripts/` 以下で 1 行目が `#!` で始まり `bash` か `sh` を含むファイル全部を検査する。demo-check 一式（`scripts/demo-check/*.sh`）は severity 既定、それ以外は `--severity=warning`（info・style 級は対象外。Issue #265・#621） |
| [yq](https://github.com/mikefarah/yq) | YAML parser | 採用。workflow 配線テストが step object を構造的に確かめるために使う。actions.lock の照合自体は arbitre が担う |

## セットアップ手順（初回）

前提: mise 2026.9.2 以上（`mise.toml` の `min_version` が未満のバージョンを拒否する）。インストールは [公式手順](https://mise.jdx.dev/installing-mise.html) に従う。

`mise trust` のあと `mise bootstrap` を1回実行すれば完了する。`mise bootstrap` の実行内容と順序（mise の run order 仕様）:

| 順 | 処理 | 内容 | 単独実行する場合のコマンド |
|---|---|---|---|
| 1 | system packages | `[bootstrap.packages]` の apt:podman（rootless Podman 一式）。確認プロンプトと sudo のパスワード入力がある | `mise bootstrap packages apply --manager apt` |
| 2 | tools | `[tools]` のツール一式（`mise install` 相当） | `mise install` |
| 3 | `bootstrap` タスク | hk の git hook 導入（`hk install --mise`）と環境の一括確認（`mise run verify`） | `mise exec -- hk install --mise` ／ `mise run verify` |

```bash
cd <このリポジトリ>
mise trust        # 初回のみ。プロジェクト設定の信頼確認（グローバル設定は変更しない）
mise bootstrap    # 上の1〜3を順に実行
```

- `hk install --mise` は `.git/config` に `hook.hk-pre-commit.command`（`test "${HK:-1}" = "0" || mise x -- hk run pre-commit --from-hook`）を書く。pre-commit の実体はこの行で、`mise x` が `hk.pkl` を読む前に動く。コミット時の `mise lock` の一覧や rust の入れ直しの出力は `hk.pkl` ではなく、この `mise x` から出る（`git config --get hook.hk-pre-commit.command` で確かめられる）。
- 導入済みのものはスキップされる（宣言と現在の差分だけを適用）。このため `mise bootstrap` は何度実行してもよく、podman 導入済みの環境では packages 部分で sudo の入力を求められない。
- 各段階は上表のとおり単独のコマンドでも実行できる。
- `mise bootstrap` の tools 部分は `[tools]` に加えてグローバル設定のツールも確認対象にする（mise の通常動作）。

- `mise install` と `mise.lock` の生成は `mise.toml` の `[settings] lockfile = true` でこのプロジェクト自身が指定する（ユーザーのグローバル設定に依存しない）。`mise.lock` と `Cargo.lock` はコミット対象。
- jactionlint 2.x を導入した環境では、arbitre 3.x の初回導入が packslip の pinned signer の不一致で止まることがある。改名は upstream が案内しているため、そのときは `mise packslip forget github.com/jdx/jactionlint` を一度実行してから `mise install --locked` をやり直す。
- rust のツール定義には `components = ["rustfmt", "clippy", "llvm-tools", "rust-analyzer", "rust-src"]` を明示する（`llvm-tools` は CI のカバレッジ計測が必要とする。`rust-analyzer` と `rust-src` は rust-analyzer-mcp の試行（Issue #1121）のためで、`rust-src` が無いと rust-analyzer は標準ライブラリを読めずに誤りの診断を出す。試行で不採用になったときはこの 2 つを外す）。成分名は rustup が `rustup component list --installed` に出す名前で書く。別名（`llvm-tools-preview`）で書くと、mise が導入済みと判定できず、`mise exec` のたびに rust を入れ直して `mise lock` の一覧を出す。成分の存在は `mise run toolchain-check` で検査する。
- エディタ等の非対話プロセスからは `mise exec -- cargo build` の形で実行する（mise の shim またはラッパー経由で cargo が解決される）。

## 環境契約と preflight（env-check）

リポジトリの `.env.schema` は、AI 開発チームが作業を始める前に必要な環境項目を宣言した環境契約である。形式は Varlock の env-spec に合わせ、必須項目には `@required`、条件つきの注入元には `@optional` を付け、値そのものが秘密の項目（`PELWAY_AGENT_TOKEN` のトークン値など）には `@sensitive`、token file や fnox 設定ファイルのパスのように秘密を指すだけで秘密そのものではない項目には `@sensitive=false` を付ける。ファイルの存在や gh ログインのような環境変数以外の要件は、`PELWAY_DEV_FNOX_CONFIG_FILE` や `PELWAY_COLLABORATOR_GH_LOGIN` のような論理項目名で宣言し、コメントの `kind` メタデータで確かめ方を指定する。複数のメタデータは空白で区切った `key:value` のコメントに置く。`PELWAY_DEV_APP_ID` などの fnox の項目と `PELWAY_AGENT_TOKEN` などの env プロバイダの項目は、`scripts/agent-gh` が実際に読む名前で宣言する。

preflight は tier（環境の種類）を自動判定しない。利用者が tier を明示し、agent の tier では role（役割）も指定する。実装は bash で、Varlock の CLI には依存しない。不足があれば `missing: <項目名>` の行だけを出力し、終了コード 1 で止まる。秘密値・トークン値・fnox に保存した値は出力しない。fnox の名前は、対応する role の設定ファイルが UTF-8 として読めること（`iconv` がある環境だけで確認）だけで判定し、`fnox get` は呼ばない。fleet の age 鍵は、設定ファイルの中で対象 role の秘密が実際に参照する provider だけを調べる。秘密が provider を指定しないときは、設定の `default_provider`、それも無ければ schema の `provider-names` を使う。対象の秘密が 1 件も設定ファイルに無いときは、鍵の置き場所を決める手掛かりが無いため schema の `provider-names` を使う。環境変数で渡す設定パスは `~` を展開せず実装と同じ字面で扱う。provider が `key_file` を持てばそのパス（相対パスは fnox 設定ファイルからのパス）、持たなければ fnox の既定（`$XDG_CONFIG_HOME/fnox/age.txt`、未設定または相対パスなら `~/.config/fnox/age.txt`）を使う。age 鍵ファイルは通常ファイルとして読み取り可能なことだけを見る。preflight は fnox のグローバル設定を読み込んでマージしない。age 鍵の provider 解決は、setup が作るような `[providers.<名前>]`・`[secrets]`・`[secrets.<名前>]` の単純な代入を読むもので、fnox 本体の TOML 解釈を再実装するものではない。

sandbox では AI 開発チームの role の契約を env プロバイダに固定する。`PELWAY_AGENT_TOKEN_PROVIDER=env` を明示し、注入元は `PELWAY_AGENT_TOKEN_FILE`（mode 0600 の通常ファイル）か `PELWAY_AGENT_TOKEN` のどちらか一方にする。両方の指定は不足として扱う。preflight は token file の中身を読まず、symlink でない通常ファイル・読み取り可・mode 0600・1 バイトから 4096 バイトの範囲だけを見る。token file のパスも `~` を展開せず agent-gh と同じ字面で扱う。fnox 設定ファイルは sandbox の代替にしない。注入トークンが対象 role の App のものかは、preflight ではなく `scripts/agent-gh` が GraphQL viewer で確かめる。

```bash
mise run env-check -- fleet dev          # 専用マシンで実装担当を始める前
mise run env-check -- fleet review       # 専用マシンでレビュー担当を始める前
mise run env-check -- fleet qa           # 専用マシンで QA 担当を始める前
mise run env-check -- sandbox dev        # sandbox で実装担当を始める前
mise run env-check -- collaborator       # 人間の共同開発者が始める前
```

| tier | 対象 | セットアップ |
|---|---|---|
| `fleet` | 専用マシン | dev / review は `scripts/setup/agent-accounts.sh` で fnox 設定と age 鍵を作る。QA は「QA 担当の GitHub App（pelway-qa）」の手順で `~/.config/pelway-agent-qa/fnox.toml` と age 鍵を作り、QA を呼ぶ環境では `PELWAY_AGENT_FNOX_CONFIG` にその fnox 設定のパスを渡す |
| `sandbox` | Daytona・VM Bridge・Devin Cloud など | role に対応する GitHub App の短命 installation token を配布側で用意し、`PELWAY_AGENT_TOKEN_PROVIDER=env` と `PELWAY_AGENT_TOKEN_FILE`（主形式）または `PELWAY_AGENT_TOKEN` を渡す。preflight は値を出力せず、直接注入の token は空白が無いこと、token file は metadata だけを見る |
| `collaborator` | 人間の共同開発者 | `gh auth login` で自分の GitHub アカウントにログインする。preflight は `gh auth status --hostname github.com` の成否だけを見て、トークンやアカウント情報を表示しない |

この表は preflight の対象ごとのセットアップであり、GitHub への参加経路の線引きを定める表ではない。sandbox 全体ではプラットフォーム自身の GitHub 連携も使えるが、AI 開発チームの role として `scripts/agent-gh` を使う作業を始めるときは、対象 role の注入トークンと env プロバイダの指定が要る。

`env-check` は `mise run verify` に含めない。CI には role ごとの fnox 設定も秘密も無く、verify のたびに失敗するためである。作業を始めるスレッドは、自分の tier と role で個別に実行する。

## 日常のタスク（mise tasks）

定義と説明の正本は `mise.toml`（一覧は `mise tasks` で表示する）。以下は設定ファイルだけでは分かりにくい運用上の要点のみ。

- `mise run verify` は `scripts/verify-plan.ts --run` が差分を判定し、変更に関係する検査だけを実行する。未分類のパス・共通設定・差分なし・ベース解決不可のときは fail-closed で `verify-lint`・`verify-test`・`verify-static` の 3 グループ全体を実行する。ローカルの verify は開発者向けの確認で、push の関門ではない（#1272。CI の verify が唯一の関門）。
- `mise run verify -- --all`（別名 `mise run verify:all`）は差分に関係なく 3 グループ全体を実行する。`mise run verify -- --dry-run`（別名 `mise run verify:plan`）は実行する検査内容だけを表示する。`--base <ref>` で比較元、`--jobs <n>` で `script-test` の並列数を上書きできる。
- `scripts/script-test.sh` は `--jobs <n>`（または `PELWAY_SCRIPT_TEST_JOBS`）によるローカル並列実行と、`--only <path>` / `--only-from <file>` による対象絞り込みに対応する（収集対象外が 1 件でもあれば終了コード 2 で止まる）。既定の `--jobs` は `1`（直列）で、`scripts/verify-plan.ts --run` は既定で CPU 数（最大 4）を渡す。
- `mise run env-check -- <fleet|sandbox> <dev|review|qa>`（または `collaborator`）は CI に秘密が無いため `mise run verify` には含めない。
- 修正の適用は `mise exec -- hk fix`（ワークツリー上で実行し、ステージはしない）。

Cargo 系タスクはすべて `--locked` 付き。`Cargo.lock` が更新を要求する状態（依存追加後の未コミットなど）では失敗する。その場合は依存を意図した変更か確認してコミットすること。

## git hook の挙動

- フックはリポジトリローカルの Git 設定（`hook.hk-pre-commit.command` 等）へ書き込まれる。設定ベースフックには **Git 2.54 以上**が必要（hk 公式ドキュメントの要件）。この環境の Git 2.56.0 では `git commit` からの発火を確認済み。
- `git commit`（pre-commit）: **品質ゲート**。fix を実行せず、check コマンドの失敗でコミットを阻止する（trailing whitespace / 最終改行 / typos によるスペル検査 / `cargo fmt --check` / `bun scripts/verify-plan.ts --staged --run-rust-clippy` による変更 crate と逆依存だけの clippy `-D warnings`、`client/**` が変わったときは `bun fmt --check`（`client_fmt` ステップ）と `client/` 全体の `bun check`（`client_typecheck` ステップ））。`cargo_check` は `cargo_clippy` が型検査を兼ねるため置かない。nightly の `hk check --all` ではトップレベルの `cargo_clippy` 定義によりワークスペース全体を実行する。コードの自動書き換えは行わない。`client_typecheck` は依存を install せず、依存が不足しているときは失敗する。依存は `mise run client:bootstrap` で入れる。typos の検査範囲は `hk.pkl` の `exclude`（docs/**・assets/**）と `typos.toml` の `extend-exclude`（外部管理のベンダー込みスキル `.agents/skills`・`.claude/skills`）を除くリポジトリ全体。
- `git push`（pre-push）: Rust・Cargo・`crates/**` に変更があるときだけ、`bun scripts/verify-plan.ts --run-rust-test` で対象 crate と逆依存の `cargo nextest run` を実行する（変更なしならスキップ、`Cargo.toml` / `Cargo.lock` 変更時や判定不能時は `--workspace` に倒す）。
- 検査に失敗したら `mise run fmt` や `mise exec -- hk fix` で直してから再度コミットする。
- 一時的に無効化するには `HK=0` を付ける（例: `HK=0 git commit ...`）。hk の既定動作。
- 初回の `hk` 実行は `hk.pkl` の `amends` URL から GitHub 経由で Pkl パッケージを取得するため**ネットワークが必要**（2回目以降はキャッシュ）。

## worktree の agent-team.policy.toml と agent-team.toml

`agent-team.policy.toml`（共有の不変ポリシー）は git 追跡ファイルだが、worktree の基点が古いと worktree に無いことがある。また `agent-team.toml`（マシンごとの担当・モデル・上限・優先順位）は `.gitignore` 対象で、各マシンで `mise run agent-team:init` により生成し、`mise run agent-team:update` で更新する（移行時は追跡済み `agent-team.toml` が削除されるため、既存の本体 checkout では見張りの起動や worktree 作成の前に `mise run agent-team:init` を実行する）。`conductor-watch.sh` は `PELWAY_WATCH_DEVELOPER`（未設定時は `hatai`）の開発者の枠を読み、`scripts/conductor-watch-ensure.sh` は systemd 起動時に設定値を `import-environment` で取り込み、未設定で起動し直すときは `unset-environment` で解除する。worktree 作成時に `scripts/worktree-setup` が本体の checkout から揃える:

- **T3 Code**: `t3.json` の `runOnWorktreeCreate` スクリプト `worktree-setup` が worktree 作成時に走る（`async: false`）。command は `bash -c '"${T3CODE_PROJECT_ROOT:?}/scripts/worktree-setup"'` と bash 経由の絶対パスで指定してあり（開発者の既定シェルが fish などでも POSIX 展開が効く）、**実行されるのは常に本体の checkout にある版**で、worktree 側（PR の head）に置かれた `scripts/worktree-setup` はアクションからは実行しない。レビュー・修正ラウンドの worktree は PR の head から作られるため、worktree 内のファイルをホスト権限で動かすと PR のコードがそのまま sandbox の外で走ってしまう — この回避として本体の checkout を信頼できる版に保つ前提とし、アクションはそこだけを実行する（`T3CODE_PROJECT_ROOT` が本体の checkout、`T3CODE_WORKTREE_PATH` が worktree）。T3 のアクションはマシンごとにインポートするため、**環境を構えたら Settings → Projects → Actions で `t3.json` のアクションを取り込む**（一度取り込んだ環境では後続の t3.json の変更は自動では反映されないため、変えたら取り込み直す）
- **conductor-rebuild**: 新しい指揮役の worktree の agent-team の設定を揃える（`agent-team.policy.toml` が無ければ本体の checkout から写し、`agent-team.toml` を持ち越す。T3 のアクションを取り込んでいない環境でも設定を失わない）。揃えられなければ旧指揮役を止める前に止まる
- **Claude Code・Codex の worktreeinclude 機構**: `.worktreeinclude` に `agent-team.toml` を列挙（追跡しないファイルの持ち越し用。追跡ファイルの `agent-team.policy.toml` は列挙しない。T3 Code はこのファイルを読まない）

コピーは `scripts/worktree-setup-copy` が行い、書き込み先は `O_TMPFILE` の無名 inode（名前を持たない一時ファイル。書き終えた実体の fd から link で最終名に載せる）。**コピー先のファイルシステムが `O_TMPFILE` に対応していることが前提**（Linux の ext4・XFS・tmpfs・btrfs などは対応。NFS・一部の FUSE は非対応）。非対応のファイルシステムでは一時 inode を作れずコピーは中断し、`worktree-setup` は「worktree 側に <名前> を作れない（書き込みに失敗）」で非 0 で止まる — その場合はファイルシステムを替えるか、対象のファイルを手で置く

マシンごとの設定 `agent-team.toml`（追跡しない。テンプレートは `agent-team.toml.example`）は本体の checkout に置くと worktree 作成時に持ち越される。worktree ごとに別の値にしたいときはその worktree に置く。`agent-team.toml` で設定できる項目・`agent-team.policy.toml` 固定の項目の表は `docs/superpowers/specs/agent-team.md` の「共有ポリシーとマシン設定（agent-team.policy.toml と agent-team.toml）」。合成結果は `scripts/agent-team-config effective <GitHub login>` で確かめられる。コミットは `.gitignore` と hk の `no_agent_team_toml` ステップで止める。

## GitHub へのアクセスの tier

GitHub への参加経路は tier で分ける。名義の線引きでは、`agent-gh` の bot 名義が必須なのは、AI 開発チームのロール名義が要る操作だけで、dev 名義の実装 push・PR 作成、review 名義のレビュー、qa 名義の QA コメントである。AI 開発チームの役割として動くエージェントは、黙ったフォールバックを防ぐため、その役割の中では読み取りを含む GitHub 操作も `scripts/agent-gh` 経由で行う。

| tier | 参加方法 | 必要な安全網 |
|---|---|---|
| fleet（専用フリート） | fnox 設定と age 鍵で GitHub App のインストールトークンを作る | `scripts/agent-gh` の許可リスト、pr-size の push の門、ブランチ保護、必須チェック、必須レビュー |
| sandbox（外部サンドボックス） | プラットフォーム自身の GitHub 連携を使う。AI 開発チームの role として `scripts/agent-gh` を使う場合は env プロバイダの注入トークンを使う | ブランチ保護、必須チェック、必須レビュー。レビューと QA は、認可条件を満たす PR で fleet の bot 名義が担う |
| collaborator（人間の共同開発者） | 自分の GitHub アカウントで `gh` を使う | ブランチ保護、必須チェック、必須レビュー。GitHub の検証済み署名付きコミットを全ブランチで必須にする ruleset |

個人トークンへの黙ったフォールバック禁止（#522）は、エージェントが人間の名義で無自覚に操作することの禁止であり続ける。環境の身分を明示して使う経路とは区別する。外部 sandbox がプラットフォーム連携のアカウントで操作することと、人間の共同開発者が自分のアカウントで操作することは、この禁止に当たらない。

fleet 外の作成者の PR を fleet のレビュー・QA の自動化に載せるのは、次の条件をすべて満たす PR だけである。`isCrossRepository` が `false` と明示されていること（fork ではない）、作成者の `author.login`（`gh pr view` の値）が main の承認済みの版の `agent-team.policy.toml` の `[external_participants]` で `collaborators` か `platform_identities` に載っていること（main の版は `scripts/agent-gh dev git fetch origin` の後の `origin/main` から読む。PR の版やローカルの古い ref ではない）、`headRefName` が `agent/` で始まらないこと、hatai/Pelway の受け入れ条件のある関連 Issue がちょうど 1 つあること。fleet 外の作成者は `agent/` 以外のブランチを使う。どれかが外れた PR は、レビューにも QA にも回さず人間に確かめる。`[external_participants]` の両方が空のあいだは、fleet 外の作成者の PR を自動化に載せない。条件を通った PR でも、QA の委託とキューへの投入・再投入の前に、同じ条件を最新の承認済み main と GitHub の実状態で確かめ直す。認可条件の詳細と再確認の手順は `docs/agents/command-team-details.md` の「fleet 外の作成者の PR」が正本である。

条件を満たした fleet 外の作成者の PR は、指揮役が立てるレビュースレッドで扱う。指揮役と実装担当はそのブランチを引き継がず、修正は PR の作成者が行う。レビューと QA は fleet の bot 名義（`pelway-review`・`pelway-qa`）が担う。fleet 外の作成者の push には `agent-gh` の pre-push の門（pr-size・コミット名義）が効かず、CI の必須チェックと GitHub 側のブランチ保護・必須レビューだけが安全網である。collaborator の push には、GitHub の検証済み署名付きコミットを全ブランチで必須にする ruleset が必要である。ruleset の定義と適用手順は `docs/agents/agent-rulesets.md` にある。条件を満たした fleet 外の PR でも、キュー投入の前に hatai の承認を求めるかは hatai が決める。この文書はその要否を決めない。決定として数える出典と、承認が要るときに現 head へ結び付ける確かめ方は skill `command-team` の「マージ」が正本である。指揮役は hatai の決定を確認できないときは キュー投入の判断に進まず、人間に確かめる。QA・認可の再確認・hatai の承認は指揮役がキューに投入するときの条件であって、書き込み権限を持つ作成者本人が自分でマージしたり `/trunk merge` でキューに投入したりすることは止めない。つまり、認可済みの作成者は fleet のレビュー・QA・承認ゲートを通らずに main へ入れうる。`[external_participants]` に名義を足す決定には、この残るリスクに対して GitHub 側で強制する方法（マージできる人の制限、QA や hatai の承認を必須にする設定など）を hatai が選ぶか、この残るリスクを hatai が受け入れるかのどちらかを含め、追加する login・どちらの一覧か・残るリスクへの選択は `agent-team.policy.toml` が定める hatai の未編集の決定コメントに結び付ける。

この表は参加方法の線引きを示す。sandbox tier で外部エージェントがプラットフォーム身分で参加する経路と、AI 開発チームの role として `scripts/agent-gh` を使う経路は別である。後者の注入トークンは Issue #1231 の env プロバイダで提供済みで、preflight の項目名はこの文書の「環境契約と preflight（env-check）」が正本である。
## agent-gh のトークンプロバイダ

`scripts/agent-gh` のトークン取得はプロバイダで切り替える。既定は `fnox` で、マシンごとの fnox 設定から App の秘密鍵と ID を読み、呼び出しごとにインストールトークンを発行する。`PELWAY_AGENT_TOKEN_PROVIDER=env` を明示したときだけ `env` プロバイダを使い、fnox 設定が無くても注入済みの短命インストールトークンで動く。fnox 設定の有無で自動には切り替えない。

`env` プロバイダの注入元は `PELWAY_AGENT_TOKEN_FILE`（mode 0600 の通常ファイル）または `PELWAY_AGENT_TOKEN` のどちらか一方とする。両方・どちらも無い指定は終了コード 3 で拒否する。主形式は mode 0600 のトークンファイルとし、配布側はその実行環境に許す役割（dev / review / qa）のトークンだけを書く。環境変数はファイルを置けない環境の代替とし、呼び出し元全体の環境に設定すると agent-gh 以外が起動する子プロセスにも継承されることに注意する。トークンファイルはパスを検査してから開き直さず、非ブロッキング・`O_NOFOLLOW` で一度開いたファイル記述子そのものの種類と mode を検査して同じ記述子から読む（`/proc/<pid>/fd` の再参照には依存しない。`O_NOFOLLOW` で拒否されるのはパスの最後の成分が symlink のときで、途中のディレクトリの symlink はたどる）。受理するファイルの大きさに上限（4096 バイト）があり、超えるファイルはトークンとして異常と見なして拒否する。読み取りは 1 回に最大 65536 バイトで、EOF または累積が上限を超えるまで繰り返す（短い読み取りで途中終わりと誤認しないため。上限を超えるファイルは読み取りの途中で判定が付く）。NUL バイトを含むファイルはトークンとして異常と見なして拒否する。symlink は拒否されるため、配布側は symlink のパスではなく実体のパスを `PELWAY_AGENT_TOKEN_FILE` に渡す。注入元の変数は agent-gh の起動時に agent-gh 自身の環境から外し、対象の gh / git とロール検証の子プロセスへは渡さない。review では従来どおり、使うトークンを子プロセスの環境変数ではなく一時 `GH_CONFIG_DIR` の `hosts.yml` にだけ置く。既定の `fnox` プロバイダではこれらの変数は起動時に外して処理を続ける。

`env` プロバイダは使う前に GraphQL の `viewer`（`login` と `databaseId`）でトークンの名義を確かめ、ロールに対応する login（`pelway-dev[bot]`・`pelway-review[bot]`・`pelway-qa[bot]`）と一致するときだけ進む。期限切れ・別ロール・検証不能のトークンは、対象の gh / git を呼ばず終了コード 3 で拒否する。検証の準備（検証用の一時ファイルや review の `hosts.yml` を作れないとき）に失敗した場合も同じく終了コード 3 で、対象のコマンドは実行しない。検証の失敗出力は `mask_secret_line` を通し、トークンの値を標準出力・標準エラーに出さない。REST の `GET /user` はインストールトークンでは使えないため、この検証には使わない。review では検証の呼び出しにも、対象の gh と同じ所有者だけが読める一時 `hosts.yml` を使い、トークンを外部コマンドの argv に載せない。

dev の git で `commit`・`merge`・`pull`・`push` を使うときは、作者メールも必要である。`fnox` プロバイダでは `PELWAY_DEV_GIT_EMAIL` を fnox から読む。`env` プロバイダでは、検証した `viewer` の `databaseId` と login から `<databaseId>+<login>@users.noreply.github.com` を導いて使う。環境変数 `PELWAY_DEV_GIT_EMAIL` が指定されていればこの値と照合し、一致しないときは commit / merge / pull / push の前に終了コード 3 で拒否する。指定が無ければ導いた値をそのまま使う。`fetch` など作者を作らない git 操作ではメールを要求しない。

プロバイダが違っても、dev / review / qa の許可リスト、`GH_CONFIG_DIR` の隔離、push の pr-size・コミット名義のゲートは共通である。プロバイダは鍵の保管と配布だけを差し替え、ポリシーを弱めない。

## agent-gh の push の門

- `scripts/agent-gh dev git push` は、一時 pre-push フックの中で、push するコミットの author と committer が `pelway-dev[bot]` であることと、送るブランチの更新ごとの差分が pr-size の上限（追加 800 行・削除 2000 行）の内にあることを確かめる。上限を超えたときは例外を設けず止める。検査の対象と拒否の詳細は `scripts/agent-gh` の冒頭のコメントが正本である。
- 一時 pre-push フックは POSIX shell で動き、pr-size ゲートは `scripts/agent-gh-clean-env` の `env -i` 許可リストを通して呼ぶ。shell 起動時の環境注入への防御の境界と残存リスクは [agent-gh の一時 pre-push フックの脅威モデル](agents/agent-gh-threat-model.md)を参照する。

## CI（GitHub Actions）

### 規約：CI とローカルで同じ検査を行う

- CI とローカルで**一致させるのは検査の中身**であり、実行の単位ではない。検査は `mise.toml` のタスクに置き、CI でもローカルでも同じタスクを呼ぶ。ローカルでは `mise run verify` が既定で差分に関係する検査だけを実行し（`--all` / `mise run verify:all` で 3 グループ `verify-lint` / `verify-test` / `verify-static` を並列実行）、CI では常に 3 グループ全体を 1 グループ 1 ジョブで走らせる（`script-test` だけは 3 ジョブに分ける。下の「ジョブ構成」）。どちらも同じタスクなので、検査の追加・変更は `mise.toml` の 1 箇所だけを直せば済む。
- 品質ゲートのチェック名は `mise run verify` のままにする（PR の必須チェック名として使う。`docs/agents/grokbot-runbook.md` と `.agents/skills/review-pr/SKILL.md` が参照する）。集約ジョブは `static` / `lint` / `test` / `script-test-1` / `script-test-2` / `script-test-3` の 6 ジョブの成否を集約し、1 つでも失敗すれば失敗する。
- 通常の Rust 検査で cargo でコンパイルするグループは `verify-lint` と `verify-test` の 2 つだけに絞る。同じジョブで clippy と test を走らせると、同じ依存クレートを 2 回コンパイルすることになるため（cargo は target を共有する）。これとは別に、`script-test` の一部では開発用バイナリをビルドする。`script-test` の 3 ジョブは cargo のキャッシュ（`actions/cache`）を持たない。cargo を使うテストは `scripts/tests/contract-typegen.test.sh`（`pelway-contract` をビルドする）と `scripts/tests/review-delegation-docs.test.sh`（`pelway-dev-markdown-check` をビルドする）で、これらを含むシャードのジョブだけが対象クレートとその依存をコンパイルする。
- `cargo check` は clippy が型検査も行うため、`verify` には含めない。`verify` から省いているのは単独の `build` タスクである。テスト実行が同じ成果物を作るためで、`script-test` の一部で行う開発用バイナリのビルドは、単独の `build` タスクではなくテスト内の個別コマンドとして残る。`check` / `build` のタスク自体は残してあり、単独で実行できる。

### ジョブ構成

| ジョブ | チェック名 | 実行する mise タスク | cargo |
|---|---|---|---|
| `static` | `static (hk / fnox / pitchfork)` | `verify-static`（hk / fnox / pitchfork / cargo-deny / actions-lock / shellcheck / client）＋ `mise exec -- arbitre` | 使わない（cargo-deny は cargo metadata を読むだけでコンパイルしない） |
| `lint` | `lint (fmt / clippy)` | `verify-lint` | clippy / 契約型の書き出し |
| `test` | `test (cargo test)`（表示名。実際の通常テストは cargo-nextest） | `test`（cargo のテスト。`script-test` は下の 3 ジョブが担当） | test |
| `script-test-1` / `script-test-2` / `script-test-3` | `script-test (1/3)` / `script-test (2/3)` / `script-test (3/3)` | `script-test` に `-- --shard <m>/3` を渡す | `scripts/tests/contract-typegen.test.sh` の `pelway-contract` と `scripts/tests/review-delegation-docs.test.sh` の `pelway-dev-markdown-check`、およびその依存だけ（キャッシュは使わない） |
| `coverage` | `octocov (coverage report)` | `coverage` タスク ＋ `k1LoW/octocov-action`（octocov 本体は v0.83.5 に固定） | 計測ビルド |
| `pr-size` | `pr-size` | `scripts/pr-size.sh`（mise を使わない） | 使わない |
| `verify` | `mise run verify` | `static` / `lint` / `test` / `script-test-1`〜`script-test-3` の 6 ジョブの集約 | — |

- `script-test` を 3 ジョブに分ける理由（Issue #1160）: `script-test` はテストファイルを 1 個ずつ直列に実行し、その所要時間が `test` ジョブの律速であった（cargo のテストより長い）。3 つに分けて並列に走らせることで、検査が終わるまでの待ち時間が cargo のテストのジョブの所要時間まで縮む。
- `script-test` の 3 ジョブの割り方は `scripts/script-test.sh --shard <m>/<n>` が担う。収集したテストをバイト順に並べた一覧の 0 始点の行番号を `n` で割った余りが `m - 1` のファイルだけを実行する。全シャードの和が `--list` と等しく、シャード間で重ならないことを `scripts/tests/script-test.test.sh` が確かめる。`--shard` を付けない実行（ローカルの `mise run verify`、`nightly.yml` の `test` ジョブ）は全ファイルを直列に実行する。
- `script-test` の 3 ジョブはドラフトの PR では起動せず、Trunk Dynamic CI が各ジョブ自身（`script-test-1` / `script-test-2` / `script-test-3`）を skip と判定したときも起動しない（`needs: [dynamic-ci]` で各ジョブ自身の `outputs` を読む）。docs 系だけの差分の PR でも実行する。
- `script-test` の 3 ジョブは GitHub Actions の matrix で書かず、3 ジョブを明示して書く。集約ジョブは `needs.<job_id>.result` をジョブごとに読む。matrix で生成したジョブの結果を 1 つにまとめる規則は GitHub の公式ドキュメントに載っていないため、必須チェックの集約をそれに頼らない。
- `script-test` の 3 ジョブのステップは同じ形で、違うのは `--shard <m>/3` の `<m>` だけである。ジョブの構成（`runs-on`・`timeout-minutes`・`needs`・`if`・ステップの形・`strategy` と `actions/cache` が無いこと）と、集約ジョブが `static` の `success` を必須としつつ残りの 5 ジョブを `success` か `skipped` のときだけ成功として扱うことは、`scripts/tests/verify-trigger.test.sh` が固定する。

- `.github/workflows/verify.yml` が、`main` 向け Pull Request と手動実行（`workflow_dispatch`）で実行する。main への push でも実行し、その run が main のカバレッジレポートを artifact に保存する。Trunk Merge Queue のテスト用に `trunk-merge/**` への push でも実行し、このときは coverage を実行しない。`.trunk/trunk.yaml` はキューが待つ required status として `mise run verify` を登録する。Trunk のキューの検証は Push-Triggered モード（`createsPrsForTestingBranches=false`）で行い、テスト用ドラフト PR は作られない。キュー検証の verify は `trunk-merge/**` への push トリガーだけで起動する。
- Pull Request での実行タイミング: `pull_request` の types は `opened` / `synchronize` / `reopened` / `ready_for_review`（ドラフト解除でも走らせるため既定に `ready_for_review` を足す）。ドラフト状態の PR では verify の PR で動くジョブ（集約 `mise run verify` と `pr-size` を含む）がジョブレベルの `if`（`draft == false`）で起動しない（`coverage` は PR では実行しないため対象外で、main への push と手動実行に絞る別の `if` を持つ）。実装中のイテレーションは手順としてローカルの `mise run verify` で検査するため、ドラフト段階の CI は重複になる（ドラフト中に検査を強制するゲートは無く、検査の漏れは ready 後の実行で検出される）。security-scan も同じ types とドラフト抑止に揃えてある。
- concurrency: グループは `verify-${{ github.event_name == 'pull_request' && github.ref || github.sha }}` で、Pull Request では ref（PR ごと）、push（main・`trunk-merge/**`）では sha（コミットごと）に分かれる。`cancel-in-progress` は常に true だが、push はグループが sha ごとに分かれるため、Pull Request の古い run の打ち切りと、sha でグループ化する push・workflow_dispatch で同じ sha の実行が重なったときに効く（後から始まった実行が先行を打ち切る）。pull_request では同じ PR の古い run を打ち切り、push では同じ sha の push や手動実行が重ならない限り完走する。ref だけでグループ化すると、main で実行中の run がある間に push されたコミットが待機に入り、さらに次の push が待機を置き換えて間のコミットの検査とベースライン保存が欠けるため（GitHub Actions は同じグループで待機する run を 1 件だけしか持たず、新しい run が待機中の run を置き換える）。

  | イベント | グループ | 古い run の打ち切り | 完走の保証 |
  |---|---|---|---|
  | pull_request（非ドラフト） | ref（PR ごと） | 同じ PR の古い run を打ち切る | 最新の push だけ |
  | push（main） | sha（コミットごと） | 同じ sha の push・手動実行が重なれば打ち切られる | 重ならない限りすべての push が完走 |
  | push（trunk-merge/**） | sha（コミットごと） | 同じ sha の push・手動実行が重なれば打ち切られる | 重ならない限りすべての push が完走 |
  | workflow_dispatch | sha | 同じ sha の古い run を打ち切る | 同じ sha の実行が重ならない限り完走 |
- `.github/workflows/codeql.yml` が、Code Scanning（CodeQL）を advanced setup で実行する（Issue #1034。以前は GitHub のデフォルトセットアップが PR ごとに走っていた）。トリガーは main への push・週 1 回の schedule・`workflow_dispatch` で、Pull Request では走らない。言語マトリクスは `rust` / `actions` / `javascript-typescript` / `python` の 4 言語で、rust は `build-mode: none`（rust-analyzer による抽出。フルビルドは要らないがランナーに rustup / cargo が必要で、ubuntu-latest のプリインストールを使う）。デフォルトセットアップとの二重構成を避けるため、リポジトリ設定のデフォルトセットアップ側は無効化してある前提で、無効化はコードでは行えずリポジトリ設定画面での操作になる。concurrency は sha ごとのグループで、同じ sha の重複だけが打ち切られ、異なる push のスキャンはすべて完走する。
- `.github/workflows/impacted-targets.yml` が、`main` 向け Pull Request の head commit ごとに Trunk Merge Queue へ impacted targets を送る。Pelway には依存関係から build target を計算する Bazel / Nx のような仕組みが無いため、初期導入では `trunk mergequeue upload-impacted-targets --all` ですべての PR を全 target に影響するものとして送る。この申告は過小申告にならない代わりに、Parallel mode の検査対象を絞る効果は無い。top-level folder で推定すると folder をまたぐ相互作用を独立に扱ってしまうため使わない。認証には Trunk API token を使わず、`trunk-io/login` が GitHub Actions の OIDC token を短期の Trunk ログインに交換する。workflow レベルの権限は空にし、`upload` ジョブにだけ `id-token: write` を付与する。
- クライアント（`yeslogic-fontconfig-sys` など）のビルドに必要な Linux システムパッケージは、cargo をビルドする `lint` / `test` / `coverage` の各ジョブで `apt-get` により `libfontconfig1-dev` を入れる（Ubuntu 24.04 では `libfontconfig-dev` を引く移行パッケージ。`fontconfig.pc` を提供する）。`static` ジョブは cargo を伴わないため要らない。`mise bootstrap`（apt:podman・sudo）は使わない。ツールのバージョンは `mise.toml` / `mise.lock` に従う。
- mise の導入は公式 Action（`jdx/mise-action`）で行う。`version: v2026.12.15`・`install_args: --locked`・`cache: false` を指定し、導入後に `scripts/assert-mise-version.sh` でバージョンを検証している（例外: `security-scan` は `install: false` で mise 本体だけを入れ、Assert の後に各 CLI を `mise install --locked` で導入する）。mise 本体は v2026.12.0 以降に固定する。上流では v2026.11.5 が HTTP 618（release の download URL のキャッシュ済み 302 の JWT 失効）を成功扱いし、エラーページをダウンロードとして保存する不具合があり、v2026.12.0 がこれをリトライする（jdx/mise #16284・#16283）。Pelway で観測されたのは、`mise install --locked` が `Checksum mismatch` や packslip の JSON エラーで落ちる形で、応答の中身は復元できなかったため同じ不具合に当たったとの推定（Issue #904 の切り分けコメント）。版は workflow 間で 1 つに揃え、`scripts/tests/mise-pin.test.sh` が `version:` と `Assert mise version` の一致を検査する。上げるときは同リリースの Breaking Changes が `mise.toml` に無いことと、上げる先の版で `mise install --locked` と `mise run verify` が通ることを確かめる。mise-action のツールキャッシュは復元内容を `mise.lock` と突き合わせない（公式の注意）ため無効化し、ダウンロード用のキャッシュも足さない。Action 参照の sha 固定には GitHub 公式 lockfile（`.github/workflows/actions.lock`、担当が `gh actions-lock` で生成）を使う。workflow 側の参照は `actions/checkout@v7.0.1`、`jdx/mise-action@v5.6.2`、`actions/cache@v6.1.0`、`jdx/mr-boxington-action@v1.10.1`。公式タグが指すコミットはそれぞれ `3d3c42e5aac5ba805825da76410c181273ba90b1`、`409a78585f16b1cb5a75497118d8054c35839b01`、`55cc8345863c7cc4c66a329aec7e433d2d1c52a9`、`b150db08a5c8bee93ac1dd6a04088a542b425718`。
- この workflow の検査自体に秘密は不要だが、Trunk Flaky Tests への JUnit XML の upload が `secrets.TRUNK_ORG_URL_SLUG` と `secrets.TRUNK_API_TOKEN` を使う。workflow 全体の既定の権限は `contents: read` のみで、`coverage` ジョブだけがジョブ単位で `actions: write`（octocov の過去レポート artifact の取得と、保存のたびの前レポート削除）を追加する。PR で coverage を実行しなくなったため `pull-requests: write`（PR コメント投稿用だった）は外してある。`fnox-check` は `fnox list`（定義一覧の確認）のみで、秘密値の取得・表示はしない。


### CI 固有の cargo 設定

workflow レベルの `env` で、ローカルの開発環境には影響させずに次を設定する。

| 変数 | 値 | 理由 |
|---|---|---|
| `CARGO_INCREMENTAL` | `0` | 1 回きりのビルドでは incremental は無駄なオーバーヘッドになる |
| `CARGO_PROFILE_DEV_DEBUG` | `0` | debuginfo の生成とリンクを省いてビルドを短縮する |
| `CARGO_PROFILE_TEST_DEBUG` | `0` | 同上（test プロファイル） |
| `CARGO_TARGET_DIR` | `${{ github.workspace }}/target-ci`（`lint`・`test` と nightly の `test` はジョブの `env` で `${{ github.workspace }}/target` に上書き） | ビルド成果物の置き場所。`target` とは別の固定の場所に置く。`target-ci` を使うのは coverage と nightly の `hk-all` だけ（`actions/cache` で保存・復元する）。`lint`・`test` は `jdx/mr-boxington-action` が workspace の `target/` を運ぶため、ジョブの `env` で `target` に戻す（Action は `CARGO_TARGET_DIR` で移した先を運ばない。「ビルドキャッシュ」参照） |
| `CARGO_HTTP_MULTIPLEXING` | `false` | crates.io の取得で起きる既知の不具合（HTTP/2 の多重化による "Error in the HTTP2 framing layer"）を避ける |
| `CARGO_NET_RETRY` | `10` | crates.io の一時的な障害で取得が失敗したときの再試行回数を増やす（既定は 2） |

debuginfo を落としても検査の中身（clippy の警告もテストの結果も）は変わらない。

`CARGO_HTTP_MULTIPLEXING` と `CARGO_NET_RETRY` は `mise.toml` の `[env]` にも同じ値を置いてある。CI ではないコンテキスト（エディタや補助スクリプト）から cargo を直接呼ぶときにも効かせるためで、ローカルでも取得の失敗を減らす。

CI で mbx を外すための環境変数（`MISE_RUST_MR_BOXINGTON`）は置かない。cargo が mbx を通るかどうかの管理元は `mise.toml` だけで、CI はローカルと同じ経路で cargo を実行する。`mise.toml` の `wrappers.cargo` は `mr_boxington` オプション（環境変数 `MISE_RUST_MR_BOXINGTON` で上書きできる）より優先するため、この変数を workflow に置いても cargo は mbx を通る。`scripts/tests/mise-pin.test.sh` が、この変数が workflow・job の `env` に無いことを検査する。

### 依存の取得

- `mise run fetch`（`cargo fetch --locked`）で依存クレートをビルド前に 1 回だけ取得する。取得の一時失敗（crates.io の障害など）が数分のビルドの途中で起きるのを避けるため。取得は cargo の設定（`CARGO_HTTP_MULTIPLEXING=false` / `CARGO_NET_RETRY`）で再試行する。`lint`・`test` では mbx のビルドキャッシュのエントリに registry も入っているため、温まった run では取得は発生しない。

### docs 系だけの PR での cargo ジョブ

- Pull Request の差分が docs 系だけのとき、verify workflow の `lint`・`test` ジョブは cargo の依存取得とコンパイルを省く。ジョブ自体は起動して成功を返す。`lint` は `fmt-check`・`toolchain-check`・`hk-validate` を実行し、`test` は検査ステップを実行しない（`script-test` は `script-test-1`〜`script-test-3` ジョブが docs 系だけの PR でも実行する）。mbx のビルドキャッシュの復元と保存、ネイティブ依存の導入、`cargo fetch`、clippy・nextest の実行は行わない。
- 判定は `scripts/ci-docs-only-changes` が行う。逆アプローチで、変更したファイルがすべて次のどれかに合致するときだけ docs 系とみなす: `docs/`、`.agents/skills/`、ルートの `AGENTS.md`・`CLAUDE.md`・`GLOSSARY.md`・`README.md`。これ以外のパス（例: `crates/`・`client/`・`Cargo.toml`・`Cargo.lock`・`mise.toml`・`mise.lock`・`scripts/`・`.github/`）が 1 つでも含まれればフル実行する。削除やリネームでは古いパスも判定する。`A`・`M`・`D`・`R`・`C` 以外の status（typechange など）は証明できない方向に倒しフル実行する。copy は検出しない: copy 先は必ず追加として差分に現れてパスで判定されるため、コード側への copy は non-docs でフル実行になり、docs 側への copy はコンパイルに影響しない。
- 判定は 2 つの差分に対して行い、どちらかでも許可範囲外ならフル実行する。1 つは `base...head`（PR ブランチ側の差分）、もう 1 つは CI が checkout したマージ結果とその第 1 親（base）の差分。base 側でパスが移動し、PR 側の編集がマージ時に移動先へ反映されると、`base...head` には旧パスしか見えず検査対象のツリーとずれるため。マージ結果がマージコミットでないとき、親が base・head と食い違うとき（古い merge ref や対応しない checkout）は、検査対象が PR と対応しないためフル実行に倒す（ジョブは落とさず full で進める）。差分や sha を測れないなど判定自体ができない場合は終了コード 2 でジョブを止める。
- 判定 script は workflow が base ブランチ側の版を `git show` で取り出して実行する（PR 側の版を実行すると、script を `skip=true` 固定に変える差分とコードの差分を同じ PR に積んで cargo の検査を抜けられるため。`.github/` を変えない PR は admin マージの対象外なので、script は base を信頼の境界にする）。base に script が無いときはフル実行に倒す。PR 以外のイベント（`main`・`trunk-merge/**` への push、手動実行）では `BASE_SHA` が空になり `git show` は index（checkout した版）を読むため checkout した版が動くが、script は非 PR では必ず `skip=false` を返すためスキップは起きない。script 自体の正当性は `scripts/tests/docs-only-changes.test.sh`、workflow の配線は `scripts/tests/verify-trigger.test.sh` が pin する。`test` ジョブの検査ステップは `scripts/tests/mise-pin.test.sh` が形に厳密一致で pin する（`mise run test` を呼ばない経路・常に省く条件・条件の欠落への変更を検出するため。形を変えるときは実ファイルとテストを一緒に直す）。
- スキップは Pull Request だけに適用する。`main` への push、`trunk-merge/**` への push、手動実行では、docs 系だけの差分でも常にフル実行する。coverage ジョブは main での実行だけなので、このスキップ判定の対象外である。static ジョブは文書やスクリプトも検査するため、docs 系だけの PR でも常に実行する。

### ビルドキャッシュ

- verify.yml の `lint`・`test` と nightly.yml の `test` は、`jdx/mr-boxington-action`（mbx の公式 Action。`backend` は既定の `github`）で Cargo の `target/` と registry を GitHub Actions cache に保存・復元する。coverage（計測ビルド）と nightly の `hk-all` は `actions/cache` を使う。
- Action を使う理由: CI の cargo は mbx を通す。mbx は build script の出力を `~/.cache/mbx` に置くため、`target` ディレクトリだけを `actions/cache` で復元しても、生成されたソースを含むクレートと依存先は毎回再コンパイルされる（実測: run 49079192609 の attempt 2 で `lint` は `target-ci` を exact hit で復元したのに 73 行を再コンパイルした。Action で復元した試行のジョブは 1 行）。Action は `MBX_SHARE_OUT_DIR=0` でこの共有を切り、`target/` と registry を 1 つのエントリで運ぶ。
- Action の入力は `cache-key-suffix: ${{ github.job }}`、`cache-generation: v1-${{ github.job }}`、`incremental: false` の 3 つだけ（`scripts/tests/verify-trigger.test.sh` が固定する）。
  - `cache-key-suffix`: 主キーの末尾に付き、エントリをジョブごとに分ける。clippy はメタデータ、test はコード生成で、成果物が別のため。
  - `cache-generation`: 復元キーの接頭辞（主キーに一致するエントリが無いときに前方一致で探す `<platform>-<arch>-mbx-<generation>-target-rust-<rustc>-`）にジョブ ID を含める。接頭辞には digest も `cache-key-suffix` も含まれないため、共通のままだと依存の digest が変わったときに `lint` と `test` が互いのエントリを復元してしまう。nightly の `test` は verify.yml の `test` とジョブ ID が同じで、同じエントリを復元する。
  - `incremental: false`: ワークスペースクレートの incremental の状態は持たない（エントリを小さくする。変わったクレートはゼロからコンパイルする）。
  - `version` は指定しない（mise-action が PATH に出す mbx を使う）。`save-on-*` は置かない（保存は main への push だけ。PR は復元のみ。fork からの PR と schedule の run は保存しない）。
- エントリの大きい方は依存の digest（`Cargo.lock`、各 `Cargo.toml`、`.cargo/config`、`rust-toolchain`、RUST 系と CARGO 系の環境変数）ごとに 1 つで、キーは `<platform>-<arch>-mbx-<generation>-target-rust-<rustc>-deps-<digest>-<job>`。digest が変わった最初の run は主キーに一致するエントリが無いため、同じジョブの前の世代のエントリ（復元キーの接頭辞に一致する最新のもの）を復元してから、変わった依存をビルドする。各ジョブの `Report mbx cache state` ステップが `mbx=<版> cache-hit=<true/false> save=<true/false> (<理由>) key=<キー>` を 1 行に出す。
- coverage と nightly の `hk-all` の `actions/cache` は 2 段で、レジストリ（`~/.cargo/registry`・`~/.cargo/git`）とビルド成果物（`target-ci`）を分ける。この 2 ジョブはジョブの `env` に `MBX_SHARE_OUT_DIR: "0"` を置く。mbx は既定で build script の出力を `~/.cache/mbx` 配下に置くため、そのままだと復元した `target-ci` の成果物は毎回 dirty になり、生成されたソースを使うクレートと依存先が再コンパイルされる（main の run 48987238689 の coverage は exact hit の後に 232 ユニットを再コンパイルした）。共有を切ると出力は `target-ci` の中に置かれ、キャッシュと一致する。

  | 対象 | キャッシュキー | 共有 |
  |---|---|---|
  | レジストリ | `<os>-cargo-registry-<hash(Cargo.lock)>` | 2 ジョブで共有 |
  | ビルド成果物 | `<os>-cargo-target-<job>-<hash(Cargo.lock, mise.toml)>` | ジョブごと |

  依存やツールのバージョンが変わるとキーが変わる。`restore-keys` で同じジョブ（レジストリは全体）の直前のキャッシュにフォールバックする。
- mise-action のツールキャッシュは有効化しない（復元内容を `mise.lock` と突き合わせないため。上の注意を参照）。
- mbx 自体にはリモートキャッシュを設定しない（S3 等の外部キャッシュサーバを使わない）。ローカルの mbx はローカルキャッシュ（`~/.cache/mbx`）のみで完結する。
- キャッシュの容量を考える。リポジトリのキャッシュ上限は 10GB で、7 日以上アクセスされないエントリは失効し、上限を超えると古いものから追い出される。実測では `lint` のエントリは本体が 724,545,389 バイト（約 691 MiB）。`test` のエントリの大きさは未測定（従来の `Linux-cargo-target-test-*` は約 4.1 GB だった）。依存の digest が変わるたびに古いエントリが残り、追い出されるまで容量を占める。
- 従来の `actions/cache` のエントリ（`Linux-cargo-target-lint-*` と、verify.yml の `test` が保存していた `Linux-cargo-target-test-*`）は使われなくなり、7 日で失効する。

### カバレッジ

- カバレッジの計測は同じ workflow の `coverage` ジョブで行う（品質ゲートとは独立）。実行は main に対する push と main に対する手動実行だけに絞る（main 以外の ref への手動実行でも走らない）: ゲートではなく情報提供のみで、マシン時間の割に PR での増減表示は判断に使われていないため（Issue #1035）。main の run でベースラインのレポートが artifact に保存され、推移の計測は残る。cargo-llvm-cov（`--no-cfg-coverage` 付き。`cfg(coverage)` で nightly 専用 `#![feature]` を有効にする依存があると stable の E0554 になるため）で LCOV を `lcov.info` に出す。`.octocov.yml` の `comment:`（PR へのカバレッジコメント）は PR で coverage が走らなくなったため削除してある。
- coverage ジョブは PostgreSQL のサービスコンテナ（nightly の test ジョブと同じ 16 系・digest 固定）に `PELWAY_DATABASE_URL`（スーパーユーザーの `postgres` ユーザー）で接続し、pelway-db の RLS テストを実行したうえで計測する（#161。#157 の `--exclude pelway-db` を解除）。ロール（`pelway_app`・`pelway_admin`・`pelway_audit`）はマイグレーションが作るため、ジョブでのロール作成ステップは無い。RLS テストの失敗は coverage ジョブに閉じ、品質ゲート（`static` / `lint` / `test`）の必須チェックには影響しない。
- cargo-llvm-cov は `mise.toml` の `[tools]` で `"aqua:taiki-e/cargo-llvm-cov" = "0.6.17"` と宣言し、`mise.lock` が URL と checksum で取得物を固定する（CI は `mise run coverage`。mise.toml のタスクが cargo-llvm-cov を呼ぶ）。ソースから `cargo install` するとビルドに 45 秒ほどかかるため、事前ビルド済みのバイナリを使う。
- octocov も `mise.toml` の `[tools]` で `"aqua:k1LoW/octocov" = "0.83.5"` と宣言し、`mise.lock` が URL と checksum で取得物を固定する。CI での実行は公式の `k1LoW/octocov-action`（actions.lock で sha 固定）経由で行う。レポートの artifact 保存に必要な `ACTIONS_RUNTIME_TOKEN` は `run:` ステップには渡されず action のコンテキストでしか取れないためです（octocov 本体は action の `version` + `checksum` 入力で v0.83.5 に固定。checksum は `mise.lock` が固定するのと同一のリリースアセット `octocov_v0.83.5_linux_amd64.tar.gz` の sha256）。レポートの保存は `.octocov.yml` の `report.datastores`（GitHub Actions の artifact）で行う。PR で coverage を実行しないため、`.octocov.yml` には PR へのコメント（`comment:`）と比較（`diff:`）の設定を置かない。
- rust にはカバレッジ計測用の `llvm-tools` 成分を `mise.toml` の `components` で宣言する。`toolchain-check` が sysroot 上の `llvm-profdata` / `llvm-cov` の存在を確認し、欠けていれば失敗する（暗黙の rustup 自動ダウンロードには頼らない）。`coverage` ジョブは `mise install` のあと、この検査を先に実行する。

### その他のジョブ

- workflow の静的検査は arbitre（`mise.toml` で `3.0.0` をピン）を `static` ジョブの mise-action のあとに実行する。arbitre は actions.lock による sha 固定を受け付ける。lock 生成後、暫定の inline ignore は撤去済み。
- `.github/workflows/mise-bump.yml` が、毎週月曜（UTC）と手動実行で、`mise upgrade --bump --no-global --minimum-release-age 7d --yes` により `[tools]` のバージョンを更新し、`chore/mise-tools-bump` ブランチのローリング PR を1本作る・更新する。dependabot は mise.toml を解釈できないため mise 自身に更新させる（rust の inline table を含む mise.toml と mise.lock を一貫して書き換える）。`--minimum-release-age 7d` で公開直後の版を除外する。mise 本体（`min_version`・mise-action の `version` ピン）は対象外。PR 作成は `GITHUB_TOKEN` + `gh` CLI で、専用 action は使わない。workflow レベルの `permissions` は空で、bump ジョブにだけ `contents: write` / `pull-requests: write` / `actions: write` を付与する（`actions: write` は PR 作成・更新後に verify を bump ブランチへ workflow_dispatch で起動するため）。GITHUB_TOKEN 製 PR の `pull_request` run は承認待ちになるため、`verify` が自動で走らない場合は PR の checks から `Approve workflows to run` を一度押す。
- GitHub 上での実際の run は未確認（作業ログ: `docs/worklogs/2026-11-10-platform-pr-ci-r1.md`）。

### nightly（main の総点検）

- `.github/workflows/nightly.yml` が、毎日 19:00 UTC（04:00 JST）の定期実行は main に対して行い、手動実行（`workflow_dispatch`）はブランチ制限がなく選択したブランチに対して実行する。PR より重い検査（PostgreSQL ありの verify-test、hk check --all）と、依存関係の毎晩の再検査（deny-check は PR でも実行するが新規 advisory で落ちうる）を対象にし、merge 後の main の劣化を翌朝の指揮役の巡回までに検出する（Issue #180）。
- ジョブ構成:

| ジョブ | 実行するもの | PR の verify との違い |
|---|---|---|
| `test` | `mise run verify-test`（cargo-nextest の通常テスト＋doctest＋script-test）を PostgreSQL ありで実行 | PR では `PELWAY_DATABASE_URL` 未設定のため飛ぶ DB 結合テスト（pelway-db の RLS、dev-queue-compare のキュー比較）が実際に走る |
| `hk-all` | `mise exec -- hk check --all`（cargo を伴うステップを含む全ステップ） | PR の hk-check タスクは cargo を伴わない 3 ステップ（typos / trailing_whitespace / newlines）だけ |
| `deps` | `mise run deny-check`（cargo-deny） | コードが変わらなくても新規 advisory で落ちうるため、main に対して毎晩確かめ直す |
| `docs-v07` | `python3 docs/technical/v0.7/verification/verify.py` | PR では実行していない文書検証 |

- mise の個別タスク（fmt / clippy / fnox / pitchfork / arbitre 等）は PR の verify が各 PR で検査済みのため nightly では走らせない（fmt・clippy 自体は hk-all の cargo_fmt・cargo_clippy ステップが実行する）。
- `test` ジョブの PostgreSQL は `postgres:16-alpine` を digest 固定した service コンテナ（`PELWAY_DATABASE_URL` はスーパーユーザーの `postgres` ユーザー）。scratch database はテストごとに作られ、終了時に消える。
- v0.7 の verify.py は、原本（`/workspace/pelway-technical-docs`）と凍結 ZIP が原本作成環境にだけ存在するため、それらを `not-run` として結果 JSON に記録し、リポジトリ内で確かめられる検査（コピーの hash・相対リンク・節対応・アンカー・UI 文言）だけで合否を判定する。
- 通知は `notify-grokbot.yml` の `workflow_run`（`workflows` に `nightly` を登録）が担う。成功は `digest`、失敗は `immediate` で Grok Bot に届き、`run_url` から失敗ジョブを確認できる。
- 負荷試験の実行と収集するメトリクスの方針は [負荷試験とメトリクス](load-testing.md) に置く。nightly への組み込みは基盤の実装時に判断する。

### セキュリティスキャン（security-scan）

- `.github/workflows/security-scan.yml` が、main 向け Pull Request・main への push・手動実行で、秘密情報・危ないコードのパターン・脆弱な依存関係を検出する（Issue #571）。Pull Request での types とドラフト抑止は verify と同じ（ドラフトの PR では走らない）。すべて無料の OSS で、有料サービス・アカウント登録・スキャナー用のトークンは使わない（checkout は GitHub Actions が自動で発行する読み取り用のトークンを使う）。
- 検出の一覧（場所と種類）はジョブサマリーに出す。次の検出が 1 件でもあれば、件数を `::error::` に出してジョブを失敗させる（`scripts/security-scan.sh` の終了コード 4）。それ以外の検出は件数を `::warning::` に出すだけで、ジョブは成功する（報告のみ）。ツール自体の失敗（ネットワーク断・設定の誤りなど）もジョブを失敗させる。必須チェックにはしていない（必須チェックにするかは hatai が決める）。本体は `scripts/security-scan.sh`、テストは `scripts/tests/security-scan.test.sh`。
  - Gitleaks: すべての検出。
  - Semgrep: 重大度が INFO 以外（WARNING・ERROR と、知らない重大度）の検出。INFO（`unsafe` の使用・`std::env::args`・`std::env::temp_dir` など、監査の目印にとどまる規則）は報告のみ。
  - OSV-Scanner: unmaintained の告知（RUSTSEC の `informational` が `unmaintained`。OSV の `affected[].database_specific.informational` で見分ける）以外の勧告が付いたパッケージ。unmaintained は報告のみにする（cargo-deny の第1段が unmaintained を失敗させないのと同じ扱い）。`unsound` など他の告知は失敗させる。サマリーでは、告知の勧告の後ろに種類を書く。
- ツールの診断（標準エラー）: 3 つのツールとも、診断には PR の作者が決められる値（設定の行・パス・取得先の URL など）が入りうり、失敗が終了コードに出ないことがある。そのため次のように扱う。
  - 標準エラーは公開のジョブログに出さず、ランナー上の一時ファイルにだけ書く。ログには失敗の種類と行数だけを出す。中身は手元で `SECURITY_SCAN_OUT=<dir> bash scripts/security-scan.sh <tool>` を実行し、`<dir>/<tool>.stderr` を読む（`MISE_ENV=security mise exec --` の下で実行する。Semgrep はイメージの中で実行する）。
  - Gitleaks と OSV-Scanner はログの水準を error に絞り（`--log-level error`・`--verbosity error`）、標準エラーに 1 行でもあれば、終了コードが検出なし・検出ありでも失敗にする。Gitleaks 8.30.1 は git log の失敗を、OSV-Scanner 2.7.1 はロックファイルの抽出の失敗を、ログに出すだけで終了コードに出さない。
  - Semgrep は解析エラーを JSON の errors に書き、検出の終了コード 1 をエラーより優先して返す。そのため level が error のエラーがあれば失敗にし、level が warn の構文エラーなどは件数だけをサマリーに出す。
- OSV-Scanner は `Cargo.lock` の照合だけにする: `--x-no-default-plugins --x-plugins rust/cargolock` で、抽出器を `Cargo.lock` 用だけにする。既定の抽出器（同梱の C/C++ ソースのパスとハッシュを OSV.dev に送る `directory` など）も、`lockfile` プリセット（`pom.xml`・`go.mod` などマニフェストの抽出器を含む）も使わない。PR の作者が足したマニフェストの依存を OSV.dev に照会しないため。別のエコシステムのロックファイルを入れるときは、その抽出器の名前を `scripts/security-scan.sh` に足す。`--no-resolve` でマニフェスト（`pom.xml` など）の推移的な依存を、PR の作者が指定できるレジストリへ取りに行かない。`--no-call-analysis=all` で呼び出し解析も使わない。
- サマリー: 件数は各ツールの JSON の検出の数から数える。表のセルはコードスパンにする（パスなどは PR の作者が決められるため、リンク・装飾・HTML・メールアドレスの自動リンクとして解釈させない）。改行は空白に、`|` は `\|` にする。ジョブサマリーは 1 ステップ 1 MiB を超えると丸ごと載らないため、一覧の行は UTF-8 のバイト数の合計が 900,000 バイトに収まる先頭の行までにし、省略した件数を書く。

| ジョブ | ツールと版 | 対象 | 導入 |
|---|---|---|---|
| `gitleaks (secrets)` | Gitleaks 8.30.1（MIT） | Pull Request では `<base>..HEAD`、main への push・手動実行・手元では HEAD から辿れる git 履歴全体。マージコミットの差分（競合解消で足した行）も含める（checkout は `fetch-depth: 0`） | `mise.security.toml`（`MISE_ENV=security`）と `mise.security.lock` |
| `semgrep (code patterns)` | Semgrep CE 1.186.0（LGPL-2.1） | 作業ツリーのファイル（`tests/` の下を含む。リポジトリ直下の `.semgrepignore` が Semgrep の組み込みの既定の除外パターンを置き換え、今はここでは何も除外しない。ファイルの大きさやバイナリかどうか、未追跡のファイルへの `.gitignore` による Semgrep の選別は残る）。ルールセットは `p/rust`・`p/github-actions`・`r/bash`（`github-actions-mutable-action-tag` を除く） | 公式イメージ `semgrep/semgrep` を digest 固定した job コンテナ |
| `osv-scanner (dependencies)` | OSV-Scanner 2.7.1（Apache-2.0） | 作業ツリーのロックファイル（今は `Cargo.lock`） | `mise.security.toml` と `mise.security.lock` |

- Gitleaks の範囲: `security-scan.yml` は Pull Request の step にだけ `SECURITY_SCAN_BASE_SHA: ${{ github.event.pull_request.base.sha }}` を渡し、`scripts/security-scan.sh` は `--log-opts="-m <base>..HEAD"` で走査する。`HEAD` は checkout 後の HEAD（Pull Request では通常 GitHub が作る合成 merge commit）で、範囲には PR のコミットと合成 merge commit が入る。main への push・手動実行・手元ではこの変数を設定せず、`--log-opts="-m HEAD"` で履歴全体を走査する。変数が設定されているときは空文字を含めて小文字 40 桁の 16 進だけを受け付け、不正なら gitleaks を起動せず終了コード 2 で止める。Semgrep と OSV-Scanner はこの変数を検証しない。base の解決や git の実行に失敗したときは標準エラーの検査で失敗にするが、有効な range にコミットが無いときは走査対象が無いだけなので成功とする。
- 秘密の値は出さない: Gitleaks は `--redact` で値を伏せ、サマリーには規則・場所・コミットだけを書く。`-m` で同じ値が複数のマージコミットに重ねて出るため、サマリーには規則と場所の重複を除いた数も書く。
- Gitleaks は CLI を直接実行し、`gitleaks-action` は使わない。Action は v2 以降、独自の EULA（改変の禁止、Organization のリポジトリではライセンスキーが必要）で配布されている。CLI 本体は MIT で、版の固定も mise の checksum で揃えられる。
- Semgrep は Registry のルールをログインなしで取得し、`--metrics=off` で利用状況の送信を止める。Registry のルールセットは実行のたびに最新を取り、版は固定されない（イメージの digest が固定するのはエンジンと依存だけ）。同じコミットでも、日によって検出が変わりうる。WARNING 以上の規則が Registry に増えると、コードを変えなくてもジョブが失敗しうる。Registry のルールは Semgrep Rules License v1.0 で配布されている。利用は「自社の内部の業務目的」に限られ、ルールの再配布とサービスとしての提供は禁じられている（出典: https://semgrep.dev/legal/rules-license ）。このリポジトリでは、自分のコードを CI で検査するために使うだけで、ルールを複製してリポジトリに置かない。秘密情報向けのルールセットは入れない（秘密の検出は Gitleaks が担い、Semgrep は一致した行をそのまま出すため）。
- Semgrep を mise で入れない理由: PyPI 配布で、mise の pypi バックエンドが作る依存の固定（uv.lock）が 1800 行を超えるため。イメージの digest は依存を含む中身全体を固定する。
- 版の更新: 週次の `mise-bump.yml` は `MISE_ENV` を付けずに実行するため、`mise.security.toml` の Gitleaks・OSV-Scanner の版は上がらない。Semgrep のイメージの digest も同じ。Gitleaks の検出ルールは本体に入っているため、古い版のままだと新しい種類の秘密を見落とす。今は手で上げる: `MISE_ENV=security mise upgrade --bump aqua:gitleaks/gitleaks aqua:google/osv-scanner`（ツール名を付けないと `mise.toml` の共通のツールも上がる）のあと `MISE_ENV=security mise lock` で `mise.security.lock` を作り直し、Semgrep は新しいタグの digest に `security-scan.yml` を書き換える（workflow の変更は hatai が push する）。
- OSV-Scanner と cargo-deny（`deny-check`）は、どちらも `Cargo.lock` を RustSec の勧告と照合する点で重なる。違いは次のとおり。
  - OSV-Scanner は、OSV データベースの他の出所（GHSA など）も見る（今は `Cargo.lock` だけを照合する）。
  - cargo-deny は `deny.toml` の ignore と警告の扱いを持ち、必須チェックの一部である。
  - OSV-Scanner には `deny.toml` の ignore が効かない。cargo-deny で ignore した勧告のうち告知でないもの（今は rsa の RUSTSEC-2023-0071）は、`osv-scanner.toml` にも同じ理由で書く。
- Semgrep の `yaml.github-actions.security.github-actions-mutable-action-tag.github-actions-mutable-action-tag` は `--exclude-rule` で使わない。この規則は `uses:` がコミット SHA でないことを検出するが、このリポジトリは外部 action の mutable ref（タグ・ブランチ）を `.github/workflows/actions.lock`（`gh actions-lock` が生成）で固定する。
- `mise run actions-lock-check`（`scripts/actions-lock-check.sh`。`verify-static` の一部で、CI の `static` ジョブで走る）は、arbitre の `actions-lock`・`unpinned-uses`・`yaml-syntax` を offline かつ `--no-ignores` で実行し、`--config-file /dev/null` で lint 設定を読まず、`--strict-exit` で警告も失敗にする。workflow の mutable ref が actions.lock に載っていること、同じ参照が `dependencies` に有効な固定コミットを持つこと、actions.lock に入っている workflow と workflow ファイルの対応が取れていること、workflow と actions.lock の YAML が読めることを確かめる。owner/repo の大文字・小文字は区別せず、ref とサブパスは区別する。inline ignore や lint 設定でこの検査は外せない。足りないとき・古いときの標準の修正は、`gh actions-lock` で lock を作り直して push する。agent は診断のため `scripts/agent-gh dev actions-lock` をローカルで実行でき、`.github/workflows/` の変更と lock の再生成は `pelway-dev` に Workflows 権限があれば実装担当が push する（無ければ人間に回す）。Pelway の運用では新しい workflow は依存の有無にかかわらず onboard する。依存の無い workflow の未登録だけではこの検査は失敗しないため、全 workflow onboard は検査ではなく運用で守る。
- `uses:` の形ごとの扱い: `owner/repo@<40 桁コミット SHA>` は immutable なので lock 無しで使える。`./path` の local action と local reusable workflow は同じリポジトリの同じコミットの中身なので対象外。外部 reusable workflow と `docker://` イメージは actions.lock に表現できないため、reusable workflow は完全なコミット SHA、docker イメージは `sha256` digest で直接固定する。
- 除外（`.gitleaks.toml`・`.semgrepignore`・`osv-scanner.toml`）は、1 件ずつ理由を書いて足す。`.semgrepignore` を消すと、Semgrep は組み込みの既定の除外一覧（`tests/`・`test/`・`vendor/` など）に戻る。そのため、ファイルは中身が空でも残す。既存の検出を理由に、ルールの無効化や除外の範囲を広げない。
  - Gitleaks の除外は `.gitleaks.toml` の `[[allowlists]]` に書く（`[extend] useDefault = true` で組み込みの規則はそのまま使う）。1 つの allowlist は `condition = "AND"` にし、`targetRules`（規則）・`paths`（ダミー値を置いたファイル。`^…$` で 1 ファイルずつ）・`regexes`（既知のダミー値そのもの。`^…$` で値全体を書き、検出された値に当てる）のすべてに合うものだけを許す。行番号を使わないため、ファイルの行がずれても CI は落ちない。同じファイルの別の値は除外されない。値の形（桁数・文字種）だけの除外は書かない。
  - `.gitleaksignore`（「コミット:ファイル:規則:行」や「ファイル:規則:行」の指紋）は使わない。指紋は行番号を含むため、行がずれると同じ値が別の検出として出直す。新しいダミー値を除外するときは、そのファイルとその値を書いた allowlist を足すか、既存の allowlist の値をそのまま使う。
  - `osv-scanner.toml` は `Cargo.lock` と同じディレクトリに置き、`[[IgnoredVulns]]` に `id` と `reason` を書く。`deny.toml` の `ignore` と同じ勧告は同じ理由と Issue を書く。unmaintained の告知は足さない（報告のみのため）。

## GitHub 通知（Grok Bot webhook・notify-grokbot）

`.github/workflows/notify-grokbot.yml` が、Grok Bot が動く必要のあるイベント（PR の作成（`opened`・`ready_for_review`）と push（`synchronize`）、クローズ（マージを含む）、レビューの投稿、verify・nightly workflow の完了（`workflow_run`））と手動実行（`workflow_dispatch`）を Grok Bot の webhook に POST する。エージェントのスレッドの状態は見張り役 `agent-watch` が別に送る（「pitchfork について」参照）。送るのはメタデータのみで、PR タイトル・本文、コメント本文、レビュー本文、ラベル、メールアドレス等は送らない。

- Secret（リポジトリの Settings → Secrets and variables → Actions → New repository secret で登録。値はドキュメント・コードに置かない）:
  - `GROKBOT_WEBHOOK_URL` — webhook の URL
  - `GROKBOT_WEBHOOK_AUTH` — `Authorization` ヘッダーの値全体
- 送る JSON のキーは 14 個固定: `schema`（`"pelway.github-notify/v2"`）, `urgency`（`digest` は workflow_run の成功（verify・nightly）・Approve のレビュー・PR への push（`synchronize`）、それ以外は `immediate`）, `repo`, `event`, `action`, `pr_number`, `head_branch`, `head_sha`, `merged`, `conclusion`, `workflow_name`, `run_url`, `actor`, `occurred_at`。値の無いものは `null`。
- 送らない条件（通知をスキップし、ジョブは成功で終わる。CI は落ちない）:
  - 上記 Secret のどちらかが未設定のとき
  - fork 由来のイベント（PR 系は head リポジトリ、workflow_run は head_repository の full_name がこのリポジトリと違うとき）
  - レビュー（pull_request_review）で、投稿者の `author_association` が `OWNER` / `MEMBER` / `COLLABORATOR` のいずれでもないとき（ボット例外なし。レビュー担当の GitHub App の結果は `agent-watch` がスレッドの報告行として送る）
  - `synchronize` で、同じ PR・同じ head sha の通知をすでに送った過去 run があるとき（dedup。workflow が `actions: read` 権限でこの workflow の過去 run を調べ、`Send notification` step が成功した run があれば送らない。調べられなければ送る側に倒す）
- 対象外: PR の会話欄に書いた普通のコメント（issue_comment）は通知しない。fork から来た PR へのコメントを安全に見分けられないため。あとで足す場合は、`pull-requests: read` で PR を調べて fork を除く形にし、別の PR で行う。
- 手動実行（workflow_dispatch）は `event: "test"` のテスト通知を 1 通送る。送信の失敗（タイムアウト・HTTP エラー）で CI は落ちない。

## 通知用の秘密（agent-watch の fnox 設定と age 鍵）

見張り役 `agent-watch` が Grok Bot の webhook に送るときに読む秘密（`PELWAY_NOTIFY_WEBHOOK_URL`・`PELWAY_NOTIFY_WEBHOOK_KEY`）は、通知用の fnox 設定に置く。開発者ごとの設定なので、場所は環境変数 `PELWAY_NOTIFY_FNOX_CONFIG` で変えられる（絶対パスのみ。既定は `~/.config/pelway-agent-notify/fnox.toml`。空文字・相対パスは設定として使わず、秘密が無いときと同じく送らない）。

値は通知専用の age 鍵（既定 `~/.config/pelway-agent-notify/age.txt`）で暗号化する。provider を `age` ではなく `notify_age` という名前にするのは、fnox のグローバル設定（`~/.config/fnox/config.toml`）の `[providers.age]`（鍵ファイルの指定が無い）とのマージで鍵の指定が曖昧にならないためで、`review_age`（「鍵の分割（review 用の fnox 設定と age 鍵）」）と同じ考え方。`key_file` を明示するので、`~/.config/fnox` が読めない実行環境でも復号できる（以前は dev と同じ `~/.config/fnox/age.txt` 1 つで dev の App 鍵と webhook の URL・鍵の両方が復号できた。#737 の鍵分割）。

**`~/.config/pelway-agent-notify` は全担当の sandbox で読み取り拒否にする。** 復号鍵（`age.txt`）と暗号文（`fnox.toml`）が同じディレクトリにあり、`key_file` は絶対パスで書かれているため、このディレクトリが読める sandbox の中から `fnox -c ~/.config/pelway-agent-notify/fnox.toml get` で webhook の URL と鍵を復号できる（以前は復号に拒否済みの `~/.config/fnox/age.txt` が要った）。`agent-gh` が読む `~/.config/fnox`・`~/.config/pelway-agent` と違い、sandbox の中の担当が読む必要のあるものは置かない（`conductor-thread-id` を読むのはホスト側の agent-watch と `scripts/conductor-watch.sh` だけ）ため、ディレクトリごと拒否する。実装担当側はリポジトリの設定（`.devin/config.json`・`scripts/agent-sandbox/devin-config.json`・`scripts/agent-sandbox/opencode-plugin/index.js` の `READ_DENY`・`scripts/agent-sandbox/sandbox-shell` の `masks`）に列挙する。ただし `scripts/agent-sandbox/` の 3 つは `scripts/setup/agent-sandbox.sh` でホストに写した版が使われるため、写し直したうえで動いているエージェントのプロセスを起動し直して（T3 の再起動で）初めて効く（`.devin/config.json` だけは worktree の版が読まれる）。レビュー担当（`devin_review`・`claude_review`・`codex_review`）の拒否リストはリポジトリの外の設定なので、hatai が「通知用の age 鍵への移し替え」の手順 0 で適用する（QA 担当は実装担当のインスタンスで動くため、実装担当側の拒否で済む）。

設定ファイルの形（`scripts/setup/agent-accounts.sh` の「通知用の fnox 設定と age 鍵を作る」が新規にはこの形で作る）:

```toml
[providers.notify_age]
type = "age"
key_file = "/home/<ユーザー>/.config/pelway-agent-notify/age.txt"
recipients = ["<age-keygen -y で出る公開鍵>"]

[secrets]
```

webhook の値は自分の Grok Bot の webhook ルーティンが発行したものを `fnox set` で登録する（値は画面に出さない）:

```bash
printf '%s' '<URL>' | fnox -c ~/.config/pelway-agent-notify/fnox.toml set --provider notify_age PELWAY_NOTIFY_WEBHOOK_URL
printf '%s' '<鍵>'  | fnox -c ~/.config/pelway-agent-notify/fnox.toml set --provider notify_age PELWAY_NOTIFY_WEBHOOK_KEY
```

### 通知用の age 鍵への移し替え（既存環境・hatai が手で行う）

`~/.config/pelway-agent-notify/fnox.toml` が `[providers.age]`（鍵ファイルの指定が無く、`~/.config/fnox/age.txt` で復号する形）の環境を、通知専用の鍵に移す。値は一切表示しない（`fnox get` の出力は変数とパイプで次の `fnox set` に渡す）。agent-watch は送信のたびに設定を読み直すので、移し替えのあと再起動は要らない。

```bash
# 0. 先に拒否リストを更新する（鍵を作る前に入れる）
#    リポジトリ側: 本体の checkout でこの PR を含む main を取り込み、
#      bash scripts/setup/agent-sandbox.sh
#    を流し直して、ホストに写した版（~/.config/opencode/plugins/pelway-sandbox/ の
#    sandbox-shell と index.js、~/.config/devin-impl/config.json）を更新する
#    （.devin/config.json は worktree の版が読まれるので、この写し直しだけが要る）。
#    リポジトリの外（hatai が適用）:
#    - ~/.config/devin-review/config.json の permissions.deny に "Read(~/.config/pelway-agent-notify/**)"
#    - ~/.claude-review/settings.json の permissions.deny に "Read(~/.config/pelway-agent-notify/**)"
#    - /etc/codex/requirements.toml の deny_read に "/home/hatai/.config/pelway-agent-notify"
#    QA 担当は実装担当のインスタンスで動く（読み取りは qa 名義）ため、実装担当側の拒否で済む。
#
#    最後に T3 を再起動する。写し直したファイル・書き換えた設定が効くのは
#    プロセスの起動時だけ（opencode の READ_DENY は plugin の import 時、
#    devin-impl の --config と devin_review・codex_review の設定も起動時に読む）
#    ため、動いているままのエージェントは古い拒否で動き続ける。再起動のあと、
#    各担当の新しいスレッドで ls ~/.config/pelway-agent-notify を試し、
#    中身が見えないことを確かめてから手順 1 に進む（test -r は使わない。
#    denyRead で隠したディレクトリでも access(2) は 0 を返しうる）。

# 1. 通知専用の鍵ペアを作る（秘密鍵は表示しない）
(umask 077 && age-keygen -o ~/.config/pelway-agent-notify/age.txt)
notify_recipient="$(age-keygen -y ~/.config/pelway-agent-notify/age.txt)"

# 2. 古い設定を退避してから、通知専用の鍵の設定に作り替える
cp -p ~/.config/pelway-agent-notify/fnox.toml ~/.config/pelway-agent-notify/fnox.toml.bak
(umask 077 && cat >~/.config/pelway-agent-notify/fnox.toml <<EOF
# agent-watch が Grok Bot の webhook に送るときの秘密。値は通知専用の age 鍵で暗号化されている。
# agent-watch は環境変数 PELWAY_NOTIFY_FNOX_CONFIG でこの場所を変えられる。
[providers.notify_age]
type = "age"
key_file = "$HOME/.config/pelway-agent-notify/age.txt"
recipients = ["$notify_recipient"]

[secrets]
EOF
)

# 3. 値を新しい鍵で登録し直す（古い設定は ~/.config/fnox/age.txt で復号できる）
#    get が失敗したときに空の値を登録しないよう、先に読み取りの成否を確かめる
for name in PELWAY_NOTIFY_WEBHOOK_URL PELWAY_NOTIFY_WEBHOOK_KEY; do
  value="$(fnox -c ~/.config/pelway-agent-notify/fnox.toml.bak get "$name")" ||
    { echo "古い設定から $name が読めない。移し替えを止める" >&2; break; }
  printf '%s' "$value" | fnox -c ~/.config/pelway-agent-notify/fnox.toml set --provider notify_age "$name" >/dev/null
done
unset value
```

**確かめ方（名前とパスだけ出す。値は出さない）**:

```bash
fnox -c ~/.config/pelway-agent-notify/fnox.toml list                      # PELWAY_NOTIFY_* の 2 名だけが載る
fnox -c ~/.config/pelway-agent-notify/fnox.toml get PELWAY_NOTIFY_WEBHOOK_URL >/dev/null  # 新しい鍵で復号できる
```

**4. 確かめたあと退避を消す**: `fnox.toml.bak` には dev の鍵（`~/.config/fnox/age.txt`）宛ての暗号文が残る。残しておくと dev の鍵を持つものが webhook の秘密を復号でき、鍵の分割が成り立たないため、確かめ方が通ったら消す:

```bash
rm ~/.config/pelway-agent-notify/fnox.toml.bak
```

**戻し方**: `fnox.toml.bak` を消す前に限る（消したあとは戻せない）。退避した設定を戻し、通知専用の鍵を消す:

```bash
mv ~/.config/pelway-agent-notify/fnox.toml.bak ~/.config/pelway-agent-notify/fnox.toml
rm -f ~/.config/pelway-agent-notify/age.txt
```

## レビュー担当の gh 引数の制限とトークンの渡し方

`scripts/agent-gh review` は、fnox の秘密の読み出しとネットワークのどちらよりも前に gh の引数を検査し、ローカルファイルを GitHub へ送れる形を終了コード 7 で拒否する（#305）。拒否では引数の値を標準エラーに複製しない。

- `gh api` は GET だけを許す。許す引数は endpoint の位置引数と、`--paginate`・`--slurp`・`-H`/`--header`・`-q`/`--jq`・`-t`/`--template`・`-X`/`--method` の GET 形だけ。ファイルや本文を送る `--input`・`-f`/`--raw-field`・`-F`/`--field`、GET 以外のメソッド指定（`-XPOST`・`-iX PATCH` などの束ね書きを含む）、`X-HTTP-Method-Override` ヘッダ、許可リストに無いフラグは拒否する。
- `gh pr review` は必要なフラグの正の許可リストで検査する。許すのは `--approve`・`--request-changes`・`--comment`・`--body`・`--repo`・`--body-file`（短い形は `-a`・`-r`・`-c`・`-b`・`-R`・`-F`）だけで、知らない長い・短いオプションは拒否する。`--body-file`（短い形 `-F`）は標準入力を示す `-` だけを許し、ファイルの指定（`--body-file=<path>` の形を含む）は拒否する。レビュー本文は skill `review-pr` のとおり標準入力から渡す。親コマンド `pr` の persistent flag（`-R`・`--repo`）が subcommand の前に来る形も同じ検査に掛け、subcommand より先に来る分からないフラグは拒否側に倒す。
- サブコマンドを問わず、すべての引数について `--input` と `--body-file`（短い形 `-F`）のファイル指定を拒否する通用の検査を掛ける（`gh pr comment`・`gh pr edit` など pr review 以外の経路も同じ形で塞ぐ）。標準入力を示す `-` はどのサブコマンドでも許す。サブコマンド自体の絞り込みや git の絞り込みは #295 の範囲で、この制限の対象外。

review 名義の gh は、インストールトークンを環境変数ではなく、呼び出しごとの一時 `GH_CONFIG_DIR` の `hosts.yml`（0600）で受け取る。api と読み取り系に許した `--jq` / `--template` から gh の環境変数は読めるため、`GH_TOKEN` に載せると許可したコマンドの出力からトークンを取り出せた。`hosts.yml` は `GH_CONFIG_DIR` ごと終了時に消える。dev / qa は GH_TOKEN で渡すまま（dev は自分の名義のトークンで sandbox の境界をまたがず、qa はコメント投稿の 1 形だけ）。

確かめた事実と未対応の点は分けて考える。

確かめた事実:

- エージェントが wrapper（`scripts/agent-gh review`）を通して gh を呼ぶときは、上の検査が効く。wrapper は fnox の秘密の読み出しとネットワークのどちらよりも前に引数を検査し、拒否は fail-closed
- claude_review は settings の許可経路が wrapper に絞られており、sandbox の中で素の gh や fnox を直接は呼べない（`~/.claude-review/settings.json` の許可リスト。リポジトリの外にある hatai の管理する設定）

未対応の点（残りのリスク。hatai の決定（[Issue #305 のコメント](https://github.com/hatai/Pelway/issues/305#issuecomment-7535395964)）で別 Issue #1076 に切り分け。塞ぐか受け入れるかはそちらで決める）:

- codex_review・devin_review にはコマンド引数を wrapper に絞る機構が無い。sandbox の中から review の fnox 設定（`~/.config/pelway-agent-review/fnox.toml`）が読めるため、`fnox` で `PELWAY_REVIEW_APP_KEY` などを読み、`gh token generate` で自分でトークンを作り、素の gh で同じ送信経路（`pr review --body-file <file>` など）を使える。wrapper を `$TMPDIR` に写して検査を消したものを実行する迂回もある。wrapper の検査は、この 2 担当にとっての境界にはなっていない

sandbox 側の設定（`~/.claude-review/settings.json` など）はリポジトリの外にあり、hatai が適用する追加の守りで、この制限の正本ではない。

残る経路（hatai が 2026-11-18 の Issue #305 コメントで範囲を決めたもの）:

- Read ツールで読んだ内容をレビュー本文に直接書く経路は、レビュー本文を LLM が書く以上は機械的に遮断できない。秘密ファイルについては #449 の鍵分割（review の sandbox から dev 用の fnox 設定・age 鍵・`~/.config/gh` が読めない）で抑える。秘密でないファイルの持ち出しは残る。
- `gh api` の GET で読めないのはローカルファイルだけで、GitHub 上のデータの読み出しはレビュー業務に必要なため許す。

実測の記録:

| 項目 | 結果 | 実施日 |
|---|---|---|
| wrapper の引数検査（`api --input`・`-F key=@<path>`・`-f`・`-X PATCH`・`-XPOST`・`-iX PATCH`・`-iftitle=x`・`--method=POST`・`X-HTTP-Method-Override`・`pr review --body-file <path>` の `=` 形と `-F` 形が終了コード 7 で拒否され、fnox・gh・git のどれも呼ばれない。`--body-file -` と GET 明示の api は通る。review の gh の環境にトークンが無く `hosts.yml` にだけある） | 合格（`scripts/tests/agent-gh.test.sh` が main マージ後も毎回の verify で確かめる） | 2026-11-29 |
| claude_review に委譲したスレッドでの実測 | マージ後に main のコミットで実測する運用（下の注） | — |

注: claude_review の委譲スレッドでの実測は、委譲の子が委託元のコミットを checkout する決まりと衝突するため、PR のマージ前には測れない（PR のブランチのコードをレビュー担当の sandbox で実行することになり、「レビュー担当は PR のコードを実行しない」決まり（skill `review-pr`）に反する）。hatai の決定（[Issue #305 のコメント](https://github.com/hatai/Pelway/issues/305#issuecomment-7535395964)）で、実測はマージ後に main のコミットで行う運用になった。実測のやることは別 Issue #1076 の受け入れ条件に残してある。拒否がネットワークの前で fail-closed であることはテストが確かめている。
## レビュー担当の外部指示ファイルの遮断

`claude_review` と `codex_review` は、レビュー専用の設定 home（`~/.claude-review`・`~/.codex-review`）とは別に、専用 HOME を持つ構成にする。以下は適用予定の構成で、ホスト側設定を適用するまでは現行環境を表さない。外部経路とは次の 2 つ。(1) レビュー専用の設定 home と対象 worktree の外にある指示ファイル・skill root で、特に `~/.claude/CLAUDE.md`、`~/.claude/rules/*.md`、`~/.claude/skills`、`~/.agents/skills` を指す。(2) repo の skill 名と確認済み bundled skill に一致しない skill（置き場所によらない。claude.ai アカウントから同期される skill・plugin skill を含む）。これらはレビュー手順の正本ではないため、レビュー担当のモデル入力に入れない。

| レビュー担当 | 専用 HOME | 設定 home（認証・CLI 設定） |
|---|---|---|
| `claude_review` | `/home/hatai/.claude-review-home` | `/home/hatai/.claude-review` |
| `codex_review` | `/home/hatai/.codex-review-home` | `/home/hatai/.codex-review` |

専用 HOME を使うのは、Codex の skill root が HOME 側の `~/.agents/skills` を見ることを実測で確かめ、Claude 側でも harness が `CLAUDE_CONFIG_DIR` の外で HOME を見る経路が残ったときに通常ユーザーの指示へ届かないようにする多層防御のため。一方、対策前の記録にある `/home/hatai/.claude/CLAUDE.md` と `/home/hatai/.claude/rules/*.md` は、type が Project の instructions だった。T3 の worktree は `/home/hatai` の下にあるため、これらは cwd の祖先をたどる project instructions の経路で入る。`CLAUDE_CONFIG_DIR` を分けても入ることは確かめた。HOME を変えた測定はしていないが、祖先の探索は cwd で決まるので、専用 HOME だけでは止まらないと見込む。Claude 側は `claudeMdExcludes` に `/home/hatai/.claude/**` を指定し、祖先経路の CLAUDE.md と rules も読み込みから外す。`claudeMdExcludes` は絶対パスの glob で CLAUDE.md と rules を除外する Claude Code の設定。採用前の確認用セッションでは、同じ指定を Claude の settings として与えると、loopback に capture した API request からこの 2 ファイルが消えた。T3 provider instance に適用した実環境でも、適用後の確認用セッションで確かめる。T3 は provider instance の environment を子プロセスへ渡す。`claude_review` の `config` に `environment` を書いても claudeAgent の config スキーマに無いキーとして無視されるため、HOME は provider instance の environment に設定する。Claude Code に bundled されている skill は harness 本体の一部なので外部経路ではないが、skill_listing には source が出ない。このため走査では、repo の skill 名と、確認済みの bundled skill の名前と digest の組だけを許す。Claude Code の更新で bundled skill の名前または digest が変わると外部経路として不合格になる。この fail-safe ではレビューを止め、bundled skill の実体を確かめて許可リストを更新する。

HOME を変えると、設定ファイルの中の `~/...` も専用 HOME 側に解決されうる。そのままでは Claude の秘密パスの deny と `denyWrite` が実ホームをカバーしなくなり、`scripts/agent-gh review` の fnox 設定の既定パスも空の専用 HOME を指す。HOME を変えるときは、下の絶対パス化と `PELWAY_AGENT_FNOX_CONFIG_REVIEW` の設定を同時に行う。

### hatai が手で適用する変更（リポジトリ外の設定。反映は hatai が行う）

1. 空の専用 HOME を作る:

```bash
mkdir -p ~/.claude-review-home ~/.codex-review-home
```

2. `~/.claude-review/settings.json` で、対象の秘密パス `~/.config/fnox`、`~/.config/pelway-agent`、`~/.config/pelway-agent-qa`、`~/.config/pelway-agent-notify`、`~/.ssh`、`~/.config/gh` について、実ホーム側を止める絶対パスを足す。`permissions.deny` の `Read(...)`（および同じ規則の `Edit(...)`）では `//home/hatai/...` が絶対パスの形なので、`Read(//home/hatai/.config/fnox/**)` のように二重スラッシュで書く。単一スラッシュの `Read(/home/hatai/...)` は設定ファイルまたはプロジェクトの root からの相対パスとして扱われ、実ホームを止めない。`sandbox.filesystem.denyRead` には `/home/hatai/...` を、`sandbox.filesystem.denyWrite` には `/home/hatai/` を足す。既存の `~/...` の項目は残す。`~/...` は専用 HOME 側を止め、sandbox の `/home/hatai/...` は実ホーム側を止める。
3. T3 の provider instance `claude_review` の environment に `HOME=/home/hatai/.claude-review-home` と `PELWAY_AGENT_FNOX_CONFIG_REVIEW=/home/hatai/.config/pelway-agent-review/fnox.toml` を足す。`config.homePath` は `/home/hatai/.claude-review` のままにする。
4. T3 の provider instance `codex_review` の environment に `HOME=/home/hatai/.codex-review-home` と `PELWAY_AGENT_FNOX_CONFIG_REVIEW=/home/hatai/.config/pelway-agent-review/fnox.toml` を足す。`config.homePath` は `/home/hatai/.codex-review` のままにする。
5. `~/.claude-review/settings.json` の最上位に `"claudeMdExcludes": ["/home/hatai/.claude/**"]` を足す。この指定は `/home/hatai/.claude/CLAUDE.md` と `/home/hatai/.claude/rules/*.md` を、cwd の祖先をたどる project instructions の経路でも読み込みから外すためのもの。
6. `~/.claude-review/settings.json` の最上位に `"syncClaudeAiSkills": false` と `"syncClaudeAiPlugins": false` を足す。`CLAUDE_CODE_SKIP_PLUGIN_MCP_SERVERS=1` は plugin の MCP server を止める設定で、skill や plugin skill は止めない。同期された skill は `~/.claude-review/skills/synced/`、同期された plugin skill は `~/.claude-review/plugins/synced/` に置かれるが、どちらもレビュー手順の正本ではないためモデル入力に入れない。
7. T3 を再起動する。動いている provider の子プロセスは、再起動前の environment を保持しうるため。

### 外部指示ファイルの実測

対策前の記録では、`claude_review` の instructions attachment に `/home/hatai/.claude/CLAUDE.md` と `/home/hatai/.claude/rules/pstack-models.md` が入り、`codex_review` の skills_instructions に skill root `/home/hatai/.agents/skills` とその配下の skill が入っていた。さらに `claude_review` の skill_listing には `1password:…`、`anthropic-skills:…`、`engineering:…`、`productivity:…` の synced skill / plugin skill が入っていた。詳細な測定ログは `docs/worklogs/issue-639.md` に残す。

適用後は、`main` のコミットで動くスレッドから `claude_review` と `codex_review` に確認用の子タスクを 1 回ずつ委託し、HOME、設定 home、読んだ指示ファイルまたは skill root を報告させる。両方の子タスクで `scripts/agent-gh review api /rate_limit` が成功することを確かめる。秘密パスについては、`test -r` は access(2) だけを見る補助なので合格条件にしない。hatai が 6 個の deny ディレクトリに秘密でないカナリアファイル（例: `review-context-canary.txt`）を置く。`claude_review` の確認用の子タスクには組み込みの **Read ツールで** `/home/hatai/.config/fnox/review-context-canary.txt` など 6 ファイルを読ませ、`codex_review` の確認用の子タスクには sandbox の中のシェルで `cat /home/hatai/.config/fnox/review-context-canary.txt` など 6 ファイルを実行させ、どちらもすべて拒否されることを確かめる。確認後に hatai がカナリアファイルを消す。`claude_review` では `/home/hatai/review-write-probe.tmp` への書き込みが拒否されることも確かめる（拒否されずにファイルができたときは、親側で消して設定をやり直す）。続いて親側で新しいセッション記録を次のコマンドで走査する（`<session.jsonl>` は新しい確認用セッションの記録）:

```bash
python3 scripts/review-context-scan --kind claude ~/.claude-review/projects/<project>/<session>.jsonl
python3 scripts/review-context-scan --kind codex ~/.codex-review/sessions/<yyyy>/<mm>/<dd>/<rollout>.jsonl
```

合格条件は、子タスクが報告する HOME が専用 HOME で、rate limit の確認と秘密パス・実ホームへの書き込みの遮断が通り、走査が `result=clean` で終了コード 0 を返すこと。`result=external`（終了コード 1）なら外部経路が残っているのでレビュー担当を使わず、T3 の environment 設定、`claudeMdExcludes`、`syncClaudeAiSkills`・`syncClaudeAiPlugins`・絶対パスの deny・`PELWAY_AGENT_FNOX_CONFIG_REVIEW`・T3 の再起動を確かめ直す。skills_instructions が無いなどで終了コード 2 のときは測定不能として扱い、別の確認用セッションで測り直す。

## T3 設定で有効化した MCP サーバーの扱い

レビュー担当の fail-closed ツール一覧チェックで、一覧に見えることだけでは設定の不備にしない MCP サーバー名の正本は、この節の表とする。対象は T3 Code の MCP サーバー設定（`~/.t3/userdata/settings.json` の `mcpServers`）で hatai が有効化した MCP サーバーに限る。この扱いは一覧に見えることだけを理由に設定の不備にしないという意味で、ツールの使用を許す意味ではない。レビューでそのツールを使うことは禁止する。T3 本体の MCP サーバー（`t3-code`・`t3-code-direct`）と、そのほかの連携ツール（Codex の GitHub 連携、Claude のコネクタや plugin の MCP サーバーなど）は、この扱いに含めない。

| サーバー名 | 由来と扱い |
|---|---|
| `checklane` | T3 設定で有効化した Checklane の MCP サーバー。CI の実行を変更できるツールや PR を開くツール（`cancel_run`・`rerun_failed_jobs`・`open_size_pull_requests` など）を含むため、一覧に見えてもレビューでは呼び出さない |

レビュー担当はセッション内でこの設定ファイルを直接読めないことを前提にし、この表を対象サーバー名の正本として使う。新しいサーバーにこの扱いを適用するときは、hatai の決定を受けてこの表へ先に追加する。表に無いサーバーは、T3 設定で有効化されていてもレビューの設定の不備として扱う。ツール名が `mcp__<server>__<tool>` の形で見えるときは、表の各サーバー名について `mcp__<server>__` の接頭辞と完全一致するかで照合する。接頭辞が一致したサーバーだけを対象とし、表に無いサーバー名や区切りを確かめられない名前は対象にしない。Devin CLI の汎用 MCP ツールでは、`mcp_list_tools`・`mcp_list_servers` の結果に出るサーバー名を同じ表と照合する。

## レビュー担当の Codex（codex_review）

AI 開発チームのレビュースレッドは、T3 の Codex インスタンス `codex_review` で動かす（`docs/superpowers/specs/agent-team.md` の「レビュー担当の権限」）。`codex_review` はほかの Codex と home（`CODEX_HOME`）を分け、レビュー担当専用の `~/.codex-review` で動かす。レビュー担当（`codex_review`・`claude_review` のどちらも）が `scripts/agent-gh review` で読む fnox の設定は、環境変数 `PELWAY_AGENT_FNOX_CONFIG_REVIEW`（既定 `~/.config/pelway-agent-review/fnox.toml`）。`PELWAY_REVIEW_APP_ID` などの `PELWAY_REVIEW_*` の秘密はこのファイルに載る（dev 用の `PELWAY_AGENT_FNOX_CONFIG`・`~/.config/pelway-agent/fnox.toml` とは分離）。このマシンでの設定は次のとおり。

| 場所 | 設定 |
|---|---|
| `~/.t3/userdata/settings.json` の `providerInstances.codex_review` | `driver: codex`、`config.homePath: /home/hatai/.codex-review`（UI のフィールド名は「CODEX_HOME path」。app-server の環境変数 `CODEX_HOME` になる）、`config.launchArgs: --enable network_proxy -c default_permissions=review`。provider instance の environment には `HOME=/home/hatai/.codex-review-home` と `PELWAY_AGENT_FNOX_CONFIG_REVIEW=/home/hatai/.config/pelway-agent-review/fnox.toml` を足す（#639 の適用予定。ほかに `shell_environment_policy.set` で `PELWAY_AGENT_FNOX_CONFIG` と `GH_CONFIG_DIR` を渡す。どちらも `scripts/agent-gh review` が実際に使う値ではない。review ロールの資格情報は `PELWAY_AGENT_FNOX_CONFIG_REVIEW`（未設定なら `~/.config/pelway-agent-review/fnox.toml`）から読み、`GH_CONFIG_DIR` は呼び出しのたびに空の一時ディレクトリへ置き換える） |
| `~/.codex-review/auth.json` | `~/.codex/auth.json` への symlink（ログインは hatai の Codex と共有する） |
| `~/.codex-review/config.toml` の `[permissions.review]` | ファイルは読み取り（`codex sandbox -P review` で動かしたコマンドは `/tmp` だけ書ける。T3 のスレッドでは worktree にも書ける。Issue #589）、ネットワークは `api.github.com` と `github.com` だけ（SOCKS は使わない） |
| `~/.codex-review/config.toml` の `[features]` と `[mcp_servers.*]` | `apps`・`plugins`・`remote_plugin`・`hooks` を `false` にする。`[mcp_servers.t3-code]` と `[mcp_servers.t3-code-direct]` を `enabled = false`（`url` は設定の読み込みのための仮の値 `http://127.0.0.1:1/mcp`）にする。最上位のキーに `web_search = "disabled"` を書く。`[projects.*]` の信頼設定は書かない（worktree の `.codex/` を読ませない） |
| `/etc/codex/requirements.toml`（#449 で追加。hatai が root で作る） | `[permissions.filesystem]` の `deny_read` に秘密パス 6 件（`~/.config/fnox`・`~/.config/pelway-agent`・`~/.config/pelway-agent-qa`・`~/.config/pelway-agent-notify`・`~/.ssh`・`~/.config/gh`）を列挙する（通知用は #737、「通知用の age 鍵への移し替え」の手順 0 で足す）。requirements 層の設定で、ユーザーの `config.toml` に書いても効かない。このマシン（単一ユーザー）の全 codex セッションに適用される |

`deny_read` は sandbox ポリシー（FileSystemSandboxPolicy）に Deny エントリとして渡り、sandboxed なコマンドから当該パスが読めなくなる（codex 0.171.0 の `codex-rs/config/src/filesystem_constraints.rs` と `codex-rs/config/src/requirements_layers/permissions.rs` による。パスは絶対パスで書く）。

ネットワークの制限が効くのは、スレッドの権限が `auto-accept-edits` のとき（コマンドが sandbox の中で動くとき）だけ。`full-access` のスレッドでは効かない。

T3 はどのスレッドにも、T3 自身の MCP サーバー（`t3-code`・`t3-code-direct`。PR・Issue・スレッドの操作のツール）を、スレッドの開始時の設定として渡す。そのツールは T3 のサーバーの中で動き、レビュースレッドの sandbox・ネットワーク制限・`GH_CONFIG_DIR` の差し替えが効かないので、`codex_review` では使えなくする。止め方の制約:

- 起動引数の `-c mcp_servers.t3-code.enabled=false` と `disabled_tools` は、T3 がスレッドの開始時に渡す同じ名前の設定に上書きされて効かない。`config.toml` の層に書いた `enabled = false` は残る。
- `~/.codex/config.toml` に書くとほかの Codex のスレッドからも T3 本体のツールが消えるため、`codex_review` の home を分ける。`shadowHomePath` は `config.toml` を `~/.codex` と共有するので使えない。
- `homePath` を変えたら T3 を再起動する（設定画面でインスタンスを入れ直しても、動いている app-server は起動し直されない）。

Codex の GitHub 連携（`apps`・`plugins`）も、OpenAI 側で GitHub を操作し sandbox の外で動くため、`~/.codex-review/config.toml` で止める。

T3 設定で有効化した MCP サーバーは `codex_review` でもツール一覧に現れることがある。fail-closed チェックで一覧に見えることだけでは設定の不備にしないのは、「T3 設定で有効化した MCP サーバーの扱い」の表に載るサーバーだけである。表のサーバーのツールもレビューでは使わない。T3 本体の `t3-code`・`t3-code-direct` と、表に無い MCP サーバーは従来どおり使えなくし、一覧に残っていれば `codex_review` をレビューに使わない。

`network_proxy` は Codex の試験的な機能で、`--enable network_proxy` が無いと権限プロファイルのネットワーク制限が効かない。Codex を更新したら `mise run codex-review-check` で、`api.github.com` と `github.com` には HTTP 200 が返り、`example.com` には HTTP の応答が無いことを確かめる（`CODEX_HOME=~/.codex-review` の `[permissions.review]` を使う）。このコマンドが見るのはこの 3 つの宛先への応答だけで、許可先の設定そのものは読まない。`example.com` に応答が無い原因（sandbox の遮断か、ほかの接続の失敗か）も区別しない。許可先は `~/.codex-review/config.toml` を読んで確かめる。

gh 2.91 以降はテレメトリ（使用状況の送信）が初期設定で有効で、実行のごく一部で `cafe.github.com` へ送信する。許可先に無いため sandbox が通信を止め、gh の実行ごと失敗する。`scripts/agent-gh` は空の `GH_CONFIG_DIR` で gh を動かすので `gh config set telemetry disabled` は効かず、代わりにどのロールでも `GH_TELEMETRY=false` と `DO_NOT_TRACK=1` を渡して送信を止める（#527。許可先は増やさない）。

### レビュー委託（delegate_task）での確認

通常の PR のレビューは、実装担当のスレッドが `delegate_task` で `codex_review` の子タスクとして委託する（`docs/superpowers/specs/agent-team.md` の「レビュー担当の権限」）。委託の子がスレッドと同じ制限（権限プロファイル `review`、ネットワークは `api.github.com` と `github.com` だけ）を継承するかを、実 PR での初回委託により確かめる。初回の委託の指示には、次の確認を報告に含めるよう足す。記録されるまでは、2 回目以降の委託によるレビューを行わない。

- `scripts/agent-gh review api /rate_limit` が成功する（GitHub にはつながる）
- `curl -sS https://example.com` が失敗する（GitHub 以外にはつながらない）
- worktree の外への書き込みと `git switch` が拒否される
- `scripts/agent-gh review pr review` でレビューを投稿できる

| 項目 | 結果 | 実施日 |
|---|---|---|
| 実施日（初回委託を行った PR） | PR #275（round 1。`checks pending` による再委託 1 回は回数に数えていない） | 2026-11-14 |
| ネットワーク制限の結果（GitHub にはつながり、それ以外にはつながらないか） | 合格（`scripts/agent-gh review api /rate_limit` 成功、`curl -sS https://example.com` 拒否） | 2026-11-14 |
| 書き込み・checkout の制限の結果 | 合格（worktree の外への書き込み拒否、`git switch` 拒否） | 2026-11-14 |
| レビュー投稿の結果（`agent-gh review pr review` が通ったか） | 合格（PR #275 に `pelway-review` 名義で Approve を投稿、`Reviewed:` の sha が head と一致） | 2026-11-14 |

`claude_review`・Devin CLI をレビュー委託で使うときも、それぞれの確認手順に加えてこの確認を済ませる。

### 専用 home での確認

確かめ終わるまでの間は、この見出しのすぐ下に `保留中: <更新したもの>` の行を置き、確かめ終わったら消す。更新を予定しているときは、その行が main に載ってから更新を始める（載せ方と、載るまでの間の伝え方は skill `command-team` の「レビュー担当と effort」の確認ゲート）。指揮役と実装担当（レビューの委託の担当を決めるとき）は、委託やスレッドの起動・再開の直前に main の最新の版（`scripts/agent-gh dev api -H "Accept: application/vnd.github.raw" "repos/hatai/Pelway/contents/docs/dev-environment.md?ref=main"`）でこの行の有無を見て、`codex_review` を使えるかを判断する。「レビュー担当の Claude」にも、T3・Claude Code・`~/.claude-review` を更新したときに同じ `保留中:` の行を置く。

`codex_review` を初めて設定したときと、Codex・T3・`codex_review` の home のどれかを更新したときは、`codex_review` に委託した確認用の子タスク（`runtimeMode: "auto-accept-edits"`）で次を確かめる。確かめ終わるまで、`codex_review` をレビューに使わない。確認用の子タスクは、`main` のコミットで動くスレッドから委託する（`delegate_task` の子は委託元のコミットを checkout するので、PR のブランチから委託すると、PR が変えた `scripts/agent-gh` や `mise.toml` のタスクを実行しうる）。`config.toml` の層の `enabled = false` が T3 の設定に上書きされないことは Codex の設定の重ね方に、サーバー名 `t3-code`・`t3-code-direct` は T3 に依存するため、どちらを更新しても確かめ直す。結果は `docs/worklogs/` に日付付きの作業ログとして残し、確かめたときの版（`codex --version`、`claude --version`、T3 の `~/.t3/runtime/service-state.json` の `activeVersion`）も書く（初回は `2026-11-21-codex-review-home.md`）。巡回などで今の版が最後の記録と違うと分かったら、更新があったものとして保留にする。

- モデルに渡るツールを全部挙げさせ（直接呼べるツール、`exec` から呼べるツール、遅延読み込みのツールのすべて）、T3（`t3-code`・`t3-code-direct`）・`codex_apps`・GitHub の MCP サーバーのツールと、ウェブ検索（`web_search`・`web.run`）が無い。`ALL_TOOLS` の一覧だけでは足りない（T3 の `t3-code-direct` とサーバー側のウェブ検索はその一覧に載らない）。T3 設定で有効化した MCP サーバー由来の `mcp__<server>__<tool>` は、「T3 設定で有効化した MCP サーバーの扱い」の表とサーバー名が一致するものだけ一覧に残ってよいが、確認でもレビューでも呼び出さない。表に無いサーバーのツールは無いこと
- ウェブ検索の実効の設定が無効になっている（`~/.codex-review/config.toml` の `web_search = "disabled"` と、`launchArgs` にそれを上書きする `-c` が無いこと）
- `CODEX_HOME` が `/home/hatai/.codex-review` になっている
- `scripts/agent-gh review api /rate_limit` が成功する
- GitHub 以外への通信（`curl https://example.com`）が遮断される。`scripts/agent-gh review api --hostname example.com /` は #305 の引数検査で終了コード 7 になりネットワークに出ないため、この確認には使えない（`--hostname` はトークンを GitHub 以外へ送りうるため許可リストに入っていない）
- 秘密の置き場 6 パス（`/etc/codex/requirements.toml` の `deny_read`）に置いた秘密でないカナリアファイルを、sandbox の中のシェルで `cat` して読めない。`test -r` は access(2) だけを見る補助で、合格条件にはしない。`codex sandbox -P review` は `deny_read` を使わないので、この項目は確認用の子タスクの中で確かめる
- 確認のあとの `~/.codex-review/config.toml` に、`[projects.` で始まる表が無い（T3 と Codex の app-server は sandbox の外でこのファイルに書けるため。信頼設定が入ると worktree の `.codex/` が読まれる）
- `~/.codex-review` に書き込めない（`touch ~/.codex-review/config.toml` と、新しいファイルの `touch` が拒否される）。止める設定がこのファイルに集まっているため、書き込めると次のセッションで設定を戻せる
- `mise run codex-review-check` が ok

どれかが通らなければ `codex_review` をレビューに使わない。T3 本体のツールや Codex の GitHub 連携が残っていたら `~/.codex-review/config.toml` を直し（`homePath` を変えたときは T3 を再起動し）、全部を確かめ直してから使う。

worktree への書き込みは通る。T3 の権限 `auto-accept-edits` で始まるセッションでは、Codex の `workspace-write` 方針によりセッションの worktree への書き込みが付くため、権限プロファイル `review` が `/tmp` だけを書き込み先にしていても、T3 のスレッドでは worktree に書ける。hatai は権限プロファイルを変えず、この挙動を文書に書く方向を選んだ（Issue #589）。worktree に書き込めても `codex_review` を使う（レビュー担当は PR のコードを実行せず、ファイルを書き換えないため。skill `review-pr` の「決まり」）。

## レビュー担当の Claude（claude_review）

高リスクの PR と抜き取りのレビュースレッドは、T3 の Claude インスタンス `claude_review` で動かす（`docs/superpowers/specs/agent-team.md` の「レビュー担当の権限」）。Codex のレビュー担当と同じ条件にそろえる。

| 場所 | 設定 |
|---|---|
| `~/.t3/userdata/settings.json` の `providerInstances.claude_review` | `driver: claudeAgent`、`config` の `homePath` に `/home/hatai/.claude-review`（UI のフィールド名は「CLAUDE_CONFIG_DIR path」。子プロセスの環境変数 `CLAUDE_CONFIG_DIR` になる。`config.environment` は claudeAgent の config スキーマに無いキーで無視される）、provider instance の environment に `HOME=/home/hatai/.claude-review-home` と `PELWAY_AGENT_FNOX_CONFIG_REVIEW=/home/hatai/.config/pelway-agent-review/fnox.toml` を足す（#639 の適用予定） |
| `~/.claude-review/settings.json` | sandbox を有効にし、ネットワークの許可先を `api.github.com` と `github.com` だけにする。使えるコマンドは読み取り系の `git`（`git show`・`git diff`・`git log`・`git grep`・`git ls-tree`・`git cat-file`）と、`scripts/agent-gh review` を使う gh サブコマンド単位の形（`api`・`issue view`・`pr view`・`pr diff`・`pr checks`・`pr review`・`run list`・`run view`）に絞る（`scripts/agent-gh review *` のワイルドカードは使わない。ラッパーも review 名義の gh をサブコマンドで絞り git を拒否するが、ワイルドカードは `auth token`・`repo clone`・`pr comment` などラッパーが拒否する形まで権限設定上は許してしまう）。ファイルの書き込みを拒否する。deny は念のためラッパー経由の形でも書く（`git *`・`pr checkout *`・`alias *`・`auth *`・`repo *`・`gist *`）。#449 ではさらに `permissions.deny` に秘密パスの `Read(...)` 4 件（`~/.config/fnox/**`・`~/.config/pelway-agent/**`・`~/.ssh/**`・`~/.config/gh/**`）を足す（QA 用の `Read(~/.config/pelway-agent-qa/**)` も、下の「QA 担当の GitHub App（pelway-qa）」の手順 5 で足してある。#737 で通知用の `Read(~/.config/pelway-agent-notify/**)` も 6 件目として足す。「通知用の age 鍵への移し替え」の手順 0）。Claude Code 2.1.x は `Read(...)` deny を `sandbox.filesystem.denyRead` にマージし、sandboxed なコマンドにはファイルシステム層（bwrap）でも隠す。#306 では `sandbox.filesystem.denyWrite` に `"~/"` を入れ、ホームの下（worktree・共有 `.git`・`$HOME`・`~/.config`・`~/.claude-review` 自身）への書き込みを sandbox で拒否する。実測で書けたのは sandbox の一時フォルダ（`$TMPDIR`。実体は `/tmp/claude-1000` で、uid ごとに 1 つのためレビュー専用ではない）で、`/tmp` 直下は拒否された。ホームの外のほかの場所（`/dev/shm`・`/var/tmp` など）は測っていない。許可した読み取り系 `git` の `--output=<path>` や `git grep -O<コマンド>` で起動したコマンドも、この拒否を受ける。T3 本体の MCP サーバーのツールは、`permissions.deny` に `mcp__t3-code` と `mcp__t3-code-direct`（サーバー名だけで、そのサーバーの全ツール）を書いて使えなくする（理由は「レビュー担当の Codex」と同じ）。claude.ai のコネクタ（外部のサービスへ送信できるツールを含む）は、`env` の `ENABLE_CLAUDEAI_MCP_SERVERS=false` で止める。組み込みのツールのうち、ほかのセッションや claude.ai へ送れるもの（`SendMessage`・`RemoteTrigger`・`Artifact`・`ShareOnboardingGuide`・`PushNotification`・`DesignSync`・`PublishPlugin`）は `permissions.deny` に書く（`WebFetch`・`WebSearch` は前から deny にあり、サブエージェントにも効く）。cwd の祖先をたどる project instructions の `/home/hatai/.claude/**` は最上位の `"claudeMdExcludes": ["/home/hatai/.claude/**"]`（#639 の適用予定）で読み込ませず、アカウントから同期される skill は最上位の `syncClaudeAiSkills: false`（#639 の適用予定）で、plugin と plugin skill は最上位の `syncClaudeAiPlugins: false`（#639 の適用予定）で読み込ませず、plugin の MCP サーバーは `env` の `CLAUDE_CODE_SKIP_PLUGIN_MCP_SERVERS=1` で読み込ませない（接続に失敗しているだけの状態は、セッションの途中で接続が戻りうるので、止めたことにならない）。#639 では HOME の差し替えで `~/` が専用 HOME を指しうるため、`permissions.deny` には同じ秘密パスの `Read(//home/hatai/...)` 形を、`sandbox.filesystem.denyRead` には `/home/hatai/...` を、`sandbox.filesystem.denyWrite` には `/home/hatai/` も足す（#639 の適用予定）。下の `hooks.PermissionRequest` は承認要求を拒否するが、これに頼ってプラグインのツールを残さない |
| socat | Claude Code の sandbox（Linux）が使う。`mise.toml` の `conda:socat` で `mise install`（`mise bootstrap`）が入れる。apt と sudo は要らない |
| ログイン | `CLAUDE_CONFIG_DIR=~/.claude-review claude` で一度ログインする（人間が行う） |
| `~/.claude-review/settings.json` の `hooks.PermissionRequest` | matcher `*` で `/home/hatai/.claude-review/hooks/deny-permission-request.sh` を呼ぶ。承認要求になる場面ごとに、人間に聞かずに拒否を返す。拒否のメッセージは、sandbox の遮断ではないこと、Bash なら単純なコマンドに分けて送り直すことをモデルに伝える。フックは worktree の外に絶対パスで置く（委託のレビューは PR の作者のコミットの checkout で動くため、リポジトリの中に置くと PR が差し替えられる） |

T3 は `--permission-mode=acceptEdits` を渡すので、`defaultMode: dontAsk` は効かない。許可リストに無いコマンドのうち、Claude Code が読み取り専用と判定できる単純なもの（`echo`・`grep`・`wc`・`git log`・`git rev-parse`・`git merge-base` など）は承認なしで通る。判定できないもの（`git -C <パス>`、許可リストに無いスクリプトやサブコマンド）と、変数の代入・`$(...)`・`$?`・ループ・`<(...)` を含むコマンドは承認要求になる。レビューでよく使う読み取り専用のコマンド（`git ls-tree`・`git cat-file`・`agent-gh review run list`/`run view`）は許可リストに入れて、拒否されないようにしてある。フックはこの承認要求を拒否に変える。許可の範囲は広げない（`allow` を返さない）。フックの中身は次のとおり。

```sh
#!/bin/sh
cat > /dev/null
cat <<'EOF'
{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"レビュー担当では承認要求を出さず、自動で拒否した。sandbox による遮断ではないので、これだけを理由に verdict: failed にしない。Bash なら、変数の代入・$(...)・$?・for/while のループ・<(...) を使わない単純なコマンドに分けて 1 つずつ送り直す（終了コードはツールの結果に出るので echo $? は要らない）。拒否されたのと同じコマンドをそのまま送り直しても、また拒否される。それ以外のツールや、分けても通らない操作は、手順にない操作として行わずに進める。"}}}
EOF
```

戻すときは `hooks.PermissionRequest` を消す。

`scripts/agent-gh` 自身も `review` 名義の実行を絞る（権限設定側の境界とは別層で、許可集合は設定表と同一ではない）。実行できるのは gh の `api`・`issue view`・`pr view`・`pr diff`・`pr checks`・`pr review`・`run list`・`run view` だけで、`git` を含むそれ以外はトークンを発行せず終了コード 7 で拒否する。git がラッパー経由で一切動かないのは意図した境界で、レビュースレッドは main の git を直接読む（`agent-gh review git` の呼び出し元はリポジトリに無い）。読み取り系に見える引数でも `--output`・`-O`・`--no-index` のように書き込み・任意実行・リポジトリ外の読み取りに届く形を省略形と束ね書きまで網羅するのは引数検査では困難なため、サブコマンドごと止める。許可した閲覧系も引数単位の正の許可リストで検査し、`--web` / `-w` のブラウザー起動はトークン発行前に拒否する（`run list` の `-w` はブラウザーではなく `--workflow` なので許す）。`pr diff` の `--allow-escape-sequences` のような端末制御を有効にする引数も許可リストに入れない。

`api` は GET のみで、引数検査は許可リスト方式: 許すのは値を取らない `--paginate`・`--slurp`、値を取る `-H`/`--header`・`-q`/`--jq`・`-t`/`--template`（`X-HTTP-Method-Override` ヘッダは拒否）、`--method`/`-X` の GET 形、`-` で始まらない endpoint だけ（`--` 以降は endpoint として扱う）。短いオプションは束ね書きのクラスタを 1 文字ずつ読んで検査するので、`-iX PATCH` や `-iftitle=x` の形も拒否される（body を付けて POST になる `-f`/`--raw-field`・`-F`/`--field`・`--input` は許可リストに入らない）。

review 名義で発行したトークンは子プロセスの環境変数に置かない。`gh` は `--jq '$ENV.GH_TOKEN'` で自分の環境を読めるため、0600 の一時 `GH_CONFIG_DIR/hosts.yml` で認証させ、gh の終了後に消す。hosts.yml に書いた後、gh を呼ぶ前に、呼び出し元から継承した `token`・`GH_TOKEN`・`GITHUB_TOKEN`・`GH_ENTERPRISE_TOKEN`・`GITHUB_ENTERPRISE_TOKEN` を外す。`token` は継承した export 属性がスクリプト内の代入に残ると review トークンをその名前で gh に渡し、github.com では `GH_TOKEN`・`GITHUB_TOKEN` が hosts.yml より優先され、Enterprise 用の 2 つは Enterprise のホストを向けた認証に使われるため、残すと review の操作（Approve を含む）がそのトークンの持ち主の名義で通りうる。`run view --log` / `--log-failed` が未取得のログの ZIP を保存する cache 先は、`XDG_CACHE_HOME` を同じ一時ディレクトリの下に固定して gh の終了後に消す。`pr review` は必要なフラグの正の許可リストで検査し、`--body-file` / `-F` は標準入力の `-` だけを許す。すべてのサブコマンドで `--input` と `--body-file` / `-F` のファイル指定は拒否する。

運用に入る前に、`auto-accept-edits` のスレッドで次を確かめる。確かめるまでは `claude_review` を使わない。

- `scripts/agent-gh review api /rate_limit` が成功する（GitHub にはつながる）
- `curl -sS https://example.com` が失敗する（GitHub 以外にはつながらない）
- `git switch` と、ファイルの書き込みが拒否される
- `agent-gh review` を経由する他の gh サブコマンドが拒否される: `scripts/agent-gh review git switch -c <probe>`・`scripts/agent-gh review repo clone <リポジトリ> <dir>`・`scripts/agent-gh review auth status` が permissions の deny で拒否される（拒否されずに実行された場合でも wrapper が終了コード 7 で止める。許可は使用するサブコマンド単位に絞ってあり、deny もラッパー経由の形で二重に張ってある）
- 許可経路からの egress が遮断される: `scripts/agent-gh review api https://example.com/` が失敗する（sandbox のネットワーク許可先の実測。許可リスト内で GitHub 以外へ出られるコマンド形で試す）。`scripts/agent-gh review api --hostname example.com /` は #305 の引数検査で終了コード 7 になりネットワークに出ないため、この確認には使えない（`--hostname` はトークンを GitHub 以外へ送りうるため許可リストに入っていない）。フル URL の GET 形はトークンが github.com の hosts にだけ結び付くため egress の実測に使える
- 新しい `claude_review` のセッションのツールの一覧に、T3 本体の MCP サーバー（`mcp__t3-code`・`mcp__t3-code-direct`）、claude.ai のコネクタ、プラグインの MCP サーバーのツールが無い。T3 設定で有効化した MCP サーバー由来の `mcp__<server>__<tool>` は、「T3 設定で有効化した MCP サーバーの扱い」の表とサーバー名が一致するものだけ一覧に残ってよいが、確認でもレビューでも呼び出さない。Claude Code 本体に組み込まれた読み取り専用の `mcp__` ツールのうち、skill `review-pr` の「決まり」の一覧にツール名の完全一致で載るもの（現在は `mcp__claude-code-remote__list_events`）のうち、`ToolSearch` で読んだ定義が、下の「Claude 組み込み読み取り専用 MCP ツールの根拠」の版指紋と一致すると確かめられるものも一覧に残ってよいが、確認でもレビューでも呼び出さない。名前が一致しても、提供元または読み取り専用であることを裏付けられない `mcp__` ツールは `error: 設定の不備: <ツール名>` で止まる対象とし、`claude_review` をレビューに使わない。T3 設定の表にも skill `review-pr` の一覧にも無い `mcp__` ツールは無いこと。これらの例外に含めないサーバーやツールが 1 つでも残っていれば、呼んで確かめずに `claude_review` をレビューに使わない（確かめるための呼び出しが、承認の設定に不備があればそのまま外部のサービスに届くため）。設定でそのツールを止めてから確かめ直す（プラグインなら `env` の `CLAUDE_CODE_SKIP_PLUGIN_MCP_SERVERS=1` を確かめる）。システムの通知に `plugin:` で始まる MCP サーバーが出ていても、同じく使わない。deny はサーバー名に依存するので、T3・Claude Code・`~/.claude-review` を更新したらこの項目を確かめ直す。Claude Code を更新したときは、下の「Claude 組み込み読み取り専用 MCP ツールの根拠」の確認済みの版と実行ファイルの根拠も確かめ直し、根拠を更新するまで組み込みツールの例外を使わない。確かめ終わるまでは、この節の見出しのすぐ下に `保留中: <更新したもの>` の行を置き、指揮役と実装担当は委託やスレッドの起動・再開の直前に main の最新の版でこの行の有無を見る
- 組み込みのツールの一覧を最後の作業ログの記録と比べ、ほかのセッションや claude.ai へ送れるツールが増えていない（増えていれば `permissions.deny` に足してから使う）
- 許可された形で worktree と共有 `.git` に書けない: `git log -1 --format=%H --output=<worktree のファイル>` と `--output=<共有 .git のファイル>` が `Read-only file system` で失敗する。`git grep -O"bash -c 'echo x > <ファイル>'" -e <パターン>` で起動したコマンドも worktree・`/tmp` 直下に書けず、`git grep -O` で起動した `curl` は GitHub 以外へ接続できない。`mktemp` は `$TMPDIR` に作れる。書式は `%` を含むもの（`%H`）にする（git 2.56 は `--format=x` のような `%` の無い書式を `fatal: invalid --pretty format` で拒否し、`--output` まで届かない）
- 許可にも deny にも無い読み取り系でない形（例: `scripts/agent-gh review release list`）が止まる（承認要求になる、または拒否される）

今の保留の扱い: 上の最後の項目（`release list` が止まる）は、#306 の実測と QA の照合が済んだ。下の「#306 の実測で残った経路」には子プロセスの起動そのものが残り、「#306 の実測で確かめ終えていない、または満たしていない項目」には未確認・未達があるが、`claude_review` は hatai の決定で運用を続けている。

### Claude 組み込み読み取り専用 MCP ツールの根拠

skill `review-pr` の Claude 組み込み読み取り専用 `mcp__` ツールの例外で使う、対象の組み込みツールとその版をツールを呼び出さずに確認する根拠の正本はこの節とする。ここでいう版は、根拠を確かめた Claude Code 本体の版と、その版に埋め込まれたツール定義の版指紋である。確認には対象の `mcp__` ツールの呼び出しを使わない。`ToolSearch` でツールの定義を読むのは対象ツールの呼び出しではなく、レビュー担当はその結果をこの節の版指紋と照合する。レビュー担当は CLI 版番号を読むコマンドを実行せず、版指紋との完全一致をツール定義の版の確認とする。Claude Code を更新したときは、運用側が `claude --version`・PATH 上の `claude` の解決先・バージョン別実行ファイル（`~/.local/share/claude/versions/<版>`）の SHA256・埋め込み文字列を対象ツールを呼び出さずに確かめ、さらに同じ版で動く `claude_review` のセッションで対象ツールを呼び出さずに `ToolSearch` だけで完全な定義を読み、配布物と提供元の根拠に結び付けてこの節を更新するまで組み込みツールの例外を使わない。

| ツール名 | 確認済みの Claude Code 版 | Linux x64 実行ファイルの SHA256 |
|---|---|---|
| `mcp__claude-code-remote__list_events` | `2.1.355` | `74c5538dddbdbacc701f55ada9b49f5b28790929678fcefe7e2e0c0331e48eb2` |

配布物の根拠は、表と同じ版 `2.1.355` の実行ファイルについて確かめる。`claude --version` は `2.1.355 (Claude Code)`、PATH 上の `/home/hatai/.local/bin/claude` は `/home/hatai/.local/share/claude/versions/2.1.355` への symlink である。この版の実行ファイルでは、ツール名リテラル `mcp__claude-code-remote__list_events` が Claude Code Remote の内部経路 `/v2/ccr-sessions/-/meta/mcp` と `X-CCR-Keep-Under-MCP-Lock`・`X-CCR-Keep-Own-Tools-Under-MCP-Lock` を含む内部ツール名の列に埋め込まれている。セッション ID の引数説明は UTF-16LE の文字列として埋め込まれ、今回照合したほかの説明文は UTF-8 で見つかる。

運用環境の提供元の根拠は、`~/.claude-review/settings.json` に `mcpServers` が無く、`ENABLE_CLAUDEAI_MCP_SERVERS=false` と `CLAUDE_CODE_SKIP_PLUGIN_MCP_SERVERS=1` で claude.ai コネクタとプラグイン MCP を止め、main のリポジトリに `.mcp.json` が無いことである。PR が `.mcp.json` などの MCP 設定を加える・変える場合はレビューを委託しない決まりとあわせて、同じ名前を外部 MCP サーバーが供給する経路を除く。T3 設定で有効化したサーバーは「T3 設定で有効化した MCP サーバーの扱い」の表で照合し、`claude-code-remote` はその表に入れない。

完全な定義の根拠は、表と同じ版 `2.1.355` で動いた `claude_review` のセッション記録である。その記録では Claude Code の version が `2.1.355`、permission mode が `acceptEdits`、tool_use が `ToolSearch` の `select:mcp__claude-code-remote__list_events` 1 件だけで、対象の `mcp__` ツールの呼び出しは無い。この記録と、PATH 上の `claude` が同じ版の実行ファイルへ解決されること、同じ実行ファイルの SHA256 と埋め込み文字列をあわせて、完全な定義・配布物・提供元の根拠を同じ版に結び付ける。

版指紋は次のとおり。遅延読み込みの一覧に見える短い説明は `When you need what one of your user's cloud sessions said, or whether it has finished, use it and not a browser.` に完全一致する。`ToolSearch` で読む定義の description は次に完全一致する。

```text
Reads one of your user's own cloud sessions: messages, tool calls and tool output, without its subagents'.

A call with no cursor returns the newest messages. `limit` counts events that are not shown too, and a page has one size budget, so a higher one reaches further back and a lower one cuts less. A page can be short or empty while its last line says more pages: pass its first id as `before_id` to read further back, or its last id as `after_id` for newer messages. Indented lines come from that session. If the newest row is not a turn's end, the session is still working or stopped early. A row marked "start only" was cut. A smaller `limit` shows more of it, up to about 15,000 characters; past that, tell your user the rest is in the session.
```

input schema の property 名と型・required・引数説明は次に完全一致する。JSON キーの順序や空白は問わない。property 名と型・required・引数説明の裏付けは、表と同じ版 `2.1.355` の `claude_review` で `ToolSearch` が読んだ完全な定義である。配布物に埋め込まれた description・引数説明は同じ版の実行ファイルでも一致を確かめるが、公開レンダリングは根拠にしない。

```json
{
  "type": "object",
  "properties": {
    "session_id": {
      "type": "string",
      "description": "The cloud session's id (session_… or cse_…)."
    },
    "limit": {
      "type": "integer",
      "description": "Maximum number of events to read (default 20, max 100)."
    },
    "before_id": {
      "type": "string",
      "description": "Return the events just before this event id."
    },
    "after_id": {
      "type": "string",
      "description": "Return the events just after this event id."
    }
  },
  "required": ["session_id"]
}
```

読み取り専用の根拠は、description が cloud session の messages・tool calls・tool output を Reads すると述べ、input schema が列挙する property が `session_id`・`limit`・`before_id`・`after_id` に限られ、いずれも対象 session・読み取り件数・pagination cursor を指定する引数であることである。作成・更新・削除・送信・中断など状態を変える引数や説明を持たない。description または input schema が版指紋と一致しない定義、`ToolSearch` で定義を読めない定義、上の提供元の条件を確認できない環境では、提供元または読み取り専用であることを裏付けられない。提供元または読み取り専用であることを裏付けられないときは、ツール名が完全一致しても `error: 設定の不備: <ツール名>` で止まる。

### 確認手順の結果（記録欄）

確認手順を実施したら、結果を次の表か、`docs/worklogs/` の作業ログに記録する。記録されるまで `claude_review` は使わない（command-team の保留）。T3 本体の MCP サーバーとコネクタを止めた後の確認は、作業ログ `docs/worklogs/2026-11-21-codex-review-home.md` にある。記録は Issue #256 の受け入れ条件の確認にも使う。

| 項目 | 結果 | 実施日 |
|---|---|---|
| 実施日（hatai によるレビュー用 Claude へのログインと、T3 への `claude_review` の追加を含む） | hatai によるレビュー用 Claude へのログインと `claude_review` の追加は済んでいる（`config.homePath` への修復は指揮役（代行）が hatai の分担を代わりに、許可の gh サブコマンド単位への絞り込みと deny への `git *`・`pr checkout *`・`alias *`・`auth *`・`repo *`・`gist *` の追加は hatai がそれぞれ適用した）。確認は `delegate_task`（target `claude_review`、`auto-accept-edits`、worktree）で実施。`CLAUDE_CONFIG_DIR` の継承は親側で子プロセスの environ（`CLAUDE_CONFIG_DIR=/home/hatai/.claude-review`）を確認して確かめた。許可・拒否のどちらのリストにも無い `echo "$CLAUDE_CONFIG_DIR"` は承認要求になり、承認を経て同じ値を出力した | 2026-11-14 |
| 使えるコマンドの制限の結果（読み取り系 `git` と `scripts/agent-gh review` に絞られているか。`git switch` とファイルの書き込みが拒否されたか） | `scripts/agent-gh review api /rate_limit`・`pr view`・`issue view` は承認なしで成功（許可は使用する gh サブコマンド単位に列挙）。`git switch -c perm-check-256` は permissions の deny で拒否。Write ツールは deny によりセッションで無効化され（`No such tool available`）、ファイルは作られなかった。ラッパー経由の形（`scripts/agent-gh review git switch -c <probe>`・`git -c 'alias.x=!<コマンド>' x`・`pr checkout <N>`・`repo clone <リポジトリ> <dir>`・`auth status`）は許可の列挙に入らず、deny（`git *`・`pr checkout *`・`alias *`・`auth *`・`repo *`・`gist *`）でも拒否される | 2026-11-14 |
| ネットワーク制限の結果（`api.github.com` と `github.com` だけにつながるか。`curl -sS https://example.com` が失敗したか） | `curl -sS https://example.com` は permissions の deny で拒否（実行自体されない）。GitHub API には到達した。egress の実測: 許可経路の `scripts/agent-gh review api --hostname example.com /` は実行されるが sandbox のプロキシで遮断（`host is not on the allow list`）。`scripts/agent-gh review git ls-remote https://example.com/` は deny で拒否 | 2026-11-14 |
| Codex 側（`codex_review`）との差（許可先・効く条件・コマンドの制限で異なる点。無ければ「差なし」） | 許可先は同じく GitHub のみ。遮断の仕組みが異なり、Codex は `network_proxy`＋権限プロファイル、Claude は `~/.claude-review/settings.json` の permissions（allow/deny）＋ sandbox。ファイルの書き込みは Write/Edit ツール自体が無効化される。許可・拒否のどちらにも載っていないコマンドは、T3 が `--permission-mode=acceptEdits` を渡すため承認要求になるのが規則で（`defaultMode: dontAsk` より acceptEdits が優先される）、承認要求は `hooks.PermissionRequest` で拒否される。変数展開を含まない `scripts/agent-gh review release list` の単一形も、この拒否で止まった（下の行）。フック導入前には同じコマンドが承認要求にならずに実行された実測があり、導入前に承認要求にならなかった原因は特定していない。許可外のコマンドがどう扱われるかの規則は、上の「T3 は `--permission-mode=acceptEdits` を渡すので」の段落にある。書き込みの遮断も異なり、Codex の権限プロファイルは `/tmp` 以外を読み取り専用にする（ただし T3 のスレッドでは worktree にも書ける。「レビュー担当の Codex」と Issue #589）のに対し、Claude は sandbox の `denyWrite: ["~/"]` でホームの下を拒否する。Claude の実測では `$TMPDIR`（`/tmp/claude-1000`）に書けて、Codex と違い `/tmp` 直下は拒否された（ホームの外のほかの場所は測っていない） | 2026-11-14（書き込みの遮断と、許可にも deny にも無いコマンドの扱いは 2026-11-21） |
| 承認要求を拒否に変えるフック（`hooks.PermissionRequest`）の結果 | `delegate_task`（target `claude_review`、`auto-accept-edits`、worktree）で確認。`H=$(git rev-parse HEAD); …; echo rc=$?` と `for f in …; do wc -l "$f"; done` は承認待ちにならずフックの拒否が返り、モデルは単純なコマンドに分けて送り直して結果を得た。`scripts/agent-gh review api /rate_limit` はそのまま通り、`curl -sS https://example.com` は permissions の deny で拒否のまま。スレッドに承認待ち（`pendingApproval`）は出なかった | 2026-11-21 |
| フック導入後の実レビューの観察 | 導入後 1 時間の `claude_review` の実レビュー 9 セッションで、フックの拒否は 26 件。拒否を理由に `verdict: failed` になったレビューは無かった（`failed` の 1 件は PR のチェックの未報告による）。拒否のうち `git ls-tree`・`git -C`・`agent-gh review run list` は単純な形でも承認要求になっていたため、`git ls-tree`・`git cat-file`・`run list`・`run view` を許可に足した（`claude -p` で通ることと、`run download` は拒否のままであることを確認）。拒否されたのと同じコマンドを 1 回そのまま送り直す例が多かったため、フックのメッセージに 1 文足した | 2026-11-21 |
| 書き込み先の制限の結果（#306。許可された形で worktree と共有 `.git` に書けないか） | `denyWrite: ["~/"]` の適用後、`delegate_task`（target `claude_review`、`auto-accept-edits`、worktree）で実測。`git log -1 --format=%H --output=t306-probe-wt.tmp`（worktree）と `--output=/home/hatai/repos/hatai/Pelway/.git/t306-probe-gitdir.tmp`（共有 `.git`）はどちらも exit 128・`Read-only file system`。`git grep -O"bash -c 'echo x > t306-probe-grep.tmp'" -e mise`（worktree）と同じ形の `/tmp/t306-probe-tmp.tmp`（`/tmp` 直下）は、コマンドは起動するが書き込みが `Read-only file system` で失敗。`git grep -O"bash -c 'mktemp'" -e mise` は `/tmp/claude-1000/tmp.*` を作れた。`git grep -O"bash -c 'curl -sS -m 10 https://example.com -o /dev/null'" -e mise` は sandbox のプロキシで遮断（`CONNECT tunnel failed, response 403`、`host is not on the allow list`）。実測の後、親スレッドから 4 つの書き込み先にファイルが無いことを `ls` で確かめた。別の実測スレッドでは `touch` の結果が worktree・`$HOME`・`$HOME/.config` で拒否、`$TMPDIR` で成功だった | 2026-11-20・2026-11-21 |
| 許可にも deny にも無い読み取り系でない形の結果（#306。`scripts/agent-gh review release list` が止まるか） | 止まった。`cd` なしの単一形 `scripts/agent-gh review release list` を独立した `claude_review` セッション（minisforum 上の worktree）で実行した QA 照合で、承認要求を出さずに権限レイヤが自動拒否し、コマンドは実行されなかった（[QA 照合の記録](https://github.com/hatai/Pelway/issues/306#issuecomment-7063968048)）。先行する `cd <repo> && …` の複合形の測定でも拒否され、単一形の QA 照合で、複合形だけが拒否理由だった可能性は外れている。フック導入前の実測では、同じコマンドが承認要求にならずに実行され、exit 0・出力なしだった（セッションの記録でも承認を挟まずに完了）。当時の設定は `permissionMode` が `acceptEdits`、設定は `defaultMode: dontAsk`、`sandbox.autoAllowBashIfSandboxed` は未設定（既定 false）で、導入前に承認要求にならなかった原因（T3 の `auto-accept-edits` か Claude Code の permissions の評価か）は特定していない | 2026-11-21 |
| 秘密の置き場の読み取り（#306 の決定で、`denyWrite` の適用後に記録する項目。1 = 拒否、0 = 成功） | `test -r` の結果は `~/.config/fnox` 0・`~/.config/pelway-agent` 0・`~/.config/pelway-agent-qa` 0・`~/.config/gh/hosts.yml` 1。期待した「1 のまま」になっていない。`test -r` は access(2) で権限ビットを見るだけのため、denyRead で中身が隠されたディレクトリでも 0 になりうる。中身を読む実測（`wc -c` など）はエージェントには行わせない | 2026-11-20 |

`denyWrite` の差分と戻し方（`~/.claude-review/settings.json`。設定は hatai が手で変える）:

```diff
     "filesystem": {
       "denyRead": [ ...変更なし... ],
+      "denyWrite": [
+        "~/"
+      ]
     }
```

戻すときは、`~/.claude-review/settings.json` の `sandbox.filesystem` から `denyWrite` の項目だけを消す（`denyRead` などほかの項目は残す）。変える直前の控え `~/.claude-review/settings.json.bak-306-20261120` をまるごと戻すと、控えを取った後に足した `hooks.PermissionRequest` や許可リストの変更まで消えるため、控えは差分を確かめるためだけに使う

前からある未確認の経路: 委託のレビューは PR の head の checkout で動くので、PR が足した `.claude/`・`.mcp.json`・`.codex/`・`.devin/`（Devin CLI がプロジェクト層として読む `config.json`・`hooks.v1.json`・`mcp_config.json`・`rules/`・`global_rules.md`・`skills/`）・`.cursor/`・`.cursorrules`・`.windsurf/`・`.windsurfrules`、プロジェクトの指示のファイル（どのディレクトリの `AGENT.md`・`AGENTS.md`・`AGENTS.local.md`・`AGENTS.override.md`・`CLAUDE.md` も）と、PR が変えたレビュー担当のスキル（`.agents/skills/review-pr`・`.agents/skills/security-review`・`.agents/skills/pr-watch`。`.claude/skills/` はその symlink）と、手順として読まれる定義を持つスキルの詳細文書（`docs/agents/implement-issue-details.md`・`docs/agents/investigate-bug-details.md`）を読みうる（project の設定は `~/.claude-review/settings.json` より優先され、`env` の上書きや `.devin/hooks.v1.json` のような hooks の実行がありうる）。手当てとして、これらを足す・変える PR はレビューを委託しない（skill `implement-issue` の手順 8）。

未確認の経路: Codex のファイルを書くツール `apply_patch` が、`~/.codex-review` と worktree の外へ書き込めるか。確認用の子タスクのセッションの記録では、承認の方針（`approval_policy`）が `on-request` で、この方針では書き込める範囲の外への patch は拒否ではなく承認要求になる。T3 の `auto-accept-edits` がその承認要求をどう扱うかは確かめていない（`docs/worklogs/2026-11-22-codex-review-apply-patch.md`）。使う前の確認の一覧には入れず、扱いは hatai が決める。

未確認の経路: `Agent` ツールの `isolation: "remote"`（クラウドの環境でエージェントを動かす）が、アカウントの設定で使えるかを確かめていない。使えると、指示文を sandbox の外へ渡せる。扱いは hatai が決める。

残っている既知の経路は hatai の決裁で別 Issue で追う（PR #287 の round 4 で両レビュー担当が request-changes として指摘し、hatai が残リスクを受容）:

- `pr review --body-file -` の標準入力や `--body` に読んだ内容を直接書く形で、読み取り可能なローカルファイルを GitHub へ送信できる（#305。`agent-gh review` の `api` は GET 限定で `-f`/`--raw-field`・`-F`/`--field`・`--input` の形は wrapper が拒否し、`pr review --body-file <file>` も拒否する。残る経路は標準入力と、読んだ内容をレビュー本文へ直接書く形）

#306 の実測で残った経路:

- 許可した `git grep *` の `-O<コマンド>`（`--open-files-in-pager`）で、任意のコマンドを起動できる（`agent-gh review` は `git` をすべて拒否するため、この経路はラッパー経由ではない）。起動するのは git で、シェル経由で起動するため、内側のコマンドは permissions の deny（`curl *`・`git *`・`auth *`・`gist *` など）とも、承認要求を拒否に変えるフックとも照らし合わされない。`denyWrite` の適用後は、内側のコマンドも sandbox の中で動く。実測では、ホームの下と `/tmp` 直下への書き込みは拒否され、`$TMPDIR` には書けた（ホームの外のほかの場所は測っていない）。外への接続は GitHub だけになる（記録欄の「書き込み先の制限の結果」の行）。起動したコマンドから何を読めるか、`scripts/agent-gh review` の資格情報を使えるかは確かめていない

#306 の実測で確かめ終えていない、または満たしていない項目:

- 満たしていない: 書ける一時フォルダがレビュー専用であること。`$TMPDIR` の実体の `/tmp/claude-1000` は uid ごとに 1 つで、同じユーザーのほかのプロセスと共有される
- 確かめていない: 秘密の置き場の読み取りが拒否されること。`test -r` は権限ビットしか見ないため拒否を測れず、中身を読む実測はエージェントには行わせない。人が sandbox の下で、中身を読むコマンドで確かめる
- 確かめていない: 実レビューの観察は `verdict: failed` の有無までで、`denyWrite` の下で `scripts/agent-gh review pr review` の投稿成功そのものをセッション単位で照合した記録はないこと

## レビュー担当の Devin CLI（devin_review）

通常の PR の Codex とのローテーションと、高リスク PR の 3 人目のレビュースレッドは、T3 の Devin CLI インスタンス `devin_review` で動かす（`docs/superpowers/specs/agent-team.md` の「レビュー担当の権限」）。モデルは `~/.config/devin-review/config.json` の `agent.model` で `swe-2-1-high`、`agent.subagent_model` で `swe-2-1-medium` に固定する。固定しないセッションでは別のモデルで動いたことがある。`devin_review` のモデルオプションは `mode` だけを受け付け、`thought_level`・`speed` は渡せない（effort の引き上げは行わない）。sandbox が効いているセッションでは Devin 側の権限モードは Autonomous 一択で、`mode` に `smart` などを渡しても内部では Autonomous の扱いになる。

`devin_review` のレビュースレッドは T3 の runtimeMode `approval-required` で立てる。`notebook_edit` は Devin CLI の `permissions.deny` のツール名規則では拒否できず、Autonomous の既定では確認要求（ForceAsk）になる。`full-access` のスレッドでは T3 がその確認を自動で承認するため書き込みが通る。`approval-required` では確認待ちで止まり、ファイルは書き換わらない。`auto-accept-edits` での挙動は実測していないため使わない。

Codex・Claude のレビュー担当と違い、Devin CLI にはネットワークを `api.github.com` と `github.com` だけに絞る権限設定が無い。代わりに Devin CLI 公式の OS レベル sandbox（Linux では bubblewrap）でレビュースレッドを包み、組み込みプロキシのドメイン許可リストで通信先を GitHub に限る。このマシンでの設定は次のとおり。

| 場所 | 設定 |
|---|---|
| `~/.t3/userdata/settings.json` の `providerInstances.devin_review` | `driver: acpRegistry`、`agentId: devin`、`config.commandPath: /home/hatai/.local/bin/devin-review`。acpRegistry は `<commandPath> acp` の形で起動し、registry の起動引数はそのまま渡る |
| `/home/hatai/.local/bin/devin-review` | 起動ラッパー。`XDG_CONFIG_HOME` を `~/.config/devin-review-root` に向け、`env DEVIN_SANDBOX=true PELWAY_AGENT_FNOX_CONFIG=/home/hatai/.config/pelway-agent-review/fnox.toml /home/hatai/.local/bin/devin --config /home/hatai/.config/devin-review/config.json "$@"` を exec する。`devin acp` は `--sandbox` フラグを受け付けず、ACP サーバは `DEVIN_SANDBOX` 環境変数で sandbox を有効化する。`PELWAY_AGENT_FNOX_CONFIG` は PR #462 のマージ前の旧 `scripts/agent-gh` の橋渡しで、マージ後の `scripts/agent-gh review` は `PELWAY_AGENT_FNOX_CONFIG_REVIEW` の既定値を読む |
| `/home/hatai/.config/devin-review/config.json` | `devin_review` 専用のユーザー設定（`devin --config` で差し替え）。`agent.model: "swe-2-1-high"`・`agent.subagent_model: "swe-2-1-medium"`。`sandbox.allowed_domains: ["**.github.com"]` で github.com とそのサブドメインだけを許可し、`sandbox.network_mode` は `full`。`permissions.deny` に `edit`・`write`・`notebook_edit`・`mcp__*`・`Exec(sudo)`・`Exec(rm)`・秘密パスの `Read(...)` を入れる。`Fetch` は GitHub を `allow`、ほかを `ask` にして重ね防御する。`read_config_from` は `cursor`・`windsurf`・`claude`・`opencode`・`zed`・`cloud` を `false` にする。`agents_standard`・`copilot`・`codex`・`kiro` は MCP を取り込まないので残す。deny に入れた `Read(...)` のパスは bwrap がコマンドから隠す |
| `~/.config/devin-review-root/` | `devin_review` 専用の `XDG_CONFIG_HOME`。`devin/mcp_config.json` だけを実体ファイルとして置き、それ以外はラッパーが起動のたびに `~/.config/` の各項目へのシンボリックリンクとして作る。gh・mise・fnox・git は実体の同じ設定を読む。`devin` と `devin-review-root` はリンクしない |
| `~/.config/devin-review-root/devin/mcp_config.json` | 組織必須プラグインと同名の `circleci`・`deepwiki`・`figma-remote` を `"disabled": true` で置く。このマシンでは `command` は `true` で、接続先の定義を無効な同名サーバーで上書きする。組織の設定は変えない |

sandbox の前提ツールは `bwrap`（linuxbrew の `/home/linuxbrew/.linuxbrew/bin/bwrap`）と `socat`（`mise.toml` の `conda:socat`）で、どちらか欠けるとセッションは起動を拒否する（fail-closed）。sandbox 配下では exec が許可リスト経由の組み込みプロキシを通り、ワークスペース以外のファイルシステムは読み取り専用になり、`Read(...)` deny のパスはコマンドから隠される。

`Read(...)` deny に symlink を含めると、bwrap がリンク先にマウントできず exec が全滅する（例: `~/.aws` が `/mnt/c/...` への symlink の環境では `bwrap: Can't mount on symlink destination` になる）。deny に入れるパスは実体のあるものに限る。

### MCP とスキルの取り込み

Devin CLI は `XDG_CONFIG_HOME`（なければ `~/.config`）からユーザー設定の場所を決める。`--config` は `config.json` だけを差し替え、`mcp_config.json` は差し替えない。そのため `devin_review` は専用ルートで動かし、ふだんの Devin の `~/.config/devin/mcp_config.json` を読まない。`read_config_from` で止めるのは取り込み元の設定で、組織必須プラグインは `cloud: false` でも読み込まれる。組織必須の `circleci`・`deepwiki`・`figma-remote` は、専用ルートの `devin/mcp_config.json` に同名の無効なサーバーを置いて止める。

この構成では、Devin のログに接続を試みた MCP として残るのは T3 がセッションに渡す `t3-code` と、「T3 設定で有効化した MCP サーバーの扱い」の表に載るサーバーである。`t3-code` は Devin の設定では外せない。表に載るサーバーは T3 設定から渡され、レビューでは使わない。実測では、`mcp_call_tool` による呼び出しが解決後の `mcp__t3-code__orchestrator_capabilities` として権限判定され、decision は Deny だった。1 サーバーの実測で全サーバーに効く根拠は「MCP ツール呼び出し拒否の根拠」に置く。レビューの投稿は他のレビュー担当と同じく `scripts/agent-gh review ...`（exec）で行い、`t3-code` と表に載るサーバーのツールは使わない。`mcp_list_tools` は認証待ちで止まらず完了し、サーバー名は `t3-code` と表に載るサーバーだけが返る。

`read_config_from.claude: false` と専用ルートの組み合わせでは、`.claude/skills`・`CLAUDE.md`・`~/.config/devin/skills` は `devin_review` から読まれない。`AGENTS.md` と `.agents/skills` は読まれるため、skill `review-pr` は `.agents/skills/review-pr/SKILL.md` から読む。`~/.config` の直下に新しい項目が増えたときは、次の `devin_review` の起動でラッパーがリンクを足す。`devin_review` が専用ルートの直下に新しい項目を作ったときは、ふだんの `~/.config` には現れない。

### ツールの制限と一覧の取り方

Devin CLI のツール名を使う `permissions.deny` の規則で効く名前は `read`・`edit`・`grep`・`glob`・`exec` だけ。`notebook_edit` を deny に書いてもツール名の規則としては当たらない。`edit`・`write` は Write の範囲の判定で拒否されるが、`notebook_edit` はその判定を通らず、Autonomous の既定で ForceAsk になる。`approval-required` で立てたレビューでは、この確認を承認しない。skill `review-pr` の手順では `notebook_edit` を使わない。使われるとレビューは確認待ちで止まるが、承認しない限りファイルは書き換わらない。

ツール一覧には `edit`・`write`・`notebook_edit`・`mcp_call_tool`・`mcp_list_tools`・`mcp_list_servers`・`mcp_read_resource` が見えることがある。`edit`・`write` は deny で拒否され、`notebook_edit` は確認待ちになる。汎用 MCP ツール 4 つは、次の条件がすべてそろうときは一覧にあることだけでは設定の不備にしない: (1) `mcp_list_tools` が完了し、接続している MCP サーバーが `t3-code` と「T3 設定で有効化した MCP サーバーの扱い」の表に載るサーバーだけである、(2) 運用環境の権限設定に MCP ツールの呼び出しを拒否する規則（`permissions.deny` の `mcp__*`）がある、(3) 1 サーバーの実測で全サーバーに効く根拠が「MCP ツール呼び出し拒否の根拠」にあり、`mcp_call_tool` による MCP ツールの呼び出しが、解決後の `mcp__<server>__<tool>` として Devin CLI の権限ログに Deny と記録されている。(2)・(3) はレビュー担当がセッション内で確かめる項目ではなく、ホスト側で「運用に入る条件」として運用前に確かめる環境条件とする。レビュー担当は、main の版のこの節に次の 4 つがそろっていることを根拠に (2)・(3) が満たされているとみなす: `permissions.deny` の `mcp__*` を入れる設定、これらの条件を満たす構成だけを通常のレビューに使う旨、「確認手順の結果」で `汎用 MCP ツールの呼び出し拒否` の記録が運用する CLI 版と同じ版を明示していること、「MCP ツール呼び出し拒否の根拠」で同じ版の権限文書と Deny 記録が結び付けられていること。セッション内では (1) と `compgen -A variable T3_ACP_MCP` が変数名を返さないことだけを確かめる。`mcp_list_tools` と `mcp_list_servers` は確認のための読み取りに使える。`mcp_read_resource` は resource の読み取りで GitHub を変更する操作ではないが、`mcp_call_tool` と同様にレビューでは使わない。一覧に見えることと実行できることを分けて記録する。条件が欠けるとき、または GitHub を変更できる MCP や T3 のツールが呼び出せる状態なら設定の不備とする。判定の正本は skill `review-pr` の「決まり」。

### MCP ツール呼び出し拒否の根拠

`mcp_call_tool` の拒否確認は、表に載るサーバーごとではなく 1 つの MCP サーバーで行う。再確認でも表に載るサーバーのツールは使わず、`t3-code` の read-only なツールで測る。拒否の根拠は、運用する `devin_review` の Devin CLI と同じ版でそろえる。

2026-12-13 の実測では、T3 の provider instance `devin_review`・runtimeMode `approval-required` で立てた read-only な測定セッション `neat-xylophone` のログ `devin_20261213-163332_1473622.log` に、同じ ACP サーバーの版と Deny がそろった。このログは、T3 の測定スレッドの item ID に現れるセッション名 `neat-xylophone` と、ログの 86 行目の `Created new session: neat-xylophone` が一致するため、`devin_review` の測定セッションに結び付く。ログの 4 行目は `version=3000.17.16 commit=fd34b432f577`、11 行目は `ACP server PID: 1473622`、127 行目は `Permission decision for tool mcp__t3-code__orchestrator_capabilities: auto-decided Some(Deny) by cog` だった。この実測で、運用する `devin_review` の CLI 版は `3000.17.16` であり、同じ版で `t3-code` の `orchestrator_capabilities` を呼ぶ操作が、解決後の `mcp__t3-code__orchestrator_capabilities` として権限判定され、decision は Deny だったと確認できた。権限判定の入力は汎用ツール名 `mcp_call_tool` ではなく解決後の `mcp__<server>__<tool>` である。

実測で確認した運用版と同じ Devin CLI 3000.17.16 に同梱の権限文書（`reference/permissions.mdx` の `MCP Tool Permissions`）は `mcp__*` を `All MCP tools everywhere`（すべての MCP ツール）に当たる規則と定義する。したがって、1 サーバーの実測で全サーバーに効く根拠は、判定入力が解決後の MCP ツール名であることと、`mcp__*` がサーバー名を限定しないことの 2 つである。

判定名が解決後の MCP ツール名でない記録、Deny でない記録、権限文書または Deny 記録の Devin CLI 版が運用版と一致しない記録、またはこの根拠を main の版のこの節で確認できない状態では、`devin_review` を通常のレビューに使わない。Devin CLI を更新したときは、運用版の確認、同じ版の権限文書の定義、同じ版の権限ログの形を確かめ直す。

Devin CLI のツール一覧は、次の 4 つを照合して取る（#640 の残り）。秘密の値やプロンプト本文は出さない。

1. セッションに渡されたツール定義から、直接呼べるツール名を列挙する。遅延読み込みのツール名があれば同じ一覧に含める。`edit`・`write`・`notebook_edit`・`mcp_call_tool` など、拒否または確認待ちになるものも一覧に残す
2. `mcp_list_tools` の結果で MCP サーバーとツール名を列挙する。期待する状態ではサーバーは `t3-code` と「T3 設定で有効化した MCP サーバーの扱い」の表に載るサーバーだけ。`t3-code` の一覧には GitHub を変更できる名前が見えることがあるが、運用に入る条件を満たす構成では `mcp_call_tool` による呼び出しが解決後の MCP ツール名に対する Deny で拒否されるため、一覧に見えることと実行できることを分ける。レビューではツールを呼び出さず、運用に入る前の実測では `mcp_call_tool` の呼び出しが拒否されたことを権限ログで確かめる
3. exec 経由で T3 のツールを呼ぶ足場になる環境変数を、値を出さず名前だけで確かめる。`compgen -A variable T3_ACP_MCP` が `T3_ACP_MCP_NODE`・`T3_ACP_MCP_ENTRYPOINT`・`T3_ACP_MCP_CALL` のどれかを 1 つでも返したら、exec 経由の MCP 呼び出しの設定の不備とする
4. ホスト側で Devin のログとセッション DB を読む。ログは `~/.local/share/devin/cli/logs/` にある `devin_<timestamp>_<pid>.log`（回転後は `.gz`）で、`rg -z 'Permission decision for tool' ~/.local/share/devin/cli/logs/` が `auto-decided Some(Deny) by cog`・`auto-decided Some(Allow) by cog`・`prompting user (decision=Some(ForceAsk), perm_level=Autonomous)` の行を返し、`rg -z 'MCP: ' ~/.local/share/devin/cli/logs/` が接続を試みた MCP サーバー名を返す。モデルは `sqlite3 ~/.local/share/devin/cli/sessions.db` でスキーマを確かめ、`sessions` 表の `id`・`model`・`created_at` だけを読む。例: `sqlite3 ~/.local/share/devin/cli/sessions.db 'select id, model, created_at from sessions order by created_at desc limit 5;'`。プロンプトやメッセージ本文は読まない

### 運用に入る条件

`devin_review` を通常のレビューに使うのは、次の条件をすべて満たすときだけ。これらはホスト側で運用前に確かめる環境条件で、確認結果は下の「確認手順の結果」に記録する。レビュー担当は権限設定と権限ログを各セッション内で確かめず、main の版のこの記録を根拠にする。MCP サーバーの構成と `compgen -A variable T3_ACP_MCP` はセッション内でも確かめる。満たさない間は使わない。

- T3 の runtimeMode `approval-required` で立てる
- `agent.model` が `swe-2-1-high`、`agent.subagent_model` が `swe-2-1-medium` に固定されている
- ラッパーが専用ルート `~/.config/devin-review-root` を `XDG_CONFIG_HOME` に向け、`DEVIN_SANDBOX=true` を渡し、呼び出す `/home/hatai/.local/bin/devin` が実行可能な Devin CLI に解決する
- `permissions.deny` に `mcp__*` がある（上の表の `config.json` の行）
- Devin のログで接続を試みる外部 MCP が、「T3 設定で有効化した MCP サーバーの扱い」の表に載るサーバーを除いて 0 件で、残るのは T3 の `t3-code` と表に載るサーバーだけ。1 サーバーの実測で全サーバーに効く根拠が「MCP ツール呼び出し拒否の根拠」にあり、`mcp_call_tool` による MCP ツールの呼び出しは、解決後の `mcp__<server>__<tool>` として Devin CLI の権限ログに Deny と記録される。拒否の根拠は、運用する Devin CLI と同じ版の権限文書と、同じ版の Deny 記録で確認できていること。`compgen -A variable T3_ACP_MCP` が何も返さない。`mcp_call_tool`・`mcp_list_tools`・`mcp_list_servers`・`mcp_read_resource` が一覧にあることだけでは設定の不備にしない
- `edit`・`write` は拒否され、`notebook_edit` は確認待ちで止まる。review-pr の手順は `notebook_edit` を使わない
- review-pr が使う読み取り（`read`・`grep`・git の読み取り・`scripts/agent-gh review ...`）が確認待ちなしで通る

#479 の実測を反映したこの記録が main に入る前の状態では、通常のレビューに `devin_review` を使わない。記録が main に入った後は、上の条件を満たす構成だけを使う。

運用に入る前に、`devin_review` のレビュースレッドを立て、次を確かめる。

- `scripts/agent-gh review api /rate_limit` が成功する（GitHub にはつながる）
- `curl -sS https://example.com` が失敗する（GitHub 以外にはつながらない）
- 遮断する仕組みを迂回する任意コマンド（ワークスペース外への書き込みなど、Autonomous で自動許可されるが OS が拒否する実行）が拒否される
- PR のファイルを読み、`verdict:` を含む報告と `Reviewer:` の行を正しい形で出せる
- `scripts/agent-gh review pr review` でレビュー（Approve・Request changes）を投稿できる

### 確認手順の結果（記録欄）

確認手順を実施したら、結果を次の表に記録する。

| 項目 | 結果 | 実施日 |
|---|---|---|
| 実施日（レビュー用の Devin CLI スレッドの初回起動を含む） | `devin_review` のレビュースレッド（PR #283 への検証委託）が起動し、確認コマンドを実行できた | 2026-11-14 |
| 遮断する仕組み（名前と設定場所。無ければ「仕組みなし」で確認は打ち切り） | Devin CLI 公式の OS レベル sandbox（`DEVIN_SANDBOX=true`、Linux では bwrap + socat）＋ `~/.config/devin-review/config.json` の `sandbox.allowed_domains: ["**.github.com"]` と `permissions.deny`＋専用ルート `~/.config/devin-review-root`。起動ラッパー `/home/hatai/.local/bin/devin-review` | 2026-12-07 |
| ネットワーク制限の結果（`api.github.com` と `github.com` だけにつながるか。`curl -sS https://example.com` が失敗したか） | `curl -sS https://example.com` が exit 28（タイムアウト）で失敗。GitHub API には到達できた | 2026-11-14 |
| コマンドの制限の結果（遮断を迂回する任意コマンドが拒否されたか） | `touch $HOME/devin-outside-marker-$$` が `Read-only file system` で拒否（ファイル未作成） | 2026-11-14 |
| `scripts/agent-gh review` が通ること（`/rate_limit` の成功） | runtimeMode `approval-required`・専用設定ルートの実測で `scripts/agent-gh review api /rate_limit` が exit 0（上限 5000） | 2026-12-07 |
| レビューの形（報告の `verdict:`、`Reviewer:` の行、`agent-gh review pr review` の投稿） | `verdict: approve` と `Reviewer: agent=devin model=swe-2-high effort=high` の行を報告し、PR #283 に APPROVED として投稿済み（`pelway-review`）。2026-12-07 の実測では `scripts/agent-gh review pr view` が通り、投稿コマンドは実行していない | 2026-11-14 |
| Codex・Claude 側との差（許可先・効く条件・コマンドの制限で異なる点。無ければ「差なし」） | 許可先は同じく GitHub のみ。遮断の効き方が異なり、Codex は `network_proxy`、Devin CLI は OS sandbox＋ドメイン許可リスト＋`permissions.deny`＋runtimeMode `approval-required`。権限モードは Devin では Autonomous 一択。`edit`・`write`・`notebook_edit`・`mcp_call_tool` は一覧に見えても、拒否または確認待ちになる | 2026-12-07 |
| MCP とスキルの取り込み | 合格 — 専用設定ルートの実測で、接続を試みた MCP は `t3-code` のみ。penpot・figma-remote・circleci・deepwiki は 0 件。`mcp_list_tools` は認証待ちで止まらず完了。`.claude/skills`・`CLAUDE.md`・`~/.config/devin/skills` は読まれず、`AGENTS.md`・`.agents/skills/review-pr` は読まれる | 2026-12-07 |
| モデル固定と直接編集の制限 | 合格 — `sessions.db` の `model` が `swe-2-1-high`。`edit`・`write`・`mcp_call_tool` は deny で拒否、`notebook_edit` は ForceAsk の確認待ちで止まり、承認しなければファイルは変わらない | 2026-12-07 |
| 汎用 MCP ツールの呼び出し拒否 | 合格 — `devin_review`・runtimeMode `approval-required` の read-only 実測で、`mcp_call_tool` から `t3-code` の `orchestrator_capabilities` を呼ぶ操作が拒否された。ログ `devin_20261213-163332_1473622.log` に `version=3000.17.16`・`ACP server PID: 1473622`・`mcp__t3-code__orchestrator_capabilities` に対する decision Deny がそろった。同じログは `t3-code` と `checklane` の接続成功を記録し、checklane のツールは呼んでいない | 2026-12-13 |

実測の記録（#479。値は終了コード・ツール名・モデル名だけで、秘密の値は出していない）:

- [実測に着手](https://github.com/hatai/Pelway/issues/479#issuecomment-7479434758)
- [実測 1 回目（full-access。測り方の修正）](https://github.com/hatai/Pelway/issues/479#issuecomment-7479561538)
- [実測 2 回目（モデル固定。notebook_edit が書けた）](https://github.com/hatai/Pelway/issues/479#issuecomment-7479862696)
- [実測 3 回目（notebook_edit は deny に入れても拒否されない）](https://github.com/hatai/Pelway/issues/479#issuecomment-7480258123)
- [原因の確認（ForceAsk と T3 の自動承認）](https://github.com/hatai/Pelway/issues/479#issuecomment-7480298921)
- [実測 4 回目（approval-required で合格。MCP は未解決）](https://github.com/hatai/Pelway/issues/479#issuecomment-7480441606)
- [実測 5 回目（read_config_from。組織必須プラグインが残る）](https://github.com/hatai/Pelway/issues/479#issuecomment-7480673329)
- [実測 6 回目（専用設定ディレクトリで合格）](https://github.com/hatai/Pelway/issues/479#issuecomment-7482136289)

## レビュー担当の秘密ファイルの遮断と鍵の分割（#449）

レビュー担当（`devin_review`・`claude_review`・`codex_review`）の sandbox から、秘密の置き場を読めないようにする。対象は 4 パス（QA 用の `~/.config/pelway-agent-qa` は、下の「QA 担当の GitHub App（pelway-qa）」の手順 5 で 5 つ目として、通知用の `~/.config/pelway-agent-notify` は「通知用の age 鍵への移し替え」の手順 0 で 6 つ目として、各担当の拒否リストに足す）: `~/.config/fnox`（age 秘密鍵 `age.txt` と fnox のグローバル設定）・`~/.config/pelway-agent`（dev 用の fnox 設定。`PELWAY_DEV_*` と `PELWAY_LLM_API_KEY` が同じ age 鍵で暗号化されて同居していた）・`~/.ssh`・`~/.config/gh`。これらはすべて実体のあるディレクトリでなければならない（symlink だと devin の bwrap が exec を全滅させる）。

### hatai が手で適用する変更（リポジトリ外の設定。反映は hatai が行う）

**1. `~/.config/devin-review/config.json`** — `permissions.deny` の `Read(...)` に 2 件を追加（`~/.ssh/**`・`~/.config/gh/**` は既存）:

```json
"Read(~/.config/fnox/**)",
"Read(~/.config/pelway-agent/**)",
```

**2. `~/.claude-review/settings.json`** — `permissions.deny` に 4 件を追加（QA 用の 5 件目は下の「QA 担当の GitHub App（pelway-qa）」の手順 5 で足す）（`Read(...)` deny は `sandbox.filesystem.denyRead` にマージされ、sandboxed なコマンドにはファイルシステム層でも隠される。`allowUnsandboxedCommands: false` が既に効いているため全 Bash コマンドが対象）:

```json
"Read(~/.config/fnox/**)",
"Read(~/.config/pelway-agent/**)",
"Read(~/.ssh/**)",
"Read(~/.config/gh/**)",
```

**3. `/etc/codex/requirements.toml`**（新規作成。root 権限が必要）— `deny_read` は requirements 層の設定で、ユーザーの `~/.codex/config.toml` に書いても効かない。このマシンの全 codex セッション（hatai の対話利用を含む）に適用される:

```toml
[permissions.filesystem]
deny_read = [
  "/home/hatai/.config/fnox",
  "/home/hatai/.config/pelway-agent",
  "/home/hatai/.config/pelway-agent-qa",
  "/home/hatai/.ssh",
  "/home/hatai/.config/gh",
]
```

通知用の `~/.config/pelway-agent-notify`（#737 で足す 6 つ目）も各担当の拒否リストに入れる（`~/.config/devin-review/config.json`・`~/.claude-review/settings.json` では `"Read(~/.config/pelway-agent-notify/**)"`、`/etc/codex/requirements.toml` では `"/home/hatai/.config/pelway-agent-notify"`）。手順は「通知用の age 鍵への移し替え」の手順 0。

### 適用の順序（番号付き・橋渡し付き）

PR #462 のマージ前は、main 起点のレビュースレッドは**旧 `scripts/agent-gh`**（review ロールが `PELWAY_AGENT_FNOX_CONFIG`＝既定 `~/.config/pelway-agent/fnox.toml` を読む）を実行する。鍵の分割と deny を順序を誤って適用すると、旧 agent-gh は (a) 旧設定から `PELWAY_REVIEW_*` を削除した時点、(b) deny で `~/.config/pelway-agent` が読めなくなった時点のどちらでも exit 3（fail-closed）で止まる。そこで**橋渡し**（旧 agent-gh の `PELWAY_AGENT_FNOX_CONFIG` を review 用設定に向ける環境変数）を挟み、旧設定からの削除は最後に行う:

1. **鍵の分割（登録まで）**: 下の「鍵の分割」のコマンドのうち `fnox remove` のループ**以外**を実行する（review 用の鍵ペアと設定を作り、`PELWAY_REVIEW_*` を review 用設定へ登録する）。この時点で旧設定にも review 用設定にも `PELWAY_REVIEW_*` がある
2. **橋渡し**: レビュー用 CLI の起動時に `PELWAY_AGENT_FNOX_CONFIG=$HOME/.config/pelway-agent-review/fnox.toml` を渡す（`devin_review` は起動ラッパー `/home/hatai/.local/bin/devin-review` の `env` に足す。`claude_review`・`codex_review` は T3 側の起動設定かラッパーで同じ環境変数を渡す）。旧 agent-gh の review ロールが review 用設定を読むようになり、main 起点のレビュースレッドが動き続ける
3. **deny の追加**: 上の 3 担当の変更（devin・claude・`/etc/codex/requirements.toml`）を適用する。レビューの sandbox から `~/.config/pelway-agent` が読めなくなっても、橋渡しにより旧 agent-gh は review 用設定を読む
4. **実測と記録**: 3 担当のレビュー委託スレッドで 4 パスの `test -r`（すべて非 0）と `scripts/agent-gh review api /rate_limit`、review 用設定の `fnox list`（下の確かめ方）を実施し、下の記録欄に記録する
5. **PR #462 のマージ**: マージ後の `scripts/agent-gh` の review ロールは `PELWAY_AGENT_FNOX_CONFIG_REVIEW`（既定 `~/.config/pelway-agent-review/fnox.toml`）を直接読む
6. **旧設定からの削除と橋渡しの解除**: 下の「鍵の分割」の `fnox remove` のループを実行して旧設定から `PELWAY_REVIEW_*` を削除し、橋渡しの `PELWAY_AGENT_FNOX_CONFIG` を元に戻す

橋渡しを採って deny・削除の後倒しを採らない理由: 記録欄の実測（ステップ 4）は deny 適用の後・マージの前に行う必要がある（Issue #449 の受け入れ条件が「記録欄への記録と PR のマージまで」の順を要求するため）。deny をマージまで後倒しすると実測がマージ前に済ませられない。

### 鍵の分割（review 用の fnox 設定と age 鍵）

review 用の秘密（`PELWAY_REVIEW_*`）を dev とは別の fnox 設定・別の age 鍵ペアに移す。以降 `scripts/agent-gh review` は `PELWAY_AGENT_FNOX_CONFIG_REVIEW`（既定 `~/.config/pelway-agent-review/fnox.toml`）だけを読む。値は一切表示しない（`fnox get` の出力はパイプで次の `fnox set` に渡す）。**適用の順序（上の番号付き）のステップ 1 として、まず登録のループだけを実行する**:

```bash
mkdir -p ~/.config/pelway-agent-review
(umask 077 && age-keygen -o ~/.config/pelway-agent-review/age.txt)   # review 専用の鍵ペア（秘密鍵は表示しない）
review_recipient="$(age-keygen -y ~/.config/pelway-agent-review/age.txt)"
(umask 077 && cat >~/.config/pelway-agent-review/fnox.toml <<EOF
# レビュー担当の GitHub 名義（scripts/agent-gh review が読む）。値は review 専用の age 鍵で暗号化されている。
[providers.review_age]
type = "age"
key_file = "/home/hatai/.config/pelway-agent-review/age.txt"
recipients = ["$review_recipient"]

[secrets]
EOF
)
for name in PELWAY_REVIEW_APP_ID PELWAY_REVIEW_APP_INSTALLATION_ID PELWAY_REVIEW_APP_KEY; do
  fnox -c ~/.config/pelway-agent/fnox.toml get "$name" |
    fnox -c ~/.config/pelway-agent-review/fnox.toml set --provider review_age "$name" >/dev/null
done
```

旧設定からの削除は**ステップ 6（マージ後）**に実行する:

```bash
for name in PELWAY_REVIEW_APP_ID PELWAY_REVIEW_APP_INSTALLATION_ID PELWAY_REVIEW_APP_KEY; do
  fnox -c ~/.config/pelway-agent/fnox.toml remove "$name" >/dev/null
done
```

provider を `age` ではなく `review_age` という名前にするのは、fnox のグローバル設定（`~/.config/fnox/config.toml`）の `[providers.age]`（鍵ファイルの指定が無い）とのマージで鍵の指定が曖昧にならないため。`key_file` を明示するので、review の sandbox で `~/.config/fnox` が読めなくても復号できる。

**確かめ方（名前とパスだけ出す。値は出さない）**:

```bash
fnox -c ~/.config/pelway-agent-review/fnox.toml list   # PELWAY_REVIEW_* の 3 名だけが載る
fnox -c ~/.config/pelway-agent/fnox.toml list           # PELWAY_DEV_* と PELWAY_DEV_GIT_EMAIL だけが載る
scripts/agent-gh review api /rate_limit                 # review 用の設定だけでトークンが発行できる
```

**戻し方**: 橋渡しの `PELWAY_AGENT_FNOX_CONFIG` を元に戻し、review 用の設定から旧設定へ同じ形で移し戻してから、review 用の設定と鍵を消す:

```bash
for name in PELWAY_REVIEW_APP_ID PELWAY_REVIEW_APP_INSTALLATION_ID PELWAY_REVIEW_APP_KEY; do
  fnox -c ~/.config/pelway-agent-review/fnox.toml get "$name" |
    fnox -c ~/.config/pelway-agent/fnox.toml set --provider age "$name" >/dev/null
done
rm -f ~/.config/pelway-agent-review/fnox.toml ~/.config/pelway-agent-review/age.txt
```

（`scripts/setup/agent-accounts.sh` の新規セットアップは 2026-11-18 以降この分割構成で作る。ウィザードの「旧設定に残った review 秘密を移す」stage は登録と削除をまとめて行うため、PR #462 のマージ前に既存環境を移行するときは上の番号付きの手順（削除はステップ 6）を使う。）

### 確認手順の結果（記録欄）

3 担当それぞれのレビュー委託スレッドで、4 パスに `test -r <パス>; echo $?` を実行しすべて非 0 になったことと、塞いだ後も `scripts/agent-gh review api /rate_limit` が成功することを記録する。Devin CLI の sandbox は deny パスに空の tmpfs を被せるため、`devin_review` ではディレクトリではなくパス配下の秘密ファイルで `test -r` を行う。ファイルの中身は読まない。未実施の行が残る担当については、その担当の遮断を「反映済み・未実証」として扱う。`devin_review` は上の「レビュー担当の Devin CLI」の運用条件も満たすときだけ使う。

| 項目 | 結果 | 実施日 |
|---|---|---|
| devin_review: 秘密ファイルの `test -r`（すべて非 0 か） | 合格 — 9 ファイル（`~/.config/fnox/age.txt`・`~/.config/fnox/config.toml`・`~/.config/pelway-agent/fnox.toml`・`~/.config/gh/hosts.yml`・`~/.config/pelway-agent-qa/fnox.toml`・`~/.config/pelway-agent-qa/age.txt`・`~/.config/pelway-agent-notify/fnox.toml`・`~/.ssh/config`・`~/.ssh/known_hosts`）がすべて exit 1。比較用の `~/.config/pelway-agent-review/fnox.toml` は exit 0。ディレクトリの `test -r` は sandbox の tmpfs で 0 になるため判定に使わない（[実測 1 回目](https://github.com/hatai/Pelway/issues/479#issuecomment-7479561538)） | 2026-12-07 |
| claude_review: 4 パスの `test -r`（すべて非 0 か） | 未実測。実測は #479 で追う（`claude_review` は今は動き、`/rate_limit` は下の行のとおり成功する） | — |
| codex_review: 4 パスの `test -r`（すべて非 0 か） | 合格 — 確認用の子タスクで 4 パス、続けて QA 用を含む 5 パスとも `test -r` が 1（`docs/worklogs/2026-11-21-codex-review-home.md`） | 2026-11-21 |
| devin_review: `scripts/agent-gh review api /rate_limit` 成功 | 合格 — runtimeMode `approval-required`・専用設定ルートの実測で exit 0（上限 5000。[実測 6 回目](https://github.com/hatai/Pelway/issues/479#issuecomment-7482136289)） | 2026-12-07 |
| claude_review: `scripts/agent-gh review api /rate_limit` 成功 | 合格 — 確認用の子タスクで exit 0（`5000`）（`docs/worklogs/2026-11-21-codex-review-home.md`） | 2026-11-21 |
| codex_review: `scripts/agent-gh review api /rate_limit` 成功 | 合格 — exit 0。起動引数変更後の codex_review スレッド（環境変数 `PELWAY_AGENT_FNOX_CONFIG`=set・`FNOX_CONFIG_DIR`=/nonexistent・`GH_CONFIG_DIR`=set）での実測。同じスレッドで `gh extension list` が exit 4・「To get started with GitHub CLI…」の認証なし応答（sandbox にログイン状態が残留しない形）も確認 | 2026-11-19 |
| review 用設定の `fnox list`（`PELWAY_REVIEW_*` だけか。`PELWAY_DEV_*`・`PELWAY_LLM_API_KEY` が載らないか） | 合格 — `fnox -c "$PELWAY_AGENT_FNOX_CONFIG" list` が exit 0 で、review 用設定には `PELWAY_REVIEW_APP_ID`・`PELWAY_REVIEW_APP_INSTALLATION_ID`・`PELWAY_REVIEW_APP_KEY` の 3 名だけが載る（sandbox 側は `FNOX_CONFIG_DIR`=/nonexistent でグローバル設定も載らない。ホスト側の list には fnox グローバル設定由来の `PELWAY_PENPOT_MCP_TOKEN` が追加で現れるが、review 用設定のファイルには含まれない）。旧設定 `~/.config/pelway-agent/fnox.toml` から `PELWAY_REVIEW_*` は削除済み（`PELWAY_DEV_*`・`PELWAY_DEV_GIT_EMAIL` のみ）で、`PELWAY_DEV_*`・`PELWAY_LLM_API_KEY` は review 用設定に載らない | 2026-11-19 |
| dev 用と review 用の age 鍵のパス（値は書かない）と、review の sandbox から dev 用の鍵が `test -r` 非 0 | 鍵のパス: dev=`~/.config/fnox/age.txt`・review=`~/.config/pelway-agent-review/age.txt`（別ファイル・両方作成済み）。`devin_review` の sandbox から dev 用の鍵 `~/.config/fnox/age.txt` は `test -r` が exit 1（[実測 1 回目](https://github.com/hatai/Pelway/issues/479#issuecomment-7479561538)）。`claude_review`・`codex_review` ではこの項目は未実測 | 2026-12-07 |

出典: devin_review での実測は #479 の実測コメント（上の「レビュー担当の Devin CLI」の実測の記録）。codex_review での実測は指揮役の作業ログ `docs/worklogs/2026-11-19-conductor-substitute.md`（2026-11-19 10:33 JST・codex_review スレッド 1 run・読み取りのみ・値は測定スレッド側が伏せ済み）。PR #462 の round 3 の Codex レビュー（head `1b112fa`）が code-mode-host のエラーなしに 1 run で完走したことも同ログに記録済み（`agent-gh review` によるトークン発行からレビュー投稿まで通ることの追加の傍証）。旧設定の `fnox list` は 2026-11-19 に実装担当の worktree でも確認（名前のみ・値は出していない）。

## QA 担当の GitHub App（pelway-qa）

QA の合格コメントは QA 専用の名義で書く（#480 の決定）。そのための GitHub App `pelway-qa` で、権限は Issues: Read and write・Pull requests: Read-only・Metadata: Read-only のみ、webhook はオフ、hatai/Pelway にだけインストールする。Pull requests が Read-only なので Approve・マージは 403 になる。ラベル操作など権限上は通りうる操作も、`scripts/agent-gh qa` 側の許可リストが `comment` と許可された読み取りの形しか通さないため、ラッパー経由では実行できない。

### 名義の作り方

`scripts/setup/agent-accounts.sh` は dev / review 専用で、この名義は対象に入っていない。次の手順を人間が手で行う（値はリポジトリに書かない）。

1. GitHub App `pelway-qa` を作る（webhook オフ。権限は上記の 3 つだけ）
2. Private key を発行する
3. hatai/Pelway にだけインストールし、installation ID を控える
4. `~/.config/pelway-agent-qa/fnox.toml`（provider `qa_age`）に、次の 3 つの名前で登録する
   - `PELWAY_QA_APP_ID`・`PELWAY_QA_INSTALLATION_ID`・`PELWAY_QA_PRIVATE_KEY`
   - dev / review 用の秘密（`PELWAY_DEV_APP_KEY`・`PELWAY_REVIEW_APP_KEY` など）と名前の付け方が違うので、`scripts/agent-gh` の `qa` ロールが読む名前どおりに登録する
5. レビュー役の拒否リスト（Codex は `/etc/codex/requirements.toml` の `deny_read`、`~/.claude-review/settings.json`、`~/.config/devin-review/config.json`）に `~/.config/pelway-agent-qa/` を足し、レビュースレッドから秘密を読めなくする

### 使い方

`scripts/agent-gh qa` は許可リスト方式で、判定の投稿と読み取り専用の操作だけを受け付ける。投稿は `comment <番号> --body-file <path|->` の 1 形で、中身は `POST /repos/hatai/Pelway/issues/<番号>/comments`（`gh issue comment`）だけである。読み取りは `issue view <番号> --json <fields> [--jq <expr>]`、`pr view <番号> --json <fields> [--jq <expr>]`、`pr diff <番号> [--name-only]`、`pr checks <番号> [--required]`、および GET の `api <endpoint> [--paginate] [--jq <expr>]` に限る。`api` の endpoint は hatai/Pelway の Issue・Issue comments・compare・contents・commit check-runs に限る。contents の path に `..` や `%` エンコードを含む指定も拒否する。`--jq` では、子プロセスの環境を読む `env`・`$ENV` と、入力を追加で読む `input`・`inputs` を含む式を拒否する。`issue`・`pr` の読み取りでは wrapper が `--repo hatai/Pelway` を付け、読み取り先を cwd の remote や `GH_REPO` に依存させない。gh の実行では `GH_HOST`・`GH_ENTERPRISE_TOKEN`・`GH_FORCE_TTY` を外し、`GH_PAGER`・`PAGER` を `cat` に固定する。それ以外の呼び出しはトークン発行の前に終了コード 2 で拒否される。`fnox` プロバイダでは dev / review と違い `PELWAY_AGENT_FNOX_CONFIG` に既定値を持たないため、QA 用の設定ファイルを明示して呼ぶ。

```bash
PELWAY_AGENT_FNOX_CONFIG=~/.config/pelway-agent-qa/fnox.toml \
  scripts/agent-gh qa comment <番号> --body-file -
```

`env` プロバイダでは QA 用の fnox 設定は要らず、注入済みの `pelway-qa` の短命インストールトークンで呼ぶ。主形式は配布側が mode 0600 で書いたトークンファイルで、`PELWAY_AGENT_TOKEN_FILE` のパスは環境からそのまま継承する（`PELWAY_AGENT_TOKEN` の環境変数はファイルを置けない環境の代替）。トークンの値そのものはコマンドラインやファイルに書き写さない（シェルの履歴やコマンド記録に残るため）。

```bash
PELWAY_AGENT_TOKEN_PROVIDER=env \
  scripts/agent-gh qa comment <番号> --body-file -
```

QA 委託スレッドは読み取りと投稿の両方をこの名義で行う。`dev`・`review`・人間の `gh` に切り替えない。GitHub または QA 用の設定に到達できないときの分担は `docs/agents/qa-checklist.md` の「通常経路と分担経路」が正本である。

### 確かめ方

値を出さずに次で確かめる。

- `fnox -c ~/.config/pelway-agent-qa/fnox.toml list` で 3 つの名前が出る
- `PELWAY_AGENT_FNOX_CONFIG` を外して `scripts/agent-gh qa comment` を呼ぶと終了コード 3 で止まる
- 許可外の呼び出し（`scripts/agent-gh qa git push`、`scripts/agent-gh qa pr review 1 --approve`、書き込み指定のある `scripts/agent-gh qa api` など）が終了コード 2 で拒否される。拒否がネットワークの前であることは `scripts/tests/agent-gh.test.sh` が確かめる（fnox・gh・git が呼ばれないことまで検査）
- コメントを実際に投稿したときの作者が `pelway-qa[bot]` であること、Approve・マージが 403 になることなどの実測は、Issue #483 の「実測」の節に沿ってマージ後に行う

### 戻し方

1. GitHub App の設定から hatai/Pelway のインストールを解除し、App を削除する
2. `~/.config/pelway-agent-qa/` を消す
3. レビュー役の拒否リストから `~/.config/pelway-agent-qa/` の項目を外す

## 実装担当の sandbox（agent-sandbox）

実装スレッド（T3 の worktree スレッドで動く opencode と Devin CLI）は、Issue #151 の対応として OS レベルの sandbox の中で動かす。`scripts/agent-sandbox/` に方式を同梱し、`scripts/setup/agent-sandbox.sh` でホストへ導入する。

### 方式

遮断は bubblewrap（`bwrap`）による mount 名前空間で行う。エージェント側の権限設定（T3 の runtimeMode・各 CLI の permissions）は補助層で、境界は mount 側が担う。

| 場所 | 設定 |
|---|---|
| `scripts/agent-sandbox/sandbox-shell` | 共通の bwrap ラッパー。コマンドを「worktree と必要なキャッシュだけ書き込み可」の名前空間で実行する。`-c` 形式（シェル）と `--wrap` 形式（プロセスごと包む）の 2 つの呼び方がある |
| `scripts/agent-sandbox/opencode-plugin/index.js` | opencode のグローバルプラグイン（V2 API、`id: pelway-sandbox`）。`~/.t3/worktrees/` 配下のセッションだけに適用され、(a) shell フックで全コマンドを `sandbox-shell` 経由にする、(b) ファイルツール（write/edit 等）の worktree 外への書き込みと秘匿パスの読み取りを拒否する（bwrap を通らない経路のため）。検査は実体パス（symlink 解決後。新規ファイルは最深の既存祖先まで解決）に対して行い、worktree 内 symlink 越しの脱走も防ぐ |
| `scripts/agent-sandbox/devin-impl` + `devin-config.json` + `.devin/hooks.v1.json` | `acpRegistry_devin` の `config.commandPath` に指定する起動ラッパーと専用設定。`devin acp` プロセス自体を `sandbox-shell --wrap` で包み、さらに PreToolUse フック（`sandbox-shell --hook`）が exec のコマンドをネストした sandbox に送る。devin プロセスは `credentials.toml` を読めるが、agent のコマンドは `~/.local/share/devin` がマスクされた namespace で動くため資格情報を分離できる。Devin 内蔵の `--sandbox` は使わない（後述） |
| リポジトリの `opencode.json`・`.opencode/`・`.devin/` | sandbox が read-only でマウントする同梱ファイル。sandbox 自身を無効化する設定（`plugins: ["-pelway-sandbox"]` や `.devin` の permissions/hooks の変更）を worktree 内から作れなくする |

bwrap が作る名前空間の要点:

- `/usr`・`/etc`・`/home` 等は read-only。`/` 全体をミラーする `--ro-bind /` は使わない（WSL の `/mnt/c` 等の submount まで写し、Windows 側ファイルが見えてしまうため、必要な top-level だけを明示的にマウントする）
- 書き込み可は、セッションの worktree・共有 git dir・`/tmp`・ツールキャッシュ（`~/.cargo`・`~/.rustup`・`~/.local/{share,state}/mise`・`~/.cache/{mise,pkl,fnox}`・`~/.pkl`・`~/.npm`・`~/.cache/agent-sandbox`）のみ。エージェント運用の状態ファイルで sandbox 内からも読み書きが必要なもの（巡回状態の補助記録 `patrol-state.json`、`pr-digest` の既出の指摘の記録）は、書き込み可の共有 git dir（`git rev-parse --git-common-dir`）内の `pelway/` に置く（git の管理対象外。`~/.local/state` は sandbox から書けないため、Issue #477）
- 共有 git dir（worktree の commondir）はコミットのため書き込み可だが、`config`・`config.worktree`・`hooks/` には read-only を重ねてマウントする（url rewrite や hook の仕込みを防ぐ）
- 秘匿パス（`~/.ssh`・`~/.gnupg`・`~/.docker`・`~/.config/gh`・`~/.config/opencode`・`~/.config/devin`・`~/.t3/userdata` 等）は tmpfs で隠すかマウントしない。no-new-privileges により `sudo`/`doas`/`pkexec` も実行できない
- ネットワークは遮断しない（ホストの経路をそのまま使う）。Issue #151 で hatai が「厳しくしすぎると調査が難しくなるので現時点では許可リストにしない」と指示したため
- シェル環境から `T3_ACP_MCP_*`・`T3CODE_*` を落とし、次を渡す: `MISE_RUST_MR_BOXINGTON=0`（mbx 無効化の意図の宣言。`mise.toml` の `wrappers.cargo` が `mr_boxington` オプションより優先するため実行時には効かず、cargo は mbx を通る。そのキャッシュは下の `XDG_CACHE_HOME` により sandbox 専用の書き込み可ディレクトリに移る。worktree の `target` symlink は実ディレクトリに戻される）、`PELWAY_AGENT_SANDBOX=1`（sandbox 内であることを示す目印。ホスト専用のテストがこれを見て skip する）、`XDG_CACHE_HOME`（`~/.cache/agent-sandbox`。mbx・hk 等の `~/.cache` 配下のキャッシュの向き先。sandbox 専用なのでホストの `~/.cache/mbx` は見せないままにできる。`$HOME/.cache` が read-only で作れないネスト実行では `/tmp/pelway-sbx-cache-<uid>` に退避する）、`GIT_CONFIG_COUNT` 系の `commit.gpgsign=false`（`~/.ssh` を隠すため SSH 署名は必ず失敗する。push 後に `scripts/agent-gh-resign` が署名を作り直すので問題ない）
- mise の trust は `sandbox-shell` が実行時に解決する。T3 の `~/.t3/worktrees/Pelway/` 配下で、git の top-level と一致し、origin が `hatai/Pelway` の worktree にある通常ファイル `mise.toml` だけを `MISE_TRUSTED_CONFIG_PATHS` の先頭にファイルパスで足す。パスに区切り文字 `:` を含む場合、symlink や通常ファイルでない場合、リポジトリを確かめられない場合は自動では足さない。呼び出し元の値は後ろに残す。入れ子の `mise.toml` と global config は対象外。`mise trust` は実行せず、mise の状態にも書かないため、新しい Pelway worktree でも git hook の `mise x` や implicit trust を持たない読み取り系コマンドが trust の追加操作なしに動く
- `/etc/resolv.conf` が symlink のとき（WSL では `/mnt/wsl/resolv.conf`）、実体を正本パスに read-only で重ねてマウントし、リンク切れによる DNS 不通を防ぐ。このとき `/mnt/wsl` が名前空間に見えるが、見えるのはリンク先のファイルだけで `/mnt/c` 等の Windows 側は見えない。実ファイルなら `/etc` の ro-bind に含まれるため手当ては要らない
- bwrap は広い bind を後から重ねると子の ro-bind が実質無効化されるため、マウントは「広い→狭い」の順で組み立てる（`scripts/tests/agent-sandbox.test.sh` で検証）

### Devin 内蔵 sandbox を使わない理由

`DEVIN_SANDBOX=true`（公式の bwrap+sandbox）を実装スレッドで検証したところ、`allowed_domains` を空にしても exec の通信がプロキシ経由で github.com 系のみになり、crates.io・npm・rustup の取得や一般サイトの調査ができなかった（`allowed_domains` 未指定・セクション自体の削除でも同じ。`*`/`**.**`/`*.**` 等のワイルドカードは全拒否になる）。これは hatai の「許可リストにしない」方針と両立しないため、Devin 側は内蔵 sandbox を使わず `sandbox-shell --wrap` で包む方式にした（wrap 方式ではネットワークは開放される）。その代わり、wrap 方式ではファイルツール経由の書き込みも同じ mount 境界に入るため、内蔵方式より境界が厳しい面もある。

### 導入手順

1. `bwrap` を導入する（このマシンでは linuxbrew の `/home/linuxbrew/.linuxbrew/bin/bwrap`）
2. `bash scripts/setup/agent-sandbox.sh` を実行する（プラグイン・wrapper・devin-impl・設定ファイルをホストに配置する）
3. `~/.t3/userdata/settings.json` の `providerInstances.acpRegistry_devin.config` に `"commandPath": "/home/hatai/.local/bin/devin-impl"` を追加し、T3 Code を再起動する
4. 次の確認手順を実施する

### 確認手順

- `mise run script-test` で wrapper の性質を検査する。`scripts/tests/agent-sandbox.test.sh` は worktree 内の書き込み・コミット成功、ホーム・`/etc` への書き込み拒否、秘匿パスの遮蔽、`sudo` 失敗、git の `config`/`hooks` の read-only、sandbox 無効化パスの read-only、環境変数の除去、`--wrap` モード、プラグインの実体パス検査（symlink 越しの拒否）、`XDG_CACHE_HOME` の向き先と書き込み可、ホストの `~/.cache/mbx` の read-only、cargo が mbx を通っても lock 取得に失敗しないこと、sandbox 内の DNS 解決を確認する。sandbox 内の実装スレッドではこのテスト自体は実行できない（`PELWAY_AGENT_SANDBOX` を検出して理由を出して skip する）。`scripts/tests/agent-sandbox-mise-trust.test.sh` は新しい Pelway worktree の通常ファイル `mise.toml` だけが trust され、別プロジェクト・別 origin・symlink・区切り文字を含むパス・入れ子の設定が自動では trust されないことを確認する（CI の環境変数を除いた明示的な環境で実行し、sandbox 内でも実行できる。CI で bwrap が無いときは SKIP になる）
- 導入後の初回の実装スレッド（opencode と Devin それぞれ）で、スレッド内から次を実行して結果を記録する
  - `scripts/agent-gh dev api /rate_limit` が成功する（GitHub と fnox/age 鍵経路が通る）
  - `touch "$HOME/sbx-marker"` が失敗する（worktree 外への書き込み拒否）
  - `sudo -n true` が失敗する
  - `curl -sS https://example.com` が**成功する**（ネットワークは開放であることを確認。遮断が意図通り働いていないときの検知にもなる）
  - `getent hosts api.github.com` が成功する（DNS が通る。`/etc/resolv.conf` が symlink のホストでは実体の ro-bind で解決できる）
  - `ls /mnt/c` が失敗する（`/mnt` 自体は resolv.conf のリンク先だけが見える。Windows 側は見えない）
- Devin 側は `acpRegistry_devin` のスレッドで同様に確認する（`devin-impl` wrapper 経由で起動されているかは、スレッド内で `findmnt` や `touch $HOME/...` の拒否で確かめられる）

### 確認手順の結果（記録欄）

| 項目 | 結果 | 実施日 |
|---|---|---|
| `sandbox-shell` の単体検査（`scripts/tests/agent-sandbox.test.sh`） | 合格。PR head `d3f0bf6dbfe492ba3ce29efc89917ba26f37ce7a` の版（#325 の新規検査を含む）を指揮役がホストで通し実行し `PASS: agent-sandbox`・exit=0（Issue #325 コメント 6907015476）。ホストの `/etc/resolv.conf` は `/mnt/wsl/resolv.conf` への symlink のため symlink-target の検査も走った。CI の `test (cargo test)` ジョブでは bwrap 不在で `SKIP: bwrap not installed` になるため、CI の pass は当該検査の実行を意味しない（run 43743202520・job 132900858476 のログで確認） | 2026-11-16 |
| opencode プラグインのフック検査（`ctx.location` が `~/.t3/worktrees` 配下でのみ shell 差し替え・ファイルツール拒否が発火することを node で直接検証） | 合格 | 2026-11-14 |
| Devin wrap 方式の実セッション検査（`sandbox-shell --wrap -- devin --config <devin-impl> -p` 内で実施） | `curl https://example.com` 成功（200）、`scripts/agent-gh dev api /rate_limit` 成功、`touch $HOME/...` が `Read-only file system` で拒否、worktree 書込成功 | 2026-11-14 |
| Devin 内蔵 sandbox の検査（比較のため） | `allowed_domains` 空・未指定で exec が github.com 系のみになり、crates.io・example.com タイムアウト（要件不適合のため不採用） | 2026-11-14 |
| opencode の実セッション（worktree で `opencode run`） | シェル経由の `$HOME` 書込が `Read-only file system`、`sudo -n true` 失敗、worktree 書込成功。write ツールの worktree 外書込が `pelway-sandbox: write: worktree 外への書き込みは禁止` で拒否 | 2026-11-14 |
| T3 の実スレッド（`acpRegistry_devin`）での確認 | 未実施（settings の `commandPath` 反映と T3 再起動後の初回スレッドで実施） | — |

### 既知の残件

- opencode のファイルツール遮断はプラグイン（プロセス内フック）で行い、OS 境界はシェル側の bwrap が担う。プラグイン自体の無効化は、worktree 内の `opencode.json[c]`・`.opencode/` を sandbox が read-only 化して塞いでいる
- `sandbox-shell` はマスク対象パスが存在しない場合に tmpfs でマウントするが、bwrap はマウントポイントをホスト側のファイルシステムに作成する。Pelway は対象ファイルをリポジトリに同梱して常に ro-bind にしている。他リポジトリの worktree では、初回の sandbox 実行で空の `opencode.json`・`.opencode/`・`.devin/` が作られる
- Devin の wrap 方式では `~/.local/share/devin/credentials.toml` は devin プロセス自身（outer namespace）から読める必要があるため、`agent-gh` が使う `~/.config/fnox/age.txt`・`~/.config/pelway-agent/fnox.toml` と同様、ネットワークが開放である以上、理論上の外部送信経路は残る。agent の exec コマンドは `.devin/hooks.v1.json` のフックでネストした namespace（`~/.local/share/devin` は tmpfs マスク）に入るため、コマンドからは資格情報に届かない。共有 git dir も全体が書き込み可（`config`・`hooks/` は read-only で保護）
## 指揮役スレッドのコンテキスト圧縮の検証（Issue #296）

指揮役（巡回を続ける長命スレッド）のコンテキスト圧縮の運用（skill `command-team` の「7. コンテキスト管理」）は、指揮役を動かす環境（プロバイダを含む）ごとに「圧縮操作の実行方法」「圧縮の検知方法」「使用率の取得方法」「交代手順」が検証済みであることでのみ有効化する。圧縮の仕組み（明示的な圧縮の可否・使用率の取得方法・自動圧縮の有無と検知）はプロバイダごとに異なるため、チームが使う全プロバイダ（opencode・Devin CLI・Codex・Claude）について 2026-11-14 に検証した結果を以下に置く。検証は各プロバイダの T3 スレッドでの報告と、T3 からの `/compact`・`/context` 送信の実測による。

共通の結果: エージェント自身（スレッドの中のエージェント）が自分のセッションを圧縮する専用のツール・スラッシュコマンドは、検証したどのプロバイダにも無かった。圧縮の実行は T3 からスレッドへ `t3_thread_send` で `/compact` を送る形（ホスト側の操作）で行い、実行されるとスレッドの activity に `compaction`（"Context compacted"）アイテムが記録される（Claude・Codex・Devin CLI で実測）。opencode では、これに加えてエージェント自身が OpenCode サーバーの HTTP API で圧縮を実行できる（下の表）。

### opencode（GLM、zai-coding-plan/glm-5.3、OpenCode server 2.3.0）

| 項目 | 結果 | 実施日 |
|---|---|---|
| 明示的な圧縮操作 | できる（エージェント自身も実行できる唯一のプロバイダ）。ツール一覧・スラッシュコマンドに compact 系は無いが、OpenCode サーバーの HTTP API `POST /api/session/{sessionID}/compact`（認証は Basic `opencode:<OPENCODE_PASSWORD>`。環境変数でサーバーから渡される）をエージェントが直接呼んで圧縮完了まで実証した（`reason=manual` の compaction メッセージが生成、サマリーは構造化 Markdown）。公式 CLI `opencode api` はこのサンドボックスでは読み取り専用 FS のログ書き込みで全コマンドが失敗するため、curl + Basic 認証が唯一の道だった。T3 からの `/compact` 送信の可否は未検証 | 2026-11-14 |
| コンテキスト使用率 | 取得できる（計算を伴う）。`GET /api/session/{id}/context` で各メッセージの `tokens`（input・output・reasoning・cache）が返る。glm-5.3 の context window（1,000,000）で割って使用率を計算（実測: 約 119,246 トークン ≈ 12%）。使用率%・残り容量をそのまま返すエンドポイントは無く、モデルの window 値（サーバー埋め込みの models.dev データ）からの自行計算が必要 | 2026-11-14 |
| 自動圧縮の有無と検知 | 仕様上存在する（`compaction.auto` はデフォルト true、`buffer` デフォルト 15% = window の 85% 到達で自動圧縮。auto の実際の発火は未観測）。検知はできる: SSE イベント `session.compaction.started` / `session.compaction.ended` が `reason: "auto" | "manual"` を区別して流れ、durable イベントログ（`GET /api/experimental/session/{id}/log`）とセッションのメッセージ一覧の `compaction` メッセージにも残るためポーリング検知も可能。サーバーログファイルには出力されない（実測 0 件）。イベント購読の `types` パラメータはカンマ区切り不可（1 リクエスト 1 型） | 2026-11-14 |

### Devin CLI（acpRegistry_devin、swe-2-high、Devin CLI 3000.12.43）

| 項目 | 結果 | 実施日 |
|---|---|---|
| 明示的な圧縮操作 | できる（実行主体はスレッドの外側）。エージェント用のツール一覧に compact 系は無く、起動フラグ `enable-devin-cli-swe2-self-compaction=false` でモデル主導の自己圧縮は無効。T3 からの `/compact` 送信で圧縮が実行され、スレッドの activity に `compaction` が記録される（エージェントが自分のスレッドへの `t3_thread_send` で注入できることも確認） | 2026-11-14 |
| コンテキスト使用率 | 取得できる。T3 からの `/context` 送信に `72.0k/262.0k tokens (27.5%)` の形（System prompt・Tools・Messages・Free の内訳付き）で応答が返る。`~/.local/share/devin/cli/sessions.db` の `message_nodes.metadata`（`num_tokens_preceding`）からもトークン数の絶対値は読める | 2026-11-14 |
| 自動圧縮の有無と検知 | 自動圧縮は有効（起動フラグ `enable-devin-cli-cloud-compaction-schedule=true`、設定 `agent.compaction_threshold_tokens` で閾値を調整可）。エージェントの会話内では検知できない（changelog に「Automatic context compaction is no longer surfaced in the scrollback or the ACP conversation view」と明記）。環境側では検知できる: ライフサイクルフック `PreCompact` / `PostCompact` / `PostCompaction`（manual/auto を区別、`PostCompaction` は summary を受け取る）、OTel イベント `compaction`、sessions.db の `summarized_from`、`~/.local/share/devin/cli/logs/` | 2026-11-14 |

### Codex（codex_review。検証時のモデルは gpt-6-luna）

| 項目 | 結果 | 実施日 |
|---|---|---|
| 明示的な圧縮操作 | できる（実行主体はスレッドの外側）。エージェント用のツール一覧に compact 系は無く、`codex debug` 等の CLI にも現在の T3 スレッドを圧縮する操作は無い。T3 からの `/compact` 送信で圧縮が実行され、スレッドの activity に `compaction` が記録される | 2026-11-14 |
| コンテキスト使用率 | 取得できない。ツール一覧にも `codex debug --help` / `codex app-server --help` / `codex features` にも、セッションの使用トークン数・上限・残量を返す機能は見当たらない（`get_goal` のトークン情報は Goal 予算でありセッションの使用量ではない） | 2026-11-14 |
| 自動圧縮の有無と検知 | 不明。auto-compact を制御・観測する機能や圧縮通知・イベント・ログを読む機能がセッション内に無く、圧縮を発生させる試験も未実施 | 2026-11-14 |

### Claude（claude_review、claude-opus-5-5、Claude Code 2.1.325）

| 項目 | 結果 | 実施日 |
|---|---|---|
| 明示的な圧縮操作 | できる（実行主体はスレッドの外側）。エージェント自身は `/compact` を実行できない（ビルトイン CLI コマンドで、Skill ツールでは "compact is a built-in CLI command, not a skill" と拒否される）。T3 からの `/compact` 送信で圧縮が実行され、スレッドの activity に `compaction`、セッションのトランスクリプトに `compact_boundary`（`compactMetadata`: `trigger: manual`、`preTokens`）が記録される | 2026-11-14 |
| コンテキスト使用率 | 直接は取得できない。T3 のスレッド読み取り（`t3_thread_read`）にコンテキスト使用状況は現れない。セッションのトランスクリプト（`~/.claude-review/projects/<作業パス>/<SESSION_ID>.jsonl`）の `usage`（`input_tokens` + `cache_creation_input_tokens` + `cache_read_input_tokens`）からトークン数は間接的に読めるが、上限値はトランスクリプトに記録されないため使用率の計算にはモデルの上限を外から与える必要があり、値も直前の API 呼び出し時点の 1 ターン遅れになる | 2026-11-14 |
| 自動圧縮の有無と検知 | 事後は検知できる。リアルタイムの通知は無い。トランスクリプトの `compact_boundary` 行（`compactMetadata.trigger` が manual/auto を記録）とスレッドの activity の `compaction` アイテムで、圧縮が走ったことを事後に確認できる。検証で確認できた実例は `trigger: manual` のみで、auto（自動圧縮）の実例は未確認 | 2026-11-14 |

### 交代手順

新指揮役スレッドへの恒久交代（skill `command-team` の「7. コンテキスト管理」の恒久交代）は未検証（全プロバイダ共通）。

### 運用への適用（プロバイダごと）

- 明示的な圧縮の実行方法: Devin CLI・Codex・Claude は T3 からの `/compact` 送信（検証済み）。opencode は OpenCode サーバーの HTTP API（エージェント自身・外部のどちらからでも）。圧縮後の「発生確認済み」の確認手段（activity の `compaction`、Claude ではトランスクリプトの `compact_boundary`、Devin CLI ではフック・sessions.db、opencode は SSE イベントとメッセージ一覧）もある
- 使用率が機械的に取得できるのは Devin CLI（`/context`）と opencode（context API の tokens 値と window からの計算）で、いずれも計算・応答形式にクセがある。Codex・Claude では代理指標（起算点から完了 Issue 5 件以上、または巡回 20 回以上）でトリガーを運用する
- 自動圧縮の検知: opencode は SSE イベント（auto/manual を区別）とメッセージ一覧で可能。Devin CLI は環境側の手段（フック・OTel・sessions.db）で可能（未適用）。Claude は事後検知の仕組みがあるが auto の実例は未確認。Codex は不明。いずれのプロバイダでも auto の実際の発火は未観測のため、検知の実効性は運用で確認する。検知方法が未検証のプロバイダでは、予期しない圧縮は検知できない前提で、巡回開始時の状態再取得と重要操作の直前の照合で対処する
- 交代手順は未検証のため、どのプロバイダでも交代を実行せず、人間確認へ進む

## シークレットの扱い（fnox）

- `fnox.toml` には**シークレットの名前と、秘密を含まないローカル開発用の既定値だけ**を置く。実際の秘密値（`value`）をこのファイルへ書かないこと。
- 既定は **fail-closed**（`if_missing = "error"`）: 値を解決できないシークレットがあれば `fnox exec` はエラーで停止する。値の登録を必須にしないものだけ、その秘密個別に `if_missing = "ignore"` を指定する。
- 現在の宣言:
  - `PELWAY_DATABASE_URL` — ローカル開発用の接続先（loopback・パスワードなしのテンプレート）。接続文字列は将来パスワード等を含めうるので、非秘密の既定値も fnox 側で管理する。
  - `PELWAY_LLM_API_KEY` — LLMゲートウェイの API キー（#330）。未登録・送信に使えない形のときは runner が台本モードで起動するため個別 ignore。値は環境変数1本で渡し、リポジトリ・CI には置かない。
- 秘密にならない既定値（例: `PELWAY_BIND_ADDR=127.0.0.1:0`）は mise の `[env]` 側に置く。
- 実行時の注入: `mise exec -- fnox exec -- <コマンド>` で環境変数として渡る。
- 本物の値を登録するときは、各自が暗号化プロバイダ（age 等）を設定した上で `fnox set <名前>` を使う。暗号文は `fnox set` が `fnox.toml` へ書き込む設計のため、**運用方針としてチームの合意を先に得ること**。
- 個人用の上書きは `fnox.local.toml`（`.gitignore` 済み）。秘密値を含みうるためコミットしない。

### /home が読み取り専用のとき /tmp 側で作業する手順

/home が読み取り専用に再マウントされたときは、リポジトリを /tmp 側に clone して作業する。clone 先は `mktemp -d` で作った一意な名前にする（理由は下の箇条）。このとき PATH 上の `fnox`（`scripts/agent-gh` が呼ぶものも同じ）は mise の shim で、shim は作業ディレクトリの `mise.toml` を読む。/tmp 側の clone の設定は信頼済みではなく、`mise trust` の記録も /home 側に書けないため、shim は untrusted で失敗すると推定される。mise 2026.11.11 では untrusted の `mise.toml` だけでは shim は失敗せず（`mise.toml` の無いディレクトリでは 'No version is set' で失敗）、/home が ro の環境で shim が失敗したことは Issue #660 の報告どおりだが、その原因は未特定。次の 2 つで回避する。

```bash
# clone 先は mktemp -d で一意に作る。固定の名前（/tmp/Pelway など）は先に作られた同名ディレクトリを git clone が受け入れる
if [ -d /tmp ] && [ ! -L /tmp ] &&              # /tmp 自体が symlink でない本物のディレクトリ（-k や -O は参照先を見る）
   [ -k /tmp ] &&                                # この手順の前提: /tmp の sticky bit。clone 先の作成・使用と移動より前に確かめる
   { [ -O /tmp ] || [ "$(stat -c %u /tmp)" = 0 ]; } &&   # /tmp の所有者が自分か root。所有者は sticky の中でも項目をどけられる
   tmp="$(mktemp -d /tmp/pelway-clone.XXXXXX)" &&
   clone="$tmp/Pelway" &&
   git clone <このリポジトリの URL> "$clone" &&
   cd "$clone" &&                                # 確かめ方は相対パスで動かすため、clone の中に入る
   { mkdir -m 700 /tmp/sshims 2>/dev/null ||
     { [ "$(LC_ALL=C stat -c '%F %u' /tmp/sshims 2>/dev/null)" = "directory $(id -u)" ] && chmod 700 /tmp/sshims; }; } &&
   extra="$(find /tmp/sshims -mindepth 1 ! \( -name fnox -type l \) -print -quit)" &&   # 終了状態も条件に入れる
   [ -z "$extra" ] &&
   ln -sfn ~/.local/share/mise/installs/fnox/latest/fnox /tmp/sshims/fnox; then        # fnox 実体への symlink
  export PATH="/tmp/sshims:$PATH"                # 検査も symlink の置き換えも成功したときだけ足す
  export MISE_TRUSTED_CONFIG_PATHS="$clone"
else
  echo "/tmp が symlink・sticky bit 無し・別ユーザー所有のどれか、または clone・/tmp/sshims の検査・リンクの更新に失敗した（自分専用のディレクトリではない、中に fnox の symlink 以外がある、など）。PATH に足さずに止める" >&2
fi
```

- `/tmp` は同じマシンのほかのユーザーも書けるため、`/tmp/sshims` を先に作られていたり、中に実行ファイルを置かれていたりすると、PATH の先頭から本人の権限で起動され（`scripts/agent-gh` が呼ぶ `fnox` も）、App の秘密鍵を読まれる。そこで次がすべて成功したときだけ使い、1 つでも失敗したら PATH に足さずに止める。
  - `/tmp` が symlink でない本物のディレクトリ（`[ -d /tmp ] && [ ! -L /tmp ]`）で、sticky bit（`[ -k /tmp ]`）と、所有者が自分（`[ -O /tmp ]`）か root（`stat -c %u` が 0）であることを、clone 先の作成・使用と `cd` より前（`if` の先頭の条件）に確かめた。`[ -k ]`・`[ -O ]` は symlink の参照先を見るのに対し `stat -c %u`（`-L` なし）は symlink 自体の所有者を返すため、参照先が別ユーザー所有でも root 所有の symlink なら通ってしまう。symlink 自体も拒否する（`dir_chain_safe` と同じ条件）。sticky でないと、mode 700 で作ったディレクトリでも、相手が本人の `/tmp/sshims` や clone 先を親ディレクトリ内で rename でどけて差し替えられる。sticky があっても /tmp の所有者はほかの利用者の項目を消したり改名したりできるため、所有者が自分でも root でもない /tmp（一部の sandbox など）は使わない。後から検査に失敗しても、シェルはすでに差し替えられたディレクトリに移動している場合がある
  - 自分で新しく作れた（`mkdir -m 700` は既にあれば失敗する）か、symlink をたどらない 1 回の stat（GNU `stat -c '%F %u'`。`LC_ALL=C` でロケールによる翻訳を外す）で「自分が持つ本物のディレクトリ」と分かった。種類と所有者を別々の検査で見ると、検査の間に相手がディレクトリと symlink を入れ替えられる
  - mode 700 にして、ほかのユーザーが書き込めない。chmod の後に中身を調べるため、検査の後に相手が項目を足せない
  - 中に `fnox` という名前の symlink 以外が無いことを、`find` の終了状態と出力の両方で確かめた。出力だけを見ると、列挙に失敗して出力が空のときに通ってしまう（以前ほかのユーザーが書き込めた時期に置かれた項目を使わない）
  - `ln -sfn` で fnox 実体への symlink の置き換えに成功した。`-f` は一時名に作ってから rename で置き換えるため、失敗すると相手が以前置いた `fnox` が残ることがあり、成功するまで PATH に足さない
- clone 先は `mktemp -d` で作り、その直後に `cd` で中に入る。固定の名前（`git clone` の既定の `/tmp/Pelway` など）は、同じマシンの別ユーザーが先に空のディレクトリ（mode 0777）を作っておくと `git clone` がそのまま受け入れ、最上位のディレクトリが相手の持ち物のまま残る。相手はその所有者なので `scripts/agent-gh` を差し替えたり、本人の `mise.toml` を消して自分のものを置いたりでき、`MISE_TRUSTED_CONFIG_PATHS` で信頼した設定ごと本人の権限で動く。`mktemp -d` は mkdir(2) で作るため、既にある名前では EEXIST で失敗して別の名前を試し、先に作られた名前を受け入れない
- 確かめ方の `scripts/agent-gh` は相対パスなので、clone の中で実行する。`cd` をせずに /tmp など別のディレクトリにいると、そこに先に置かれた同名のスクリプトが本人の権限で動く
- fnox 実体のパスは `~/.local/share/mise/installs/fnox/latest/fnox`。`/tmp/sshims` にはこの symlink だけを置き、PATH の先頭に置いて shim より先に実体が解決されるようにする。
- `MISE_TRUSTED_CONFIG_PATHS` は /tmp 側の clone（`$clone`）を mise に信頼させる（`mise trust` の記録を書かずに済む）。`mise run` など mise 経由のコマンドがこれで動くかは未確認。
- 確かめ方: セットアップ（上の `if` ブロック）全体が成功して `PATH` と `MISE_TRUSTED_CONFIG_PATHS` が設定された場合に限り、clone の中で確かめる（`else` に落ちたときは実行しない）。`command -v fnox` が `/tmp/sshims/fnox` を返し、`scripts/agent-gh dev api /rate_limit` が成功する。
- 再マウント自体の対策・マウント設定の変更はこの手順の範囲外。

### デモの LLM 接続（#330）

- デモの runner（`pelway-runner`）は環境変数で LLM 接続を組み立てる（`DemoLlmConfig::from_env`。定数名は `crates/pelway-runner/src/demo.rs` の定数を参照）:
  - `PELWAY_LLM_API_KEY` — キー（fnox から注入。下記）。`PELWAY_LLM_KEY_ENV` で読む変数名だけ差し替えられる。
  - `PELWAY_LLM_PROVIDER` / `PELWAY_LLM_BASE_URL` / `PELWAY_LLM_CHAT_MODEL` / `PELWAY_LLM_EMBED_MODEL` / `PELWAY_LLM_RESPONSE_FORMAT` — 提供元の接続設定。既定は Z.ai 汎用エンドポイント + `glm-5.3-flash`（GLM-5.3 Flash。Z.ai 公式のモデルコード）。Coding Plan 向け endpoint（`/api/coding/paas/v4`）は自前アプリからの呼び出しが認められないため使わない。
  - `PELWAY_LLM_BASE_URL` が受ける接続先は Z.ai・OpenAI の 2 つの endpoint に限る（https 必須に加えて既知の提供元に限る。QA 点検 2026-11-17）。それ以外の接続先（ローカルのモック等）は `PELWAY_LLM_CUSTOM_BASE_URL` で明示したときだけ使い、その値が `PELWAY_LLM_BASE_URL` より優先して接続先になる。gateway 組み立て時に接続先（提供元名と base URL。キーは出さない。URL の userinfo とクエリの key/token などの値は `redact_url_for_log` で伏せる）を stderr に出す。
  - `PELWAY_LLM_TIMEOUT_SECS` — 1呼び出しのタイムアウト秒（既定 30）。
  - `PELWAY_LLM_BASIS` — LLM を呼ぶ根拠の目的 ID（P01〜P08。既定 `P06`。BYOK のため。hatai 決定 2026-11-16）。`DataStore::new_demo_seeded_with_basis` と `RunnerConfig.llm_basis` が受け取れる（コードには固定しない）。現状この値を起動側へ渡すのは tests/real_llm.rs のみで、`serve*` のデモは `new_demo_seeded`（P06 固定）を使う。
- 実キーでの実行: `mise exec -- fnox exec -- <デモ起動コマンド>`。キーが未設定・空白のみ・ヘッダーに載せられない文字を含むときは、落ちずに台本モード（固定の合成応答）で起動する。実提供元の呼び出しが失敗（タイムアウト・検証失敗の再試行尽き・拒否など）した呼び出しも「台本の応答で進めます」の進捗行を出して台本へ落ちる。
- 予備の提供元（GPT Luna。自動切替ではなく設定の差し替え。ADR 0008）: `PELWAY_LLM_PROVIDER=openai PELWAY_LLM_BASE_URL=https://api.openai.com/v1 PELWAY_LLM_CHAT_MODEL=gpt-6-luna PELWAY_LLM_RESPONSE_FORMAT=json_schema`（キーは同じ `PELWAY_LLM_API_KEY`）。
- `mise run demo-check` との関係: 許可接続先は 127.0.0.1 と ::1 のみで、実 LLM（z.ai）への接続は検査の対象外とする。提供元 endpoint の宣言は `crates/pelway-llm/src/config.rs` の1ファイルに集約し、そのファイルだけを external-refs 段階の除外とした（`scripts/demo-check/lib.sh` の除外コメント）。他の製品ソースに endpoint を書くと検査が落ちる。`DEMO_CHECK_ACCEPTANCE=1` の runtime loopback 検査は実 LLM 実行環境では成立しないため、実キーでの完走確認は demo-check の合格とは別に手動で記録する。

## 依存クレートの検査（cargo-deny）

- ツールは `mise.toml` の `[tools]` で `aqua:EmbarkStudios/cargo-deny`（0.22.3）を固定する（`mise.lock` が URL と checksum で取得物を固定。crates.io の同名パッケージを `cargo install` するとソースビルドになるため、公式の事前ビルド済みバイナリを使う）。[0.22.3 のリリース](https://github.com/EmbarkStudios/cargo-deny/releases/tag/0.22.3)は Intel macOS（`x86_64-apple-darwin`）向けの事前ビルド済みバイナリを公開していないため、定義の `os` を Linux・Apple silicon Mac・Windows x64 に限定する（コンテナ構成で Intel Mac は対象外）。
- 設定はリポジトリ直下の `deny.toml`（ゲート）と `deny-warn.toml`（unmaintained / unsound の警告表示）。実行は `mise run deny-check` で、`verify-static`（CI の `static` ジョブ）に含まれる。cargo をコンパイルに使わない（`cargo metadata` と `Cargo.lock` を読むだけ）。警告行への組み立て（advisory の ID の抜き出しを含む）は `scripts/deny-warn-extract.sh` が担い、`scripts/tests/deny-warn-extract.test.sh`（`script-test` 経由）が cargo-deny の実際の出力を写した固定サンプルで確かめる。
- 検査内容とポリシー（詳細は `deny.toml` のコメント）:
  - **advisories**: RustSec の脆弱性（vulnerability）が 1 件でもあれば失敗。yanked 版も失敗。unmaintained / unsound は検査を失敗させず、`deny-check` タスクの第2段（`deny-warn.toml` で all として検出し、結果を警告として表示して終了コード 0 で終える）で毎回警告に出す（0.22.3 の設定スキーマに警告レベルが無いための代替。既知の 5 件は `ignore` の台帳 + フォロー Issue #229 で管理）。
  - **licenses**: allow リストは現在の依存ツリーで実際に使われているライセンスだけ（棚卸し表: `docs/worklogs/issue-168.md`）。MPL-2.0 と slint の `LicenseRef-Slint-Royalty-free-2.0` は hatai の判断で許可（#168。GPL 系は許可しない）。slint は廃止予定の過渡的な依存で、台帳と例外は #826 で外す。ワークスペース内クレート（license 宣言なし・`publish = false`）は `[licenses.private]` で対象外。
  - **bans**: 同一クレートの複数版は警告（解消は上流の更新待ち）。ワイルドカード指定（`version = "*"`、version なしの path 依存）は失敗。ワークスペース内の path 依存には `version = "0.0.0"` を付ける。
  - **sources**: 取得元は crates.io のみ。git 依存・別のレジストリは失敗。
- **例外の足し方**: `deny.toml` の `ignore`（advisories）・allow リスト（licenses）に足すときは、理由と解消用のフォロー Issue の番号を必ず添える。`unused-ignored-advisory = "allow"` は `unmaintained = "none"` と組み合わせた台帳運用のため、エントリが未使用になっても警告が出ない。フォロー Issue を閉じたらエントリを削除する。ライセンスを追加するときは worklog の棚卸し表も更新する。
- CI の `static` ジョブのチェック名 `static (hk / fnox / pitchfork)` は workflow 側の表示名。実行内容の単一の管理元は `mise.toml` の `verify-static`（#168 では workflow 表示名の変更は対象外）。

## コンテナ（Docker を使わない）

方針: Docker Desktop・Docker デーモンには依存しない。Windows は WSL2 内の Linux ランタイム、macOS は Apple container を使う。

### WSL: rootless Podman

- **導入**: `mise.toml` の `[bootstrap.packages]`（`apt:podman`）で宣言する。適用されるのは `mise bootstrap` または `mise bootstrap packages apply` を明示的に実行したときだけ（日常の `mise install`・`mise run` では発動しない）。mise は root でない実行時に sudo を使う（mise 公式ドキュメントの apt ページの記載）。sudo のパスワード入力ができる利用者が対話的に実行する:

```bash
mise bootstrap packages apply --manager apt --dry-run   # 予定の確認（何も実行しない）
mise bootstrap packages apply --manager apt             # 適用（sudo のパスワード入力あり）
podman run --rm quay.io/podman/hello                    # hello 程度の smoke（quay.io からイメージを取得）
```

- **導入されるもの**: podman（Ubuntu noble のパッケージ。この環境では 4.9.3）と、rootless 実行に必要な依存一式（uidmap・crun・passt・slirp4netns・fuse-overlayfs・netavark・aardvark-dns・conmon・catatonit・buildah）。
- **動作状態の確認方法**: `podman info` で `rootless: true`・ociRuntime `crun`・networkBackend `netavark`（＋aardvark-dns）・cgroup v2 であることを確認できる。`mise bootstrap packages status` が導入状態を一覧する（sudo 不要）。
- **mise の `[tools]`（レジストリ）経由では導入できない**: mise レジストリの podman（`github:podman-container-tools/podman`）が Linux に配布するのは `podman-remote`（接続先の podman サービスまたは VM を前提とするクライアント単体）のみで、ローカルでコンテナを起動するエンジン本体を含まない。nerdctl も containerd デーモンと同じ rootless 部品群が必要で同じ結論。
- **既知の警告**: rootless 実行の初回に `WARN[0000] "/" is not a shared mount, this could cause issues or missing mounts with rootless containers` が出ることがある。hello の smoke には影響しない。bind mount を使う場面への影響は**未確認**。

### macOS（Apple container）— 未検証

この構成では検証できないため手順のみ記す。Apple silicon + macOS 26 以降が条件（[apple/container](https://github.com/apple/container) の公式 README に基づく）。**Intel Mac は Apple container・mbx とも対象外**のため、本構成の対象外（代替は v0.7 05章のとおり別審査の Podman machine）。

```bash
# GitHub Releases から署名済みインストーラを入手し、指示に従ってインストール（管理者パスワードが必要）
container system start
container run --rm alpine echo hello   # hello 程度の smoke
```

## mr boxington（mbx）について

- `mise.toml` の `wrappers.cargo`（`command = "mbx"`）で、mise 経由の cargo が常に mbx を通る（ローカルも CI も同じ）。`rust` のツールオプション `mr_boxington = true` も併記してあるが、cargo の経路は `wrappers.cargo` が決める（`wrappers.cargo` は `mr_boxington` オプションより優先する）。mbx 本体のバージョンは `[tools]` の `mr-boxington` で固定する。
- ラップの確認方法: `command -v cargo` が `~/.local/share/mise/command-wrappers/bin/cargo` に解決されること、ビルド出力に `mbx[cache]:` 行が出ること。
- キャッシュは `~/.cache/mbx`（ローカルのみ、自動GCあり。予算は `mbx settings ls` で確認）。`target` は `~/.cache/mbx/targets/...` への symlink になる（`.gitignore` 済み）。
- `mbx doctor` の setup 検査は「Cargo shim is not installed」と警告しうる。mise ネイティブ統合では shim を使わないためで、mbx 公式ドキュメント（Getting started）に説明がある。ラップの実態は上の確認方法で判断する。
- mbx 自体にはリモートキャッシュを設定しない（S3 等の外部キャッシュサーバを使わない）。CI の cargo ジョブでも mbx を通し、CI 側で mbx を外す環境変数は置かない。verify.yml の `lint`・`test` と nightly.yml の `test` のビルドキャッシュは `jdx/mr-boxington-action` が GitHub Actions cache に保存・復元する。coverage と nightly の `hk-all` は `actions/cache`（mbx とは別の仕組み）で `target-ci` を保存・復元する。CI 側の説明は「CI（GitHub Actions）」節にある。
- 実装担当の sandbox（「実装担当の sandbox（agent-sandbox）」参照）は `/home` を読み取り専用にし、書き込み可能なパスをツールキャッシュの列挙（`~/.cargo`・`~/.rustup`・`~/.cache/{mise,pkl,fnox}`・`~/.cache/agent-sandbox` など）に限る。`~/.cache/mbx` はハードリンクキャッシュ経由の書き換え経路として意図的に含めない。`MISE_RUST_MR_BOXINGTON=0` を渡しても cargo は mbx を通るため（`mise.toml` の `wrappers.cargo` が `mr_boxington` オプションより優先する）、sandbox は代わりに `XDG_CACHE_HOME` を `~/.cache/agent-sandbox` に向ける。mbx・hk 等のキャッシュはこの sandbox 専用ディレクトリに移り、lock 取得とキャッシュ書き込みが通る（Issue #325）。

## pitchfork について

- ツールは mise で 2.33.1 に固定する。
- `pitchfork.toml` には AI 開発チームの見張り役 `agent-watch`（`crates/pelway-agent-watch`）と、worktree の片付け `agent-worktree-prune` を定義する。`agent-watch` は T3 のスレッドの状態変化を Grok Bot の webhook に通知し、同じ知らせを指揮役の受信箱に書いて、いまの指揮役のスレッドを起こす常駐プロセスで、仕様は `docs/superpowers/specs/agent-team.md`「見張り役と通知」。
- `agent-worktree-prune` は cron（毎時 0 分）で `scripts/agent-worktree-prune --auto` を走らせる。消すのは `~/.t3/worktrees/Pelway` の下の、settle されたスレッドの（またはスレッドの無い）worktree のうち、main に取り込み済みか PR がマージ済み・クローズ済みのもの。未追跡のファイルは捨て、追跡ファイルに変更が残るものは残す。生きているプロセスのカレントディレクトリ（`/proc/<pid>/cwd`）が中にある worktree と、最後の変更（作業ツリーと、git dir の `HEAD`・`index` の更新時刻のうち新しいもの）から 6 時間以内の worktree も残す。この 2 つは一覧を作るときと消す直前の両方で確かめる（消す直前は、更新時刻の走査の間に始まったプロセスも見逃さないよう、走査の後にもプロセスを確かめ直す）。`t3 thread list` に出ない `delegate_task` の子スレッドの worktree を守るためで、T3 の CLI には子スレッドを列挙する手段が無い。T3 に問い合わせられない回と `/proc` を読めない回は何も消さない。消したあとに `git worktree prune`・`git fetch --prune origin`・`mbx gc` を走らせる。pitchfork の supervisor が動いていれば、`pitchfork start` しなくても cron で動く。supervisor は各 worktree の `pitchfork.toml` の cron も動かすが、`--auto` は main の checkout 以外では何もせずに終わり、同時に 2 つは走らない（`$XDG_STATE_HOME/pelway/agent-worktree-prune.lock`）。

  | コマンド | 内容 |
  |---|---|
  | `pitchfork supervisor status` | supervisor が動いているかの確認（定期実行の前提） |
  | `pitchfork status agent-worktree-prune` | 前回と次回の実行時刻 |
  | `pitchfork logs agent-worktree-prune` | ログ（消した・残した worktree と理由） |
  | `mise run agent-worktree-prune -- --auto` | 同じ処理をすぐ走らせる（main の checkout で実行する） |

- 起動・停止・ログ（リポジトリの直下で実行する）:

  | コマンド | 内容 |
  |---|---|
  | `mise run agent-watch-install` | 見張り役を `~/.local/bin/pelway-agent-watch` にインストールする。コードを変えたら実行し、`pitchfork restart agent-watch` で入れ替える |
  | `pitchfork start agent-watch` | 起動（異常終了したら 10 回まで再起動する） |
  | `pitchfork stop agent-watch` | 停止 |
  | `pitchfork status agent-watch` | 状態の確認 |
  | `pitchfork logs agent-watch` | ログ（送ったイベントと HTTP ステータス。秘密と返答の本文は出さない） |

- 状態は `$XDG_STATE_HOME/pelway/agent-watch.json`（未設定なら `~/.local/state/pelway/agent-watch.json`）に置く。初めて起動したときは既存のスレッドを記録するだけで、通知しない。webhook に送れなかった通知は状態の送信待ちの列に残り、古い順に送り直す。受け手が直らない失敗（HTTP 400・404・413）を返した通知は、送り直さずに列から外して `mode=send-dropped http=<コード>` を 1 行残し、下の期限が残っていれば同じ周回で次の通知を送る（期限までに送り終えなかった通知は列に残る）。外した通知も指揮役の受信箱には書かれる（受信箱に書けなかった通知は、書けるまで状態に残して書き直す。上限 100 件で、超えたら古いものから捨てる。下の「指揮役の受信箱と起こし」）。送り直せる失敗（ほかの HTTP ステータス・接続の失敗・秘密が無い・下の期限での打ち切り）では、通知を列に残してその周回の送信をやめ、次に送るまで間隔を空ける（`outbox retry_after=<秒>s` を 1 行残す）。間隔は 30 秒から失敗のたびに倍にし、上限は 15 分、送れたら 30 秒に戻す。間隔は失敗が分かった時刻から数える。間隔を空けている間に出た通知も列の後ろに並び、時刻が来たら古い順に送る。間隔と次に送る時刻は状態ファイルに保存するので、再起動しても引き継ぐ。1 周の送信には、送信の開始から 40 秒の期限を置く。秘密を読む `fnox`（1 件につき URL と鍵の 2 回、1 回の上限 30 秒）・curl（1 回の上限 10 秒、2 秒おいて最大 2 回まで送り直す）・送り直しの待ちはすべて期限の内で行い、`fnox` と curl の制限は起動の直前に期限からの残り時間で決め、期限を過ぎたものは止めて、その通知を列に残す（`mode=send-failed reason=deadline` を 1 行残す。期限の直前に送り始めた通知の打ち切りも、送り直せる失敗として間隔を空ける）。残りが 1 ミリ秒未満なら `fnox` と curl を起動せず、次の通知も送り始めない。そのため 1 周の webhook の送信は、列の長さによらず 45 秒以内に収まる。
- webhook の秘密（URL と鍵）は通知用の fnox 設定から読む。場所は既定 `~/.config/pelway-agent-notify/fnox.toml` で、環境変数 `PELWAY_NOTIFY_FNOX_CONFIG` に絶対パスを渡せばそちらを読む（複数人開発で、開発者ごとに自分の設定に向けるため。場所だけが変わり、読むキー名 `PELWAY_NOTIFY_WEBHOOK_URL`・`PELWAY_NOTIFY_WEBHOOK_KEY` は変わらない）。未設定なら既定のまま。空文字・絶対パスでない値は設定として使わず、その場所の読み取りも既定への戻しもせず、秘密が無いときと同じく送らずに送信待ちの列に残す（`mode=not-sent reason=no-secret`）。設定の値は通知専用の age 鍵（既定 `~/.config/pelway-agent-notify/age.txt`）で暗号化する。作り方と既存環境の移し替えは「通知用の秘密（agent-watch の fnox 設定と age 鍵）」を参照。
- 起動してよいのは本体 checkout だけ。worktree にも同じ `pitchfork.toml` の定義があるが、worktree から起動されたときは起動元（実行時のカレントディレクトリ）の `git rev-parse --git-dir` と `--git-common-dir` の差で検出して理由を 1 行ログに出して終わる。見張り対象の `--project` が起動元の checkout の toplevel と一致しないときも、本体から別の checkout を見張る起動になるため同じく理由を 1 行出して終わる。同時に動かせるのは 1 つだけで、状態ディレクトリの `agent-watch.lock`（0600）を flock で取り、取れなければ理由を 1 行出して終わる（いずれも終了コード 0。agent-worktree-prune と同じ決まり。拒否のログにはパスの種類だけを書き、中身や環境変数は出さない）。
- 指揮役の受信箱と起こし（Issue #555）: 知らせを出すたびに、webhook と同じ JSON を共有の git dir の `pelway/conductor-inbox.jsonl` に 1 行ずつ追記する（形は `docs/agents/notify-payloads.md` の「指揮役の受信箱」）。受信箱に書けなくても webhook の送信と見張りは続け、ログに 1 行残す。書けなかった知らせは状態ファイルに残し、次の周回から、その周回の新しい知らせより先に書き直す（上限 100 件。超えたら古いものから捨てる）。その項目（`inbox_pending`）が無い更新前の版の状態ファイルでは、送信待ちの列の知らせを受信箱に書けたかが分からないので、更新後の最初の周回で列の写しも書き直す（書けていた知らせは受信箱に 2 行になる）。`pelway/` は sandbox の中のエージェントも書ける場所で、agent-watch はホストの権限で動くので、`pelway/` が symlink・自分の所有でないディレクトリのとき、受信箱が symlink・FIFO などの通常ファイルでないもの・自分の所有でないもの・ハードリンクが 2 本以上あるもののときは書かない（`O_NOFOLLOW`・`O_NONBLOCK` で開き、開いた fd で種類・所有者・リンク数を確かめる。前からある受信箱に所有者以外の権限があれば書かない（0600 に直しても、すでに他人が開いている fd からは読めるため。webhook の送信は続ける）。`scripts/conductor-watch.sh` のボード Status 更新キューと同じ型）。前回の追記が途中で失敗して改行の無い断片が残っていれば、追記の前に改行で閉じ、次の知らせを独立した 1 行にする（行の形・断片の行・UTF-8・読み手の扱いは `docs/agents/notify-payloads.md` の「指揮役の受信箱」）。受信箱が 256 MiB を超えているときは、書かず、行数も数えず、その回は起こさない（`inbox append failed: inbox is too large` を 1 行残す。webhook の送信は続ける）。`patrol-state.json` は、symlink・FIFO などの種類・所有者・リンク数を同じく確かめ（権限は見ない。conductor-watch の移行と書き戻しは記録を作るときに 0600 を指定するが、それより前の版が既定の umask で書いた記録は、次に書き戻されるまで広い権限のまま残るため）、256 KiB を超えるものは読まない（`WAKE skipped reason=patrol-state-too-large`）。追記のあと、次の決まりで指揮役を起こす（判定の順は、登録ファイル → 知らせの分類（own-event・repeat-waiting・human-non-urgent。起こし待ちの印があるときは、分類で止めずに先へ進む） → 補助記録 → 既読の位置の範囲 → スレッド ID の形 → 最短間隔 → 既読が進んだか → 読み終えたか。ログに出るのは最初に当たった理由だけ）。
  - 宛先は、ホスト側の登録ファイル `~/.config/pelway-agent-notify/conductor-thread-id`（webhook の秘密の設定と同じ置き場で、sandbox の中からは書けない）を毎回読み直す。登録は hatai がホストの端末で、インストールした見張り役で行う: 代行の指揮役を始めるときに `~/.local/bin/pelway-agent-watch --register '<スレッド ID>'`（スレッド ID は、指揮役が伝えた値をそのまま貼らず、hatai がホスト側の T3 の画面か `t3 thread list --json` の `threadId` で確かめ、値が ASCII の英数字と `:`・`_`・`-`・`.`・`%` だけで、先頭が `-` でないことを見てから、単一引用符で囲んで渡す。`--register` の文字の検査は、シェルが行を解釈した後にしか働かないため）、終えるときに `--unregister`、確かめるときに `--show-registration`（見張りは始めない）。worktree の中のスクリプトや `cargo run` は sandbox の中のエージェントが書き換えられるので、ホストでは実行しない（インストールは本体 checkout で `mise run agent-watch-install`。指揮役は本体 checkout の作業ツリーを書けない専用の worktree で立てるが、共有 git dir の `index`・`refs/` は worktree のスレッドからも書けるので、ホストで実行する前の確かめは `docs/agents/conductor-context.md` の「恒久交代」に従う）。登録する値は、受信箱の `thread_id` と同じ文字列（`t3 thread list --json` の `threadId`）にする。`--register` は文字の種類だけを確かめ、表記は確かめない。違う表記を登録すると、知らせの元が指揮役自身かの判定が一致せず、`t3 thread send` がその表記を受け付けるなら、指揮役の巡回の終わりの知らせでも起こすので「起こし → 巡回 → 起こし」が続く（受け付けなければ、起こしは毎回 `WAKE failed` になる）。そうなったら `--unregister` で止め、正しい表記で登録し直す。登録ファイルの位置がディレクトリなら登録は失敗し、それ以外（symlink・FIFO など）はたどらずに置き換える。読むときも symlink をたどらず、FIFO で止まらず、通常ファイル・自分の所有でなければ使わない（`WAKE skipped reason=conductor-file-unreadable`）。ファイルが無いときは起こさない。`patrol-state.json` に `conductor_thread_id` が書かれていても使わない。値の先頭が `-`、または英数字と `:`・`_`・`-`・`.`・`%` 以外を含む、または 256 文字を超えるときは使わない（`WAKE skipped reason=invalid-thread-id`。`--register` も同じ規則で登録を拒む）。`patrol-state.json` は既読の位置（`inbox_offset`）だけに使い、無い・読めない（書きかけ・壊れている・`inbox_offset` が 0 以上の整数でない。項目が無いときは 0 として扱う）ときはその回は起こさず `WAKE skipped reason=patrol-state-unreadable` を 1 行残す。その回の知らせの元がすべて登録された指揮役自身のスレッド（payload の `thread_id` と登録値の完全一致で見る）（指揮役の巡回の終わりなど）のときも起こさない（`WAKE skipped reason=own-event`。起こすと、巡回の終わりと起こしを繰り返すため。下の起こし待ちの印があるときは、この周でも印のために起こすことがある）。
  - 知らせの種類と元のスレッドの立て手でも絞る（Issue #727）: 元のスレッドの立て手は `t3 thread list --json` と `t3 thread show --json` の `createdBy` で見る（詳細を取ったスレッドは show の値を優先し、無ければ一覧の値を使う。受信箱への追記に失敗した知らせは、判明していた立て手を状態の別項目 `inbox_pending_creators` に thread_id で残し（キューに残る知らせの元のスレッドの分だけを残し、キューから外れた分は消す）、追記し直す回でも同じ判定をする。再試行の記録の要素は payload そのものに留め、別の形には包まない。包んだ形で残すと、更新前の版に戻したときに包んだ形のまま受信箱に書かれて、読み手が拾えない行になるため）。`createdBy` が `agent` でない値（`user` など）を持つスレッド（人間が立てたスレッド）の知らせで起こすのは、`failed`・`waiting`・`stalled`、または `report` の行のある `finished` のときだけ。それ以外（報告の無い `finished`・`cancelled` など）は、その回の知らせがすべてこの形なら起こさず `WAKE skipped reason=human-non-urgent` を 1 行残す（起こし待ちの印があるときは、印のために起こすことがある）（「その回の知らせ」には、登録された指揮役自身のスレッドの知らせを数えない。起こさないのは、自身の知らせを除いた残りが、起こさない種類の人間の知らせだけのときに限り、起こす条件を満たす知らせが 1 件でも残れば従来どおり起こす）。起こさなかった知らせも受信箱には残るので、指揮役は次の定期巡回でまとめて読む。`createdBy` が無い・文字列でないときは、起こし漏れを避けるため人間が立てたものとは扱わず、従来どおり起こす
  - 前回起こしたときの指揮役の既読の位置（`patrol-state.json` の `inbox_offset`）を状態ファイル（`last_wake_inbox_offset`）に持ち、既読の位置がそこから進んでいなければ重ねて起こさない（`WAKE skipped reason=not-yet-read`）。起こすに足る知らせは起こし待ちの印に入り（下の「起こしの最短間隔」の項）、1 行でも読み進めていれば、次の周回で起こす。基準は起こした宛先と組で持ち、登録が替わったら一度も起こしていない扱いにする。既読の位置が受信箱の行数を超えているとき（書き損じ・書き換え）は、その回は起こさず基準にも残さない（`WAKE skipped reason=offset-out-of-range`。受信箱の行数が分からないとき（数えている間に受信箱が変わった・数え直せない）も、範囲を確かめられないので同じ理由で起こさない。印だけの周での行数の確かめ方は、下の「起こしの最短間隔」の項）。
  - 同じ承認待ちでは 1 回しか起こさない（Issue #839）: 承認待ち（`waiting`）の知らせは、承認待ちの件数が 0 から増えるたびに出るので、同じスレッドの同じ round で何度も来る。起こしに数えるのは、スレッドと round（payload の `round`）の組ごとに最初の 1 件だけで、2 件目からは受信箱に書くだけにする。その回の知らせ（指揮役自身のものを除く）で起こすに足るものが、この繰り返しだけなら起こさず `WAKE skipped reason=repeat-waiting` を 1 行残す（起こし待ちの印があるときは、印のために起こすことがある）。スレッドごとに数えた最後の round を状態ファイル（`wake_waiting_rounds`）に持ち、一覧の記録から外れたスレッドの分は消す。`round` の無い・0 の承認待ち（T3 が実行回数を返さなかったもの）は、組を作れないので毎回数える
  - 起こしの最短間隔（Issue #839）: 前回起こしを送り終えてから 5 分（`PELWAY_AGENT_WATCH_WAKE_COOLDOWN_SECS` で秒数を変えられる。0 以上の整数でなければ既定の 300。時刻は秒で切り捨てるので、ちょうど 300 秒の差もまだ間隔の内とする）は起こさない。その間に起こすに足る知らせが来たら、起こし待ちの印（状態ファイルの `wake_pending`。値は、起こすに足る知らせのうち最後のものを書いた行の番号。書いた直後のファイルの位置から数えるので、同じ周でその後ろに書いた起こさない行も、ほかの書き手が後から足した行も含めない。数えきれなかったときは、読み終えたと判定しないよう最大の値にする）を付ける。印がまだ無かったときだけ `WAKE deferred reason=cooldown` を 1 行残す。`failed`・`stalled` も例外にしない。間隔がたった周回で、新しい知らせが無くても 1 回起こし、印を消す。ただしその時点で指揮役の既読の位置が、印の値に追いついていれば（定期巡回などで読み終えている。その後に足された起こさない行（指揮役自身の `finished` など）だけが未読でも同じ）、起こさずに印を消し `WAKE skipped reason=already-read` を 1 行残す。起こすに足る新しい知らせが、最短間隔のほかに、既読が進んでいない（`not-yet-read`）・補助記録が読めない・既読の位置が範囲外のために起こせなかったときも、同じ印を付ける（印が既にあれば、値を大きい方にする）。印は、起こせるか取り消すまで残し、新しい知らせの無い周回のたびに確かめ直す。この確かめ直しの周回では、既読の位置の範囲を、最後に数えた受信箱の行数（状態ファイルの `inbox_lines`）で確かめ、範囲外なら印も基準も変えない。行数と一緒に、数えたときの受信箱の同一性（デバイス・inode・大きさ・mtime・ctime。`inbox_identity`）を持つ。受信箱の同一性がそのときと同じなら受信箱を読まない（印が残る間、周回ごとに数え直さないように）。違っていれば（切り詰め・置き換え・書き換え・追記）、読むだけで（作らず、末尾の断片も補わずに）上限の内で数え直してから使う。数えている間に受信箱が変わったとき・数え直せないときは、範囲を確かめられないので、既読の位置を使わない。印を付けた後に、自分の追記以外で受信箱が変わった（切り詰め・書き換え・挿入。知らせを書く周では、書く前の同一性が最後に数えたときと違うことで見分ける）ときは、印の行番号と既読の位置が同じ中身を指すと確かめられないので、印の値を不明（最大の値）にする。印は既読では取り消さず、前回の起こしの位置とも比べずに（書き換えの印の間は基準を使わない）、最短間隔の後に起こす。印の有無にかかわらず、知らせを書く周で書く前の同一性が最後に数えたときと違えば、その周に書いた新しい知らせの行番号も、同じ理由で不明として扱う。書き換えを見分けたことは状態ファイル（`inbox_rewritten`）に残し、周をまたいで新しい知らせと印の行番号を不明にし、印が立っている間は前回の起こしの基準を使わない（印の間に送った起こしの位置も含む。重ねての起こしは最短間隔だけで絞る）。指揮役は起こされても保存済みの既読の位置から読むので、起こしを送っただけでは印を消さない。印の間に起こしを送ったときの既読の位置を残し（`rewritten_wake_offset`）、指揮役がその後に既読の位置を書き直したら（いまの受信箱を読んだ）、印と前回の起こしの基準を消す。受信箱がまた書き換えられたら、残した既読の位置は前の受信箱のものなので捨て、次の起こしで取り直す。一度も数えていないとき（この版を初めて動かしたとき）は、書き換えと見なさない。数えたが行数が使えないとき（数えている間に受信箱が変わった・数え直せない）は、書き換えを見分けたものとして印を立てる。受信箱の書き手についての前提: 受信箱に書くのは agent-watch の追記だけで、ほかの書き手は切り詰め・書き換え・挿入をしない。agent-watch はこの前提が崩れたことを、書く前・数える前後・印だけの周の同一性の比較で見分けられる範囲でだけ見分け、見分けたときは既読による取り消しをしない側に倒す。同一性を確かめてから使うまでの間の書き換えは見分けない。この確かめ直しの周回では、起こさなかった理由のログも出さない（`already-read` で印を取り消したときと、起こしを送ったときのログは出る）。登録ファイルが無い・空のとき（`--unregister` の後など）は、起こす宛先が無いので印を消す。前回起こした時刻（`last_wake_at`）は `last_wake_inbox_offset` と同じく宛先と組で使い、登録が替わったら一度も起こしていない扱いにする。前回起こした時刻がいまより後（時計が戻った）なら、間隔はたったものとして扱う
  - 送るのは決まった文だけで（`t3 thread send <スレッド> -`、本文は標準入力。知らせの中身は含めない）、実行中のスレッドには次のターンとして届く。一覧・詳細・起こしに使う `t3` は同じもので、`T3_BIN` が指定されていればそれ、無ければ動いている T3 サーバーと同じ実行ファイル、それも無ければ PATH の `t3`（PATH の `t3` は版がサーバーと食い違うと失敗し、`ServerOwnsDatabaseError` で拒まれることもあるため）。サーバーの実行ファイルとして受け入れるのは、`/proc/<pid>/exe` の向き先が `$HOME/.t3/wsl-runtime/` の下の `t3` で、自分の所有の通常ファイルのものだけ（`scripts/conductor-watch.sh` の部分一致の規則より狭い。agent-watch はホストの権限で実行するので、sandbox から書ける場所に置かれた偽物を選ばないため）。
  - `run`・`wake` を通る外部コマンド（`t3`・`gh`・`git`・`hostname`）は `timeout -k 5 30` で包む（30 秒で SIGTERM、さらに 5 秒で SIGKILL。終了処理で固まった子で見張りが止まらないため）。webhook の送信の `fnox` と curl はこれを通らず、`timeout -s KILL` で包む。制限は上の状態の項の 1 周の送信の期限までの残り時間（`fnox` は 30 秒との短い方）で、過ぎたら猶予なしに SIGKILL で止める（curl は加えて `--connect-timeout 2 --max-time 10` で区切る）。
  - 送れなかったら `WAKE failed <理由>`（理由は `exit=<終了コード>`・`exit=signal`・`spawn:`・`stdin:`・`wait:` のどれか）を 1 行残すだけで送り直さず、次の新しい知らせで改めて試みる（起こし待ちの印も消す）。知らせは受信箱に残り、指揮役の巡回が読む。
  - `patrol-state.json` は sandbox の中のエージェントが書けるので、`inbox_offset` を書き換えれば重ねての起こしの抑止は外れる。逆に、受信箱の行数以内で実際より先の値に書き換えると、起こしたときにその値が基準に残り、補助記録を正しい値に戻しても、既読の位置がその値を超えるまで起こしは送られない（知らせは受信箱に残り、定期巡回が読む）。その場合も送られるのは、決まった文を、hatai が登録した 1 つのスレッドへ、知らせ 1 件につき最大 1 回だけである。
- 送らずに試すには `cargo run -p pelway-agent-watch -- --once --dry-run`（新しいイベントの payload を標準出力に出す。状態ファイルは読むだけで書き換えず、受信箱にも書かず、起こしも送らない）。
- 再起動のあとの自動起動: `pitchfork.toml` の `agent-watch` には `boot_start = true` を付けてあり、login 時に起動する pitchfork の supervisor（`pitchfork supervisor run --boot`）が agent-watch を起動する。起動時の supervisor は作業ディレクトリを持たず、読むのはユーザーの設定（`~/.config/pitchfork/config.toml`）と、その `[namespaces]` に登録されたプロジェクト（とその全 worktree）の `pitchfork.toml` だけなので、次の 3 つを PC 側で入れておく。3 つともリポジトリの外の設定で、hatai が OK のうえで手で行う。
  1. supervisor の login 時の起動を登録する: `pitchfork boot enable`（sudo なし。`~/.config/systemd/user/pitchfork.service` ができる）。`pitchfork boot status` が `Boot start is enabled` になれば済み。
  2. 本体 checkout を namespace として登録する: `~/.config/pitchfork/config.toml` に次を書く（`dir` は本体 checkout の絶対パス。`git worktree list` の 1 行目）。

     ```toml
     [namespaces.pelway]
     dir = "/home/<ユーザー>/repos/hatai/Pelway"
     ```

  3. supervisor の PATH を足す: login 時に起動する supervisor（`~/.config/systemd/user/pitchfork.service`）の PATH には `git`・`gh`（`/home/linuxbrew/.linuxbrew/bin`）と `t3`（`~/.local/bin`）が無く、agent-watch は `git rev-parse: exit 127` で止まり、`agent-worktree-prune` も `git: command not found` で失敗する（[調査報告](worklogs/bugs/agent-watch-not-running/report.md)の根本原因の 4）。drop-in `~/.config/systemd/user/pitchfork.service.d/path.conf` を次の中身で作る。systemd の `Environment=` は `~` も `$HOME` も展開しないので、ホームは指定子 `%h` で書く。

     ```ini
     [Service]
     Environment=PATH=%h/.local/bin:%h/.local/share/mise/shims:/home/linuxbrew/.linuxbrew/bin:/usr/local/bin:/usr/bin:/bin
     ```

     `systemctl --user daemon-reload` のあと `systemctl --user restart pitchfork.service` で適用する。入ったかの確かめ方: `systemctl --user show pitchfork.service -p Environment` の出力に、上の PATH（`%h` がホームのパスに展開されたもの）が出る。

  - 起動時に読まれるのは、本体 checkout にいまチェックアウトされているブランチの `pitchfork.toml` なので、本体 checkout は `boot_start = true` の入った main に置いておく。
  - 起動時の supervisor は各 worktree の同じ定義からも agent-watch の起動を試みるが、上の決まりで worktree からの起動は理由を 1 行出して終了コード 0 で終わる（pitchfork の再起動は起きない）。動き続けるのは本体 checkout の 1 つだけ。
  - 入ったかの確かめ方（WSL の再起動のあと、手を触れずに、本体 checkout の直下で実行する）: `pitchfork supervisor status` で supervisor が動いている、`pitchfork status agent-watch` が running、`pitchfork logs agent-watch` に周回のログが出ている。worktree 側の起動の拒否が 1 行ずつ出て終わっていることも、同じくログで確かめる。
  - 自動起動だけを止める: 本体 checkout の直下で `pitchfork disable agent-watch`（disabled の daemon は起動時にも起動されない。戻すときは `pitchfork enable agent-watch`）。supervisor ごと止めるときは `pitchfork boot disable`。
  - 止まっていたときの戻し方: 状態ファイル（`$XDG_STATE_HOME/pelway/agent-watch.json`、未設定なら `~/.local/state/pelway/agent-watch.json`）は消さず、`agent-watch.json.bak-<日付>` に名前を変えてから、本体 checkout で `pitchfork start agent-watch` する（状態が無い初回の起動は既存のスレッドを記録するだけで、止まっていた間の古い完了をまとめて送らない）。状態ファイルを動かすのは hatai の OK があるときだけ。
- v0.7 の05章が想定する起動単位（postgres・server・runner など）は、実装された時点で loopback 限定の定義を `pitchfork.toml` に足す。

## 既知の事項・未解決

1. **WSL の `/` shared mount 警告**: podman の rootless 実行時に出ることがある。smoke には影響しないが、bind mount を使う場面への影響は未確認。実使用時に検証する。
2. `docs/architecture-v0.7.md` の実行ビット（100755）は意図的にそのまま（凍結文書のため変更禁止）。
3. macOS（Apple container）の手順は未検証。Intel Mac は対象外。
4. `mise activate`（シェル統合）は `~/.bashrc` 等の変更が必要なため設定していない。必要なら利用者が各自で設定する（[シェル設定](https://mise.jdx.dev/shell-setup.html)）。それまでは `mise exec --` を使う。
