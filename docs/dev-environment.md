# ローカル開発環境の構築と手順

- 対象: Windows 11 + WSL2（Ubuntu 24.04、systemd 有効）上のこのリポジトリ。クライアントの開発版を Windows ネイティブで動かす手順は [windows-client-dev.md](testing/windows-client-dev.md)。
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
| [typos](https://github.com/crate-ci/typos) | スペルチェッカ | 採用。`hk.pkl` の `typos` ステップ（Windows の cmd.exe でも動く平文コマンド。pre-commit と `hk check --all`＝CI で実行）。除外は `typos.toml` に置く |
| [fnox](https://fnox.jdx.dev) | シークレットの管理 | 採用。`fnox.toml` にはシークレットの名前と秘密を含まないテンプレートだけを置く |
| [pitchfork](https://pitchfork.jdx.dev) | ローカル開発用プロセスマネージャー | 採用。`pitchfork.toml` に AI 開発チームの見張り役 `agent-watch` を定義する |
| [cargo-deny](https://embarkstudios.github.io/cargo-deny/) | 依存クレートの脆弱性（RustSec）・ライセンス・重複・取得元の検査 | 採用。ポリシーは `deny.toml` / `deny-warn.toml` に置き、`verify-static`（CI の static ジョブ）で実行 |
| [AEL](https://github.com/0xff-ai/ael) | crate の境界の検査 | 採用。仕様は `.ael/` に置き、`mise run verify` と CI の `ael` ジョブで `ael-check` を実行する。下の「境界の検査（AEL）」 |
| Node・[bun](https://bun.sh) | `client/`（Electron と Octane の画面。ADR 0014）の開発の道具 | 採用。依存の入れ方・整形・lint・型検査・試験は `client/README.md`。`client:verify` タスク（`verify-static`・CI の static ジョブ）で実行 |
| [shellcheck](https://github.com/koalaman/shellcheck) | シェルスクリプトの静的検査 | 採用。`shellcheck` タスク（`verify-static`・CI の static ジョブ）が `scripts/` 以下で 1 行目が `#!` で始まり `bash` か `sh` を含むファイル全部を検査する。demo-check 一式（`scripts/demo-check/*.sh`）は severity 既定、それ以外は `--severity=warning`（info・style 級は対象外。Issue #265・#621） |
| [yq](https://github.com/mikefarah/yq) | YAML parser | 採用。workflow 配線テストが step object を構造的に確かめるために使う。actions.lock の照合自体は arbitre が担う |

## セットアップ手順（初回）

前提: mise 2027.1.1 以上（`mise.toml` の `min_version` が未満のバージョンを拒否する。hk の署名検証がこの版から `main` から署名されたリリースを受け付ける）。インストールは [公式手順](https://mise.jdx.dev/installing-mise.html) に従う。

`mise trust` のあと `mise bootstrap` を1回実行すれば完了する。

**Windows ネイティブ（PowerShell）で検査を動かす場合の前提**: 検査のタスクは Bun（`bun scripts/*.ts`）と mise が入れたツールから起動し、bash を介さない（PowerShell の `bash` は WSL の bash.exe に解決され、Windows 側の mise のツールが見えないため）。テキストは `.gitattributes` の `eol=lf` で LF に固定される（CRLF のままだと AEL と解析系のテストが読めない）。checkout が symlink を作れない設定のとき、`.devin/skills/` の symlink は中身がリンク先のパスだけの通常ファイルになる。Windows では `verify-test` の `script-test`（bash のテスト一式）を対象外とし、WSL か Linux で回す。`mise run script-test` は Windows では実行せず、その旨を表示して成功で終わる。`clippy` と `test` は Windows だけ `pelway-agent-watch`（Unix 専用の API を使う開発用の見張り役）を外す（`mise.toml` の `run_windows` と `scripts/verify-plan.ts`）。`mise.toml` の `mutants`・`mutants:diff`・`coverage` は cmd.exe 向けに書かれていないため、同じく WSL か Linux で実行する。

**Windows の `client:verify`（bun test）**: 次の試験は、その環境で使える仕組みを使う前に確かめ、使えなければ飛ばす（判定は `client/test/platform.ts`）。飛ばすのは、symlink を作れない（開発者モードなし）・`flock`・`mkfifo`・POSIX の `sh`・プロセスの終了の扱いに頼る試験（どの試験かは `symlinkTest`・`flockTest`・`flockSymlinkTest`・`fifoTest`・`posixTest` の使用箇所で分かる）。製品の symlink の拒否（lstat）は Windows でも動くが、その試験は symlink を作れる環境でだけ動く。`mise run client:type-ratchet-update` と `mise run client:type-ratchet-add` は Windows では `flock` が無く書き込みを排他できないため、理由を出して止まる。基準値の更新と追加は WSL か Linux で実行する。

`mise bootstrap` の実行内容と順序（mise の run order 仕様）:

| 順 | 処理 | 内容 | 単独実行する場合のコマンド |
|---|---|---|---|
| 1 | system packages | `[bootstrap.packages]` の apt:podman（rootless Podman 一式）。確認プロンプトと sudo のパスワード入力がある | `mise bootstrap packages apply --manager apt` |
| 2 | tools | `[tools]` のツール一式（`mise install` 相当） | `mise install` |
| 3 | `bootstrap` タスク | hk の git hook 導入（`hk install --mise`）のみ。検査は含まない | `mise exec -- hk install --mise` |

```bash
cd <このリポジトリ>
mise trust        # 初回のみ。プロジェクト設定の信頼確認（グローバル設定は変更しない）
mise bootstrap    # 上の1〜3を順に実行
mise run verify -- --all   # 検査（bootstrap には含まれない）。bash と cargo の PATH が要る（後述）
```

- `hk install --mise` は `.git/config` に `hook.hk-pre-commit.command`（`test "${HK:-1}" = "0" || mise x -- hk run pre-commit --from-hook`）を書く。pre-commit の実体はこの行で、`mise x` が `hk.pkl` を読む前に動く。コミット時の `mise lock` の一覧や rust の入れ直しの出力は `hk.pkl` ではなく、この `mise x` から出る（`git config --get hook.hk-pre-commit.command` で確かめられる）。
- 導入済みのものはスキップされる（宣言と現在の差分だけを適用）。このため `mise bootstrap` は何度実行してもよく、podman 導入済みの環境では packages 部分で sudo の入力を求められない。
- 各段階は上表のとおり単独のコマンドでも実行できる。
- `mise bootstrap` の tools 部分は `[tools]` に加えてグローバル設定のツールも確認対象にする（mise の通常動作）。

- `mise install` と `mise.lock` の生成は `mise.toml` の `[settings] lockfile = true` でこのプロジェクト自身が指定する（ユーザーのグローバル設定に依存しない）。`mise.lock` と `Cargo.lock` はコミット対象。
- jactionlint 2.x を導入した環境では、arbitre 3.x の初回導入が packslip の pinned signer の不一致で止まることがある。改名は upstream が案内しているため、そのときは `mise packslip forget github.com/jdx/jactionlint` を一度実行してから `mise install --locked` をやり直す。
- rust のツール定義には `components = ["rustfmt", "clippy", "llvm-tools", "rust-analyzer", "rust-src"]` を明示する（`llvm-tools` は CI のカバレッジ計測が必要とする。`rust-analyzer` と `rust-src` は rust-analyzer-mcp の試行（Issue #1121）のためで、`rust-src` が無いと rust-analyzer は標準ライブラリを読めずに誤りの診断を出す。試行で不採用になったときはこの 2 つを外す）。成分名は rustup が `rustup component list --installed` に出す名前で書く。別名（`llvm-tools-preview`）で書くと、mise が導入済みと判定できず、`mise exec` のたびに rust を入れ直して `mise lock` の一覧を出す。成分の存在は `mise run toolchain-check` で検査する。
- エディタ等の非対話プロセスからは `mise exec -- cargo build` の形で実行する（mise の shim またはラッパー経由で cargo が解決される）。

## 始める前の確認（env-check）

```bash
mise run env-check
```

普通の `gh` が github.com にログイン済みかだけを確かめる。足りないときは `missing:` の行を出して止まる。`gh` の出力は、アカウント名などを含むので表示しない。人のログインの確認なので、`mise run verify` には含めない。

## 日常のタスク（mise tasks）

定義と説明の正本は `mise.toml`（一覧は `mise tasks` で表示する）。以下は設定ファイルだけでは分かりにくい運用上の要点のみ。

- `mise run verify` は `scripts/verify-plan.ts --run` が差分を判定し、変更に関係する検査だけを実行する。未分類のパス・共通設定・差分なし・ベース解決不可のときは fail-closed で `verify-lint`・`verify-test`・`verify-static` の 3 グループと `ael-check` の全体を実行する。ローカルの verify は開発者向けの確認で、push の関門ではない（#1272。CI の verify が唯一の関門）。
- `mise run verify -- --all`（別名 `mise run verify:all`）は差分に関係なく全体を実行する。`mise run verify -- --dry-run`（別名 `mise run verify:plan`）は実行する検査内容だけを表示する。`--base <ref>` で比較元、`--jobs <n>` で `script-test` の並列数を上書きできる。
- `scripts/script-test.sh` は `--jobs <n>`（または `PELWAY_SCRIPT_TEST_JOBS`）によるローカル並列実行と、`--only <path>` / `--only-from <file>` による対象絞り込みに対応する（収集対象外が 1 件でもあれば終了コード 2 で止まる）。並列のときは最後に所要時間の長いテストを 5 件まで出す。既定の `--jobs` は `1`（直列）で、`scripts/verify-plan.ts --run` は既定で CPU 数（最大 4）を渡す。
- `scripts/script-test.sh` を root で実行すると（クラウドの作業環境など）、テストは uid 1000 に見えるユーザー名前空間の中で走る。root は書き込み不可のファイルにも書けるので、「書けないとき」を確かめるテストが root のままでは失敗する。テストを 1 件だけ走らせるときも `mise exec -- bash scripts/script-test.sh --only <path>` を使う。
- 文書のリンクの検査（`mise run doc-links-check`）で、直せない切れたリンクを例外にするときは、`scripts/doc-links-check.ts` の `KNOWN_BROKEN` に、リンク元とリンク先の組で理由と一緒に足す。
- 画像と動画の置き場所は `scripts/media-dirs-check.ts` の `ALLOWED_DIRS` で決め、`mise run media-dirs-check` が外に置いたものを見つける。PR に見せるだけの画像はコミットせず、`docs/agents/pr-image-attachments.md` の手順で添付する。
- 修正の適用は `mise exec -- hk fix`（ワークツリー上で実行し、ステージはしない）。
- `mise run test:db` は、`mise run verify` で飛ばされる DB の試験を、使い捨ての PostgreSQL を立てて実行する。PostgreSQL のサーバー（`initdb`・`pg_ctl`）が要る。使い方と探す場所は `scripts/test-db` の先頭にある。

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

人もエージェントも、その環境でログインしている普通の `gh` と `git` で参加する。決まりの正本は `AGENTS.md`「Hard rules」の「Agent workflow」で、マージの条件はどの経路でも同じである。

| 参加者 | 参加方法 | GitHub 側で強制されるもの |
|---|---|---|
| 書き込み権限のある人と、その人の環境で動くエージェント | 自分の GitHub アカウントで `gh auth login` し、本体リポジトリにブランチを push して PR を作る | main のルールセット |
| 外部 sandbox のエージェント | プラットフォーム自身の GitHub 連携を使う | main のルールセット |
| 書き込み権限の無い人 | fork から PR を作る。書き込み権限のある人が読んで認めるまで、エージェントには渡さない | main のルールセットと、書き込み権限が無いこと |

- ルールセットの今の値は `docs/superpowers/specs/agent-team.md` の「マージキュー」の表にある。承認は必須ではないので、書き込み権限のある人は、手順を通さなくても必須チェックだけで main に入れられる。書き込み権限を信頼できる人にだけ渡すのは、このためである。
- 署名付きコミットは必須ではない。
- 見張り（`scripts/conductor-watch.sh`）と補助スクリプトも、普通の `gh` を使う。
- 指揮役が、自分の割り当てではない PR を自動のレビューに載せる条件は `docs/agents/command-team-details.md` の「fleet 外の作成者の PR」にある。

## CI（GitHub Actions）

### 規約：CI とローカルで同じ検査を行う

- CI とローカルで**一致させるのは検査の中身**であり、実行の単位ではない。検査は `mise.toml` のタスクに置き、CI でもローカルでも同じタスクを呼ぶ。ローカルでは `mise run verify` が既定で差分に関係する検査だけを実行し（`--all` / `mise run verify:all` で 3 グループ `verify-lint` / `verify-test` / `verify-static` と `ael-check` を並列実行）、CI では 3 グループと `ael-check` を別々のジョブに分けて走らせる（ジョブの分け方は下の「ジョブ構成」）。このうち `lint`・`test`・`script-test` のジョブは、Trunk Dynamic CI の判定で skip されることがある。どちらも同じタスクなので、検査の追加・変更は `mise.toml` の 1 箇所だけを直せば済む。
- 品質ゲートのチェック名は `mise run verify` のままにする（PR の必須チェック名として使う。`docs/agents/grokbot-runbook.md` と `.agents/skills/review-pr/SKILL.md` が参照する）。集約ジョブは `static` / `lint` / `test` / `script-test-1` / `script-test-2` / `script-test-3` / `pr-size` / `ael` の 8 ジョブの成否を集約し、1 つでも失敗すれば失敗する。
- 通常の Rust 検査で cargo でコンパイルするグループは `verify-lint` と `verify-test` の 2 つだけに絞る。同じジョブで clippy と test を走らせると、同じ依存クレートを 2 回コンパイルすることになるため（cargo は target を共有する）。これとは別に、`script-test` の一部では開発用バイナリをビルドする。`script-test` の 3 ジョブは cargo のキャッシュ（`actions/cache`）を持たない。cargo を使うテストは `scripts/tests/contract-typegen.test.sh`（`pelway-contract` をビルドする）で、これを含むシャードのジョブだけが対象クレートとその依存をコンパイルする。
- `cargo check` は clippy が型検査も行うため、`verify` には含めない。`verify` から省いているのは単独の `build` タスクである。テスト実行が同じ成果物を作るためで、`script-test` の一部で行う開発用バイナリのビルドは、単独の `build` タスクではなくテスト内の個別コマンドとして残る。`check` / `build` のタスク自体は残してあり、単独で実行できる。

### ジョブ構成

| ジョブ | チェック名 | 実行する mise タスク | cargo |
|---|---|---|---|
| `static` | `static (hk / fnox / pitchfork)` | `verify-static`（hk / fnox / pitchfork / cargo-deny / actions-lock / shellcheck / 文書のリンク / 画像の置き場所 / client）＋ `mise exec -- arbitre` | 使わない（cargo-deny は cargo metadata を読むだけでコンパイルしない） |
| `ael` | `ael (crate boundaries)` | `ael-check` | `cargo metadata` を使う（コンパイルはしない） |
| `lint` | `lint (fmt / clippy)` | `verify-lint` | clippy / 契約型の書き出し |
| `test` | `test (cargo test)`（表示名。実際の通常テストは cargo-nextest） | `test`（cargo のテスト。`script-test` は下の 3 ジョブが担当） | test |
| `script-test-1` / `script-test-2` / `script-test-3` | `script-test (1/3)` / `script-test (2/3)` / `script-test (3/3)` | `script-test` に `-- --shard <m>/3 --jobs 4` を渡す | `scripts/tests/contract-typegen.test.sh` の `pelway-contract` とその依存だけ（キャッシュは使わない） |
| `coverage` | `octocov (coverage report)` | `coverage` タスク ＋ `k1LoW/octocov-action`（octocov 本体は action の `version` と `checksum` 入力で固定。値は `.github/workflows/verify.yml` の「Run octocov」ステップ参照） | 計測ビルド |
| `pr-size` | `pr-size` | `scripts/pr-size.sh`（mise を使わない） | 使わない |
| `verify` | `mise run verify` | `static` / `lint` / `test` / `script-test-1`〜`script-test-3` / `pr-size` / `ael` の 8 ジョブの集約 | — |

- `script-test` を 3 ジョブに分ける理由（Issue #1160）: `script-test` を 1 つのジョブで直列に実行すると cargo のテストより長くかかり、検査全体の律速になる。3 つに分けたうえで、各ジョブの中でも `--jobs 4` でテストファイルを 4 つずつ並列に走らせ、検査が終わるまでの待ち時間を cargo のテストのジョブの所要時間に近づける。4 は `ubuntu-latest`（公開リポジトリ）の vCPU 数で、ローカルの `scripts/verify-plan.ts --run` の上限と同じである。
- `script-test` の 3 ジョブの割り方は `scripts/script-test.sh --shard <m>/<n>` が担う。収集したテストをバイト順に並べた一覧の 0 始点の行番号を `n` で割った余りが `m - 1` のファイルだけを実行する。全シャードの和が `--list` と等しく、シャード間で重ならないことを `scripts/tests/script-test.test.sh` が確かめる。`--shard` を付けない実行は全ファイルを対象にする（`nightly.yml` の `test` ジョブは `--jobs` も渡さないので直列）。
- `script-test` の 3 ジョブはドラフトの PR では起動せず、Trunk Dynamic CI が各ジョブ自身（`script-test-1` / `script-test-2` / `script-test-3`）を skip と判定したときも起動しない（`needs: [dynamic-ci]` で各ジョブ自身の `outputs` を読む）。docs 系だけの差分の PR でも実行する。
- `script-test` の 3 ジョブは GitHub Actions の matrix で書かず、3 ジョブを明示して書く。集約ジョブは `needs.<job_id>.result` をジョブごとに読む。matrix で生成したジョブの結果を 1 つにまとめる規則は GitHub の公式ドキュメントに載っていないため、必須チェックの集約をそれに頼らない。
- `script-test` の 3 ジョブのステップは同じ形で、違うのは `--shard <m>/3` の `<m>` だけである。ジョブの構成（`runs-on`・`timeout-minutes`・`needs`・`if`・ステップの形・`strategy` と `actions/cache` が無いこと）と、集約ジョブが `static` と `ael` の `success` を必須としつつ残りの 6 ジョブ（`pr-size` を含む）を `success` か `skipped` のときだけ成功として扱うことは、`scripts/tests/verify-trigger.test.sh` が固定する。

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
- `.github/workflows/client-e2e.yml` が、クライアントの E2E（`mise run client:e2e`）と、部品の画像の比較（`mise run client:vrt`）と、本物のデモサーバーにつなぐ試験（`mise run client:real-server`）を実行する。必須チェックではない。手動実行（`workflow_dispatch`）でいつでも走らせられる。試験の書き方は `docs/client-ui-testing.md` の 5 節。
- `.github/workflows/desktop-release.yml` が、手動実行でデスクトップアプリの配布物を作る。使い方は [client/README.md](../client/README.md) の「リリースの配布物を作る」。
- `.github/workflows/impacted-targets.yml` が、`main` 向け Pull Request の head commit ごとに Trunk Merge Queue へ impacted targets を送る。Pelway には依存関係から build target を計算する Bazel / Nx のような仕組みが無いため、初期導入では `trunk mergequeue upload-impacted-targets --all` ですべての PR を全 target に影響するものとして送る。この申告は過小申告にならない代わりに、Parallel mode の検査対象を絞る効果は無い。top-level folder で推定すると folder をまたぐ相互作用を独立に扱ってしまうため使わない。認証には Trunk API token を使わず、`trunk-io/login` が GitHub Actions の OIDC token を短期の Trunk ログインに交換する。workflow レベルの権限は空にし、`upload` ジョブにだけ `id-token: write` を付与する。
- `mise bootstrap`（apt:podman・sudo）は使わない。ツールのバージョンは `mise.toml` / `mise.lock` に従う。
- mise の導入は公式 Action（`jdx/mise-action`）で行う。`version: v2027.1.1`・`install_args: --locked`・`cache: false` を指定し、導入後に `scripts/assert-mise-version.sh` でバージョンを検証している（例外: `security-scan` は `install: false` で mise 本体だけを入れ、Assert の後に各 CLI を `mise install --locked` で導入する。`desktop-release` の `build` ジョブは、Windows と macOS でも動かすので、使う道具だけを `install_args` に並べる）。mise 本体は v2026.12.0 以降に固定する。上流では v2026.11.5 が HTTP 618（release の download URL のキャッシュ済み 302 の JWT 失効）を成功扱いし、エラーページをダウンロードとして保存する不具合があり、v2026.12.0 がこれをリトライする（jdx/mise #16284・#16283）。Pelway で観測されたのは、`mise install --locked` が `Checksum mismatch` や packslip の JSON エラーで落ちる形で、応答の中身は復元できなかったため同じ不具合に当たったとの推定（Issue #904 の切り分けコメント）。版は workflow 間で 1 つに揃え、`scripts/tests/mise-pin.test.sh` が `version:` と `Assert mise version` の一致を検査する。上げるときは同リリースの Breaking Changes が `mise.toml` に無いことと、上げる先の版で `mise install --locked` と `mise run verify` が通ることを確かめる。mise-action のツールキャッシュは復元内容を `mise.lock` と突き合わせない（公式の注意）ため無効化し、ダウンロード用のキャッシュも足さない。Action 参照の sha 固定には GitHub 公式 lockfile（`.github/workflows/actions.lock`、担当が `gh actions-lock` で生成）を使う。版とコミットは workflow の `uses:` と同 lockfile が正本で、この文書には書かない。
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
- coverage ジョブは PostgreSQL のサービスコンテナ（nightly の test ジョブと同じ image。版と digest は `.github/workflows/verify.yml` の `services.postgres.image`）に `PELWAY_DATABASE_URL`（スーパーユーザーの `postgres` ユーザー）で接続し、pelway-db の RLS テストを実行したうえで計測する（#161。#157 の `--exclude pelway-db` を解除）。ロール（`pelway_app`・`pelway_admin`・`pelway_audit`）はマイグレーションが作るため、ジョブでのロール作成ステップは無い。RLS テストの失敗は coverage ジョブに閉じ、品質ゲート（`static` / `lint` / `test`）の必須チェックには影響しない。
- cargo-llvm-cov は `mise.toml` の `[tools]` で `"aqua:taiki-e/cargo-llvm-cov" = "0.6.17"` と宣言し、`mise.lock` が URL と checksum で取得物を固定する（CI は `mise run coverage`。mise.toml のタスクが cargo-llvm-cov を呼ぶ）。ソースから `cargo install` するとビルドに 45 秒ほどかかるため、事前ビルド済みのバイナリを使う。
- octocov も `mise.toml` の `[tools]` で `aqua:k1LoW/octocov` として宣言し（版は mise.toml 参照）、`mise.lock` が URL と checksum で取得物を固定する。CI での実行は公式の `k1LoW/octocov-action`（actions.lock で sha 固定）経由で行う。レポートの artifact 保存に必要な `ACTIONS_RUNTIME_TOKEN` は `run:` ステップには渡されず action のコンテキストでしか取れないためです（octocov 本体は action の `version` + `checksum` 入力で固定。checksum は `mise.lock` が固定するのと同一のリリースアセットの sha256 で、両入力の値は `.github/workflows/verify.yml` の「Run octocov」ステップ参照）。レポートの保存は `.octocov.yml` の `report.datastores`（GitHub Actions の artifact）で行う。PR で coverage を実行しないため、`.octocov.yml` には PR へのコメント（`comment:`）と比較（`diff:`）の設定を置かない。
- rust にはカバレッジ計測用の `llvm-tools` 成分を `mise.toml` の `components` で宣言する。`toolchain-check` が sysroot 上の `llvm-profdata` / `llvm-cov` の存在を確認し、欠けていれば失敗する（暗黙の rustup 自動ダウンロードには頼らない）。`coverage` ジョブは `mise install` のあと、この検査を先に実行する。

### その他のジョブ

- workflow の静的検査は arbitre（版は `mise.toml` がピンする）を `static` ジョブの mise-action のあとに実行する。arbitre は actions.lock による sha 固定を受け付ける。lock 生成後、暫定の inline ignore は撤去済み。
- `.github/workflows/mise-bump.yml` が、毎週月曜（UTC）と手動実行で、`mise upgrade --bump --no-global --minimum-release-age 7d --yes` により `[tools]` のバージョンを更新し、`chore/mise-tools-bump` ブランチのローリング PR を1本作る・更新する。dependabot は mise.toml を解釈できないため mise 自身に更新させる（rust の inline table を含む mise.toml と mise.lock を一貫して書き換える）。`--minimum-release-age 7d` で公開直後の版を除外する。mise 本体（`min_version`・mise-action の `version` ピン）は対象外。PR 作成は `GITHUB_TOKEN` + `gh` CLI で、専用 action は使わない。workflow レベルの `permissions` は空で、bump ジョブにだけ `contents: write` / `pull-requests: write` / `actions: write` を付与する（`actions: write` は PR 作成・更新後に verify を bump ブランチへ workflow_dispatch で起動するため）。GITHUB_TOKEN 製 PR の `pull_request` run は承認待ちになるため、`verify` が自動で走らない場合は PR の checks から `Approve workflows to run` を一度押す。
- GitHub 上での実際の run は未確認（作業ログ: `docs/worklogs/2026-11-10-platform-pr-ci-r1.md`）。

### nightly（main の総点検）

- `.github/workflows/nightly.yml` が、毎日 19:00 UTC（04:00 JST）の定期実行は main に対して行い、手動実行（`workflow_dispatch`）はブランチ制限がなく選択したブランチに対して実行する。PR より重い検査（PostgreSQL ありの verify-test、hk check --all）と、依存関係の毎晩の再検査（deny-check は PR でも実行するが新規 advisory で落ちうる）を対象にし、merge 後の main の劣化を翌朝の指揮役の巡回までに検出する（Issue #180）。
- ジョブ構成:

| ジョブ | 実行するもの | PR の verify との違い |
|---|---|---|
| `test` | `mise run verify-test`（cargo-nextest の通常テスト＋doctest＋script-test）を PostgreSQL ありで実行 | PR では `PELWAY_DATABASE_URL` 未設定のため飛ぶ DB 結合テスト（pelway-db の RLS、dev-queue-compare のキュー比較）が実際に走る |
| `hk-all` | `mise exec -- hk check --all`（cargo を伴うステップを含む全ステップ） | PR の hk-check タスクは cargo を伴わない 2 ステップ（trailing_whitespace / newlines）だけ。typos は PR でも `typos-check` タスクで直接実行する |
| `deps` | `mise run deny-check`（cargo-deny） | コードが変わらなくても新規 advisory で落ちうるため、main に対して毎晩確かめ直す |
| `docs-v07` | `python3 docs/technical/v0.7/verification/verify.py` | PR では実行していない文書検証 |

- mise の個別タスク（fmt / clippy / fnox / pitchfork / arbitre 等）は PR の verify が各 PR で検査済みのため nightly では走らせない（fmt・clippy 自体は hk-all の cargo_fmt・cargo_clippy ステップが実行する）。
- `test` ジョブの PostgreSQL は service コンテナ（版と digest は `.github/workflows/nightly.yml` の `services.postgres.image`。`PELWAY_DATABASE_URL` はスーパーユーザーの `postgres` ユーザー）。scratch database はテストごとに作られ、終了時に消える。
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
  - Gitleaks と OSV-Scanner はログの水準を error に絞り（`--log-level error`・`--verbosity error`）、標準エラーに 1 行でもあれば、終了コードが検出なし・検出ありでも失敗にする。Gitleaks 8.30.1 は git log の失敗を、ログに出すだけで終了コードに出さない。OSV-Scanner は、ロックファイルの抽出に失敗しても、検出があれば検出ありの終了コード 1 を返す。
  - Semgrep は解析エラーを JSON の errors に書き、検出の終了コード 1 をエラーより優先して返す。そのため level が error のエラーがあれば失敗にし、level が warn の構文エラーなどは件数だけをサマリーに出す。
- OSV-Scanner は `Cargo.lock` の照合だけにする: `--x-no-default-plugins --x-plugins rust/cargolock` で、抽出器を `Cargo.lock` 用だけにする。既定の抽出器（同梱の C/C++ ソースのパスとハッシュを OSV.dev に送る `directory` など）も、`lockfile` プリセット（`pom.xml`・`go.mod` などマニフェストの抽出器を含む）も使わない。PR の作者が足したマニフェストの依存を OSV.dev に照会しないため。別のエコシステムのロックファイルを入れるときは、その抽出器の名前を `scripts/security-scan.sh` に足す。`--no-resolve` でマニフェスト（`pom.xml` など）の推移的な依存を、PR の作者が指定できるレジストリへ取りに行かない。`--no-call-analysis=all` で呼び出し解析も使わない。
- サマリー: 件数は各ツールの JSON の検出の数から数える。表のセルはコードスパンにする（パスなどは PR の作者が決められるため、リンク・装飾・HTML・メールアドレスの自動リンクとして解釈させない）。改行は空白に、`|` は `\|` にする。ジョブサマリーは 1 ステップ 1 MiB を超えると丸ごと載らないため、一覧の行は UTF-8 のバイト数の合計が 900,000 バイトに収まる先頭の行までにし、省略した件数を書く。

| ジョブ | ツールと版 | 対象 | 導入 |
|---|---|---|---|
| `gitleaks (secrets)` | Gitleaks（MIT。版は `mise.security.toml`） | Pull Request では `<base>..HEAD`、main への push・手動実行・手元では HEAD から辿れる git 履歴全体。マージコミットの差分（競合解消で足した行）も含める（checkout は `fetch-depth: 0`） | `mise.security.toml`（`MISE_ENV=security`）と `mise.security.lock` |
| `semgrep (code patterns)` | Semgrep CE（LGPL-2.1。版は `security-scan.yml` の `image:` の digest が指すイメージで、コメントにタグを書く） | 作業ツリーのファイル（`tests/` の下を含む。リポジトリ直下の `.semgrepignore` が Semgrep の組み込みの既定の除外パターンを置き換え、今はここでは何も除外しない。ファイルの大きさやバイナリかどうか、未追跡のファイルへの `.gitignore` による Semgrep の選別は残る）。ルールセットは `p/rust`・`p/github-actions`・`r/bash`（`github-actions-mutable-action-tag` を除く） | 公式イメージ `semgrep/semgrep` を digest 固定した job コンテナ |
| `osv-scanner (dependencies)` | OSV-Scanner（Apache-2.0。版は `mise.security.toml`） | 作業ツリーのロックファイル（今は `Cargo.lock`） | `mise.security.toml` と `mise.security.lock` |

- Gitleaks の範囲: `security-scan.yml` は Pull Request の step にだけ `SECURITY_SCAN_BASE_SHA: ${{ github.event.pull_request.base.sha }}` を渡し、`scripts/security-scan.sh` は `--log-opts="-m <base>..HEAD"` で走査する。`HEAD` は checkout 後の HEAD（Pull Request では通常 GitHub が作る合成 merge commit）で、範囲には PR のコミットと合成 merge commit が入る。main への push・手動実行・手元ではこの変数を設定せず、`--log-opts="-m HEAD"` で履歴全体を走査する。変数が設定されているときは空文字を含めて小文字 40 桁の 16 進だけを受け付け、不正なら gitleaks を起動せず終了コード 2 で止める。Semgrep と OSV-Scanner はこの変数を検証しない。base の解決や git の実行に失敗したときは標準エラーの検査で失敗にするが、有効な range にコミットが無いときは走査対象が無いだけなので成功とする。
- 秘密の値は出さない: Gitleaks は `--redact` で値を伏せ、サマリーには規則・場所・コミットだけを書く。`-m` で同じ値が複数のマージコミットに重ねて出るため、サマリーには規則と場所の重複を除いた数も書く。
- Gitleaks は CLI を直接実行し、`gitleaks-action` は使わない。Action は v2 以降、独自の EULA（改変の禁止、Organization のリポジトリではライセンスキーが必要）で配布されている。CLI 本体は MIT で、版の固定も mise の checksum で揃えられる。
- Semgrep は Registry のルールをログインなしで取得し、`--metrics=off` で利用状況の送信を止める。Registry のルールセットは実行のたびに最新を取り、版は固定されない（イメージの digest が固定するのはエンジンと依存だけ）。同じコミットでも、日によって検出が変わりうる。WARNING 以上の規則が Registry に増えると、コードを変えなくてもジョブが失敗しうる。Registry のルールは Semgrep Rules License v1.0 で配布されている。利用は「自社の内部の業務目的」に限られ、ルールの再配布とサービスとしての提供は禁じられている（出典: https://semgrep.dev/legal/rules-license ）。このリポジトリでは、自分のコードを CI で検査するために使うだけで、ルールを複製してリポジトリに置かない。秘密情報向けのルールセットは入れない（秘密の検出は Gitleaks が担い、Semgrep は一致した行をそのまま出すため）。
- Semgrep を mise で入れない理由: PyPI 配布で、mise の pypi バックエンドが作る依存の固定（uv.lock）が 1800 行を超えるため。イメージの digest は依存を含む中身全体を固定する。
- 版の更新: 週次の `mise-bump.yml` は `MISE_ENV` を付けずに実行するため、`mise.security.toml` の Gitleaks・OSV-Scanner の版は上がらない。Semgrep のイメージの digest も同じ。
  - GitHub Actions の action の版: Dependabot と Renovate がそれぞれ更新 PR を出す。公開直後に攻撃された release が write 権限を持つ CI に取り込まれるのを防ぐため、GitHub Actions の更新では、action 参照について Dependabot と Renovate の両方に 7 日の待機を適用する。日数の正本は Dependabot が `.github/dependabot.yml` の `cooldown`、Renovate が `renovate.json` の github-actions 向けの `minimumReleaseAge` で、Renovate の側は `scripts/tests/renovate-github-actions-age.test.sh` が検査する。Renovate の規則は depType が `action` の `uses:` の参照に限り、`with:` に書くツール版（`uses-with`）と `container:`・`services:` のイメージは対象外にする。Renovate の待機は releaseTimestamp を基準にする。releaseTimestamp は注釈付きタグではタグの作成日時、軽量タグではコミット日時で、GitHub Release があれば、その公開日時とこれらの日時のうち最も新しいものである。このため、古いコミットに新しく付けた軽量タグは releaseTimestamp がそのコミット日時になり、7 日の待機を通る。この経路は現状のまま受け入れ、対処は Issue #2053 の対象とする。Renovate の custom regex manager（datasource が `github-releases` の `jdx/mise`・`hk`）は github-actions manager ではないため、この待機の対象外である。
  - `mise.security.toml` の Gitleaks・OSV-Scanner: Renovate が PR を出す（`mise.security.lock` も同じ PR で更新する。Dependency Dashboard #1187 の「mise.security.toml」に載る）。
  - Semgrep のイメージ: `security-scan.yml` の `image:` はタグを書かず digest だけを指定している。Renovate はタグの無い digest を `latest` で追うため、Renovate の PR は digest を `latest` のものへ更新する（Dependency Dashboard #1187 に `semgrep/semgrep sha256:…` として載る）。`latest` は同じタグの再ビルドのことも、新しい版のこともある。そのため Renovate の PR で Semgrep の版が上がることがあり、同じタグの digest の更新に限らない。`renovate.json` にはタグを上げる規則は無い。
  - 手で上げる予備の手順: Renovate の PR が来ないとき（Dependency Dashboard の checkbox で再実行しても出ないときなど）に使う。`MISE_ENV=security mise upgrade --bump aqua:gitleaks/gitleaks aqua:google/osv-scanner`（ツール名を付けないと `mise.toml` の共通のツールも上がる）のあと `MISE_ENV=security mise lock` で `mise.security.lock` を作り直す。Gitleaks の検出ルールは本体に入っているため、古い版のままだと新しい種類の秘密を見落とす。Semgrep を Renovate より先に上げるときや `latest` 以外のタグに固定するときは、そのタグの digest に `security-scan.yml` の `image:` を書き換え、コメントのタグと出典も直す（`.github/workflows/` の push には `gh` のトークンに `workflow` の権限が要る）。
- OSV-Scanner と cargo-deny（`deny-check`）は、どちらも `Cargo.lock` を RustSec の勧告と照合する点で重なる。違いは次のとおり。
  - OSV-Scanner は、OSV データベースの他の出所（GHSA など）も見る（今は `Cargo.lock` だけを照合する）。
  - cargo-deny は `deny.toml` の ignore と警告の扱いを持ち、必須チェックの一部である。
  - OSV-Scanner には `deny.toml` の ignore が効かない。cargo-deny で ignore した勧告のうち告知でないものは、`osv-scanner.toml` にも同じ理由で書く。
- Semgrep の `yaml.github-actions.security.github-actions-mutable-action-tag.github-actions-mutable-action-tag` は `--exclude-rule` で使わない。この規則は `uses:` がコミット SHA でないことを検出するが、このリポジトリは外部 action の mutable ref（タグ・ブランチ）を `.github/workflows/actions.lock`（`gh actions-lock` が生成）で固定する。
- `mise run actions-lock-check`（`scripts/actions-lock-check.ts`。`verify-static` の一部で、CI の `static` ジョブで走る）は、arbitre の `actions-lock`・`unpinned-uses`・`yaml-syntax` を offline かつ `--no-ignores` で実行し、`--config-file` で lint 設定を読ませず（Linux は `/dev/null`、Windows は `NUL`）、`--strict-exit` で警告も失敗にする。workflow の mutable ref が actions.lock に載っていること、同じ参照が `dependencies` に有効な固定コミットを持つこと、actions.lock に入っている workflow と workflow ファイルの対応が取れていること、workflow と actions.lock の YAML が読めることを確かめる。owner/repo の大文字・小文字は区別せず、ref とサブパスは区別する。inline ignore や lint 設定でこの検査は外せない。足りないとき・古いときの標準の修正は、`gh actions-lock` で lock を作り直して push する。`.github/workflows/` の変更を push するには、`gh` のトークンに `workflow` の権限が要る（無ければ `gh auth refresh -s workflow` で足す）。Pelway の運用では新しい workflow は依存の有無にかかわらず onboard する。依存の無い workflow の未登録だけではこの検査は失敗しないため、全 workflow onboard は検査ではなく運用で守る。
- `uses:` の形ごとの扱い: `owner/repo@<40 桁コミット SHA>` は immutable なので lock 無しで使える。`./path` の local action と local reusable workflow は同じリポジトリの同じコミットの中身なので対象外。外部 reusable workflow と `docker://` イメージは actions.lock に表現できないため、reusable workflow は完全なコミット SHA、docker イメージは `sha256` digest で直接固定する。
- 除外（`.gitleaks.toml`・`.semgrepignore`・`osv-scanner.toml`）は、1 件ずつ理由を書いて足す。`.semgrepignore` を消すと、Semgrep は組み込みの既定の除外一覧（`tests/`・`test/`・`vendor/` など）に戻る。そのため、ファイルは中身が空でも残す。既存の検出を理由に、ルールの無効化や除外の範囲を広げない。
  - Gitleaks の除外は `.gitleaks.toml` の `[[allowlists]]` に書く（`[extend] useDefault = true` で組み込みの規則はそのまま使う）。1 つの allowlist は `condition = "AND"` にし、`targetRules`（規則）・`paths`（ダミー値を置いたファイル。`^…$` で 1 ファイルずつ）・`regexes`（既知のダミー値そのもの。`^…$` で値全体を書き、検出された値に当てる）のすべてに合うものだけを許す。行番号を使わないため、ファイルの行がずれても CI は落ちない。同じファイルの別の値は除外されない。値の形（桁数・文字種）だけの除外は書かない。
  - `.gitleaksignore`（「コミット:ファイル:規則:行」や「ファイル:規則:行」の指紋）は使わない。指紋は行番号を含むため、行がずれると同じ値が別の検出として出直す。新しいダミー値を除外するときは、そのファイルとその値を書いた allowlist を足すか、既存の allowlist の値をそのまま使う。
  - `osv-scanner.toml` は `Cargo.lock` と同じディレクトリに置き、`[[IgnoredVulns]]` に `id` と `reason` を書く。`deny.toml` の `ignore` と同じ勧告は同じ理由と Issue を書く。unmaintained の告知は足さない（報告のみのため）。

#### 報告のみの検出の台帳

ジョブを失敗させない検出（Semgrep の INFO と OSV-Scanner の unmaintained）のうち、コードを直さずに残しているものの一覧。新しい検出が出たら、直すか、理由を書いてここに足す。検出が消えたら行を消す。`scripts/security-scan.sh` がスキャンの結果と比べ、ずれを `::warning::` とジョブサマリーに出す（ジョブは失敗させない）。見出しと表の列の形を変えるときは、このスクリプトの読み方も直す。行番号は書かない。同じファイルに同じ規則の検出が複数あるときは 1 行にまとめ、理由はそのすべてに当てはまるものを書く。

Semgrep（規則は `check_id` の最後の部分）:

| 規則 | ファイル | 残す理由 |
|---|---|---|
| `args` | `crates/dev-llm-eval/src/main.rs` | `parse_args` が `argv[0]` を捨てる。残りは開発者が手元で渡す評価の設定で、権限の判断に使わない |
| `args` | `crates/dev-llm-transcript/src/main.rs` | `argv[0]` は `skip(1)` で捨てている。残りは開発者が手元で渡す記録の設定で、権限の判断に使わない |
| `args` | `crates/pelway-agent-watch/src/main.rs` | `argv[0]` は `skip(1)` で捨てている。残りは起動した本人の操作の指定で、呼び出し元の身元や権限の判断に使わない |
| `args` | `crates/pelway-contract/src/bin/export-contract-types.rs` | `argv[0]` は `skip(1)` で捨てている。受け取るのは開発者が指定する型の書き出し先だけ |
| `current-exe` | `crates/dev-llm-transcript/tests/record.rs` | テストが自分自身を子プロセスとして起動し直すためだけに使う。パスを信頼の判断に使わない |
| `current-exe` | `crates/dev-llm-transcript/tests/replay.rs` | テストが自分自身を子プロセスとして起動し直すためだけに使う。パスを信頼の判断に使わない |
| `current-exe` | `crates/pelway-http/src/trace.rs` | テストが自分自身を子プロセスとして起動し直すためだけに使う。パスを信頼の判断に使わない |
| `current-exe` | `crates/pelway-llm/tests/gateway.rs` | テストが自分自身を子プロセスとして起動し直すためだけに使う。パスを信頼の判断に使わない |
| `current-exe` | `crates/pelway-llm/tests/pure.rs` | テストが自分自身を子プロセスとして起動し直すためだけに使う。パスを信頼の判断に使わない |
| `temp-dir` | `crates/pelway-agent-watch/src/io.rs` | テスト（`#[cfg(test)]`）だけ。置くのは合成したファイルと偽の `/proc` で、秘密を含まない |
| `temp-dir` | `crates/pelway-agent-watch/tests/once.rs` | テストだけ。置くのは偽のコマンドと合成した状態で、秘密を含まない |
| `temp-dir` | `crates/pelway-at-rest/src/attachments.rs` | テスト（`#[cfg(test)]`）だけ。置くのは合成データの添付で、秘密を含まない |
| `temp-dir` | `crates/pelway-at-rest/src/vault.rs` | テスト（`#[cfg(test)]`）だけ。置くのは合成データの添付で、秘密を含まない |
| `temp-dir` | `crates/pelway-at-rest/tests/message_attachments.rs` | テストだけ。置くのは合成データの添付で、秘密を含まない |
| `temp-dir` | `crates/pelway-at-rest/tests/staging.rs` | テストだけ。置くのは合成データの添付で、秘密を含まない |
| `temp-dir` | `crates/pelway-audit-checkpoint/tests/formats.rs` | テストだけで、`CARGO_TARGET_TMPDIR` が無いときの代わり。置くのは合成したチェックポイントで、秘密を含まない |
| `temp-dir` | `crates/pelway-audit-checkpoint/tests/tamper.rs` | テストだけで、`CARGO_TARGET_TMPDIR` が無いときの代わり。置くのは合成したチェックポイントで、秘密を含まない |
| `temp-dir` | `crates/pelway-http/tests/attachment_fixture/mod.rs` | テストだけ。置くのは合成データの添付で、秘密を含まない |
| `unquoted-command-substitution-in-command` | `scripts/tests/conductor-rebuild.test.sh` | `seq` の出力を語に分け、`printf` に桁数分の引数として渡すため、引用符を付けない |
| `unquoted-variable-expansion-in-command` | `.agents/skills/implement-issue/required-checks` | テストが `gh` の代わりに `bash <偽の gh>` の 2 語を渡すため、`$GH` を語に分ける |
| `unquoted-variable-expansion-in-command` | `.agents/skills/pr-watch/pr-digest.test.sh` | `${mode:+"$mode"}` は中で引用済み。外側に引用符を付けると、値が空のときに空の引数が渡る |
| `unquoted-variable-expansion-in-command` | `scripts/tests/conductor-rebuild.test.sh` | テスト内の固定の文字列を、オプションと値の複数の引数に分けて渡すため、引用符を付けない |
| `unquoted-variable-expansion-in-command` | `scripts/tests/env-check.test.sh` | `${arg:+"$arg"}` は中で引用済み。外側に引用符を付けると、値が空のときに空の引数が渡る |
| `unquoted-variable-expansion-in-command` | `scripts/tests/mise-pin.test.sh` | テスト内の固定の文字列を `set --` で語に分けるため、引用符を付けない |
| `unquoted-variable-expansion-in-command` | `scripts/tests/script-test.test.sh` | テスト内の固定の文字列を、オプションと値の複数の引数に分けて渡すため、引用符を付けない |
| `unsafe-usage` | `crates/pelway-agent-watch/src/io.rs` | `openat`（開いたディレクトリの fd を起点に開く）と、それが返す fd の `from_raw_fd`、`geteuid` に、標準ライブラリの安定した代わりが無い。安全である理由は `// SAFETY:` コメント |

OSV-Scanner の unmaintained（依存の経路は `deny.toml` の `ignore`）:

| 勧告 | パッケージ | 解消を追う Issue |
|---|---|---|
| RUSTSEC-2026-0542 | humantime | #1617（#648 から引き継ぎ。`Cargo.lock` に無い間は検出されない） |
| RUSTSEC-2026-0543 | chrono | #1617（#648 から引き継ぎ） |
| RUSTSEC-2026-0555 | chrono-tz | #1617（#648 から引き継ぎ） |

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

漏れた疑い・人が抜けた・PC を替えたときの作り直しは [鍵の作り直し](agents/key-rotation.md) に従う。

見張り役 `agent-watch` が Grok Bot の webhook に送るときに読む秘密（`PELWAY_NOTIFY_WEBHOOK_URL`・`PELWAY_NOTIFY_WEBHOOK_KEY`）は、通知用の fnox 設定に置く。開発者ごとの設定なので、場所は環境変数 `PELWAY_NOTIFY_FNOX_CONFIG` で変えられる（絶対パスのみ。既定は `~/.config/pelway-agent-notify/fnox.toml`。空文字・相対パスは設定として使わず、秘密が無いときと同じく送らない）。

値は通知専用の age 鍵（既定 `~/.config/pelway-agent-notify/age.txt`）で暗号化する。provider を `age` ではなく `notify_age` という名前にするのは、fnox のグローバル設定（`~/.config/fnox/config.toml`）の `[providers.age]`（鍵ファイルの指定が無い）とのマージで鍵の指定が曖昧にならないためである。dev の鍵と分けるのは、片方が漏れてももう片方の秘密を復号できないようにするためである。

復号鍵（`age.txt`）と暗号文（`fnox.toml`）は同じディレクトリにあるので、このディレクトリを読めるプロセスは webhook の URL と鍵を復号できる。エージェントは専用の sandbox を使わずに動くので、同じ PC の同じユーザーで動くものはこのディレクトリを読める前提で扱う。値が漏れた疑いがあるときは、[鍵の作り直し](agents/key-rotation.md) に従う。

新しく作るときは、リポジトリの checkout の中の bash で次を打つ（`fnox` と `age-keygen` の版は `mise.toml` が決めるため）。設定がすでにあるときは何も変えずに止まる。鍵がすでにあるときは、その鍵を使う（使い回してよいのは、その PC で作った、漏れた疑いの無い鍵だけ）。秘密鍵は表示しない。

```bash
dir=~/.config/pelway-agent-notify
(
  umask 077
  if [ -e "$dir/fnox.toml" ]; then echo "すでにある。止める: $dir/fnox.toml" >&2; exit 1; fi
  mkdir -p "$dir" && { [ -e "$dir/age.txt" ] || age-keygen -o "$dir/age.txt" 2>/dev/null; } &&
    recipient="$(age-keygen -y "$dir/age.txt")" && cat >"$dir/fnox.toml" <<EOF
[providers.notify_age]
type = "age"
key_file = "$dir/age.txt"
recipients = ["$recipient"]

[secrets]
EOF
)
```

webhook の値は自分の Grok Bot の webhook ルーティンが発行したものを登録する。値は聞かれてから貼り付ける。入力は画面にも bash の履歴にも残らない。

```bash
for name in PELWAY_NOTIFY_WEBHOOK_URL PELWAY_NOTIFY_WEBHOOK_KEY; do
  read -rsp "$name: " value && echo && [ -n "$value" ] &&
    printf '%s' "$value" | fnox -c ~/.config/pelway-agent-notify/fnox.toml set --provider notify_age "$name" >/dev/null ||
    echo "登録していない: $name" >&2
done; unset value
```

### 通知用の age 鍵への移し替え（既存環境・hatai が手で行う）

`~/.config/pelway-agent-notify/fnox.toml` が `[providers.age]`（鍵ファイルの指定が無く、`~/.config/fnox/age.txt` で復号する形）の環境を、通知専用の鍵に移す。値は一切表示しない（`fnox get` の出力は変数とパイプで次の `fnox set` に渡す）。agent-watch は送信のたびに設定を読み直すので、移し替えのあと再起動は要らない。

```bash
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

## 使わなくなった設定と片付け方（レビュー担当の隔離・QA の App・実装担当の sandbox）

次の 3 つは使わない。新しく参加する人は、どれも用意しなくてよい。決まりの正本は `AGENTS.md`「Hard rules」の「Agent workflow」の「GitHub access」・「Sandbox」・「Approval and QA」である。

- **レビュー担当の隔離**: レビュー専用の T3 のインスタンス（`codex_review`・`claude_review`・`devin_review`）、その設定 home と sandbox、レビュー用の GitHub App の鍵。レビューは普段のエージェントで行う（`docs/superpowers/specs/agent-team.md` の「レビュー担当の権限」）。
- **QA の App**: GitHub App `pelway-qa` とその鍵。QA は普通の `gh` で行う（`docs/agents/qa-checklist.md`）。
- **実装担当の sandbox**: コマンドを bwrap の中で動かしていた道具（`~/.local/share/pelway-sandbox/` など）。実装は普段のエージェントを T3 の worktree で動かす（`docs/superpowers/specs/agent-team.md` の「実装担当の権限」）。

ただし、`AGENTS.md`「GitHub access」の条件に合わせてコメントと approve に bot の名義を使う個人の環境では、そのための GitHub App の鍵を残してよい。

これらを用意したことがある PC では、次の設定が残っていることがある。ホームの下と `/etc` の設定なので、片付けは PC の持ち主が行う。上から順に進める。

| 順 | 残っている設定 | 片付け方 |
|---|---|---|
| 1 | `/etc/codex/requirements.toml` の `deny_read` | 自分が足した秘密の置き場の項目を外す。この設定は、その PC のすべての Codex のセッションに効く。`~/.config/gh` の項目が残っていると、Codex から普通の `gh` のログイン情報を読めない。`deny_read` を 1 件でも残した PC の Codex では、フルアクセスのスレッドが起動しない。`runtimeMode: "auto"` なら起動するが、コマンドは sandbox の中で動き、shell の `gh` は通信できない。残すときのレビューの頼み方は `.agents/skills/implement-issue/references/review.md` の「頼み方」に従う |
| 2 | `~/.t3/userdata/settings.json` の `providerInstances` | `acpRegistry_devin` の `config.commandPath` が `devin-impl` を指していれば外す。`codex_review`・`claude_review`・`devin_review` は、使っているスレッドが無いことを確かめてから T3 の設定画面で消す |
| 3 | `~/.config/opencode/plugins/pelway-sandbox/` | opencode のスレッドが動いていないことを確かめてから消し、続けて次の再起動まで進める。opencode は起動のときにこのプラグインを読み、コマンドを中の `sandbox-shell` に通す。読み込んだまま動いている opencode は、消した後のコマンドの起動に失敗する |
| 4 | T3 の動いているプロセス | T3 を再起動する。動いているプロセスは古い設定のまま動き続ける |
| 5 | `~/.local/share/pelway-sandbox/`・`~/.local/bin/devin-impl`・`~/.config/devin-impl/` | 消す。`~/.local/share/pelway-sandbox/` は、Devin CLI を動かす worktree のどれにも `.devin/hooks.v1.json` が残っていないことを確かめてから消す。残っている worktree では、Devin CLI がコマンドの前にこの中の `devin-hook` を呼ぶ。main を取り込めば無くなる |
| 6 | `~/.codex-review`・`~/.codex-review-home`・`~/.claude-review`・`~/.claude-review-home`・`~/.config/devin-review`・`~/.config/devin-review-root`・`~/.local/bin/devin-review` | 消す。`~/.codex-review/auth.json` と `~/.config/devin-review-root/` の中には普段の設定へのシンボリックリンクがあることがあるので、リンク先は消さない |
| 7 | `~/.config/pelway-agent/`・`~/.config/pelway-agent-review/`・`~/.config/pelway-agent-qa/` | 見張り（`scripts/conductor-watch.sh`）を動かしている PC では、main を取り込み、`systemctl --user restart pelway-conductor-watch.service` で起動し直してから消す。`scripts/conductor-watch-ensure.sh` は、動いている見張りを古い版でも残すので、起動し直しには使えない。中身は GitHub App の秘密鍵である。上の例外に当たる PC では、使っている名義の鍵のディレクトリは消さない |

次は、まだ消さない。

- `~/.config/fnox/age.txt`: fnox の既定の age 鍵で、グローバル設定（`~/.config/fnox/config.toml`）のほかの秘密もこの鍵で復号することがある。
- `~/.config/pelway-agent-notify/`: 見張り役が今も使う（「通知用の秘密（agent-watch の fnox 設定と age 鍵）」）。

GitHub App（`pelway-dev`・`pelway-review`・`pelway-qa`）のアンインストールと鍵の失効は hatai が行う。上の例外に当たる環境では、使っている名義の App と鍵は残す。リポジトリの中に、これらの App を使う道具は無い。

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
  - `PELWAY_MAIL_API_TOKEN` — メールの提供元の API トークン。使い方は「[本物のメール送信](#本物のメール送信)」。
  - `PELWAY_LLM_API_KEY` — LLMゲートウェイの API キー（#330）。未登録・送信に使えない形のときは runner が台本モードで起動するため個別 ignore。値は環境変数1本で渡し、リポジトリ・CI には置かない。
- 秘密にならない既定値（例: `PELWAY_BIND_ADDR=127.0.0.1:0`）は mise の `[env]` 側に置く。
- `PELWAY_DEMO_DATABASE_URL` は `fnox.toml` に宣言しない。`pelway-demo-server` は、この変数を渡したときだけ PostgreSQL に保存する。保存するものは、チャンネル、発言、承認カード（送信の記録と人の確定を含む）。A/B の判断待ち、runner のタスク、引き継ぎの記録は保存せず、再起動すると消える（#542）。出口検査（reply-guard）の、チャンネルごとの緩和の設定と、通知・監査の記録も保存しない。再起動すると緩和は外れ、厳しい既定に戻る。データベースを安全に使えないときは安全モードで動き、待ち受けの行が `ready` ではなく `safe-mode` になる（[ADR 0024](adr/0024-server-safe-mode.md)）。接続ユーザーに要る権限は `crates/pelway-db/src/chat.rs` の `ChatDb::connect` にある。`PELWAY_DATABASE_URL` は読まないので、fnox の既定値があってもメモリだけで動く。
- 実行時の注入: `mise exec -- fnox exec -- <コマンド>` で環境変数として渡る。
- 本物の値を登録するときは、各自が暗号化プロバイダ（age 等）を設定した上で `fnox set <名前>` を使う。暗号文は `fnox set` が `fnox.toml` へ書き込む設計のため、**運用方針としてチームの合意を先に得ること**。
- 個人用の上書きは `fnox.local.toml`（`.gitignore` 済み）。秘密値を含みうるためコミットしない。

### /home が読み取り専用のとき /tmp 側で作業する手順

/home が読み取り専用に再マウントされたときは、リポジトリを /tmp 側に clone して作業する。clone 先は `mktemp -d` で作った一意な名前にする（理由は下の箇条）。このとき PATH 上の `fnox` は mise の shim で、shim は作業ディレクトリの `mise.toml` を読む。/tmp 側の clone の設定は信頼済みではなく、`mise trust` の記録も /home 側に書けないため、shim は untrusted で失敗すると推定される。mise 2026.11.11 では untrusted の `mise.toml` だけでは shim は失敗せず（`mise.toml` の無いディレクトリでは 'No version is set' で失敗）、/home が ro の環境で shim が失敗したことは Issue #660 の報告どおりだが、その原因は未特定。次の 2 つで回避する。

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

- `/tmp` は同じマシンのほかのユーザーも書けるため、`/tmp/sshims` を先に作られていたり、中に実行ファイルを置かれていたりすると、PATH の先頭から本人の権限で起動され、fnox で管理する秘密を読まれる。そこで次がすべて成功したときだけ使い、1 つでも失敗したら PATH に足さずに止める。
  - `/tmp` が symlink でない本物のディレクトリ（`[ -d /tmp ] && [ ! -L /tmp ]`）で、sticky bit（`[ -k /tmp ]`）と、所有者が自分（`[ -O /tmp ]`）か root（`stat -c %u` が 0）であることを、clone 先の作成・使用と `cd` より前（`if` の先頭の条件）に確かめた。`[ -k ]`・`[ -O ]` は symlink の参照先を見るのに対し `stat -c %u`（`-L` なし）は symlink 自体の所有者を返すため、参照先が別ユーザー所有でも root 所有の symlink なら通ってしまう。symlink 自体も拒否する（`dir_chain_safe` と同じ条件）。sticky でないと、mode 700 で作ったディレクトリでも、相手が本人の `/tmp/sshims` や clone 先を親ディレクトリ内で rename でどけて差し替えられる。sticky があっても /tmp の所有者はほかの利用者の項目を消したり改名したりできるため、所有者が自分でも root でもない /tmp（一部の sandbox など）は使わない。後から検査に失敗しても、シェルはすでに差し替えられたディレクトリに移動している場合がある
  - 自分で新しく作れた（`mkdir -m 700` は既にあれば失敗する）か、symlink をたどらない 1 回の stat（GNU `stat -c '%F %u'`。`LC_ALL=C` でロケールによる翻訳を外す）で「自分が持つ本物のディレクトリ」と分かった。種類と所有者を別々の検査で見ると、検査の間に相手がディレクトリと symlink を入れ替えられる
  - mode 700 にして、ほかのユーザーが書き込めない。chmod の後に中身を調べるため、検査の後に相手が項目を足せない
  - 中に `fnox` という名前の symlink 以外が無いことを、`find` の終了状態と出力の両方で確かめた。出力だけを見ると、列挙に失敗して出力が空のときに通ってしまう（以前ほかのユーザーが書き込めた時期に置かれた項目を使わない）
  - `ln -sfn` で fnox 実体への symlink の置き換えに成功した。`-f` は一時名に作ってから rename で置き換えるため、失敗すると相手が以前置いた `fnox` が残ることがあり、成功するまで PATH に足さない
- clone 先は `mktemp -d` で作り、その直後に `cd` で中に入る。固定の名前（`git clone` の既定の `/tmp/Pelway` など）は、同じマシンの別ユーザーが先に空のディレクトリ（mode 0777）を作っておくと `git clone` がそのまま受け入れ、最上位のディレクトリが相手の持ち物のまま残る。相手はその所有者なので `scripts/` の中のスクリプトを差し替えたり、本人の `mise.toml` を消して自分のものを置いたりでき、`MISE_TRUSTED_CONFIG_PATHS` で信頼した設定ごと本人の権限で動く。`mktemp -d` は mkdir(2) で作るため、既にある名前では EEXIST で失敗して別の名前を試し、先に作られた名前を受け入れない
- リポジトリのスクリプトは相対パスで呼ぶので、clone の中で実行する。`cd` をせずに /tmp など別のディレクトリにいると、そこに先に置かれた同名のスクリプトが本人の権限で動く
- fnox 実体のパスは `~/.local/share/mise/installs/fnox/latest/fnox`。`/tmp/sshims` にはこの symlink だけを置き、PATH の先頭に置いて shim より先に実体が解決されるようにする。
- `MISE_TRUSTED_CONFIG_PATHS` は /tmp 側の clone（`$clone`）を mise に信頼させる（`mise trust` の記録を書かずに済む）。`mise run` など mise 経由のコマンドがこれで動くかは未確認。
- 確かめ方: セットアップ（上の `if` ブロック）全体が成功して `PATH` と `MISE_TRUSTED_CONFIG_PATHS` が設定された場合に限り、clone の中で確かめる（`else` に落ちたときは実行しない）。`command -v fnox` が `/tmp/sshims/fnox` を返し、`fnox list` が成功する。
- 再マウント自体の対策・マウント設定の変更はこの手順の範囲外。

### デモの LLM 接続（#330）

- デモの runner（`pelway-runner`）は環境変数で LLM 接続を組み立てる（`DemoLlmConfig::from_env`。定数名は `crates/pelway-runner/src/demo.rs` の定数を参照）:
  - `PELWAY_LLM_API_KEY` — キー（fnox から注入。下記）。`PELWAY_LLM_KEY_ENV` で読む変数名だけ差し替えられる。
  - `PELWAY_LLM_PROVIDER` / `PELWAY_LLM_BASE_URL` / `PELWAY_LLM_CHAT_MODEL` / `PELWAY_LLM_EMBED_MODEL` / `PELWAY_LLM_RESPONSE_FORMAT` — 提供元の接続設定。既定は Z.ai 汎用エンドポイント + `glm-5.3-flash`（GLM-5.3 Flash。Z.ai 公式のモデルコード）。Coding Plan 向け endpoint（`/api/coding/paas/v4`）は自前アプリからの呼び出しが認められないため使わない。
  - `PELWAY_LLM_BASE_URL` が受ける接続先は Z.ai・OpenAI の 2 つの endpoint に限る（https 必須に加えて既知の提供元に限る。QA 点検 2026-11-17）。それ以外の接続先（ローカルのモック等）は `PELWAY_LLM_CUSTOM_BASE_URL` で明示したときだけ使い、その値が `PELWAY_LLM_BASE_URL` より優先して接続先になる。gateway 組み立て時に接続先（提供元名と base URL。キーは出さない。URL の userinfo とクエリの key/token などの値は `redact_url_for_log` で伏せる）を stderr に出す。
  - `PELWAY_LLM_TIMEOUT_SECS` — 1呼び出しのタイムアウト秒（既定 30）。
  - `PELWAY_LLM_MODE=script` — キーがあっても台本モード（固定の合成応答）で起動する。LLM につなぐときは設定しない。空か空白だけの値は未設定と同じで、キーがあれば LLM につながる。ほかの値では起動に失敗する。モードは起動時に決まるので、変えるには起動し直す。
  - `PELWAY_LLM_BASIS` — LLM を呼ぶ根拠の目的 ID（P01〜P08。既定 `P06`。BYOK のため。hatai 決定 2026-11-16）。`pelway-demo-server` は、この値を保存部の根拠記録と runner の両方に渡す（`crates/pelway-http/src/bin/pelway-demo-server.rs`）。
- 実キーでの実行: `mise exec -- fnox exec -- <デモ起動コマンド>`。キーが未設定・空白のみ・ヘッダーに載せられない文字を含むときは、落ちずに台本モード（固定の合成応答）で起動する。実提供元の呼び出しが失敗（タイムアウト・検証失敗の再試行尽き・拒否など）した呼び出しも「台本の応答で進めます」の進捗行を出して台本へ落ちる。
- 本物の LLM の手動確認（`crates/pelway-runner/tests/real_llm.rs`。hatai だけが実行する）は、台本モードになる設定では合格にせず、理由と直し方を出して失敗する。実行のコマンドはファイルの先頭にある。
- 予備の提供元（GPT Luna。自動切替ではなく設定の差し替え。ADR 0008）: `PELWAY_LLM_PROVIDER=openai PELWAY_LLM_BASE_URL=https://api.openai.com/v1 PELWAY_LLM_CHAT_MODEL=gpt-6-luna PELWAY_LLM_RESPONSE_FORMAT=json_schema`（キーは同じ `PELWAY_LLM_API_KEY`）。
- `mise run demo-check` との関係: 許可接続先は 127.0.0.1 と ::1 のみで、実 LLM（z.ai）への接続は検査の対象外とする。提供元 endpoint の宣言は `crates/pelway-llm/src/config.rs` の1ファイルに集約し、そのファイルだけを external-refs 段階の除外とした（`scripts/demo-check/lib.sh` の除外コメント）。他の製品ソースに endpoint を書くと検査が落ちる。`DEMO_CHECK_ACCEPTANCE=1` の runtime loopback 検査は実 LLM 実行環境では成立しないため、実キーでの完走確認は demo-check の合格とは別に手動で記録する。

### 本物のメール送信

`pelway-demo-server` は、既定では承認しても疑似送信にする。設定を揃えて有効にしたときだけ、承認した顧客宛てのメールを提供元（Cloudflare Email Service）へ送る。範囲と順序の決まりは [ADR 0016](adr/0016-external-email-sending.md)、変数の名前と受け付ける値は `crates/pelway-http/src/mail.rs` の先頭にある。

**本物の宛先へ送るには、hatai の別の許可が要る。** #1440 の許可はテスト宛先への 1 通だけで、使い終わっている。許可が出るまでは、模擬サーバーにだけつなぐ。

1. 変数を `fnox.local.toml` かシェルで渡す。宛先のアドレスは、公開しているこのリポジトリに書かない。`PELWAY_DEMO_DATABASE_URL` も要る。開始の記録が再起動で消えると、同じメールを 2 回送りうるため。同じデータベースを使うサーバーは 1 つだけ動かせて、2 つ目は起動に失敗する。互いの変更が見えず、カードの本文やコメントを上書きし合うため。前のサーバーが強制終了した後は、そのまま起動し直せる。動いている間にデータベースとの接続が切れると、サーバーは終了する。疑似送信で作ったカードは、同じデータベースで本物の送信を有効にしても `sender_mismatch` で断られるので、下書きから作り直す。
2. **許可が出るまでは、`PELWAY_MAIL_LOOPBACK_ADDR` に模擬サーバーを必ず設定する。** 無いと、本物の提供元につながる。このときトークンは要らない。試したカードは送信済みとして残るので、データベースは本物の送信と分ける。
3. `mise exec -- fnox exec -- cargo run -p pelway-http --bin pelway-demo-server` で起動し、**承認する前に**、出力が `mail=loopback` であることを確かめる。`mail=live` なら、承認すると本物のメールが出る。クライアントの承認カードにも、模擬サーバー行きか本物かが出る。

AI の下書きの宛先は、台本モードでは表示名、LLM では応答しだいなので、そのままでは送れないことがある。`PELWAY_MAIL_DRAFT_RECIPIENT` に許可リストのアドレスを 1 つ渡すと、どちらのモードでも下書きの宛先がそのアドレスになる。LLM には渡らないが、承認カードのほか、会話に出る下書きの投稿にも載り、データベースに残る。

許可が出たら、`mise exec -- fnox set PELWAY_MAIL_API_TOKEN` でトークンを登録し、`PELWAY_MAIL_LOOPBACK_ADDR` を外す。暗号文を `fnox.toml` に書く前に、「シークレットの扱い（fnox）」のとおりチームの合意を得る。試しに送るだけなら、トークンも起動するシェルの環境変数で渡せる。

止めるには、`PELWAY_MAIL_SEND_ENABLED` と `PELWAY_MAIL_DRAFT_RECIPIENT` を外して起動し直す。宛先だけが残っていると、送れるつもりで疑似送信になるのを防ぐため、起動に失敗する。

## 依存クレートの検査（cargo-deny）

- ツールは `mise.toml` の `[tools]` で `aqua:EmbarkStudios/cargo-deny`（0.22.3）を固定する（`mise.lock` が URL と checksum で取得物を固定。crates.io の同名パッケージを `cargo install` するとソースビルドになるため、公式の事前ビルド済みバイナリを使う）。[0.22.3 のリリース](https://github.com/EmbarkStudios/cargo-deny/releases/tag/0.22.3)は Intel macOS（`x86_64-apple-darwin`）向けの事前ビルド済みバイナリを公開していないため、定義の `os` を Linux・Apple silicon Mac・Windows x64 に限定する（コンテナ構成で Intel Mac は対象外）。
- 設定はリポジトリ直下の `deny.toml`（ゲート）と `deny-warn.toml`（unmaintained / unsound の警告表示）。実行は `mise run deny-check` で、`verify-static`（CI の `static` ジョブ）に含まれる。cargo をコンパイルに使わない（`cargo metadata` と `Cargo.lock` を読むだけ）。警告行への組み立て（advisory の ID の抜き出しを含む）は `scripts/deny-warn-extract.ts` が担い、`scripts/tests/deny-warn-extract.test.sh`（`script-test` 経由）が cargo-deny の実際の出力を写した固定サンプルで確かめる。
- 検査内容とポリシー（詳細は `deny.toml` のコメント）:
  - **advisories**: RustSec の脆弱性（vulnerability）が 1 件でもあれば失敗。yanked 版も失敗。unmaintained / unsound は検査を失敗させず、`deny-check` タスクの第2段（`deny-warn.toml` で all として検出し、結果を警告として表示して終了コード 0 で終える）で毎回警告に出す（0.22.3 の設定スキーマに警告レベルが無いための代替。既知の勧告は `ignore` の台帳 + フォロー Issue で管理）。
  - **licenses**: allow リストは現在の依存ツリーで実際に使われているライセンスだけ（棚卸し表: `docs/worklogs/issue-168.md`）。MPL-2.0 は hatai の判断で許可（#168。GPL 系は許可しない）。ワークスペース内クレート（license 宣言なし・`publish = false`）は `[licenses.private]` で対象外。
  - **bans**: 同一クレートの複数版は警告（解消は上流の更新待ち）。ワイルドカード指定（`version = "*"`、version なしの path 依存）は失敗。ワークスペース内の path 依存には `version = "0.0.0"` を付ける。
  - **sources**: 取得元は crates.io のみ。git 依存・別のレジストリは失敗。
- **例外の足し方**: `deny.toml` の `ignore`（advisories）・allow リスト（licenses）に足すときは、理由と解消用のフォロー Issue の番号を必ず添える。`unused-ignored-advisory = "allow"` は `unmaintained = "none"` と組み合わせた台帳運用のため、エントリが未使用になっても警告が出ない。フォロー Issue を閉じたらエントリを削除する。ライセンスを追加するときは worklog の棚卸し表も更新する。
- CI の `static` ジョブのチェック名 `static (hk / fnox / pitchfork)` は workflow 側の表示名。実行内容の単一の管理元は `mise.toml` の `verify-static`（#168 では workflow 表示名の変更は対象外）。

## 境界の検査（AEL）

`mise run ael-check` は 2 つを検査する。AEL が `.ael/system.k` に書いた境界に反する import を落とし、`scripts/crate-deps-check.ts` が、開発用に留める crate を `[dependencies]` へ移す変更と、`extern crate` で別名を付ける変更を落とす。AEL は `Cargo.toml` の依存の区分と `extern crate` の別名を見ないので、両方が要る。境界ごとの理由は `.ael/system.k` の `reason` に、違反を落とすことの確認は `scripts/tests/ael-boundaries.test.sh` にある。

- crate を足す・消すとき、`pelway-http` の `src/bin/` か `pelway-runner` の `src/` にファイルを足すときは、`.ael/system.k` の所有の宣言も直す。直さないと検査が落ちる。
- AEL が検査するのは Rust のソースに書かれた import とパスだけで、マクロが作る参照、glob の import（`use pelway_runner::*`）越しの参照、実行時に渡される依存は見えない。

**仕様の変更の承認**: `.ael/` の変更は architect の承認を得てから行う。architect は `AGENTS.md` の「Daily decisions」の日常の判断者で、禁止を外す・弱める変更や検査の対象から外す変更がセキュリティの境界に当たるときは、`AGENTS.md` の「Reserved for hatai」のとおり hatai である。承認は、仕様をどう変えるかを書いた Issue に architect が付けた `ready-for-agent` か、architect が書いた未編集のコメントで示す。実装担当はその URL を PR 本文に書き、レビュー担当は `.ael/` の差分が承認の範囲に収まることを確かめる。`ael check` は、コミットしていない `.ael/` の変更を終了コード 3 で落とす。承認を得た変更に限り、`PELWAY_AEL_SPEC_APPROVED=1 mise run verify` で通す。承認が無いのに違反を消すために `.ael/` を直したり、この変数を付けたりしない。コミットした後の変更は CI の `ael` ジョブでは落ちないので、承認の有無はレビューで確かめる。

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

## pitchfork について

- ツールの版は `mise.toml` で固定する。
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

- `agent-watch` の内部仕様（状態ファイル・リトライ・送信期限・受信箱・起こし判定・書き換え検知・タイムアウト）の正本は [docs/agents/agent-watch.md](agents/agent-watch.md)。
- OTel の合図の並行測定（通知は変わらない。ログの読み方は [docs/agents/agent-watch.md](agents/agent-watch.md)）:
  1. 見張り役を入れ替え、`shadow` で動かす。`pitchfork logs agent-watch` に `SIGNAL shadow listening=` が出れば受信できる。

     ```bash
     mise run agent-watch-install
     printf 'shadow\n' > ~/.config/pelway-agent-notify/agent-watch-signal
     pitchfork restart agent-watch
     ```

  2. 実行中のスレッドが無いときに、T3 の「Settings → Maintenance → Diagnostics」で traces の送り先を `http://127.0.0.1:43180/v1/traces` にし、T3 サーバーを再起動する。
  3. 直近 3 日の比較の結果を、イベントの種類ごとに数える。

     ```bash
     pitchfork logs agent-watch --raw --no-pager --since "$(date -d '3 days ago' '+%Y-%m-%d %H:%M:%S')" |
       grep -o 'SIGNAL compare .*' | sed -E 's/thread=[^ ]+ //; s/ lead_secs=.*//' | sort | uniq -c
     ```

     `updatedAt` より前に終わった合図で対応とみなした件数は、同じログを `grep -c 'ended_secs=-'` で数える。合図の無かった変化は `grep 'matched=false'` で 1 件ずつ出し、スレッド ID から原因を調べる。対応する合図のある割合は、終了（`finished`・`failed`・`cancelled`）と `waiting` のそれぞれで、`matched=true` の件数を `matched=true` と `matched=false` の合計で割って出す。`excluded=` の行は割合に入れず、件数だけを報告する。

  4. 途切れた後に戻った分の `silent_secs` を合計する（秒）。コマンドで扱えない分は手で直す。`SIGNAL silent` の行のうち、次に出る行が `SIGNAL active` でないものは、1 行ごとに途切れの時間を足す。終わりは、次が `SIGNAL shadow listening=`（途切れている間の再起動）ならその行の時刻、次の行が無ければ今とする。始まりは、`SIGNAL silent` の行の時刻から `crates/pelway-agent-watch/src/compare.rs` の `SILENT_MS` を引いたおおよその時刻とする。T3 を止めていた時間も合計に入るので、手元の記録をもとに引く。割合は、この合計を、T3 と agent-watch の両方が動いていた秒数（直近 3 日から、どちらかが止まっていた時間を引く）で割って出す。時刻を見るため、このコマンドには `--raw` を付けない。

     ```bash
     pitchfork logs agent-watch --no-pager --since "$(date -d '3 days ago' '+%Y-%m-%d %H:%M:%S')" |
       grep -E 'SIGNAL (silent|active|shadow listening=)' | tee /dev/stderr | awk -F'silent_secs=' 'NF > 1 { s += $2 } END { print s + 0 }'
     ```

  5. CPU の使用率を見る（起動からの平均。agent-watch が動かす `t3` は含まない）。

     ```bash
     ps -o cputimes=,etimes= -p "$(pgrep -x pelway-agent-wa)" | awk '{printf "%.2f%%\n", 100 * $1 / $2}'
     ```

  - 戻すには、設定ファイルに `off` と書いて `pitchfork restart agent-watch`。T3 の送り先は残してもよく、T3 の再起動は要らない。
- 送らずに試すには `cargo run -p pelway-agent-watch -- --once --dry-run`（状態ファイルは読むだけで書き換えず、受信箱にも書かず、起こしも送らない）。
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

## 見張りの PATH（conductor-watch の unit）

`pelway-conductor-watch.service` の PATH には mise の shims（`~/.local/share/mise/shims`）が要る。mise で入れたツールは shims からしか見つからず、systemd のユーザーサービスの既定の PATH には入らないため。

- PATH は drop-in `~/.config/systemd/user/pelway-conductor-watch.service.d/path.conf` が決める。`scripts/conductor-watch-ensure.sh` が、無ければ呼び出し元の PATH をもとに作り、あれば shims だけを足す。shims が入っていれば書き換えないので、`gh` などの場所が変わったときは、このファイルの PATH を手で直す。
- `systemctl --user edit` で作る `override.conf` では PATH を直せない。`path.conf` が名前の順で後に読まれ、そちらが勝つ。

見張りの `slots.json` が `issue-list-failed` のまま戻らないときは、次の順で直す。

1. `scripts/conductor-watch-ensure.sh` を実行する。`path.conf` に shims が無ければ足して、見張りを起動し直す。
2. 次の巡回のあとも戻らなければ、動いている見張りの PATH で `gh` を実行する。

   ```bash
   pid="$(systemctl --user show pelway-conductor-watch.service -p MainPID --value)"
   unit_path="$(tr '\0' '\n' < "/proc/$pid/environ" | sed -n 's/^PATH=//p')"
   env PATH="$unit_path:$HOME/.local/bin:/home/linuxbrew/.linuxbrew/bin" gh issue list --repo hatai/Pelway --limit 1
   ```

   - `gh` が見つからないときは、`path.conf` の PATH に `gh` の場所を足し、`systemctl --user daemon-reload` のあと `systemctl --user restart pelway-conductor-watch.service` で適用する。
   - ほかのエラー（ログイン切れ、API の上限など）が出たときは、PATH ではなくそのエラーを直す。
3. 次の巡回のあと、`slots.json` の `status` が `ok` に戻ったことを確かめる。

`watch.log`（`slots.json` と同じ場所）の `WATCHER path-incomplete` の行は、その起動のときに見つからなかったもの（`missing=`）と PATH（`path=`）を示す手がかりである。ログは追記されるので、直したあとも前の行が残る。Issue 一覧の取得に要るのは `gh` で、`missing=fnox` だけなら一覧の失敗の原因ではない。

## 既知の事項・未解決

1. **WSL の `/` shared mount 警告**: podman の rootless 実行時に出ることがある。smoke には影響しないが、bind mount を使う場面への影響は未確認。実使用時に検証する。
2. `docs/architecture-v0.7.md` の実行ビット（100755）は意図的にそのまま（凍結文書のため変更禁止）。
3. macOS（Apple container）の手順は未検証。Intel Mac は対象外。
4. `mise activate`（シェル統合）は `~/.bashrc` 等の変更が必要なため設定していない。必要なら利用者が各自で設定する（[シェル設定](https://mise.jdx.dev/shell-setup.html)）。それまでは `mise exec --` を使う。
